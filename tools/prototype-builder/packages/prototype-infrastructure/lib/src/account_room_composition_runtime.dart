import 'account_room_monitor_lifecycle.dart';
import 'account_process_lifecycle.dart';

/// 游戏进程唯一组合根；按能力拼装配置与监控，失败回滚全部已获取资源。
String accountRoomCompositionServerTemplate(
    {required bool config, bool monitoring = true}) {
  final configImports = config
      ? '''import group.zn.zero.prototype.config.GameConfig;
import group.zn.zero.prototype.config.RoomRules;
import group.zn.zero.prototype.config.RoomRulesTable;
import java.nio.file.Path;
'''
      : '''import group.zn.zero.prototype.config.RoomRules;
''';
  final configField =
      config ? '  /** 启动配置快照；读取后不可变。 */\n  private GameConfig config;\n' : '';
  final loadRules = config
      ? '''
  /** 读取启动配置并派生房间规则；目录由环境传入，凭据不进入蓝图。
   * @return 不可变房间规则。 @throws RuntimeException 配置缺失、坏表、超预算或引用错误。 */
  private RoomRules loadRules() {
    String root = System.getenv("ZERO_GAME_CONFIG_ROOT");
    if (root == null || root.isBlank()) throw new IllegalArgumentException("missing ZERO_GAME_CONFIG_ROOT");
    config = GameConfig.load(Path.of(root));
    return RoomRulesTable.load(config);
  }
'''
      : '''
  /** 无启动配置的数据表；容量固定为两名玩家。
   * @return 默认房间规则。 */
  private RoomRules loadRules() { return RoomRules.defaults(); }
''';
  var server = _gameServer
      .replaceAll('@CONFIG_IMPORTS@', configImports)
      .replaceAll('@CONFIG_FIELD@', configField)
      .replaceAll('@LOAD_RULES@', loadRules);
  for (final section in accountRoomMonitorSections(monitoring).entries) {
    server = server.replaceAll(section.key, section.value);
  }
  server = server.replaceFirst(
      '  /** 启动逻辑游戏进程；',
      '  /** 实际业务端口；关闭后保留最后值。 */\n'
          '  public int port() { return endpoint.port(); }\n\n'
          '${monitoring ? '  /** 实际监控端口，未启动为-1。 */\n  public int monitorPort() { return monitor == null ? -1 : monitor.port(); }\n\n' : ''}'
          '  /** 启动逻辑游戏进程；');
  server = server.replaceFirst(
      '  /** 启动逻辑游戏进程；', '${accountBorrowedGameServices()}  /** 启动逻辑游戏进程；');
  return withAccountProcessMain(server,
      login: false, monitoring: monitoring, structuredStartupFailure: true);
}

const _gameServer = r'''package group.zn.zero.prototype;

@CONFIG_IMPORTS@
import group.zn.zero.auth.redis.RedisTokenStore;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.redis.RedisDriverSettings;
@MONITOR_IMPORTS@
import java.util.concurrent.ThreadPoolExecutor;

/** 游戏进程组合根；独占 Redis 只读凭据、Mongo 数据、房间与已选择的能力资源。 @author zn */
public final class PrototypeServer implements AutoCloseable {
  /** token IO 执行域，不能使用 room owner。 */
  private final ThreadPoolExecutor authentication = RuntimeResources.pool("game-auth", 4);
  /** 房间串行执行域。 */
  private final ThreadPoolExecutor owner = RuntimeResources.pool("game-owner", 1);
@ENDPOINT_FIELDS@
@CONFIG_FIELD@
  /** 启动配置派生的房间规则。 */
  private RoomRules rules = RoomRules.defaults();
  /** 权威 token 读取器，其凭据必须为 Redis GET-only 用户。 */
  private RedisTokenStore tokens;
  /** MongoDB 游戏主数据组合根。 */
  private MongoGamePersistence persistence;
  /** 房间服务。 */
  private RoomService rooms;
@MONITOR_FIELD@
  /** 开始过初始化的实例不可重复启动；由实例锁保护。 */
  private boolean started;
  /** 关闭后不重新取得资源；由实例锁保护。 */
  private boolean closed;
@LOAD_RULES@
@START_DOCUMENTATION@
  public synchronized void start(@START_PARAMETERS@) throws Exception {
    if (started || closed) throw new IllegalStateException("game lifecycle is not new");
    started = true;
    try {
      try { rules = loadRules(); }
      catch (RuntimeException failure) { throw configFailure(failure); }
      tokens = new RedisTokenStore(new RedisDriverSettings(AuthResponses.environment("ZERO_GAME_REDIS_URI")),
          "@NAMESPACE@", @TTL@L);
      persistence = MongoGamePersistence.open(authentication);
      rooms = new RoomService(owner, authentication, tokens, persistence, rules);
@MONITOR_START@
      try { endpoint.start(port, rooms::dispatch); }
      catch (Exception failure) { throw new StartupFailure("GAME_SERVER_ERROR", "ENDPOINT_START_FAILED"); }
    } catch (Exception | Error failure) {
      try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
      throw failure;
    }
@MONITOR_READY@
  }

  private static StartupFailure configFailure(RuntimeException failure) {
    if (failure instanceof ZeroException zero && zero.code().startsWith("ZERO-CONFIG-")) {
      return new StartupFailure("CONFIG_ERROR", zero.code());
    }
    return new StartupFailure("CONFIG_ERROR", "ROOM_RULES_INVALID");
  }

@MONITOR_FAILURE@

  /** 停止入口、监控、房间与执行域；组合根独占，幂等。 */
  @Override public synchronized void close() {
    if (closed) return;
    closed = true;
    ShutdownActions.run(endpoint::close,
@MONITOR_CLOSE@
        () -> { if (rooms != null) rooms.close(); },
        () -> RuntimeResources.close(owner),
        () -> RuntimeResources.close(authentication),
        () -> { if (tokens != null) tokens.close(); },
        () -> { if (persistence != null) persistence.close(); });
  }

  /** 启动逻辑游戏进程；不读取 PostgreSQL 配置。
   * @param args 可选业务端口与监控端口。 */
  public static void main(String[] args) throws Exception {
    PrototypeServer server = new PrototypeServer();
    Runtime.getRuntime().addShutdownHook(new Thread(server::close, "game-shutdown"));
    try {
@MAIN_START@
    } catch (StartupFailure failure) {
      System.err.println(failure.stream() + " " + failure.code());
      System.exit(1);
    } catch (Exception failure) {
      System.err.println("GAME_SERVER_ERROR START_FAILED");
      System.exit(1);
    }
    System.out.println("GAME_SERVER_READY");
  }

@MONITOR_PORT@
}
''';

/// 进程内监控组合根；执行器与采样生命周期都由本类持有。
String accountRoomGameMonitorTemplate(int intervalMillis) =>
    _gameMonitor.replaceAll('@INTERVAL@', '$intervalMillis');

const _gameMonitor = r'''package group.zn.zero.prototype.monitor;

import group.zn.zero.monitor.JvmMetricSampler;
import group.zn.zero.monitor.MonitorService;
import group.zn.zero.runtime.bootstrap.MonitoringExecutors;
import java.time.Duration;

/** 游戏进程内监控；采样与HTTP执行器由本组合根持有，业务不得另建线程。 @author zn */
public final class GameMonitor implements AutoCloseable {
  /** 未配置端口时的默认监控端口。 */
  public static final int DEFAULT_PORT = 18082;
  /** 采样间隔；与监控 schema 一致。 */
  private static final long INTERVAL_MILLIS = @INTERVAL@;
  /** 本组合根拥有的执行器。 */
  private final MonitoringExecutors resources = new MonitoringExecutors();
  /** 监控生命周期。 */
  private final MonitorService service;
  /** 幂等关闭标记。 */
  private boolean closed;

  /** 创建监控，不启动资源；端口或凭据非法时立即失败。
   * @param port 回环端口 0-65535。 @param bearerToken 32-128 个 URL 安全字符。 */
  public GameMonitor(int port, String bearerToken) {
    this(port, bearerToken, GameIngressMetrics.disabled());
  }

  /** 创建含游戏接入指标的监控；线程安全，不启动资源。
   * @param port 回环端口。 @param bearerToken 认证凭据。 @param ingress 入口共享计数，不可为空。 */
  public GameMonitor(int port, String bearerToken, GameIngressMetrics ingress) {
    if (port < 0 || port > 65535 || bearerToken == null || !bearerToken.matches("[A-Za-z0-9_-]{32,128}")) {
      throw new IllegalArgumentException("invalid monitor port or bearer token");
    }
    service = new MonitorService(new JvmMetricSampler(), Duration.ofMillis(INTERVAL_MILLIS),
        resources.scheduler(), resources.httpExecutor(), port, bearerToken,
        java.util.Objects.requireNonNull(ingress, "ingress").definitions(), ingress::snapshot);
  }

  /** 从 ZERO_GAME_MONITOR_BEARER_TOKEN 读取运行凭据；凭据不进入蓝图或参数。
   * @param port 回环端口。 @param ingress 游戏共享计数。 @return 未启动的监控。 */
  public static GameMonitor fromEnvironment(int port, GameIngressMetrics ingress) {
    return new GameMonitor(port, System.getenv("ZERO_GAME_MONITOR_BEARER_TOKEN"), ingress);
  }

  /** 绑定回环端点并提交首采样；失败后由调用方关闭全部资源。 */
  public void start() { service.start(); }

  /** 实际监听端口；0 端口时为系统分配值。 @return 端口。 */
  public int port() { return service.address().getPort(); }

  /** 最近完整帧是否新鲜且探针成功。 @return 就绪状态。 */
  public boolean ready() { return service.ready(); }

  /** 先永久 not-ready 再关闭自有执行器；幂等，失败向上抛出。 */
  @Override public synchronized void close() {
    if (closed) { return; }
    closed = true;
    RuntimeException failure = null;
    try { service.close(); }
    catch (RuntimeException cause) { failure = cause; }
    try { resources.close(); }
    catch (RuntimeException cause) {
      if (failure == null) { failure = cause; } else { failure.addSuppressed(cause); }
    }
    if (failure != null) { throw failure; }
  }
}
''';
