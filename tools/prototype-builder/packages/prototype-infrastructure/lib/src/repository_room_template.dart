/// 基于仓库 LocalRoomService 的协议适配代码；房间状态唯一保存在仓库实现中。
/// 串行 owner 调用同步本地 Actor 调度器，不在 Netty IO 线程阻塞等待任务。
const repositoryRoomTemplate = '''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.node.ObjectNode;
import group.zn.zero.actor.scheduler.LocalActorScheduler;
import group.zn.zero.room.LocalRoomService;
import group.zn.zero.room.PlayerSlot;
import group.zn.zero.room.RoomId;
import group.zn.zero.room.RoomSnapshot;
import io.netty.channel.Channel;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.CompletionStage;

/** 房间协议适配；由外层受管串行 owner 独占调用。状态由 zero-room 持有。 @author zn */
public final class Room implements AutoCloseable {
  /** 原型协议状态；由仓库状态与成员准备情况派生。 */
  public enum State { WAITING, READY, ACTIVE, FINISHED }
  /** 房间唯一标识。 */
  private final RoomId id;
  /** 同步本地调度器，无独立线程，预算由仓库实现管理。 */
  private final LocalActorScheduler scheduler = new LocalActorScheduler();
  /** 房间状态与变更的唯一实现。 */
  private final LocalRoomService backend = new LocalRoomService(scheduler);
  /** 玩家当前推送连接，仅由串行 owner 修改。 */
  private final Map<String, Channel> channels = new LinkedHashMap<>();
  /** 创建者，用于绑定首个响应连接。 */
  private final String creator;

  /** 创建双玩家内存房间；由串行 owner 调用；非法标识向上抛出。 */
  public Room(String roomId, String playerId) {
    id = new RoomId(roomId);
    creator = playerId;
    backend.create(id, 2, 0);
    completed(backend.join(id, playerId));
  }

  /** 返回稳定房间 ID；不修改状态。 */
  public String id() { return id.value(); }

  /** 绑定创建连接并返回快照；仅限 owner 调用。 */
  public ObjectNode create(Channel channel, String commandId) {
    attach(creator, channel);
    return snapshot("room.create", commandId);
  }

  /** 执行已鉴权命令；输入由外层校验，错误转换为稳定协议码。 */
  public ObjectNode apply(String type, String playerId, Channel channel, String commandId) {
    return apply(type, playerId, channel, commandId, null);
  }

  /** 执行可携带持久结算 ID 的命令；结算 ID 由外层 Mongo 事务记录。 */
  public ObjectNode apply(String type, String playerId, Channel channel, String commandId, String matchId) {
    if ("room.snapshot".equals(type)) {
      if (!players().containsKey(playerId)) return Protocol.error("PLAYER_NOT_IN_ROOM", "player must join first");
      attach(playerId, channel);
      return snapshot(type, commandId);
    }
    if ("room.join".equals(type)) return join(playerId, channel, commandId);
    if ("room.ready".equals(type)) return ready(playerId, channel, commandId);
    if ("room.start".equals(type)) return start(playerId, channel, commandId);
    if ("room.finish".equals(type)) return finish(playerId, channel, commandId, matchId);
    return Protocol.error("UNKNOWN_TYPE", "unsupported room message type");
  }

  /** 当前状态；仅由游戏 owner 读取。 */
  public State stateValue() { return state(); }

  /** 当前成员快照；仅由游戏 owner 读取。 */
  public java.util.Set<String> participants() { return java.util.Set.copyOf(players().keySet()); }

  private ObjectNode join(String playerId, Channel channel, String commandId) {
    if (playerId == null || playerId.isBlank()) return Protocol.error("INVALID_PLAYER", "playerId is required");
    Map<String, Boolean> players = players();
    if (!players.containsKey(playerId)) {
      if (state() != State.WAITING || players.size() >= 2) return Protocol.error("INVALID_STATE", "room cannot accept another player");
      completed(backend.join(id, playerId));
    }
    attach(playerId, channel);
    return snapshot("room.join", commandId);
  }

  private ObjectNode ready(String playerId, Channel channel, String commandId) {
    State state = state();
    Map<String, Boolean> players = players();
    if (!players.containsKey(playerId)) return Protocol.error("PLAYER_NOT_IN_ROOM", "player must join first");
    if (state != State.WAITING) return Protocol.error("INVALID_STATE", "ready is only accepted while waiting");
    completed(backend.ready(id, playerId));
    attach(playerId, channel);
    return snapshot("room.ready", commandId);
  }

  private ObjectNode start(String playerId, Channel channel, String commandId) {
    if (!players().containsKey(playerId)) return Protocol.error("PLAYER_NOT_IN_ROOM", "player must join first");
    if (state() != State.READY) return Protocol.error("INVALID_STATE", "both players must be ready");
    completed(backend.start(id));
    attach(playerId, channel);
    return snapshot("room.start", commandId);
  }

  private ObjectNode finish(String playerId, Channel channel, String commandId, String matchId) {
    if (!players().containsKey(playerId)) return Protocol.error("PLAYER_NOT_IN_ROOM", "player must join first");
    if (state() != State.ACTIVE) return Protocol.error("INVALID_STATE", "room is not active");
    completed(backend.settle(id, matchId == null ? commandId : matchId, "finished"));
    attach(playerId, channel);
    return snapshot("room.finish", commandId);
  }

  private State state() {
    RoomSnapshot value = backend.snapshot(id);
    return switch (value.state()) {
      case RUNNING -> State.ACTIVE;
      case SETTLED, CLOSED -> State.FINISHED;
      case WAITING -> value.members().size() == 2 && value.members().stream()
          .allMatch(member -> member.slot() == PlayerSlot.READY) ? State.READY : State.WAITING;
    };
  }

  private Map<String, Boolean> players() {
    Map<String, Boolean> result = new LinkedHashMap<>();
    backend.snapshot(id).members().forEach(member -> result.put(member.playerId(),
        member.slot() == PlayerSlot.READY || member.slot() == PlayerSlot.PLAYING));
    return result;
  }

  private void attach(String playerId, Channel channel) {
    if (channel != null && playerId != null) channels.put(playerId, channel);
  }

  private ObjectNode snapshot(String type, String commandId) {
    ObjectNode response = Protocol.ok(type, commandId);
    response.put("roomId", id.value());
    response.put("state", state().name());
    ObjectNode ready = response.putObject("players");
    players().forEach(ready::put);
    return response;
  }

  private static void completed(CompletionStage<?> operation) {
    var result = operation.toCompletableFuture();
    if (!result.isDone()) throw new IllegalStateException("local room scheduler must complete inline");
    result.join();
  }

  /** 断线只撤销推送连接，保留同进程房间状态；owner 独占调用。 */
  public void disconnected(Channel channel) {
    channels.entrySet().removeIf(entry -> entry.getValue() == channel);
  }

  /** 发布已提交状态；连接写入为 Netty 异步操作，owner 不等待网络。 */
  public void publish(ObjectNode response) {
    channels.values().stream().filter(Channel::isActive)
        .forEach(channel -> channel.writeAndFlush(new io.netty.handler.codec.http.websocketx.TextWebSocketFrame(
            Protocol.push(response).toString())));
  }

  /** 关闭本地调度准入；不持有外部线程或网络资源。 */
  @Override public void close() { scheduler.close(); }
}
''';
