/// CSV先完整校验；既有角色会话保持唯一资源owner。
const networkRpcConfigMainJava = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.prototype.config.GameConfig;
import group.zn.zero.prototype.handler.QueryHandlerServer;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.query.QueryRuntime;
import group.zn.zero.rpc.query.QueryService;
import group.zn.zero.rpc.query.QuerySettings;
import java.nio.file.Path;
import java.util.Map;
import java.util.Objects;
import java.util.function.BiFunction;
import java.util.function.Function;

/** CSV启动快照与认证只读RPC；串行生命周期、并发只读配置。 @author zn */
public final class NetworkRpcConfigMain implements AutoCloseable {
    /** 当前进程唯一不可变配置快照。 */
    private final GameConfig config;
    /** caller为网络RPC根，provider仅为QueryRuntime。 */
    private final AutoCloseable session;
    /** provider无业务监听；不额外创建网络资源。 */
    private final NetworkRpcQueryMain network;

    private NetworkRpcConfigMain(final GameConfig config, final AutoCloseable session,
            final NetworkRpcQueryMain network) {
        this.config = config; this.session = session; this.network = network;
    }
    /** 校验参数并完整加载配置后，才创建caller、业务工厂与监听。
     * @param root 加载期间保持静止的CSV目录；逐文件有预算，无总IO硬期限
     * @param settings 已校验且role=caller的外部认证快照；不记录秘密
     * @param ports 精确匹配生成传输的端口映射；复制，不修改调用方集合
     * @param factory 启动线程调用一次，借用同一配置与QueryService，返回线程安全只读异步服务
     * @return 独占一个网络RPC会话的组合；用户自有资源不转移所有权
     * @throws RuntimeException 参数/配置/会话/工厂/监听失败；已取得资源反向释放
     */
    public static NetworkRpcConfigMain caller(final Path root, final QuerySettings settings,
            final Map<ServerType, Integer> ports, final BiFunction<GameConfig, QueryService, QueryService> factory) {
        validate(root, settings, "caller", factory);
        var selected = Map.copyOf(ports);
        if (!selected.keySet().equals(QueryHandlerServer.SELECTED.keySet())
                || selected.values().stream().anyMatch(p -> p < 0 || p > 65535)) {
            throw new IllegalArgumentException("invalid ports");
        }
        var snapshot = GameConfig.load(root);
        var app = new NetworkRpcQueryMain(settings, selected, borrowed -> factory.apply(snapshot, borrowed));
        return new NetworkRpcConfigMain(snapshot, app, app);
    }
    /** 完整加载配置、调用工厂后，才创建provider；无业务监听。
     * @param root 加载期间保持静止的CSV目录；逐文件有预算，无总IO硬期限
     * @param settings 已校验且role=provider的外部认证快照
     * @param factory 启动线程调用一次，借用同一快照；返回线程安全、只读、快速返回非空阶段的服务
     * @return 独占一个QueryRuntime的组合；用户自有资源由用户管理
     * @throws RuntimeException 参数/配置/工厂/会话失败；配置无效不创建Kafka资源
     */
    public static NetworkRpcConfigMain provider(final Path root, final QuerySettings settings,
            final Function<GameConfig, QueryService> factory) {
        validate(root, settings, "provider", factory);
        var snapshot = GameConfig.load(root);
        var service = Objects.requireNonNull(factory.apply(snapshot), "queryService");
        return new NetworkRpcConfigMain(snapshot, new QueryRuntime(settings, service), null);
    }
    private static void validate(final Path root, final QuerySettings settings, final String role, final Object factory) {
        Objects.requireNonNull(root, "root"); Objects.requireNonNull(settings, "settings");
        Objects.requireNonNull(factory, "factory");
        if (!settings.role().equals(role)) throw new IllegalArgumentException("invalid role");
    }
    /** @return 同一不可变快照，关闭后仍可并发读；无IO或在线重载 */
    public GameConfig config() { return config; }
    /** @param type 所选传输 @return 实际端口，provider或未选为-1；关闭后不得请求 */
    public int port(final ServerType type) { return network == null ? -1 : network.port(type); }
    /** @return caller本地pending快照；provider为0，不表示远端无在途或业务健康 */
    public int pending() { return network == null ? 0 : network.pending(); }
    /** 先停止准入/排空网络再关RPC；provider沿用原排空。幂等，保留失败/中断语义。 */
    @Override public synchronized void close() {
        try { session.close(); }
        catch (RuntimeException failure) { throw failure; }
        catch (Exception failure) {
            if (failure instanceof InterruptedException) Thread.currentThread().interrupt();
            throw ZeroException.of(NetErrorCode.STOP_FAILED, "query config close failed", failure);
        }
    }
    /** @param args caller/provider及CSV目录；认证文件来自ZERO_RPC_CONFIG_FILE，回车/EOF或Ctrl+C关闭 */
    public static void main(final String[] args) {
        int result = execute(args, System.getenv("ZERO_RPC_CONFIG_FILE"));
        if (result != 0) System.exit(result);
    }
    static int execute(final String[] args, final String file) {
        try {
            if (args.length != 2 || !(args[0].equals("caller") || args[0].equals("provider")) || file == null) {
                throw new IllegalArgumentException("role config-directory and external settings required");
            }
            var root = Path.of(args[1]);
            var settings = QuerySettings.load(Path.of(file), args[0],
                    group.zn.zero.rpc.query.QueryRuntimeOptions.loadResource("/rpc-runtime.properties"));
            try (var app = args[0].equals("caller")
                    ? caller(root, settings, QueryHandlerServer.SELECTED, (snapshot, borrowed) -> borrowed)
                    : provider(root, settings, snapshot -> new EchoQueryService())) {
                var hook = new Thread(() -> {
                    try { app.close(); } catch (RuntimeException failure) { error(NetErrorCode.STOP_FAILED.code()); }
                }, "network-rpc-config-shutdown");
                Runtime.getRuntime().addShutdownHook(hook);
                try {
                    System.out.println("CONFIG_OK schemaSha256=" + GameConfig.schemaHash() + " rows="
                            + app.config().tables().stream().mapToInt(table -> table.rowCount()).sum());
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
    private static void error(final String code) { System.err.println("NETWORK_RPC_CONFIG_FAILED " + code); }
}
''';
