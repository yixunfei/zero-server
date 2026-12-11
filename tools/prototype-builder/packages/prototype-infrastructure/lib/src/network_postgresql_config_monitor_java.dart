/// 配置先完整加载，业务工厂仅借用快照；数据/网络资源继续由既有PG组合根独占。
const networkPostgresqlConfigMonitorMainJava = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.prototype.config.GameConfig;
import group.zn.zero.prototype.handler.GreetingService;
import group.zn.zero.prototype.handler.HandlerServer;
import java.nio.file.Path;
import java.util.Map;
import java.util.Objects;
import java.util.function.BiFunction;
import group.zn.zero.data.json.JsonDocumentApi;
import group.zn.zero.data.postgresql.PostgresqlDriverSettings;

/** CSV配置、持久文档业务与认证监控组合根；构造/关闭串行，配置可并发读取。 @author zn */
public final class NetworkPostgresqlConfigMonitorMain implements AutoCloseable {
    /** 全部表校验后才发布的不可变快照。 */
    private final GameConfig config;
    /** 既有监控组合根拥有监控并委托PG组件持有池、网络与执行域。 */
    private final NetworkPostgresqlMonitorMain server;

    /** 校验参数、完整加载配置、创建业务，然后开放监听；不拥有用户业务资源。
     * @param root 加载期间保持静止的CSV目录；阻塞启动，文件读取有预算，无总IO硬期限
     * @param ports 与生成选择精确相同的TCP/WS端口；复制，不修改调用方映射
     * @param settings 外部数据库配置，不记录原值
     * @param monitorPort 回环监控端口，0自动分配
     * @param token 32至128位URL-safe凭据，不记录
     * @param factory 启动线程调用一次；借用同一配置与API，返回线程安全非空业务实现
     * @throws RuntimeException 校验/加载/业务工厂/绑定失败；配置IO或已取得池/监听回滚
     */
    public NetworkPostgresqlConfigMonitorMain(final Path root, final Map<ServerType, Integer> ports,
            final PostgresqlDriverSettings settings,
            final BiFunction<GameConfig, JsonDocumentApi, GreetingService> factory,
            final int monitorPort, final String token) {
        Objects.requireNonNull(root, "root");
        Objects.requireNonNull(settings, "settings");
        Objects.requireNonNull(factory, "factory");
        var selected = Map.copyOf(ports);
        if (!selected.keySet().equals(HandlerServer.SELECTED.keySet())
                || selected.values().stream().anyMatch(p -> p < 0 || p > 65535)
                || monitorPort < 0 || monitorPort > 65535 || token == null || !token.matches("[A-Za-z0-9_-]{32,128}")) {
            throw new IllegalArgumentException("invalid ports");
        }
        config = GameConfig.load(root);
        server = new NetworkPostgresqlMonitorMain(selected, settings, api -> factory.apply(config, api), monitorPort, token);
    }
    /** @return 同一不可变配置快照；关闭后仍可读，无IO或在线重载 */
    public GameConfig config() { return config; }
    /** @param type 所选传输 @return 实际端口，未选为-1；关闭后不得用于请求 */
    public int port(final ServerType type) { return server.port(type); }
    /** @return 回环监控实际端口；关闭后不可使用 */
    public int monitorPort() { return server.monitorPort(); }
    /** @return JVM样本新鲜，不表示数据库可用 */
    public boolean ready() { return server.ready(); }
    /** 停止准入、有界排空并关闭网络/执行域/池，再关闭监控；幂等，失败传播且保留中断。 */
    @Override public void close() { server.close(); }

    /** @param args 参数为配置目录和监控端口；业务监听自动分配，回车/EOF或Ctrl+C关闭 */
    public static void main(final String[] args) {
        int result = execute(args, System.getenv("ZERO_MONITOR_BEARER_TOKEN"));
        if (result != 0) { System.exit(result); }
    }
    static int execute(final String[] args, final String token) {
        try {
            if (args.length != 2) { throw new IllegalArgumentException("config directory required"); }
            try (var app = new NetworkPostgresqlConfigMonitorMain(Path.of(args[0]), HandlerServer.SELECTED,
                    PostgresqlDriverSettings.fromSystemProperties(),
                    (snapshot, api) -> request -> NetworkPostgresqlDataMain.executeDocument(api, request), Integer.parseInt(args[1]), token)) {
                var hook = new Thread(() -> {
                    try { app.close(); } catch (RuntimeException failure) { error(NetErrorCode.STOP_FAILED.code()); }
                }, "network-postgresql-config-monitor-shutdown");
                Runtime.getRuntime().addShutdownHook(hook);
                try {
                    System.out.println("CONFIG_OK schemaSha256=" + GameConfig.schemaHash() + " rows="
                            + app.config().tables().stream().mapToInt(table -> table.rowCount()).sum());
                    System.out.println("MONITOR_LISTEN 127.0.0.1:" + app.monitorPort());
                    System.out.println("BUSINESS_READY tcp=" + app.port(ServerType.TCP) + " websocket=" + app.port(ServerType.WEBSOCKET));
                    System.out.flush();
                    System.in.read();
                } finally {
                    try { Runtime.getRuntime().removeShutdownHook(hook); }
                    catch (IllegalStateException stopping) { app.close(); }
                }
            }
            return 0;
        } catch (Exception failure) {
            error(failure instanceof ZeroException zero ? zero.code() : NetErrorCode.START_FAILED.code());
            return 1;
        }
    }
    private static void error(final String code) { System.err.println("NETWORK_POSTGRESQL_CONFIG_MONITOR_FAILED " + code); }
}
''';
