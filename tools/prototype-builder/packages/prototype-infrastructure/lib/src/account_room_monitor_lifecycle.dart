/// 监控的生命周期贡献；关闭时不生成类型、执行器、凭据或监听引用。
/// 返回新的有序映射，纯计算，不修改输入或启动资源。
Map<String, String> accountRoomMonitorSections(bool enabled) => {
      '@MONITOR_IMPORTS@': enabled
          ? '''import group.zn.zero.prototype.monitor.GameMonitor;
import group.zn.zero.prototype.monitor.GameIngressMetrics;'''
          : '',
      '@ENDPOINT_FIELDS@': enabled
          ? '''  /** 游戏入口和监控共享的固定计数。 */
  private final GameIngressMetrics ingress = new GameIngressMetrics();
  /** 网络入口。 */
  private final ServerEndpoint endpoint = new ServerEndpoint(ingress);'''
          : '''  /** 网络入口；未选择监控，不附加指标桥接。 */
  private final ServerEndpoint endpoint = new ServerEndpoint();''',
      '@MONITOR_FIELD@': enabled
          ? '''  /** 进程内监控；绑定失败整进程退出。 */
  private GameMonitor monitor;'''
          : '',
      '@START_PARAMETERS@': enabled ? 'int port, int monitorPort' : 'int port',
      '@START_DOCUMENTATION@': enabled
          ? '''  /** 初始化依赖后监听；监控先绑定，失败时不开放业务入口。
   * @param port 业务端口。 @param monitorPort 监控端口，0 表示系统分配。 */'''
          : '''  /** 初始化依赖后监听；失败回滚全部已取得资源，不创建监控资源。
   * @param port 业务端口。 @throws Exception 初始化或端点绑定失败。 */''',
      '@MONITOR_START@': enabled
          ? '''      try {
        monitor = GameMonitor.fromEnvironment(monitorPort, ingress);
        monitor.start();
      } catch (RuntimeException failure) { throw monitorFailure(failure); }'''
          : '',
      '@MONITOR_READY@': enabled
          ? '    System.out.println("GAME_MONITOR_LISTEN 127.0.0.1:" + monitor.port());'
          : '',
      '@MONITOR_FAILURE@': enabled ? _monitorFailure : '',
      '@MONITOR_CLOSE@': enabled
          ? '        () -> { if (monitor != null) monitor.close(); },'
          : '',
      '@MAIN_START@': enabled
          ? '''      server.start(args.length == 0 ? 18080 : Integer.parseInt(args[0]),
          args.length < 2 ? monitorPortFromEnvironment() : Integer.parseInt(args[1]));'''
          : '''      if (args.length > 1) throw new IllegalArgumentException("only the business port is supported");
      server.start(args.length == 0 ? 18080 : Integer.parseInt(args[0]));''',
      '@MONITOR_PORT@': enabled ? _monitorPort : '',
    };

/// 仅监控启用时存在的稳定错误映射。
const _monitorFailure =
    '''  private static StartupFailure monitorFailure(RuntimeException failure) {
    if (failure instanceof ZeroException zero && zero.code().startsWith("ZERO-MONITOR-")) {
      return new StartupFailure("GAME_MONITOR_ERROR", zero.code());
    }
    return new StartupFailure("GAME_MONITOR_ERROR", "ZERO-MONITOR-START-FAILED");
  }
''';

/// 仅监控启用时解析的端口；关闭能力时不读取相关环境变量。
const _monitorPort = '''  /** 监控端口：参数优先，其次环境变量，最后固定默认值。
   * @return 0-65535 的端口。 */
  private static int monitorPortFromEnvironment() {
    String value = System.getenv("ZERO_GAME_MONITOR_PORT");
    if (value == null || value.isBlank()) return GameMonitor.DEFAULT_PORT;
    int port = Integer.parseInt(value);
    if (port < 0 || port > 65535) throw new IllegalArgumentException("invalid monitor port");
    return port;
  }
''';
