import 'package:prototype_application/prototype_application.dart';

/// 唯一组合根：CSV 完成后才取得监控资源，失败自动回滚。
String configMonitorMain(MonitorSchema s) =>
    r'''package group.zn.zero.prototype.config;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.monitor.JvmMetricSampler;
import group.zn.zero.monitor.MonitorService;
import group.zn.zero.runtime.bootstrap.MonitoringExecutors;
import java.nio.file.Path;
import java.time.Duration;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/** 启动配置和监控的资源 owner；实例不可重新启动。 @author zn */
public final class ConfigMonitorMain implements AutoCloseable {
    /** 启动时完整校验的只读集合。 */
    private final GameConfig config;
    /** 自有资源，只在配置成功后创建。 */
    private final MonitoringExecutors resources;
    /** 自有采样和认证HTTP。 */
    private final MonitorService monitor;
    /** 关闭状态，受实例锁保护。 */
    private boolean closed;
    /** 进程退出闸门。 */
    private final CountDownLatch stop = new CountDownLatch(1);

    /** 校验参数并同步加载配置；不开放端口。配置或初始化失败不泄漏资源。
     * @param root 加载期间静止的本地配置目录
     * @param port 回环端口，0由系统分配
     * @param token 32–128位URL-safe ASCII认证凭据；不记录
     */
    public ConfigMonitorMain(final Path root, final int port, final String token) {
        if (root == null || port < 0 || port > 65535 || token == null
                || !token.matches("[A-Za-z0-9_-]{32,128}")) { throw new IllegalArgumentException(); }
        config = GameConfig.load(root);
        configureHttp();
        resources = new MonitoringExecutors();
        try {
            monitor = new MonitorService(new JvmMetricSampler(), Duration.ofMillis(INTERVAL),
                    resources.scheduler(), resources.httpExecutor(), port, token);
        } catch (RuntimeException failure) {
            try { resources.close(); } catch (RuntimeException cause) { failure.addSuppressed(cause); }
            throw failure;
        }
    }
    /** 开放监控；绑定失败永久关闭所有已取得资源。与close串行化。 */
    public synchronized void start() {
        if (closed) { throw new IllegalStateException("closed"); }
        try { monitor.start(); }
        catch (RuntimeException failure) {
            try { close(); } catch (RuntimeException cause) { failure.addSuppressed(cause); }
            throw failure;
        }
    }
    /** 完整且不可变的启动集合；跨线程安全读取，无IO、无热发布。 */
    public GameConfig config() { return config; }
    /** 实际监听端口；仅start成功后调用。 */
    public int port() { return monitor.address().getPort(); }
    /** CSV已加载且JVM样本新鲜；不表示用户业务或外部依赖就绪。 */
    public boolean ready() { return monitor.ready(); }
    /** 永久not-ready，然后累计3秒释放执行器；幂等且线程安全，聚合关闭错误。 */
    @Override public synchronized void close() {
        if (closed) { return; }
        closed = true;
        RuntimeException failure = null;
        try { monitor.close(); } catch (RuntimeException cause) { failure = cause; }
        try { resources.close(); } catch (RuntimeException cause) {
            if (failure == null) { failure = cause; } else { failure.addSuppressed(cause); }
        } finally { stop.countDown(); }
        if (failure != null) { throw failure; }
    }
    /** 参数 configRoot port [runSeconds]；0秒持续运行，Ctrl+C释放所有资源。 */
    public static void main(final String[] args) {
        int result = execute(args);
        if (result != 0) { System.exit(result); }
    }
    private static int execute(final String[] args) {
        try {
            if (args.length < 2 || args.length > 3) { throw new IllegalArgumentException(); }
            int seconds = args.length == 3 ? Integer.parseInt(args[2]) : 0;
            if (seconds < 0 || seconds > 3600) { throw new IllegalArgumentException(); }
            try (var app = new ConfigMonitorMain(Path.of(args[0]), Integer.parseInt(args[1]),
                    System.getenv("ZERO_MONITOR_BEARER_TOKEN"))) {
                Thread hook = Thread.ofPlatform().name("config-monitor-shutdown").unstarted(() -> {
                    try { app.close(); } catch (RuntimeException failure) { error("ZERO-MONITOR-CLOSE-FAILED"); }
                });
                Runtime.getRuntime().addShutdownHook(hook);
                try {
                    app.start();
                    System.out.println("CONFIG_OK tables=" + app.config().tables().size());
                    System.out.println("MONITOR_LISTEN 127.0.0.1:" + app.port());
                    if (seconds == 0) { app.stop.await(); }
                    else { app.stop.await(seconds, TimeUnit.SECONDS); }
                } finally {
                    try { Runtime.getRuntime().removeShutdownHook(hook); }
                    catch (IllegalStateException stopping) { app.stop.await(); }
                }
            }
            return 0;
        } catch (IllegalArgumentException failure) { error("ZERO-MONITOR-CONFIG-INVALID");
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt(); error("ZERO-MONITOR-CLOSE-FAILED");
        } catch (ZeroException failure) { error(failure.code());
        } catch (RuntimeException failure) { error("ZERO-MONITOR-START-FAILED"); }
        return 1;
    }
    private static void error(final String code) { System.err.println("CONFIG_MONITOR_ERROR " + code); }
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
        .replaceAll('INTERVAL', s.sampleIntervalMillis.toString());
