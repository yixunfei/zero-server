import 'account_room_recovery_tests_java.dart';
import 'package:prototype_application/prototype_application.dart';

import 'account_room_template.dart';
import 'account_room_recovery_java.dart';
import 'repository_room_template.dart';

/// 组合模板统一用可选标记拼接，缺失锚点立即失败而不是静默生成半成品。
String _replaceOnce(String source, String marker, String replacement) {
  if (!source.contains(marker)) {
    throw ProjectGenerationException('账号/房间组合模板缺少锚点：$marker');
  }
  return source.replaceFirst(marker, replacement);
}

/// 房间协议适配的容量变体；只改容量判定，状态机仍由 zero-room 持有。
String accountRoomCapacityRoomTemplate() {
  var text = repositoryRoomTemplate;
  text = _replaceOnce(text, '''  /** 房间唯一标识。 */
  private final RoomId id;''', '''  /** 房间唯一标识。 */
  private final RoomId id;
  /** 成员上限；来自启动配置，只影响创建时的容量。 */
  private final int capacity;''');
  text = _replaceOnce(text, '''  /** 创建双玩家内存房间；由串行 owner 调用；非法标识向上抛出。 */
  public Room(String roomId, String playerId) {
    id = new RoomId(roomId);
    creator = playerId;
    backend.create(id, 2, 0);
    completed(backend.join(id, playerId));
  }''', '''  /** 创建双人内存房间；沿用既有默认，由串行 owner 调用。 */
  public Room(String roomId, String playerId) {
    this(roomId, playerId, 2);
  }

  /** 创建按启动配置限定成员数的内存房间；由串行 owner 调用。
   * @param roomId 稳定房间标识。 @param playerId 创建者。 @param capacity 至少两名成员。 */
  public Room(String roomId, String playerId, int capacity) {
    if (capacity < 2) throw new IllegalArgumentException("capacity must be at least two");
    this.capacity = capacity;
    id = new RoomId(roomId);
    creator = playerId;
    backend.create(id, capacity, 0);
    completed(backend.join(id, playerId));
  }''');
  text = _replaceOnce(
      text,
      'if (state() != State.WAITING || players.size() >= 2) return Protocol.error("INVALID_STATE", "room cannot accept another player");',
      'if (state() != State.WAITING || players.size() >= capacity) return Protocol.error("INVALID_STATE", "room cannot accept another player");');
  text = _replaceOnce(
      text,
      'case WAITING -> value.members().size() == 2 && value.members().stream()',
      'case WAITING -> value.members().size() == capacity && value.members().stream()');
  text = _replaceOnce(text, '    response.put("roomId", id.value());',
      '    response.put("roomId", id.value());\n    response.put("capacity", capacity);');
  // 账号配方把推送交给外部发送器，避免房间适配直接持有 Netty 写口。
  text = _replaceOnce(text, 'public void publish(ObjectNode response) {',
      'public void publish(ObjectNode response, java.util.function.BiConsumer<Channel, ObjectNode> sender) {');
  text = _replaceOnce(
      text,
      '''channel -> channel.writeAndFlush(new io.netty.handler.codec.http.websocketx.TextWebSocketFrame(
            Protocol.push(response).toString()))''',
      'channel -> sender.accept(channel, response)');
  text = _replaceOnce(text, '''  /** 成员上限；来自启动配置，只影响创建时的容量。 */
  private final int capacity;''', '''  /** 成员上限；来自启动配置，只影响创建时的容量。 */
  private final int capacity;
  /** 断线席位保留窗口；来自启动规则或固定默认值。 */
  private final long window;
  /** 判定断线与到期清扫共用的时间源。 */
  private final java.util.function.LongSupplier clock;''');
  text = _replaceOnce(text, '''  /** 创建双人内存房间；沿用既有默认，由串行 owner 调用。 */
  public Room(String roomId, String playerId) {
    this(roomId, playerId, 2);
  }

  /** 创建按启动配置限定成员数的内存房间；由串行 owner 调用。
   * @param roomId 稳定房间标识。 @param playerId 创建者。 @param capacity 至少两名成员。 */
  public Room(String roomId, String playerId, int capacity) {
    if (capacity < 2) throw new IllegalArgumentException("capacity must be at least two");
    this.capacity = capacity;
    id = new RoomId(roomId);
    creator = playerId;
    backend.create(id, capacity, 0);
    completed(backend.join(id, playerId));
  }''', '''  /** 创建双人内存房间；沿用既有默认，由串行 owner 调用。 */
  public Room(String roomId, String playerId) {
    this(roomId, playerId, 2);
  }

  /** 创建按启动配置限定成员数的内存房间；窗口取固定默认值；由串行 owner 调用。
   * @param roomId 稳定房间标识。 @param playerId 创建者。 @param capacity 至少两名成员。 */
  public Room(String roomId, String playerId, int capacity) {
    this(roomId, playerId, capacity, 30000L, System::currentTimeMillis);
  }

  /** 生产构造；断线窗口与时间源显式传入，保证清扫与恢复使用同一 now。
   * @param roomId 稳定房间标识。 @param playerId 创建者。 @param capacity 至少两名成员。
   * @param reconnectWindowMillis 断线席位保留毫秒。 @param clock 时间源，测试可注入。 */
  public Room(String roomId, String playerId, int capacity, long reconnectWindowMillis,
      java.util.function.LongSupplier clock) {
    if (capacity < 2) throw new IllegalArgumentException("capacity must be at least two");
    if (reconnectWindowMillis <= 0) throw new IllegalArgumentException("reconnect window must be positive");
    this.capacity = capacity;
    this.window = reconnectWindowMillis;
    this.clock = java.util.Objects.requireNonNull(clock, "clock");
    id = new RoomId(roomId);
    creator = playerId;
    backend.create(id, capacity, reconnectWindowMillis);
    completed(backend.join(id, playerId));
  }''');
  text = _replaceOnce(text, '''  /** 执行可携带持久结算 ID 的命令；结算 ID 由外层 Mongo 事务记录。 */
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
  }''', '''  /** 执行可携带持久结算 ID 的命令；结算 ID 由外层 Mongo 事务记录。
   * 每条命令先释放超窗席位、再恢复本成员的断线身份，最后才执行原命令；
   * 本次真的做了恢复时，成功响应带 resumed=true。 */
  public ObjectNode apply(String type, String playerId, Channel channel, String commandId, String matchId) {
    long now = clock.getAsLong();
    purgeExpired(now);
    boolean resumed = resume(playerId, now);
    ObjectNode response = switch (type) {
      case "room.snapshot" -> snapshotOrReject(playerId, channel, commandId);
      case "room.join" -> join(playerId, channel, commandId);
      case "room.ready" -> ready(playerId, channel, commandId);
      case "room.start" -> start(playerId, channel, commandId);
      case "room.finish" -> finish(playerId, channel, commandId, matchId, now);
      default -> Protocol.error("UNKNOWN_TYPE", "unsupported room message type");
    };
    if (resumed && response.path("ok").asBoolean()) response.put("resumed", true);
    return response;
  }

  /** 读快照前先绑定连接；仍在房间外按既有语义拒绝。 */
  private ObjectNode snapshotOrReject(String playerId, Channel channel, String commandId) {
    if (!players().containsKey(playerId)) return Protocol.error("PLAYER_NOT_IN_ROOM", "player must join first");
    attach(playerId, channel);
    return snapshot("room.snapshot", commandId);
  }''');
  text = _replaceOnce(
      text, '''  private ObjectNode snapshot(String type, String commandId) {
    ObjectNode response = Protocol.ok(type, commandId);
    response.put("roomId", id.value());
    response.put("capacity", capacity);
    response.put("state", state().name());
    ObjectNode ready = response.putObject("players");
    players().forEach(ready::put);
    return response;
  }''', '''  private ObjectNode snapshot(String type, String commandId) {
    ObjectNode response = Protocol.ok(type, commandId);
    response.put("roomId", id.value());
    response.put("capacity", capacity);
    response.put("state", state().name());
    ObjectNode ready = response.putObject("players");
    players().forEach(ready::put);
    var offline = response.putArray("disconnected");
    disconnectedPlayers().forEach(offline::add);
    return response;
  }

  /** 当前保留席位的断线成员，按玩家 ID 排序；只读，owner 独占调用。 */
  private java.util.List<String> disconnectedPlayers() {
    return backend.snapshot(id).members().stream()
        .filter(member -> member.slot() == PlayerSlot.DISCONNECTED)
        .map(member -> member.playerId())
        .sorted()
        .toList();
  }

  /** 释放窗口已过且不会恢复的席位；只在候场房间执行，不发明弃权语义。 */
  private void purgeExpired(long now) {
    if (state() != State.WAITING) return;
    backend.snapshot(id).members().stream()
        .filter(member -> member.slot() == PlayerSlot.DISCONNECTED)
        .filter(member -> !member.reconnectable(now, window))
        .map(member -> member.playerId())
        .toList()
        .forEach(player -> completed(backend.leave(id, player)));
  }

  /** 窗口内恢复断线成员身份；返回本次是否真的恢复了成员。 */
  private boolean resume(String playerId, long now) {
    if (playerId == null) return false;
    var member = backend.snapshot(id).members().stream()
        .filter(item -> item.playerId().equals(playerId))
        .filter(item -> item.slot() == PlayerSlot.DISCONNECTED)
        .findFirst();
    if (member.isEmpty() || !member.get().reconnectable(now, window)) return false;
    completed(backend.reconnect(id, playerId, now));
    return true;
  }''');
  text = _replaceOnce(text, '''  /** 断线只撤销推送连接，保留同进程房间状态；owner 独占调用。 */
  public void disconnected(Channel channel) {
    channels.entrySet().removeIf(entry -> entry.getValue() == channel);
  }''', '''  /** 登记断线：解析该连接所属成员并保留席位；陈旧关闭事件按连接身份成为空操作。
   * @param channel 已关闭的连接。 @param now 与清扫共用的当前毫秒。
   * @return 本次登记的玩家 ID；连接不属于本房间时返回 null。 */
  public String disconnected(Channel channel, long now) {
    if (channel == null) return null;
    String player = channels.entrySet().stream()
        .filter(entry -> entry.getValue() == channel)
        .map(java.util.Map.Entry::getKey)
        .findFirst()
        .orElse(null);
    if (player == null) return null;
    channels.remove(player);
    if (state() == State.FINISHED) return player;
    completed(backend.disconnect(id, player, now));
    return player;
  }

  /** owner内判定通道是否仍属于本房间，不收集无关断线事件。 */
  boolean tracks(Channel channel) { return channels.containsValue(channel); }''');
  text = _replaceOnce(
      text,
      '''  private ObjectNode finish(String playerId, Channel channel, String commandId, String matchId) {
    if (!players().containsKey(playerId)) return Protocol.error("PLAYER_NOT_IN_ROOM", "player must join first");
    if (state() != State.ACTIVE) return Protocol.error("INVALID_STATE", "room is not active");
    completed(backend.settle(id, matchId == null ? commandId : matchId, "finished"));
    attach(playerId, channel);
    return snapshot("room.finish", commandId);
  }''',
      '''  private ObjectNode finish(String playerId, Channel channel, String commandId, String matchId,
      long now) {
    if (!players().containsKey(playerId)) return Protocol.error("PLAYER_NOT_IN_ROOM", "player must join first");
    if (state() != State.ACTIVE) return Protocol.error("INVALID_STATE", "room is not active");
    ObjectNode rejection = settlementRejection(playerId, now);
    if (rejection != null) return rejection;
    completed(backend.settle(id, matchId == null ? commandId : matchId, "finished"));
    attach(playerId, channel);
    return snapshot("room.finish", commandId);
  }

  /** 判定本次结算是否被拒；null 表示允许。
   * 对手断线但仍在窗口内时拒绝，避免宽限期内的连接抖动被记成对手失败；
   * 窗口过后允许在线参与者结算，持久结算结果仍是 finished：存储层只接受该值，
   * 弃权因此不是独立结果字面量，而是「窗口已过 + 对手未归」这一事实。
   * @param playerId 调用者。 @param now 与断线判定共用的当前毫秒。
   * @return 拒绝响应或 null；不修改房间状态。 */
  public ObjectNode settlementRejection(String playerId, long now) {
    for (var member : backend.snapshot(id).members()) {
      if (member.playerId().equals(playerId) || member.slot() != PlayerSlot.DISCONNECTED) continue;
      if (now - member.disconnectedAtMillis() <= window) {
        return Protocol.error("OPPONENT_RECONNECTING",
            "opponent can still reconnect; settlement is blocked until the window expires");
      }
    }
    return null;
  }''');
  text = _replaceOnce(text, '  private static void completed(',
      '$accountRoomRecoveryMethods\n  private static void completed(');
  return text;
}

/// 房间服务的容量变体；同时把持久结算限制在恰好两名参与者。
String accountRoomCapacityRoomServiceTemplate() {
  var text = accountRoomServiceTemplate;
  text = _replaceOnce(
      text,
      'import group.zn.zero.game.persistence.PersistentProfiles;',
      'import group.zn.zero.game.persistence.PersistentProfiles;\nimport group.zn.zero.prototype.config.RoomRules;');
  text = _replaceOnce(text, '  /** 关闭准入标志。 */',
      '  /** 启动配置中的房间规则；只影响新建房间。 */\n  private final RoomRules rules;\n  /** 关闭准入标志。 */');
  text = _replaceOnce(
      text,
      '''  public RoomService(ThreadPoolExecutor roomExecutor, Executor authentication, TokenVerifier tokens) {
    this(roomExecutor, authentication, tokens, null);
  }''',
      '''  public RoomService(ThreadPoolExecutor roomExecutor, Executor authentication, TokenVerifier tokens) {
    this(roomExecutor, authentication, tokens, null, RoomRules.defaults());
  }''');
  text = _replaceOnce(
      text,
      '''  public RoomService(ThreadPoolExecutor roomExecutor, Executor authentication, TokenVerifier tokens,
      MongoGamePersistence persistence) {
    this.owner = new RoomOwner(roomExecutor);''',
      '''  public RoomService(ThreadPoolExecutor roomExecutor, Executor authentication, TokenVerifier tokens,
      MongoGamePersistence persistence) {
    this(roomExecutor, authentication, tokens, persistence, RoomRules.defaults());
  }

  /** 生产构造；房间成员上限来自启动配置快照。 */
  public RoomService(ThreadPoolExecutor roomExecutor, Executor authentication, TokenVerifier tokens,
      MongoGamePersistence persistence, RoomRules rules) {
    this.rules = java.util.Objects.requireNonNull(rules, "rules");
    this.owner = new RoomOwner(roomExecutor);''');
  text = _replaceOnce(text, '''      if (!settling.add(roomId)) {
        return new DurableDecision(Protocol.error("INVALID_STATE", "room is not active or is already settling"), null, roomId);
      }
      var participants = room.participants();''',
      '''      if (!settling.add(roomId)) {
        return new DurableDecision(Protocol.error("INVALID_STATE", "room is not active or is already settling"), null, roomId);
      }
      var participants = room.participants();
      if (participants.size() != 2) {
        settling.remove(roomId);
        return new DurableDecision(Protocol.error("SETTLEMENT_REQUIRES_TWO",
            "durable settlement requires exactly two participants"), null, roomId);
      }
      // 宽限期内对手仍可重连时不得结算，避免连接抖动被记成对手失败。
      var rejection = room.settlementRejection(player, clock.getAsLong());
      if (rejection != null) {
        settling.remove(roomId);
        return new DurableDecision(rejection, null, roomId);
      }''');
  text = _replaceOnce(text, '      Room room = new Room(roomId, player);',
      '      Room room = new Room(roomId, player, rules.maxPlayers(), rules.reconnectWindowMillis(), clock);');
  text = _replaceOnce(text, '''  /** 启动配置中的房间规则；只影响新建房间。 */
  private final RoomRules rules;''', '''  /** 启动配置中的房间规则；只影响新建房间。 */
  private final RoomRules rules;
  /** 断线登记与到期判定共用的时间源；只在 owner 内读取。 */
  private final java.util.function.LongSupplier clock;''');
  text = _replaceOnce(text, '''  /** 生产构造；房间成员上限来自启动配置快照。 */
  public RoomService(ThreadPoolExecutor roomExecutor, Executor authentication, TokenVerifier tokens,
      MongoGamePersistence persistence, RoomRules rules) {
    this.rules = java.util.Objects.requireNonNull(rules, "rules");
    this.owner = new RoomOwner(roomExecutor);''',
      '''  /** 生产构造；房间成员上限与断线窗口来自启动配置快照，时间源取系统时钟。 */
  public RoomService(ThreadPoolExecutor roomExecutor, Executor authentication, TokenVerifier tokens,
      MongoGamePersistence persistence, RoomRules rules) {
    this(roomExecutor, authentication, tokens, persistence, rules, System::currentTimeMillis);
  }

  /** 生产构造；时间源显式传入，使断线到期可以在测试里确定性验证。 */
  public RoomService(ThreadPoolExecutor roomExecutor, Executor authentication, TokenVerifier tokens,
      MongoGamePersistence persistence, RoomRules rules, java.util.function.LongSupplier clock) {
    this.rules = java.util.Objects.requireNonNull(rules, "rules");
    this.clock = java.util.Objects.requireNonNull(clock, "clock");
    this.owner = new RoomOwner(roomExecutor);''');
  text = _replaceOnce(
      text,
      '      if (previous == null) channel.closeFuture().addListener(ignored -> bindings.remove(channel));',
      '      if (previous == null) channel.closeFuture().addListener(ignored -> disconnected(channel));');
  text = _replaceOnce(text, '  /** 关闭准入并在 owner 中释放房间；组合根先排空认证 IO。 */',
      '''  /** 只暂存持久finish等待期的本房间既有通道；每房最多rules.maxPlayers个，时间取首次owner登记。 */
  private final Map<String, Map<Channel, Long>> deferredDisconnects = new HashMap<>();

  /** 连接关闭后登记断线：只投递一次 owner 任务，不在 Netty IO 线程等待业务。
   * 关闭开始后不再登记；登记失败打印稳定标记，不静默丢弃。
   * @param channel 已关闭的连接。 */
  private void disconnected(Channel channel) {
    bindings.remove(channel);
    if (closed.get()) return;
    owner.submitValue(() -> {
      long now = clock.getAsLong();
      rooms.values().forEach(room -> {
        if (!room.tracks(channel)) return;
        if (settling.contains(room.id())) {
          Map<Channel, Long> pending = deferredDisconnects.computeIfAbsent(room.id(), ignored -> new HashMap<>());
          if (!pending.containsKey(channel) && pending.size() >= rules.maxPlayers()) {
            throw new IllegalStateException("room disconnect budget full");
          }
          pending.putIfAbsent(channel, now);
        } else { room.disconnected(channel, now); }
      });
      return null;
    }).whenComplete((ignored, error) -> {
      if (error != null) {
        System.err.println("ROOM_DISCONNECT_REJECTED " + error.getClass().getSimpleName());
      }
    });
  }

  /** 确认或失败之后仍在同owner应用原断线时刻，不把IO等待延长为新的宽限期。 */
  private void applyDeferredDisconnects(String roomId) {
    Map<Channel, Long> pending = deferredDisconnects.remove(roomId);
    Room room = rooms.get(roomId);
    if (pending != null && room != null) pending.forEach(room::disconnected);
  }

  /** 关闭准入并在 owner 中释放房间；组合根先排空认证 IO。 */''');
  text = _replaceOnce(text, '    if (settling.contains(roomId))',
      '''    if (uncertainRooms.contains(roomId)) return Protocol.error("ROOM_PERSISTENCE_UNAVAILABLE", "room persistence requires reconciliation");
    if (savingRooms.contains(roomId)) return Protocol.error("SERVER_BUSY", "room persistence is committing");
    if (settling.contains(roomId))''');
  text = _replaceOnce(text, '      Room room = rooms.get(roomId);',
      '''      if (uncertainRooms.contains(roomId)) return new DurableDecision(
          Protocol.error("ROOM_PERSISTENCE_UNAVAILABLE", "room persistence requires reconciliation"), null, roomId);
      if (savingRooms.contains(roomId)) return new DurableDecision(
          Protocol.error("SERVER_BUSY", "room persistence is committing"), null, roomId);
      Room room = rooms.get(roomId);''');
  text = _replaceOnce(text, 'commands.size() >= 100000',
      'commands.size() + savingRooms.size() >= 100000');
  text = _replaceOnce(text, '    settling.remove(key.room());',
      '    settling.remove(key.room());\n    applyDeferredDisconnects(key.room());');
  text = _replaceOnce(text, 'settling.clear(); pendingCommands.clear();',
      'settling.clear(); pendingCommands.clear(); deferredDisconnects.clear(); savingRooms.clear(); uncertainRooms.clear(); roomVersions.clear();');
  var recoveryMethods = _replaceOnce(
      accountRoomServiceRecoveryMethods,
      'commands.size() + savingRooms.size() >= 100000',
      'commands.size() + savingRooms.size() >= 100000 - pendingCommands.size()');
  recoveryMethods = _replaceOnce(
      recoveryMethods,
      'owner.<Void>submitValue(() -> {',
      'owner.<Void>submitCompletion(() -> {');
  recoveryMethods = _replaceOnce(
      recoveryMethods,
      '|| savingRooms.contains(id) || uncertainRooms.contains(id)) {',
      '|| savingRooms.contains(id) || settling.contains(id) || uncertainRooms.contains(id)) {');
  text = _replaceOnce(
      text,
      '  /** 服务端UID与已验证账号principal分属不同身份维度；凭据仅在内存使用，禁止日志输出。 */',
      '$recoveryMethods\n  /** 服务端UID与已验证账号principal分属不同身份维度；凭据仅在内存使用，禁止日志输出。 */');
  return text;
}

/// 启动失败原因；错误码稳定，不携带配置值或凭据。
const accountRoomStartupFailureTemplate = r'''package group.zn.zero.prototype;

/** 启动阶段失败；流名与错误码稳定，不携带配置值或凭据。 @author zn */
final class StartupFailure extends RuntimeException {
  /** 输出流标识，例如 CONFIG_ERROR。 */
  private final String stream;
  /** 稳定错误码。 */
  private final String code;

  StartupFailure(String stream, String code) {
    super(stream + " " + code, null, false, false);
    this.stream = stream;
    this.code = code;
  }

  String stream() { return stream; }

  String code() { return code; }
}
''';

/// 房间规则：纯值对象，两个变体都使用。
const accountRoomRulesTemplate = r'''package group.zn.zero.prototype.config;

/** 启动阶段的房间规则；不可变，只在新建房间时读取。 @author zn */
public record RoomRules(int maxPlayers, long reconnectWindowMillis) {
  /** 允许的最小成员数。 */
  public static final int MIN_PLAYERS = 2;
  /** 允许的最大成员数。 */
  public static final int MAX_PLAYERS = 8;
  /** 允许的最小断线保留窗口，单位毫秒。 */
  public static final long MIN_RECONNECT_WINDOW_MILLIS = 1000L;
  /** 允许的最大断线保留窗口，单位毫秒。 */
  public static final long MAX_RECONNECT_WINDOW_MILLIS = 3600000L;
  /** 未提供窗口时的固定默认值，单位毫秒。 */
  public static final long DEFAULT_RECONNECT_WINDOW_MILLIS = 30000L;

  /** 拒绝越界容量与窗口；不修改输入。
   * @param maxPlayers 2-8。 @param reconnectWindowMillis 1000-3600000。 */
  public RoomRules {
    if (maxPlayers < MIN_PLAYERS || maxPlayers > MAX_PLAYERS) {
      throw new IllegalArgumentException("maxPlayers must be within 2..8");
    }
    if (reconnectWindowMillis < MIN_RECONNECT_WINDOW_MILLIS
        || reconnectWindowMillis > MAX_RECONNECT_WINDOW_MILLIS) {
      throw new IllegalArgumentException("reconnectWindowMillis must be within 1000..3600000");
    }
  }

  /** 只给容量的便捷构造；窗口取固定默认值。 @param maxPlayers 2-8。 */
  public RoomRules(int maxPlayers) { this(maxPlayers, DEFAULT_RECONNECT_WINDOW_MILLIS); }

  /** 未提供启动配置时的默认规则。 @return 双人房间与默认窗口。 */
  public static RoomRules defaults() {
    return new RoomRules(MIN_PLAYERS, DEFAULT_RECONNECT_WINDOW_MILLIS);
  }
}
''';

/// 从已校验的配置快照派生规则；缺失默认行视为启动失败。
const accountRoomRulesTableTemplate =
    r'''package group.zn.zero.prototype.config;

/** 把已校验的 room 表转成启动规则；无 IO、无缓存。 @author zn */
public final class RoomRulesTable {
  private RoomRulesTable() { }

  /** 读取 default 行并构造规则。
   * @param config 已完整校验的启动配置。
   * @return 不可变规则。
   * @throws IllegalStateException 缺少 default 行。
   * @throws IllegalArgumentException 容量或窗口越界。 */
  public static RoomRules load(GameConfig config) {
    var row = config.room().find("default")
        .orElseThrow(() -> new IllegalStateException("room rules require the default row"));
    return new RoomRules(row.maxPlayers(), row.reconnectWindowMillis());
  }
}
''';

/// 无数据库的真实监控验收：认证、就绪、关闭与端口复用。
const accountRoomGameMonitorTestTemplate =
    r'''package group.zn.zero.prototype.monitor;

import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 组合工程真实采样、认证、失败回滚与端口复用。 @author zn */
class GameMonitorContractTest {
  /** 仅测试合成凭据；不是使用者运行凭据。 */
  private static final String TOKEN = "synthetic-composition-test-000000";

  @Test void authenticatedLoopbackEndpointsAndPortReuse() throws Exception {
    int port;
    try (var client = HttpClient.newHttpClient(); var monitor = new GameMonitor(0, TOKEN)) {
      monitor.start();
      port = monitor.port();
      long deadline = System.nanoTime() + Duration.ofSeconds(5).toNanos();
      while (!monitor.ready() && System.nanoTime() < deadline) { Thread.sleep(10); }
      assertTrue(monitor.ready());
      var metrics = URI.create("http://127.0.0.1:" + port + "/metrics");
      assertEquals(401, client.send(HttpRequest.newBuilder(metrics).build(),
          HttpResponse.BodyHandlers.ofString()).statusCode());
      var authorized = client.send(HttpRequest.newBuilder(metrics)
          .header("Authorization", "Bearer " + TOKEN).build(), HttpResponse.BodyHandlers.ofString());
      assertEquals(200, authorized.statusCode());
      assertTrue(authorized.body().contains("zero_monitor_ready 1.0"));
      assertFalse(authorized.body().contains(TOKEN));
      assertEquals(200, client.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/ready"))
          .header("Authorization", "Bearer " + TOKEN).build(),
          HttpResponse.BodyHandlers.ofString()).statusCode());
    }
    try (var monitor = new GameMonitor(port, TOKEN)) { monitor.start(); }
  }

  @Test void invalidCredentialsFailBeforeBinding() {
    assertThrows(IllegalArgumentException.class, () -> new GameMonitor(0, "short"));
    assertThrows(IllegalArgumentException.class, () -> new GameMonitor(-1, TOKEN));
    assertThrows(IllegalArgumentException.class, () -> new GameMonitor(70000, TOKEN));
  }

  /** 关闭幂等：停机流程重复调用不会二次关闭执行器。 */
  @Test void closesIdempotently() {
    GameMonitor monitor = new GameMonitor(0, TOKEN);
    monitor.start();
    monitor.close();
    monitor.close();
  }

  @Test void occupiedPortFailsAndReleasesResources() throws Exception {
    try (var blocker = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
      try (var monitor = new GameMonitor(blocker.getLocalPort(), TOKEN)) {
        assertThrows(RuntimeException.class, monitor::start);
      }
    }
    assertTrue(Thread.getAllStackTraces().keySet().stream()
        .filter(Thread::isAlive)
        .noneMatch(thread -> thread.getName().startsWith("zero-monitor-")));
  }
}
''';

/// 房间规则启动验收：默认值、配置行、越界与缺失主键。
const accountRoomRulesTestTemplate = r'''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import group.zn.zero.auth.TokenIdentity;
@CONFIG_IMPORTS@import group.zn.zero.prototype.config.RoomRules;
import java.util.concurrent.ThreadPoolExecutor;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 配置容量是否真的决定新房间的成员上限。 @author zn */
final class RoomCapacityTest {
@CONFIG_FIELD@

  /** 默认规则在两种变体下都固定为双人。 */
  @Test void defaultRulesAreTwoPlayers() {
    assertEquals(2, RoomRules.defaults().maxPlayers());
  }

  /** 配置为三时第三名玩家可加入、第四名被拒。 */
  @Test void configuredCapacityLimitsNewRooms() throws Exception {
    try (ThreadPoolExecutor owner = RuntimeResources.pool("test-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("test-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE), null, new RoomRules(3))) {
      ObjectNode create = command("player-one", "room.create", "create");
      assertTrue(service.dispatch(create, null).toCompletableFuture().join().path("ok").asBoolean());
      for (String player : new String[] {"player-two", "player-three"}) {
        ObjectNode join = command(player, "room.join", "join-" + player);
        ObjectNode joined = service.dispatch(join, null).toCompletableFuture().join();
        assertTrue(joined.path("ok").asBoolean(), joined.toString());
        assertEquals(3, joined.path("capacity").asInt());
      }
      ObjectNode fourth = command("player-four", "room.join", "join-fourth");
      assertEquals("INVALID_STATE", service.dispatch(fourth, null).toCompletableFuture().join()
          .path("code").asText());
    }
  }

  /** 默认规则仍然只允许两名成员。 */
  @Test void defaultRulesRejectThirdPlayer() throws Exception {
    try (ThreadPoolExecutor owner = RuntimeResources.pool("test-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("test-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      service.dispatch(command("player-one", "room.create", "create"), null)
          .toCompletableFuture().join();
      ObjectNode second = command("player-two", "room.join", "join-second");
      assertTrue(service.dispatch(second, null).toCompletableFuture().join().path("ok").asBoolean());
      ObjectNode third = command("player-three", "room.join", "join-third");
      assertEquals("INVALID_STATE", service.dispatch(third, null).toCompletableFuture().join()
          .path("code").asText());
    }
  }

  /** 越界容量在值对象构造时就被拒绝，窗口同样按区间拒绝。 */
  @Test void rejectsOutOfRangeCapacity() {
    assertThrows(IllegalArgumentException.class, () -> new RoomRules(1));
    assertThrows(IllegalArgumentException.class, () -> new RoomRules(9));
    assertThrows(IllegalArgumentException.class, () -> new RoomRules(2, 999L));
    assertThrows(IllegalArgumentException.class, () -> new RoomRules(2, 3600001L));
  }
@CONFIG_TESTS@

  private ObjectNode command(String token, String type, String id) {
    ObjectNode node = new ObjectMapper().createObjectNode();
    node.put("protocolVersion", 1); node.put("requestId", id); node.put("type", type);
    node.put("roomId", "test-room"); node.put("commandId", id); node.put("sessionToken", token);
    return node;
  }
}
''';

/// 只在含配置变体生成的启动失败验收。
const accountRoomRulesConfigTestExtra =
    r'''  /** 生成的样例必须能被业务读取，且两条规则与 default 行一致。 */
  @Test void sampleConfigDerivesRulesFromDefaultRow() throws Exception {
    Files.copy(Path.of("config", "roomrules.csv"), root.resolve("roomrules.csv"));
    var config = GameConfig.load(root);
    var row = config.room().find("default").orElseThrow();
    assertTrue(row.maxPlayers() >= RoomRules.MIN_PLAYERS
        && row.maxPlayers() <= RoomRules.MAX_PLAYERS);
    var rules = RoomRulesTable.load(config);
    assertEquals(row.maxPlayers(), rules.maxPlayers());
    assertEquals(row.reconnectWindowMillis(), rules.reconnectWindowMillis());
  }

  /** 越界容量、越界窗口、缺失默认行与坏表都在启动阶段失败，不产生部分视图。 */
  @Test void invalidConfigFailsClosed() throws Exception {
    var path = root.resolve("roomrules.csv");
    Files.writeString(path,
        "mode,maxPlayers,reconnectWindowMillis\r\n\"default\",\"9\",\"30000\"\r\n");
    assertThrows(IllegalArgumentException.class, () -> RoomRulesTable.load(GameConfig.load(root)));
    Files.writeString(path,
        "mode,maxPlayers,reconnectWindowMillis\r\n\"default\",\"2\",\"500\"\r\n");
    assertThrows(IllegalArgumentException.class, () -> RoomRulesTable.load(GameConfig.load(root)));
    Files.writeString(path,
        "mode,maxPlayers,reconnectWindowMillis\r\n\"single\",\"3\",\"30000\"\r\n");
    assertThrows(IllegalStateException.class, () -> RoomRulesTable.load(GameConfig.load(root)));
    Files.writeString(path, "mode,maxPlayers,reconnectWindowMillis\r\n\"default\",\"3\",\"30000\"\r\n"
        + "\"default\",\"4\",\"30000\"\r\n");
    assertThrows(RuntimeException.class, () -> GameConfig.load(root));
    Files.delete(path);
    assertThrows(RuntimeException.class, () -> GameConfig.load(root));
  }
''';

/// 组装容量测试：只有含配置变体读取真实 CSV。
String accountRoomCapacityTestTemplate({required bool config}) =>
    accountRoomRulesTestTemplate
        .replaceAll(
            '@CONFIG_IMPORTS@',
            config
                ? '''import group.zn.zero.prototype.config.GameConfig;
import group.zn.zero.prototype.config.RoomRulesTable;
import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.jupiter.api.io.TempDir;
'''
                : '')
        .replaceAll('@CONFIG_FIELD@',
            config ? '  /** 每项测试隔离的配置根目录。 */\n  @TempDir Path root;\n' : '')
        .replaceAll(
            '@CONFIG_TESTS@', config ? accountRoomRulesConfigTestExtra : '');

/// 断线保留与窗口内恢复的生成验收：不依赖数据库，时钟可注入。
const accountRoomReconnectTestTemplate = r'''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import group.zn.zero.auth.TokenIdentity;
import group.zn.zero.prototype.config.RoomRules;
import io.netty.channel.embedded.EmbeddedChannel;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 断线席位保留、窗口内恢复与超窗释放；时钟注入，不等待真实时间。 @author zn */
final class RoomReconnectTest {
  /** 测试窗口，单位毫秒。 */
  private static final long WINDOW = 5000L;
  /** 单调推进的测试时钟。 */
  private final AtomicLong now = new AtomicLong(1000000L);

  /** 候选修改不发布到原实例；启动恢复保留检查点时间且没有旧连接。 */
  @Test void checkpointCandidateAndRecoveryAreIsolated() {
    try (Room original = new Room("checkpoint", "one", 2, WINDOW, now::get)) {
      EmbeddedChannel channel = new EmbeddedChannel();
      original.create(channel, "create");
      var before = original.checkpoint(1, now.get());
      try (Room candidate = original.candidate(1, now.get())) {
        candidate.apply("room.ready", "one", channel, "ready");
        assertEquals(before, original.checkpoint(1, now.get()));
        assertTrue(candidate.checkpoint(1, now.get()).snapshot().sequence() > before.snapshot().sequence());
        assertEquals("one", candidate.disconnected(channel, now.get()));
        assertEquals(before, original.checkpoint(1, now.get()));
      }
      try (Room recovered = Room.recover(before, now::get)) {
        assertNull(recovered.disconnected(channel, now.get()));
        var offline = recovered.checkpoint(1, now.get()).snapshot().members().getFirst();
        assertEquals(now.get(), offline.disconnectedAtMillis());
        now.addAndGet(WINDOW / 2);
        ObjectNode resumed = recovered.apply("room.join", "one", channel, "resume");
        assertTrue(resumed.path("ok").asBoolean(), resumed.toString());
        assertTrue(resumed.path("resumed").asBoolean());
      }
      channel.finishAndReleaseAll();
    }
  }

  /** 停机时间计入窗口，恢复不把已超窗席位重新保活。 */
  @Test void expiredCheckpointSeatsAreReleasedAfterRecovery() {
    try (Room original = new Room("expired-checkpoint", "one", 2, WINDOW, now::get)) {
      var checkpoint = original.checkpoint(1, now.get());
      now.addAndGet(WINDOW + 1);
      try (Room recovered = Room.recover(checkpoint, now::get)) {
        EmbeddedChannel channel = new EmbeddedChannel();
        ObjectNode joined = recovered.apply("room.join", "two", channel, "join");
        assertTrue(joined.path("ok").asBoolean(), joined.toString());
        assertFalse(joined.path("players").has("one"));
        assertTrue(joined.path("players").has("two"));
        assertFalse(joined.path("resumed").asBoolean());
        channel.finishAndReleaseAll();
      }
    }
  }

  /** 断线不动房间状态：席位保留、他人无法占用、快照可见断开标记。 */
  @Test void disconnectedSeatIsRetainedAndVisible() {
    Room room = new Room("room-retain", "player-one", 2, WINDOW, now::get);
    EmbeddedChannel first = new EmbeddedChannel();
    EmbeddedChannel second = new EmbeddedChannel();
    assertTrue(room.create(first, "create").path("ok").asBoolean());
    assertTrue(room.apply("room.join", "player-two", second, "join").path("ok").asBoolean());
    assertEquals("player-one", room.disconnected(first, now.get()));
    ObjectNode snapshot = room.apply("room.snapshot", "player-two", second, "snap");
    assertEquals("[\"player-one\"]", snapshot.path("disconnected").toString());
    assertFalse(snapshot.path("players").path("player-one").asBoolean());
    ObjectNode third = room.apply("room.join", "player-three", new EmbeddedChannel(), "join-three");
    assertEquals("INVALID_STATE", third.path("code").asText());
    assertFalse(third.path("resumed").asBoolean());
  }

  /** 窗口内恢复成员身份；准备状态不随恢复自动还原，需要客户端重新提交。 */
  @Test void reconnectingWithinWindowRestoresMembership() {
    Room room = new Room("room-resume", "player-one", 2, WINDOW, now::get);
    EmbeddedChannel first = new EmbeddedChannel();
    EmbeddedChannel second = new EmbeddedChannel();
    assertTrue(room.create(first, "create").path("ok").asBoolean());
    assertTrue(room.apply("room.join", "player-two", second, "join").path("ok").asBoolean());
    room.disconnected(first, now.get());
    now.addAndGet(WINDOW / 2);
    EmbeddedChannel again = new EmbeddedChannel();
    ObjectNode resumed = room.apply("room.join", "player-one", again, "resume");
    assertTrue(resumed.path("ok").asBoolean(), resumed.toString());
    assertTrue(resumed.path("resumed").asBoolean());
    assertEquals(0, resumed.path("disconnected").size());
    assertFalse(resumed.path("players").path("player-one").asBoolean());
    assertTrue(room.apply("room.ready", "player-one", again, "ready-one").path("ok").asBoolean());
    assertTrue(room.apply("room.ready", "player-two", second, "ready-two").path("ok").asBoolean());
    assertEquals("READY",
        room.apply("room.snapshot", "player-two", second, "snap-ready").path("state").asText());
  }

  /** 超窗后席位释放，其他玩家可以入房；释放发生在下一次 owner 命令。 */
  @Test void expiredSeatIsReleasedOnNextCommand() {
    Room room = new Room("room-expire", "player-one", 2, WINDOW, now::get);
    EmbeddedChannel first = new EmbeddedChannel();
    assertTrue(room.create(first, "create").path("ok").asBoolean());
    assertTrue(room.apply("room.join", "player-two", new EmbeddedChannel(), "join")
        .path("ok").asBoolean());
    room.disconnected(first, now.get());
    now.addAndGet(WINDOW + 1);
    ObjectNode third = room.apply("room.join", "player-three", new EmbeddedChannel(), "join-three");
    assertTrue(third.path("ok").asBoolean(), third.toString());
    assertEquals(0, third.path("disconnected").size());
    assertTrue(third.path("players").has("player-three"));
    assertFalse(third.path("players").has("player-one"));
  }

  /** 对局进行中的断线不释放席位：断线成员仍是参与者，结算交给门禁判定。 */
  @Test void activeMatchKeepsDisconnectedSeatBeyondWindow() {
    Room room = new Room("room-active", "player-one", 2, WINDOW, now::get);
    EmbeddedChannel first = new EmbeddedChannel();
    EmbeddedChannel second = new EmbeddedChannel();
    startMatch(room, first, second);
    room.disconnected(first, now.get());
    now.addAndGet(WINDOW + 1);
    ObjectNode snapshot = room.apply("room.snapshot", "player-two", second, "snap");
    assertEquals("ACTIVE", snapshot.path("state").asText());
    assertEquals("[\"player-one\"]", snapshot.path("disconnected").toString());
  }

  /** 宽限期内对手仍可重连：结算被拒，房间保持进行中且不写结算。 */
  @Test void finishingIsRejectedWhileOpponentCanReconnect() {
    Room room = new Room("room-gate", "player-one", 2, WINDOW, now::get);
    EmbeddedChannel first = new EmbeddedChannel();
    EmbeddedChannel second = new EmbeddedChannel();
    startMatch(room, first, second);
    room.disconnected(first, now.get());
    ObjectNode rejected = room.apply("room.finish", "player-two", second, "finish-early",
        "match-gate");
    assertEquals("OPPONENT_RECONNECTING", rejected.path("code").asText());
    ObjectNode snapshot = room.apply("room.snapshot", "player-two", second, "snap-gate");
    assertEquals("ACTIVE", snapshot.path("state").asText());
    assertEquals("[\"player-one\"]", snapshot.path("disconnected").toString());
  }

  /** 窗口过期后在线参与者可以结算：房态变为 FINISHED，门禁不再拒绝。 */
  @Test void expiredOpponentAllowsSettlement() {
    Room room = new Room("room-late", "player-one", 2, WINDOW, now::get);
    EmbeddedChannel first = new EmbeddedChannel();
    EmbeddedChannel second = new EmbeddedChannel();
    startMatch(room, first, second);
    room.disconnected(first, now.get());
    now.addAndGet(WINDOW + 1);
    ObjectNode finished = room.apply("room.finish", "player-two", second, "finish-late",
        "match-late");
    assertTrue(finished.path("ok").asBoolean(), finished.toString());
    assertEquals("FINISHED", finished.path("state").asText());
  }

  /** 双方都在线时结算不受门禁影响，仍是 finished。 */
  @Test void finishingWithBothPlayersConnectedStaysFinished() {
    Room room = new Room("room-normal", "player-one", 2, WINDOW, now::get);
    EmbeddedChannel first = new EmbeddedChannel();
    EmbeddedChannel second = new EmbeddedChannel();
    startMatch(room, first, second);
    ObjectNode finished = room.apply("room.finish", "player-one", first, "finish", "match-normal");
    assertTrue(finished.path("ok").asBoolean(), finished.toString());
    assertEquals("FINISHED", finished.path("state").asText());
  }

  /** 建立两人进行中的房间：创建、加入、双向准备、开局。 */
  private static void startMatch(Room room, EmbeddedChannel first, EmbeddedChannel second) {
    assertTrue(room.create(first, "create").path("ok").asBoolean());
    assertTrue(room.apply("room.join", "player-two", second, "join").path("ok").asBoolean());
    assertTrue(room.apply("room.ready", "player-one", first, "ready-one").path("ok").asBoolean());
    assertTrue(room.apply("room.ready", "player-two", second, "ready-two").path("ok").asBoolean());
    assertTrue(room.apply("room.start", "player-one", first, "start").path("ok").asBoolean());
  }

  /** 陈旧关闭事件只按连接身份生效：新连接已经替换旧连接时是空操作。 */
  @Test void staleCloseEventLeavesReplacementChannelIntact() {
    Room room = new Room("room-stale", "player-one", 2, WINDOW, now::get);
    EmbeddedChannel first = new EmbeddedChannel();
    assertTrue(room.create(first, "create").path("ok").asBoolean());
    EmbeddedChannel replacement = new EmbeddedChannel();
    assertTrue(room.apply("room.join", "player-one", replacement, "rejoin")
        .path("ok").asBoolean());
    assertNull(room.disconnected(first, now.get()));
    ObjectNode snapshot = room.apply("room.snapshot", "player-one", replacement, "snap");
    assertEquals(0, snapshot.path("disconnected").size());
    assertTrue(snapshot.path("players").has("player-one"));
  }

  /** 服务层：连接关闭经 owner 登记断线，随后同一账号可以恢复。 */
  @Test void closedConnectionIsRegisteredThroughOwner() throws Exception {
    try (ThreadPoolExecutor owner = RuntimeResources.pool("test-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("test-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE), null,
            new RoomRules(2, WINDOW), now::get)) {
      EmbeddedChannel first = new EmbeddedChannel();
      assertTrue(service.dispatch(command("player-one", "room.create", "create"), first)
          .toCompletableFuture().join().path("ok").asBoolean());
      assertTrue(service.dispatch(command("player-two", "room.join", "join"),
          new EmbeddedChannel()).toCompletableFuture().join().path("ok").asBoolean());
      first.close();
      ObjectNode snapshot = awaitDisconnected(service);
      assertTrue(snapshot.path("disconnected").toString().contains("player-one"),
          snapshot.toString());
      ObjectNode resumed = service.dispatch(command("player-one", "room.join", "resume"),
          new EmbeddedChannel()).toCompletableFuture().join();
      assertTrue(resumed.path("resumed").asBoolean(), resumed.toString());
    }
  }

  /** 关闭监听异步投递到 owner；轮询同一 owner 直到登记可见或超时。 */
  private ObjectNode awaitDisconnected(RoomService service) throws Exception {
    long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(2);
    ObjectNode snapshot = null;
    int attempt = 0;
    while (System.nanoTime() < deadline) {
      snapshot = service.dispatch(command("player-two", "room.snapshot", "snap-" + attempt++),
          new EmbeddedChannel()).toCompletableFuture().join();
      if (snapshot.path("disconnected").size() > 0) return snapshot;
      Thread.sleep(10L);
    }
    return snapshot;
  }

  private ObjectNode command(String token, String type, String id) {
    ObjectNode node = new ObjectMapper().createObjectNode();
    node.put("protocolVersion", 1); node.put("requestId", id); node.put("type", type);
    node.put("roomId", "room-owner"); node.put("commandId", id); node.put("sessionToken", token);
    return node;
  }
}
''';

/// 组合根关闭、出站错误映射与无持久化分支的契约；不需要真实中间件。
String accountRoomCompositionContractTestTemplate({required bool config}) => '''
package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import group.zn.zero.auth.AuthErrorCode;
import group.zn.zero.auth.TokenIdentity;
import java.util.Set;
import java.util.concurrent.ThreadPoolExecutor;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
${config ? '''import group.zn.zero.prototype.config.GameConfig;
import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.jupiter.api.io.TempDir;
''' : ''}
/** 组合根、出站错误映射与无持久化分支的契约；不需要真实中间件。 @author zn */
final class CompositionContractTest {
${config ? '''  /** 每项测试隔离的配置根目录。 */
  @TempDir Path root;

''' : ''}  /** 组合根在取得任何外部资源前关闭必须安全，且可重复调用。 */
  @Test void rootsCloseSafelyBeforeStart() {
    PrototypeServer game = new PrototypeServer();
    game.close();
    game.close();
    LoginServer login = new LoginServer();
    login.close();
    login.close();
  }

  /** 启动失败对象暴露稳定流名与错误码，消息只包含这两项。 */
  @Test void startupFailureKeepsStableStreamAndCode() {
    StartupFailure failure = new StartupFailure("CONFIG_ERROR", "ZERO-CONFIG-ROOM_RULES");
    assertEquals("CONFIG_ERROR", failure.stream());
    assertEquals("ZERO-CONFIG-ROOM_RULES", failure.code());
    assertEquals("CONFIG_ERROR ZERO-CONFIG-ROOM_RULES", failure.getMessage());
  }

  /** 缺失环境变量按名称失败，不回显任何凭据内容。 */
  @Test void missingEnvironmentFailsByName() {
    IllegalArgumentException failure = assertThrows(IllegalArgumentException.class,
        () -> AuthResponses.environment("ZERO_MISSING_CONTRACT_KEY"));
    assertTrue(failure.getMessage().contains("ZERO_MISSING_CONTRACT_KEY"));
    assertEquals(System.getenv("PATH"), AuthResponses.environment("PATH"));
  }

  /** 无持久化适配器时身份与结算命令显式拒绝，不伪造结果。 */
  @Test void commandsWithoutPersistenceReportUnavailable() {
    try (ThreadPoolExecutor owner = RuntimeResources.pool("contract-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("contract-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.restoreRooms().toCompletableFuture().join());
      assertEquals("SETTLEMENT_UNAVAILABLE", code(service, command("match.status", "match-1", null)));
      assertEquals("INVALID_COMMAND", code(service, command("player.rename", "rename-1", null)));
      ObjectNode profile = response(service, command("player.profile", "profile-1", null));
      assertEquals("persistent profile adapter unavailable", profile.path("error").asText());
      ObjectNode session = response(service, command("session.status", "session-1", null));
      assertTrue(session.path("ok").asBoolean());
      assertEquals("player-one", session.path("playerId").asText());
    }
  }

${accountRoomRecoveryTests}  /** 命令结果查询返回原响应，不复用当前命令的幂等槽。 */
  @Test void commandStatusReturnsOriginalResponse() {
    try (ThreadPoolExecutor owner = RuntimeResources.pool("contract-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("contract-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      assertTrue(response(service, command("room.create", "create-1", "contract-room"))
          .path("ok").asBoolean());
      ObjectNode query = command("room.commandStatus", "query-1", "contract-room");
      query.put("queryCommandId", "create-1");
      ObjectNode result = response(service, query);
      assertTrue(result.path("ok").asBoolean(), result.toString());
      assertEquals("create-1", result.path("result").path("commandId").asText());
    }
  }

  /** owner 关闭后立即拒绝，不排队等待一个已停止的执行域。 */
  @Test void closedOwnerRejectsNewWork() {
    ThreadPoolExecutor pool = RuntimeResources.pool("contract-owner", 1);
    RoomOwner owner = new RoomOwner(pool);
    owner.close();
    assertEquals("ROOM_UNAVAILABLE",
        owner.submit(() -> Protocol.ok("contract", null)).toCompletableFuture().join()
            .path("code").asText());
    assertThrows(RuntimeException.class,
        () -> owner.submitValue(() -> null).toCompletableFuture().join());
    RuntimeResources.close(pool);
  }

  /** 房间身份、状态与成员快照在构造后即可读。 */
  @Test void roomExposesIdentityStateAndParticipants() {
    Room room = new Room("room-contract", "player-one");
    assertEquals("room-contract", room.id());
    assertEquals(Room.State.WAITING, room.stateValue());
    assertEquals(Set.of("player-one"), room.participants());
  }

  /** 非法转移与越界构造在值对象层被拒绝，状态不被修改。 */
  @Test void roomRejectsIllegalTransitionsAndBounds() {
    Room room = new Room("room-illegal", "player-one");
    assertEquals("PLAYER_NOT_IN_ROOM",
        room.apply("room.ready", "stranger", null, "ready-1").path("code").asText());
    assertEquals("INVALID_STATE", room.apply("room.start", "player-one", null, "start-1").path("code").asText());
    assertEquals("INVALID_STATE", room.apply("room.finish", "player-one", null, "finish-1").path("code").asText());
    assertEquals("UNKNOWN_TYPE", room.apply("room.unknown", "player-one", null, "unknown-1").path("code").asText());
    assertEquals("INVALID_PLAYER", room.apply("room.join", null, null, "join-1").path("code").asText());
    assertEquals(Room.State.WAITING, room.stateValue());
    assertThrows(IllegalArgumentException.class, () -> new Room("room-bad", "player-one", 1));
    assertThrows(IllegalArgumentException.class,
        () -> new Room("room-bad", "player-one", 2, 0L, System::currentTimeMillis));
  }

  /** 满员与已开局房间都拒绝新成员，且状态不被修改。 */
  @Test void roomRejectsJoinWhenFullOrStarted() {
    Room full = new Room("room-full", "player-one");
    assertTrue(full.apply("room.join", "player-two", null, "join-2").path("ok").asBoolean());
    assertEquals("INVALID_STATE",
        full.apply("room.join", "player-three", null, "join-3").path("code").asText());
    assertEquals(Set.of("player-one", "player-two"), full.participants());
    Room started = new Room("room-started", "player-one");
    started.apply("room.join", "player-two", null, "join-1");
    started.apply("room.ready", "player-one", null, "ready-1");
    started.apply("room.ready", "player-two", null, "ready-2");
    started.apply("room.start", "player-one", null, "start-1");
    assertEquals(Room.State.ACTIVE, started.stateValue());
    assertEquals("INVALID_STATE",
        started.apply("room.join", "player-three", null, "join-3").path("code").asText());
    assertEquals(2, started.participants().size());
  }

  /** 出站错误码映射稳定：业务码透传，未知异常不泄漏内部信息。 */
  @Test void failureMappingUsesStableCodes() {
    assertEquals("SESSION_UNAVAILABLE",
        AuthResponses.failure(AuthErrorCode.SESSION_UNAVAILABLE.failure())
            .path("code").asText());
    assertEquals("INVALID_COMMAND",
        AuthResponses.failure(new IllegalArgumentException("bad")).path("code").asText());
    assertEquals("SERVER_BUSY", AuthResponses.failure(
        new java.util.concurrent.RejectedExecutionException("busy")).path("code").asText());
    assertEquals("AUTH_BACKEND_UNAVAILABLE",
        AuthResponses.failure(new IllegalStateException("internal detail")).path("code").asText());
    assertEquals("INVALID_COMMAND", AuthResponses.failure(
        new java.util.concurrent.CompletionException(new IllegalArgumentException("bad")))
        .path("code").asText());
  }

  /** 协议取值只接受文本字段，其余一律为空，避免隐式字符串化。 */
  @Test void protocolTextAcceptsOnlyTextualValues() {
    ObjectNode node = new ObjectMapper().createObjectNode();
    node.put("text", "value");
    node.put("count", 7);
    assertEquals("value", Protocol.text(node, "text"));
    assertNull(Protocol.text(node, "count"));
    assertNull(Protocol.text(node, "missing"));
    assertNull(Protocol.text(null, "text"));
  }
${config ? '''
  /** 配置摘要与表集合稳定；同一份样例再次加载得到相同结果。 */
  @Test void configExposesStableSchemaHashAndTables() throws Exception {
    Files.copy(Path.of("config", "roomrules.csv"), root.resolve("roomrules.csv"));
    GameConfig config = GameConfig.load(root);
    assertEquals(1, config.tables().size());
    assertEquals(64, GameConfig.schemaHash().length());
    assertFalse(config.room().values().isEmpty());
  }
''' : ''}
  private static ObjectNode command(String type, String id, String roomId) {
    ObjectNode node = new ObjectMapper().createObjectNode();
    node.put("protocolVersion", 1);
    node.put("requestId", id);
    node.put("type", type);
    node.put("commandId", id);
    node.put("sessionToken", "player-one");
    if (roomId != null) node.put("roomId", roomId);
    return node;
  }

  private static ObjectNode response(RoomService service, ObjectNode command) {
    return service.dispatch(command, null).toCompletableFuture().join();
  }

  private static String code(RoomService service, ObjectNode command) {
    return response(service, command).path("code").asText();
  }
}
''';

/// 线缆契约：真实 WebSocket 握手、信封校验、单在途准入与失败映射。
/// 只绑定本机临时端口，不依赖 Redis/Mongo；业务处理器用桩替换。
String accountRoomCompositionEndpointContractTestTemplate() => '''
package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import io.netty.channel.Channel;
import java.io.IOException;
import java.net.BindException;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.function.BiFunction;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 线缆契约：真实 WebSocket 握手、信封校验、单在途准入与失败映射。 @author zn */
final class ServerEndpointContractTest {
  /** 单条响应与单次发送的等待上限。 */
  private static final long WAIT_SECONDS = 10;
  /** 判定「仍在途」的静默窗口。 */
  private static final long QUIET_MILLIS = 200;
  /** 非升级路径的探测上限；该请求本就不该有响应。 */
  private static final int PROBE_MILLIS = 2000;

  /** 坏 JSON 与不完整信封在接入层被拒，不回落到业务处理器。 */
  @Test void rejectsInvalidJsonAndIncompleteEnvelope() throws Exception {
    ServerEndpoint endpoint = new ServerEndpoint();
    int port = start(endpoint, echo());
    try (Client client = Client.open(port)) {
      client.send("not-json");
      ObjectNode invalid = client.next();
      assertEquals("INVALID_COMMAND", invalid.path("code").asText());
      assertEquals("invalid JSON", invalid.path("message").asText());

      client.send("{\\"requestId\\":\\"no-version\\"}");
      assertEquals("INVALID_COMMAND", client.next().path("code").asText());

      client.send("{\\"requestId\\":\\"v2\\",\\"protocolVersion\\":2}");
      assertEquals("INVALID_COMMAND", client.next().path("code").asText());

      client.send("{\\"requestId\\":\\" \\",\\"protocolVersion\\":1}");
      assertEquals("INVALID_COMMAND", client.next().path("code").asText());

      client.send("{\\"requestId\\":\\"" + "r".repeat(129) + "\\",\\"protocolVersion\\":1}");
      assertEquals("INVALID_COMMAND", client.next().path("code").asText());

      client.send(request("ok-1"));
      ObjectNode accepted = client.next();
      assertEquals("ok-1", accepted.path("requestId").asText());
      assertTrue(accepted.path("ok").asBoolean());
      assertEquals("room.command.response", accepted.path("type").asText());
    } finally {
      endpoint.close();
    }
  }

  /** 同一连接第二个请求立即被拒，首个完成后准入恢复。 */
  @Test void enforcesSingleInFlightRequestPerConnection() throws Exception {
    CompletableFuture<ObjectNode> gate = new CompletableFuture<>();
    ServerEndpoint endpoint = new ServerEndpoint();
    int port = start(endpoint, (request, channel) -> gate);
    try (Client client = Client.open(port)) {
      client.send(request("first"));
      assertNull(client.pollQuietly(), "first request must stay in flight");

      client.send(request("second"));
      ObjectNode busy = client.next();
      assertEquals("SERVER_BUSY", busy.path("code").asText());
      assertEquals("second", busy.path("requestId").asText());

      gate.complete(Protocol.ok("room.command", "first"));
      ObjectNode first = client.next();
      assertEquals("first", first.path("requestId").asText());
      assertTrue(first.path("ok").asBoolean());

      client.send(request("third"));
      assertEquals("third", client.next().path("requestId").asText());
    } finally {
      endpoint.close();
    }
  }

  /** 处理器抛出异常时映射为稳定码，且不回显异常消息。 */
  @Test void mapsThrownHandlerFailureToStableCode() throws Exception {
    ServerEndpoint endpoint = new ServerEndpoint();
    int port = start(endpoint, (request, channel) -> {
      throw new IllegalStateException("boom-detail");
    });
    try (Client client = Client.open(port)) {
      client.send(request("boom-1"));
      ObjectNode failure = client.next();
      assertEquals("AUTH_BACKEND_UNAVAILABLE", failure.path("code").asText());
      assertEquals("boom-1", failure.path("requestId").asText());
      assertFalse(failure.path("message").asText().contains("boom-detail"));
    } finally {
      endpoint.close();
    }
  }

  /** 非 /ws 路径不返回 101；接入层只暴露一个升级入口。 */
  @Test void rejectsUpgradeOutsideWebSocketPath() throws Exception {
    ServerEndpoint endpoint = new ServerEndpoint();
    int port = start(endpoint, echo());
    try (Socket probe = new Socket()) {
      probe.connect(new InetSocketAddress("127.0.0.1", port), PROBE_MILLIS);
      probe.setSoTimeout(PROBE_MILLIS);
      probe.getOutputStream().write(upgrade("/other").getBytes(StandardCharsets.US_ASCII));
      probe.getOutputStream().flush();
      assertFalse(firstResponse(probe).contains("101"), "non /ws path must not upgrade");
    } finally {
      endpoint.close();
    }
  }

  /** 未绑定端口即关闭安全：不触碰空 listener，仍释放自有执行器。 */
  @Test void closesSafelyBeforeStart() {
    ServerEndpoint endpoint = new ServerEndpoint();
    endpoint.close();
  }

  private static String upgrade(String path) {
    return "GET " + path + " HTTP/1.1\\r\\nHost: 127.0.0.1\\r\\nUpgrade: websocket\\r\\n"
        + "Connection: Upgrade\\r\\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\\r\\n"
        + "Sec-WebSocket-Version: 13\\r\\n\\r\\n";
  }

  /** 读第一段响应；无响应（读超时）按「未升级」处理。 */
  private static String firstResponse(Socket socket) {
    byte[] buffer = new byte[256];
    try {
      int read = socket.getInputStream().read(buffer);
      return read <= 0 ? "" : new String(buffer, 0, read, StandardCharsets.US_ASCII);
    } catch (IOException timeout) {
      return "";
    }
  }

  private static String request(String id) {
    return "{\\"protocolVersion\\":1,\\"requestId\\":\\"" + id + "\\",\\"type\\":\\"room.status\\"}";
  }

  private static BiFunction<JsonNode, Channel, CompletionStage<ObjectNode>> echo() {
    return (request, channel) -> CompletableFuture.completedFuture(
        Protocol.ok("room.command", Protocol.text(request, "requestId")));
  }

  /** 绑定本机临时端口；探测到的端口被抢占时换一个重试。 */
  private static int start(ServerEndpoint endpoint,
      BiFunction<JsonNode, Channel, CompletionStage<ObjectNode>> handler) throws Exception {
    Exception last = null;
    for (int attempt = 0; attempt < 5; attempt++) {
      int port = freePort();
      try {
        endpoint.start(port, handler);
        return port;
      } catch (BindException busy) {
        last = busy;
      }
    }
    throw new IllegalStateException("no free loopback port", last);
  }

  private static int freePort() throws Exception {
    try (ServerSocket probe = new ServerSocket(0)) {
      return probe.getLocalPort();
    }
  }

  /** 单连接测试客户端；只把完整文本帧交给断言。 */
  private static final class Client implements WebSocket.Listener, AutoCloseable {
    private final BlockingQueue<String> messages = new LinkedBlockingQueue<>();
    private final StringBuilder partial = new StringBuilder();
    private WebSocket socket;

    private static Client open(int port) {
      Client client = new Client();
      client.socket = HttpClient.newHttpClient().newWebSocketBuilder()
          .buildAsync(URI.create("ws://127.0.0.1:" + port + "/ws"), client)
          .orTimeout(WAIT_SECONDS, TimeUnit.SECONDS).join();
      return client;
    }

    private void send(String text) throws Exception {
      socket.sendText(text, true).get(WAIT_SECONDS, TimeUnit.SECONDS);
    }

    private ObjectNode next() throws Exception {
      String text = messages.poll(WAIT_SECONDS, TimeUnit.SECONDS);
      assertNotNull(text, "expected a response frame");
      return (ObjectNode) new ObjectMapper().readTree(text);
    }

    private String pollQuietly() throws Exception {
      return messages.poll(QUIET_MILLIS, TimeUnit.MILLISECONDS);
    }

    @Override public CompletionStage<?> onText(WebSocket webSocket, CharSequence data, boolean last) {
      partial.append(data);
      if (last) {
        messages.add(partial.toString());
        partial.setLength(0);
      }
      // 需求必须显式续订：JDK 客户端不会因返回 null 自动再请求下一帧。
      webSocket.request(1);
      return null;
    }

    @Override public void close() {
      if (socket == null) return;
      try {
        socket.sendClose(WebSocket.NORMAL_CLOSURE, "done").join();
      } catch (RuntimeException closed) {
        socket.abort();
      }
    }
  }
}
''';
