/// 完整配置先于所有角色/监控资源，资源所有权委托原监控组合根。
const networkRpcConfigMonitorMainJava = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.prototype.config.GameConfig;
import group.zn.zero.prototype.handler.QueryHandlerServer;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.query.QueryService;
import group.zn.zero.rpc.query.QuerySettings;
import java.nio.file.Path;
import java.util.Map;
import java.util.Objects;
import java.util.function.BiFunction;
import java.util.function.Function;

/** CSV配置、异步RPC与认证JVM监控；串行生命周期、并发只读快照。 @author zn */
public final class NetworkRpcConfigMonitorMain implements AutoCloseable {
    /** 当前进程唯一不可变配置。 */
    private final GameConfig config;
    /** 原监控owner持有唯一角色会话；无重复RPC/网络/采样器。 */
    private final NetworkRpcMonitorMain owner;
    private NetworkRpcConfigMonitorMain(final GameConfig config, final NetworkRpcMonitorMain owner) {
        this.config = config; this.owner = owner;
    }
    /** 全部参数校验及CSV完整加载后，委托原owner启动监控、RPC、工厂与业务监听。
     * @param root 加载期间保持静止的CSV目录；逐文件有预算，无总IO硬期限
     * @param settings 已校验且role=caller的外部安全快照，不输出秘密
     * @param ports 精确匹配生成传输；复制，不修改调用方映射
     * @param factory 启动线程一次调用，借用同一配置与QueryService；返回线程安全只读异步服务
     * @param monitorPort 回环监控端口，0自动分配
     * @param token 32至128位URL-safe凭据，不记录或写盘
     * @return 独占资源的组合；用户自有业务资源不转移所有权
     * @throws RuntimeException 参数/配置/工厂/资源失败；已取得资源反向释放
     */
    public static NetworkRpcConfigMonitorMain caller(final Path root, final QuerySettings settings,
            final Map<ServerType, Integer> ports, final BiFunction<GameConfig, QueryService, QueryService> factory,
            final int monitorPort, final String token) {
        validate(root, settings, "caller", factory, monitorPort, token);
        var selected = Map.copyOf(ports);
        if (!selected.keySet().equals(QueryHandlerServer.SELECTED.keySet())
                || selected.values().stream().anyMatch(p -> p < 0 || p > 65535)) {
            throw new IllegalArgumentException("invalid ports");
        }
        var snapshot = GameConfig.load(root);
        var app = NetworkRpcMonitorMain.caller(settings, selected, borrowed -> factory.apply(snapshot, borrowed), monitorPort, token);
        return new NetworkRpcConfigMonitorMain(snapshot, app);
    }
    /** 全部参数/CSV校验后调用provider工厂，再委托原owner启动监控和唯一QueryRuntime。
     * @param root 加载期间保持静止的CSV目录；逐文件有预算，无总IO硬期限
     * @param settings 已校验且role=provider的外部安全快照
     * @param factory 启动线程一次调用；借用同一配置，返回线程安全、只读、快速返回非空阶段的服务
     * @param monitorPort 回环监控端口，0自动分配
     * @param token 32至128位URL-safe凭据，不记录
     * @return 独占监控及QueryRuntime的组合；无业务监听，用户自有资源自行管理
     * @throws RuntimeException 参数/配置/工厂/资源失败；已取得资源反向释放
     */
    public static NetworkRpcConfigMonitorMain provider(final Path root, final QuerySettings settings,
            final Function<GameConfig, QueryService> factory, final int monitorPort, final String token) {
        validate(root, settings, "provider", factory, monitorPort, token);
        var snapshot = GameConfig.load(root);
        var service = Objects.requireNonNull(factory.apply(snapshot), "queryService");
        return new NetworkRpcConfigMonitorMain(snapshot, NetworkRpcMonitorMain.provider(settings, service, monitorPort, token));
    }
    private static void validate(final Path root, final QuerySettings settings, final String role, final Object factory,
            final int port, final String token) {
        Objects.requireNonNull(root, "root"); Objects.requireNonNull(settings, "settings");
        Objects.requireNonNull(factory, "factory");
        if (!settings.role().equals(role) || port < 0 || port > 65535 || token == null || !token.matches("[A-Za-z0-9_-]{32,128}")) {
            throw new IllegalArgumentException("invalid role or monitor options");
        }
    }
    /** @return 同一不可变配置；关闭后仍可并发读，无IO或在线重载 */
    public GameConfig config() { return config; }
    /** @param type 所选传输 @return 实际业务端口；provider/未选为-1，关闭后不得请求 */
    public int port(final ServerType type) { return owner.port(type); }
    /** @return 实际回环监控端口，关闭后不可使用 */
    public int monitorPort() { return owner.monitorPort(); }
    /** @return 仅JVM样本新鲜，不代表Kafka/业务/网络准入健康 */
    public boolean ready() { return owner.ready(); }
    /** @return caller本地pending，provider为0，不证明远端执行完成 */
    public int pending() { return owner.pending(); }
    /** 原owner先排空网络并关闭RPC，再关监控/执行器；幂等、聚合失败并保留中断。 */
    @Override public void close() { owner.close(); }
    /** @param args caller/provider、CSV目录及监控端口；外部认证/token由环境提供，回车/EOF或Ctrl+C关闭 */
    public static void main(final String[] args) {
        int result = execute(args, System.getenv("ZERO_RPC_CONFIG_FILE"), System.getenv("ZERO_MONITOR_BEARER_TOKEN"));
        if (result != 0) System.exit(result);
    }
    static int execute(final String[] args, final String file, final String token) {
        try {
            if (args.length != 3 || !(args[0].equals("caller") || args[0].equals("provider")) || file == null) {
                throw new IllegalArgumentException("role config-directory monitor-port and external settings required");
            }
            var root = Path.of(args[1]);
            var settings = QuerySettings.load(Path.of(file), args[0],
                    group.zn.zero.rpc.query.QueryRuntimeOptions.loadResource("/rpc-runtime.properties"));
            int port = Integer.parseInt(args[2]);
            try (var app = args[0].equals("caller")
                    ? caller(root, settings, QueryHandlerServer.SELECTED, (snapshot, borrowed) -> borrowed, port, token)
                    : provider(root, settings, snapshot -> new EchoQueryService(), port, token)) {
                var hook = new Thread(() -> {
                    try { app.close(); } catch (RuntimeException failure) { error(NetErrorCode.STOP_FAILED.code()); }
                }, "network-rpc-config-monitor-shutdown");
                Runtime.getRuntime().addShutdownHook(hook);
                try {
                    System.out.println("CONFIG_OK schemaSha256=" + GameConfig.schemaHash() + " rows="
                            + app.config().tables().stream().mapToInt(table -> table.rowCount()).sum());
                    System.out.println("MONITOR_LISTEN 127.0.0.1:" + app.monitorPort());
                    if (args[0].equals("caller")) {
                        System.out.println("BUSINESS_READY tcp=" + app.port(ServerType.TCP) + " websocket=" + app.port(ServerType.WEBSOCKET));
                    } else System.out.println("QUERY_REGISTERED");
                    System.out.flush(); System.in.read();
                } finally {
                    try { Runtime.getRuntime().removeShutdownHook(hook); }
                    catch (IllegalStateException stopping) { app.close(); }
                }
            }
            return 0;
        } catch (Exception failure) {
            error(failure instanceof ZeroException zero ? zero.code() : RpcErrorCode.TRANSPORT_UNAVAILABLE.code());
            return 1;
        }
    }
    private static void error(final String code) { System.err.println("NETWORK_RPC_CONFIG_MONITOR_FAILED " + code); }
}
''';
