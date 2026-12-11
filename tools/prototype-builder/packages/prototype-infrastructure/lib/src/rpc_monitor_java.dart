import 'package:prototype_application/prototype_application.dart';

/// 同一进程持有 RPC 和监控；业务调用沿用现有 RPC 契约。
String rpcMonitorJava(MonitorSchema schema) =>
    r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.monitor.JvmMetricSampler;
import group.zn.zero.monitor.MonitorService;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.query.QueryRuntime;
import group.zn.zero.rpc.query.QueryService;
import group.zn.zero.rpc.query.QuerySettings;
import group.zn.zero.rpc.query.QueryText;
import group.zn.zero.runtime.bootstrap.MonitoringExecutors;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.Base64;
import java.util.function.Supplier;

/** 认证查询和本机监控的资源所有者。 @author zn */
public final class RpcMonitorMain implements AutoCloseable {
    private final MonitoringExecutors resources;
    private final MonitorService monitor;
    private final AutoCloseable session;
    /** 会话允许晚完成补清理，监控资源仅关闭一次；失败永久保留。 */
    private final group.zn.zero.runtime.bootstrap.CloseSequence closing;

    /** 创建监控后创建查询 runtime；任一失败时回滚已取得资源。
     * @param settings 已校验的外部 RPC 设置
     * @param service provider 只读实现；caller 必须为 null
     * @param port 回环监听端口，0 为自动分配
     * @param token 本机监控凭据，不记录
     */
    public RpcMonitorMain(final QuerySettings settings, final QueryService service, final int port, final String token) {
        this(port, token, checkedFactory(settings, service));
    }
    private static Supplier<AutoCloseable> checkedFactory(final QuerySettings settings, final QueryService service) {
        if (settings == null || settings.role().equals("provider") != (service != null)) {
            throw new IllegalArgumentException("invalid configuration");
        }
        return () -> new QueryRuntime(settings, service);
    }
    /** 包内测试可注入生命周期边界；业务入口始终使用真实查询。 */
    RpcMonitorMain(final int port, final String token, final Supplier<AutoCloseable> factory) {
        if (port < 0 || port > 65535 || token == null || !token.matches("[A-Za-z0-9_-]{32,128}") || factory == null) {
            throw new IllegalArgumentException("invalid configuration");
        }
        configureHttp();
        resources = new MonitoringExecutors();
        MonitorService created = null;
        try {
            created = new MonitorService(new JvmMetricSampler(), Duration.ofMillis(INTERVAL),
                    resources.scheduler(), resources.httpExecutor(), port, token);
            created.start();
            session = java.util.Objects.requireNonNull(factory.get(), "session");
            monitor = created;
        } catch (RuntimeException | Error failure) {
            if (created != null) {
                try { created.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            }
            try { resources.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
        closing = new group.zn.zero.runtime.bootstrap.CloseSequence(
                group.zn.zero.runtime.bootstrap.CloseSequence.repeatable(session),
                group.zn.zero.runtime.bootstrap.CloseSequence.once(monitor),
                group.zn.zero.runtime.bootstrap.CloseSequence.once(resources));
    }
    /** @return 本进程查询资源；关闭后不应再使用。 */
    public QueryRuntime rpc() { return (QueryRuntime) session; }
    /** @return 回环监听的实际端口。 */
    public int port() { return monitor.address().getPort(); }
    /** @return JVM 样本是否新鲜；不代表 Kafka 连接或业务就绪。 */
    public boolean ready() { return monitor.ready(); }
    /** 依次停止查询、监控与执行器；聚合关闭错误，重复调用安全。 */
    @Override public void close() { closing.close(); }
    /** provider port 或 caller port input-file；凭据通过环境变量提供。 */
    public static void main(final String[] args) {
        int result = execute(args);
        if (result != 0) { System.exit(result); }
    }
    static int execute(final String[] args) {
        try {
            if (args.length < 2 || args.length > 3 || (!args[0].equals("provider") && !args[0].equals("caller"))
                    || (args[0].equals("provider") ? args.length != 2 : args.length != 3)) {
                throw new IllegalArgumentException();
            }
            String config = System.getenv("ZERO_RPC_CONFIG_FILE");
            if (config == null) { throw new IllegalArgumentException(); }
            QuerySettings settings = QuerySettings.load(Path.of(config), args[0],
                    group.zn.zero.rpc.query.QueryRuntimeOptions.loadResource("/rpc-runtime.properties"));
            String input = args[0].equals("caller") ? readInput(Path.of(args[2])) : null;
            try (var app = new RpcMonitorMain(settings, args[0].equals("provider") ? new EchoQueryService() : null,
                    Integer.parseInt(args[1]), System.getenv("ZERO_MONITOR_BEARER_TOKEN"))) {
                Thread hook = Thread.ofPlatform().name("rpc-monitor-shutdown").unstarted(() -> {
                    try { app.close(); } catch (RuntimeException failure) { error("ZERO-RPC-TRANSPORT-UNAVAILABLE"); }
                });
                Runtime.getRuntime().addShutdownHook(hook);
                try {
                    System.out.println("MONITOR_LISTEN 127.0.0.1:" + app.port());
                    if (input == null) {
                        System.out.println("QUERY_REGISTERED");
                        System.in.read();
                    } else {
                        var response = group.zn.zero.rpc.query.QueryAwait.response(app.rpc().echo(input), settings.options());
                        System.out.println("QUERY_OK " + Base64.getEncoder().encodeToString(QueryText.encode(response.text())));
                    }
                    System.out.println("QUERY_PENDING " + app.rpc().snapshot().pendingSize());
                } finally {
                    try { Runtime.getRuntime().removeShutdownHook(hook); }
                    catch (IllegalStateException stopping) { app.close(); }
                }
            }
            System.out.println("QUERY_CLOSED");
            return 0;
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt(); error("ZERO-RPC-TRANSPORT-UNAVAILABLE");
        } catch (Exception failure) {
            error(failure instanceof ZeroException zero ? zero.errorCode().code() : RpcErrorCode.TRANSPORT_UNAVAILABLE.code());
        }
        return 1;
    }
    private static String readInput(final Path path) throws java.io.IOException {
        try (var input = Files.newInputStream(path)) { return QueryText.decode(input.readNBytes(QueryText.MAX_BYTES + 1)); }
    }
    private static void error(final String code) { System.err.println("RPC_MONITOR_FAILED " + code); }
    private static void configureHttp() {
        System.setProperty("jdk.httpserver.maxConnections", "32");
        System.setProperty("sun.net.httpserver.maxReqHeaders", "32");
        System.setProperty("sun.net.httpserver.maxReqTime", "5");
        System.setProperty("sun.net.httpserver.maxRspTime", "5");
        System.setProperty("sun.net.httpserver.idleInterval", "5");
        System.setProperty("sun.net.httpserver.clockTick", "1000");
        System.setProperty("sun.net.httpserver.timerMillis", "1000");
    }
}
'''
        .replaceAll('INTERVAL', schema.sampleIntervalMillis.toString());
