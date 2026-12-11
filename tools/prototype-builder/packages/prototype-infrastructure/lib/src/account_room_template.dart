/// 房间状态在串行 owner 内，Redis 校验在独立的有界执行器内。
const accountRoomServiceTemplate = r'''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.node.ObjectNode;
import group.zn.zero.auth.TokenIdentity;
import group.zn.zero.auth.TokenVerifier;
import group.zn.zero.game.persistence.PersistentProfiles;
import group.zn.zero.player.PlayerProfile;
import io.netty.channel.Channel;
import io.netty.handler.codec.http.websocketx.TextWebSocketFrame;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentMap;
import java.util.concurrent.Executor;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.atomic.AtomicBoolean;

/** token 验证 -> owner 业务 -> 响应；远程 IO 从不占用房间 owner。 @author zn */
public final class RoomService implements AutoCloseable {
  /** 房间状态只在 owner 访问。 */
  private final Map<String, Room> rooms = new HashMap<>();
  /** 幂等记录只在 owner 访问，键包含玩家 ID。 */
  private final Map<CommandKey, CommandRecord> commands = new HashMap<>();
  /** 等待持久结算的房间锁，只由 owner 修改。 */
  private final java.util.Set<String> settling = new java.util.HashSet<>();
  /** 已接纳且等待持久确认的命令收据槽位；只由owner修改，计入同一容量。 */
  private final java.util.Set<CommandKey> pendingCommands = new java.util.HashSet<>();
  /** 每连接不可变身份绑定；IO/owner 并发读写。 */
  private final ConcurrentMap<Channel, Binding> bindings = new ConcurrentHashMap<>();
  /** 串行房间 owner。 */
  private final RoomOwner owner;
  /** 外部受管 token IO 执行器。 */
  private final Executor authentication;
  /** 只读 token 校验接口。 */
  private final TokenVerifier tokens;
  /** 可空仅供无数据库单测注入；生产组合根必须提供。 */
  private final MongoGamePersistence persistence;
  /** 关闭准入标志。 */
  private final AtomicBoolean closed = new AtomicBoolean();

  /** 创建服务，无后台线程。 @param roomExecutor 单线程 owner。 @param authentication 有界 IO。
   * @param tokens 只读权威校验口。 */
  public RoomService(ThreadPoolExecutor roomExecutor, Executor authentication, TokenVerifier tokens) {
    this(roomExecutor, authentication, tokens, null);
  }

  /** 生产构造；Mongo IO 与 Redis IO 均提交到有界外部执行域。 */
  public RoomService(ThreadPoolExecutor roomExecutor, Executor authentication, TokenVerifier tokens,
      MongoGamePersistence persistence) {
    this.owner = new RoomOwner(roomExecutor);
    this.authentication = authentication;
    this.tokens = tokens;
    this.persistence = persistence;
  }

  /** 先读取 Redis，再转移到 owner；线程安全。 @param command 命令。 @param channel 连接。
   * @return 异步响应，错误不包含凭据。 */
  public CompletionStage<ObjectNode> dispatch(JsonNode command, Channel channel) {
    if (closed.get()) return CompletableFuture.completedFuture(Protocol.error("SERVER_CLOSED", "server closed"));
    String token = Protocol.text(command, "sessionToken");
    return CompletableFuture.supplyAsync(() -> tokens.verify(token), authentication)
        .thenCompose(identity -> persistentProfile(identity.playerId()).thenCompose(profile -> {
          String type = Protocol.text(command, "type");
          if ("player.profile".equals(type)) return CompletableFuture.completedFuture(profileResponse(profile));
          if ("player.rename".equals(type)) return rename(command, identity.playerId(), profile);
          if ("match.status".equals(type)) return matchStatus(command, profile);
          if ("room.finish".equals(type) && persistence != null && profile != null) {
            return durableFinish(command, channel, identity, profile, token);
          }
          return owner.submit(() -> handle(command, channel, token, identity, profile));
        }))
        .exceptionally(AuthResponses::failure);
  }

  private CompletionStage<ObjectNode> durableFinish(JsonNode command, Channel channel,
      TokenIdentity identity, PlayerProfile profile, String token) {
    String roomId = Protocol.text(command, "roomId");
    String matchId = Protocol.text(command, "matchId");
    if (!identifier(roomId) || matchId == null || !matchId.matches(
        "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}")) {
      return CompletableFuture.completedFuture(Protocol.error("INVALID_COMMAND", "roomId and UUID matchId required"));
    }
    String commandId = Protocol.text(command, "commandId");
    if (!identifier(commandId)) {
      return CompletableFuture.completedFuture(Protocol.error("INVALID_COMMAND", "commandId required"));
    }
    String player = Long.toString(profile.uid());
    CommandKey key = new CommandKey(roomId, player, commandId);
    return owner.submitValue(() -> {
      ObjectNode identityError = bindIdentity(command, channel, token, identity, player);
      if (identityError != null) return new DurableDecision(identityError, null, roomId);
      ObjectNode immediate = admitRoomCommand(command, "room.finish", key);
      if (immediate != null) return new DurableDecision(immediate, null, roomId);
      Room room = rooms.get(roomId);
      if (room == null || room.stateValue() != Room.State.ACTIVE || !room.participants().contains(player)) {
        return new DurableDecision(Protocol.error("INVALID_STATE", "room is not active or is already settling"), null, roomId);
      }
      if (!settling.add(roomId)) {
        return new DurableDecision(Protocol.error("INVALID_STATE", "room is not active or is already settling"), null, roomId);
      }
      var participants = room.participants();
      String other = participants.stream().filter(value -> !value.equals(player))
          .findFirst().orElse(null);
      if (other == null || !other.matches("[0-9]+")) {
        settling.remove(roomId);
        return new DurableDecision(Protocol.error("INVALID_STATE", "room requires two persistent players"), null, roomId);
      }
      pendingCommands.add(key);
      return new DurableDecision(null,
          new group.zn.zero.game.persistence.MatchSettlement(matchId, 0, roomId, player, other, "finished"), roomId, key);
    }).thenCompose(candidate -> {
      if (candidate.replay() != null) return CompletableFuture.completedFuture(candidate.replay());
      if (candidate.settlement() == null) return CompletableFuture.completedFuture(
          Protocol.error("INVALID_STATE", "room is not active or is already settling"));
      return commitAdmittedFinish(candidate, channel);
    });
  }

  /** Mongo确认后的回调只执行已准入意图，不重验/覆盖绑定或再次争用收据槽位。 */
  private CompletionStage<ObjectNode> commitAdmittedFinish(DurableDecision candidate, Channel channel) {
    CompletionStage<group.zn.zero.game.persistence.MatchSettlement> write;
    try { write = persistence.settlements().commit(candidate.settlement()); }
    catch (RuntimeException failure) { write = CompletableFuture.failedFuture(failure); }
    return write.handle((committed, error) -> owner.<ObjectNode>submitCompletion(() -> {
      try {
        if (error != null) return AuthResponses.failure(error);
        CommandKey key = candidate.key();
        ObjectNode response = apply("room.finish", key.room(), key.player(), channel, key.command(), committed.id());
        if (!response.path("ok").asBoolean()) return Protocol.error("GAME_WRITE_UNKNOWN", "query original matchId");
        return publishCommand(key, "room.finish", response);
      } catch (RuntimeException failure) {
        return Protocol.error("GAME_WRITE_UNKNOWN", "query original matchId");
      } finally { releaseDurable(candidate.key()); }
    })).thenCompose(stage -> stage).exceptionally(failure ->
        Protocol.error("GAME_WRITE_UNKNOWN", "query original matchId"));
  }

  /** 释放同一owner预留；失败不隐式重发、不换matchId。 */
  private void releaseDurable(CommandKey key) {
    pendingCommands.remove(key);
    settling.remove(key.room());
  }

  private CompletionStage<ObjectNode> matchStatus(JsonNode command, PlayerProfile profile) {
    if (persistence == null || profile == null) {
      return CompletableFuture.completedFuture(Protocol.error("SETTLEMENT_UNAVAILABLE", "persistent settlement unavailable"));
    }
    String matchId = Protocol.text(command, "matchId");
    return persistence.settlements().find(matchId, Long.toString(profile.uid())).thenApply(value -> {
      ObjectNode response = Protocol.ok("match.status", null);
      response.put("matchId", value.id()); response.put("roomId", value.roomId());
      response.put("state", value.outcome()); response.put("version", value.version()); return response;
    });
  }

  private CompletionStage<PlayerProfile> persistentProfile(String principal) {
    if (persistence == null) return CompletableFuture.completedFuture(null);
    try {
      return persistence.profiles().load(principal);
    } catch (RejectedExecutionException error) {
      return CompletableFuture.failedFuture(error);
    }
  }

  private ObjectNode profileResponse(PlayerProfile profile) {
    ObjectNode result = Protocol.ok("player.profile", null);
    if (profile == null) result.put("error", "persistent profile adapter unavailable");
    else { result.put("playerId", profile.uid()); result.put("name", profile.name()); result.put("version", profile.version()); }
    return result;
  }

  private CompletionStage<ObjectNode> rename(JsonNode command, String principal, PlayerProfile profile) {
    if (persistence == null || profile == null || !command.path("expectedVersion").canConvertToLong()) {
      return CompletableFuture.completedFuture(Protocol.error("INVALID_COMMAND", "expectedVersion and persistent profile required"));
    }
    return persistence.profiles().rename(principal,
        command.path("expectedVersion").asLong(), Protocol.text(command, "name"))
        .thenApply(this::profileResponse);
  }

  private ObjectNode handle(JsonNode command, Channel channel, String token, TokenIdentity identity,
      PlayerProfile profile) {
    String type = Protocol.text(command, "type");
    String player = profile == null ? identity.playerId() : Long.toString(profile.uid());
    ObjectNode identityError = bindIdentity(command, channel, token, identity, player);
    if (identityError != null) return identityError;
    if ("session.status".equals(type)) {
      ObjectNode result = Protocol.ok(type, null);
      result.put("playerId", player);
      result.put("expiresAtEpochMillis", identity.expiresAtEpochMillis());
      return result;
    }
    if (type == null || !type.startsWith("room.")) return Protocol.error("UNKNOWN_TYPE", "game commands only");
    CommandKey key = new CommandKey(Protocol.text(command, "roomId"), player, Protocol.text(command, "commandId"));
    ObjectNode immediate = admitRoomCommand(command, type, key);
    if (immediate != null) return immediate;
    return publishCommand(key, type, apply(type, key.room(), player, channel, key.command(), null));
  }

  /** 普通命令与持久命令共用身份准入；只在owner调用，凭据只更新一次。 */
  private ObjectNode bindIdentity(JsonNode command, Channel channel, String token, TokenIdentity identity, String player) {
    String claimed = Protocol.text(command, "playerId");
    if (claimed != null && !claimed.equals(player)) return Protocol.error("IDENTITY_MISMATCH", "identity mismatch");
    if (channel != null) {
      Binding previous = bindings.get(channel);
      if (previous != null && (!previous.player().equals(player)
          || !previous.principal().equals(identity.playerId()))) {
        return Protocol.error("IDENTITY_MISMATCH", "connection identity cannot change");
      }
      if (previous == null) channel.closeFuture().addListener(ignored -> bindings.remove(channel));
      bindings.put(channel, new Binding(player, identity.playerId(), token));
    }
    return null;
  }

  /** null表示接纳；缓存/错误为立即结果，不取得持久写入资源。 */
  private ObjectNode admitRoomCommand(JsonNode command, String type, CommandKey key) {
    String roomId = key.room(); String player = key.player(); String commandId = key.command();
    if (!identifier(roomId)) return Protocol.error("INVALID_COMMAND", "roomId required");
    if (settling.contains(roomId)) return Protocol.error("SERVER_BUSY", "room settlement is committing");
    if ("room.commandStatus".equals(type)) {
      String target = Protocol.text(command, "queryCommandId");
      CommandRecord record = commands.get(new CommandKey(roomId, player, target));
      if (record == null) return Protocol.error("COMMAND_UNKNOWN", "command result unavailable");
      ObjectNode result = Protocol.ok(type, null);
      result.set("result", record.response().deepCopy()); return result;
    }
    if (!identifier(commandId)) return Protocol.error("INVALID_COMMAND", "commandId required");
    CommandRecord previous = commands.get(key);
    if (previous != null) {
      if (!previous.type().equals(type)) return Protocol.error("COMMAND_ID_REUSED", "commandId reused");
      ObjectNode result = previous.response().deepCopy(); result.put("replayed", true); return result;
    }
    if (commands.size() >= 100000 - pendingCommands.size()) return Protocol.error("IDEMPOTENCY_CAPACITY", "command budget full");
    return null;
  }

  /** owner 独占记录已完成命令并推送；持久流程必须在保存确认后调用。 */
  private ObjectNode publishCommand(CommandKey key, String type, ObjectNode response) {
    commands.put(key, new CommandRecord(type, response.deepCopy()));
    Room room = rooms.get(key.room());
    if (response.path("ok").asBoolean() && room != null && !"room.snapshot".equals(type)) {
      room.publish(response, this::push);
    }
    return response;
  }

  private ObjectNode apply(String type, String roomId, String player, Channel channel, String commandId, String matchId) {
    if ("room.create".equals(type)) {
      if (rooms.containsKey(roomId)) return Protocol.error("ROOM_EXISTS", "room exists");
      if (rooms.size() >= 1024) return Protocol.error("ROOM_CAPACITY", "room budget full");
      Room room = new Room(roomId, player);
      rooms.put(roomId, room);
      return room.create(channel, commandId);
    }
    Room room = rooms.get(roomId);
    if (room == null) return Protocol.error("ROOM_UNAVAILABLE", "room state is process-local");
    return room.apply(type, player, channel, commandId, matchId);
  }

  private boolean identifier(String value) { return value != null && value.matches("[A-Za-z0-9_.-]{1,128}"); }

  private void push(Channel channel, ObjectNode response) {
    Binding binding = bindings.get(channel);
    if (binding == null || !channel.isActive()) return;
    try {
      CompletableFuture.supplyAsync(() -> tokens.verify(binding.token()), authentication)
          .whenComplete((identity, error) -> {
            if (bindings.get(channel) != binding) return;
            if (error != null) {
              bindings.remove(channel, binding);
              channel.writeAndFlush(new TextWebSocketFrame(AuthResponses.failure(error).toString()));
            } else if (binding.principal().equals(identity.playerId()) && channel.isActive()) {
              channel.writeAndFlush(new TextWebSocketFrame(Protocol.push(response).toString()));
            }
          });
    } catch (RejectedExecutionException error) {
      channel.writeAndFlush(new TextWebSocketFrame(Protocol.error("SERVER_BUSY", "push validation busy").toString()));
    }
  }

  /** 关闭准入并在 owner 中释放房间；组合根先排空认证 IO。 */
  @Override public void close() {
    if (!closed.compareAndSet(false, true)) return;
    owner.closeAfterDrain(() -> {
      rooms.values().forEach(Room::close); rooms.clear(); commands.clear(); bindings.clear(); settling.clear(); pendingCommands.clear();
      return Protocol.ok("closed", null);
    }).toCompletableFuture().join();
  }

  /** 服务端UID与已验证账号principal分属不同身份维度；凭据仅在内存使用，禁止日志输出。 */
  private record Binding(String player, String principal, String token) {
    @Override public String toString() { return "Binding[redacted]"; }
  }
  /** 幂等作用域包含玩家，结果不可由其他账号查询。 */
  private record CommandKey(String room, String player, String command) { }
  /** 响应不含凭据。 */
  private record CommandRecord(String type, ObjectNode response) { }
  /** owner 预检结果；重放不再次访问 Mongo 或房间状态。 */
  private record DurableDecision(ObjectNode replay,
      group.zn.zero.game.persistence.MatchSettlement settlement, String roomId, CommandKey key) {
    private DurableDecision(ObjectNode replay, group.zn.zero.game.persistence.MatchSettlement settlement, String roomId) {
      this(replay, settlement, roomId, null);
    }
  }
}
''';
