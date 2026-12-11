/// 新根仅装配原监控owner和真实角色会话，不再创建第二份RPC/网络资源。
const networkRpcMonitorMainJava = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.prototype.handler.QueryHandlerServer;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.query.QueryRuntime;
import group.zn.zero.rpc.query.QueryService;
import group.zn.zero.rpc.query.QuerySettings;
import java.nio.file.Path;
import java.util.Map;
import java.util.Objects;
import java.util.function.Function;

/** 异步网络RPC与认证JVM监控；串行构造/关闭，访问器可并发。 @author zn */
public final class NetworkRpcMonitorMain implements AutoCloseable {
    /** 原监控owner持有唯一角色会话，统一回滚及关闭。 */
    private final RpcMonitorMain owner;
    /** caller的唯一网络/RPC会话；provider为null，不创建业务监听。 */
    private final NetworkRpcQueryMain caller;

    /** caller入口；先校验所有输入，再开监控、RPC、用户工厂和业务监听。
     * @param settings 已校验caller安全快照，凭据不输出
     * @param ports 与生成选择一致的端口映射，复制、不修改
     * @param factory 启动线程一次调用；借用QueryService，返回线程安全只读异步实现
     * @param port 回环监控端口，0自动分配
     * @param token 32至128位URL-safe凭据，不写盘或记录
     * @return 独占资源的组合；业务自有资源仍由用户管理
     * @throws RuntimeException 参数/工厂/连接/绑定失败；已取得资源反向释放
     */
    public static NetworkRpcMonitorMain caller(final QuerySettings settings, final Map<ServerType, Integer> ports,
            final Function<QueryService, QueryService> factory, final int port, final String token) {
        Objects.requireNonNull(settings, "settings");
        if (!settings.role().equals("caller")) throw new IllegalArgumentException("caller required");
        return new NetworkRpcMonitorMain(settings, Map.copyOf(ports), null, Objects.requireNonNull(factory, "factory"), port, token);
    }
    /** provider入口，不创建业务网络或caller。
     * @param settings 已校验provider安全快照
     * @param service 线程安全/只读/快速返回非空阶段的服务，不转移自有资源
     * @param port 回环监控端口，0自动分配
     * @param token 32至128位URL-safe凭据，不记录
     * @return 独占一个QueryRuntime和监控的组合
     * @throws RuntimeException 参数/连接/绑定失败，已取得资源回滚
     */
    public static NetworkRpcMonitorMain provider(final QuerySettings settings, final QueryService service,
            final int port, final String token) {
        Objects.requireNonNull(settings, "settings");
        if (!settings.role().equals("provider")) throw new IllegalArgumentException("provider required");
        return new NetworkRpcMonitorMain(settings, Map.of(), Objects.requireNonNull(service, "service"), null, port, token);
    }
    private NetworkRpcMonitorMain(final QuerySettings settings, final Map<ServerType, Integer> ports,
            final QueryService provider, final Function<QueryService, QueryService> factory, final int port, final String token) {
        if (port < 0 || port > 65535 || token == null || !token.matches("[A-Za-z0-9_-]{32,128}")
                || (!ports.isEmpty() && (!ports.keySet().equals(QueryHandlerServer.SELECTED.keySet())
                    || ports.values().stream().anyMatch(value -> value < 0 || value > 65535)))
                || (settings.role().equals("caller") && ports.isEmpty())) {
            throw new IllegalArgumentException("invalid role options");
        }
        // 仅在同步构造工厂内赋值，成功后固定到final字段，不向用户暴露owner。
        NetworkRpcQueryMain[] created = {null};
        owner = new RpcMonitorMain(port, token, () -> {
            if (settings.role().equals("provider")) return new QueryRuntime(settings, provider);
            created[0] = new NetworkRpcQueryMain(settings, ports, factory);
            return created[0];
        });
        caller = created[0];
    }
    /** @param type 所选传输 @return 实际业务端口；provider/未选为-1，关闭后不可使用 */
    public int port(final ServerType type) { return caller == null ? -1 : caller.port(type); }
    /** @return 实际回环监控端口，关闭后不可使用 */
    public int monitorPort() { return owner.port(); }
    /** @return 仅JVM样本新鲜；不代表Kafka连接、远端业务或网络准入 */
    public boolean ready() { return owner.ready(); }
    /** @return caller本地pending快照，provider为0；不证明远端执行完成 */
    public int pending() { return caller == null ? 0 : caller.pending(); }
    /** 先排空/释放网络与RPC，再关闭监控和其执行器；幂等，失败聚合且保留中断。 */
    @Override public void close() { owner.close(); }

    /** @param args caller/provider与监控端口；安全文件/token来自环境，回车/EOF或Ctrl+C关闭 */
    public static void main(final String[] args) {
        int result = execute(args, System.getenv("ZERO_RPC_CONFIG_FILE"), System.getenv("ZERO_MONITOR_BEARER_TOKEN"));
        if (result != 0) System.exit(result);
    }
    static int execute(final String[] args, final String file, final String token) {
        try {
            if (args.length != 2 || !(args[0].equals("caller") || args[0].equals("provider")) || file == null) {
                throw new IllegalArgumentException("role and external config required");
            }
            var settings = QuerySettings.load(Path.of(file), args[0],
                    group.zn.zero.rpc.query.QueryRuntimeOptions.loadResource("/rpc-runtime.properties"));
            int port = Integer.parseInt(args[1]);
            try (var app = args[0].equals("provider") ? provider(settings, new EchoQueryService(), port, token)
                    : caller(settings, QueryHandlerServer.SELECTED, Function.identity(), port, token)) {
                var hook = new Thread(() -> {
                    try { app.close(); } catch (RuntimeException failure) { error(NetErrorCode.STOP_FAILED.code()); }
                }, "network-rpc-monitor-shutdown");
                Runtime.getRuntime().addShutdownHook(hook);
                try {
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
    private static void error(final String code) { System.err.println("NETWORK_RPC_MONITOR_FAILED " + code); }
}
''';
