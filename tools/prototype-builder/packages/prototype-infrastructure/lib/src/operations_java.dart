import 'package:prototype_application/prototype_application.dart';

/// 同一 JVM 的组合根；启动失败会回滚已经取得的 monitor/GM 资源。
String localOperationsMainJava(LocalOperationsSchema schema,
    {bool configLive = false}) {
  final name = configLive ? 'ConfigOperationsMain' : 'LocalOperationsMain';
  return '''package group.zn.zero.prototype.ops;

import group.zn.zero.monitor.JvmMetricSampler;
import group.zn.zero.monitor.MonitorService;
import group.zn.zero.runtime.bootstrap.MonitoringExecutors;
import group.zn.zero.prototype.gm.GmComponent;
import java.time.Duration;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
${configLive ? '''import group.zn.zero.prototype.config.ConfigGmCapability;
import group.zn.zero.prototype.config.ConfigLiveService;
import group.zn.zero.prototype.config.ConfigView;
import group.zn.zero.prototype.config.GameConfig;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.nio.file.Path;
import java.util.concurrent.CompletableFuture;''' : ''}

/** 同一 JVM 的本机运维组合根；唯一拥有启动、回滚与关闭顺序。 @author zn */
public final class $name implements AutoCloseable {
${configLive ? '''    /** 配置独立受管域，关闭等待最多3秒。 */
    private final ZeroRuntimeExecutors configResources;
    /** 配置集合唯一 owner。 */
    private final ConfigLiveService config;
    /** 返回不可变当前视图；业务跨表读取应只捕获一次。 */
    public ConfigView configView() { return config.current(); }''' : ''}
    /** 监控受管执行域，组合根唯一拥有。 */
    private final MonitoringExecutors monitorResources;
    /** 监控采样与监听生命周期。 */
    private final MonitorService monitor;
    /** GM 业务和网络组件。 */
    private final GmComponent gm;
    /** 永久关闭状态；由组合根锁保护。 */
    private boolean closed;
    /** 关闭后保留实际绑定端口用于释放验证。 */
    private int boundMonitorPort;

    /** 预检凭据后构造组件；任何失败都释放已取得资源。 */
    public $name(int gmPort, int monitorPort, String gmOperator, String gmReviewer,
            String monitorToken${configLive ? ', Path configRoot' : ''}) {
        this(gmPort, monitorPort, gmOperator, gmReviewer, monitorToken, java.nio.file.Path.of("var", "gm-audit.jsonl")${configLive ? ', configRoot' : ''});
    }

    /** 包内验收路径注入；生产路径固定。 */
    $name(int gmPort, int monitorPort, String gmOperator, String gmReviewer,
            String monitorToken, java.nio.file.Path auditPath${configLive ? ', Path configRoot' : ''}) {
        requireToken(gmOperator); requireToken(gmReviewer); requireToken(monitorToken);
        if (gmOperator.equals(gmReviewer) || gmOperator.equals(monitorToken) || gmReviewer.equals(monitorToken)) {
            throw new IllegalArgumentException("credentials");
        }
        if (gmPort < 0 || gmPort > 65535 || monitorPort < 0 || monitorPort > 65535
                || gmPort != 0 && gmPort == monitorPort) throw new IllegalArgumentException("ports");
        MonitoringExecutors createdResources = new MonitoringExecutors();
        GmComponent createdGm = null;
        MonitorService createdMonitor = null;
${configLive ? '''        ZeroRuntimeExecutors createdConfigResources = null;''' : ''}
        try {
${configLive ? '''            createdConfigResources = ZeroRuntimeExecutors.remoteIo("config-live", Duration.ofSeconds(3));
            configResources = createdConfigResources;
            GameConfig initial = CompletableFuture.supplyAsync(() -> GameConfig.loadOnManagedIo(configRoot), configResources.remoteIoExecutor()).join();
            config = new ConfigLiveService(initial, configResources.remoteIoExecutor(), () -> GameConfig.loadOnManagedIo(configRoot), java.time.Clock.systemUTC());''' : ''}
            monitorResources = createdResources;
            createdMonitor = new MonitorService(new JvmMetricSampler(), Duration.ofMillis(${schema.sampleIntervalMillis}),
                    monitorResources.scheduler(), monitorResources.httpExecutor(), monitorPort, monitorToken);
            monitor = createdMonitor;
            createdGm = new GmComponent(gmPort, gmOperator, gmReviewer, auditPath${configLive ? ', new ConfigGmCapability(config)' : ''});
            gm = createdGm;
        } catch (RuntimeException | Error failure) {
            if (createdGm != null) try { createdGm.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            if (createdMonitor != null) try { createdMonitor.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            try { createdResources.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
${configLive ? '''            if (createdConfigResources != null) try { createdConfigResources.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }''' : ''}
            throw failure;
        }
    }

    /** 监控先启动并完成绑定，GM 失败时 close 回滚全部资源。 */
    public synchronized void start() {
        if (closed) throw new IllegalStateException("closed");
        try {
            monitor.start();
            boundMonitorPort = monitor.address().getPort();
            gm.start();
        } catch (RuntimeException | Error failure) {
            try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    /** 返回实际 GM 端口；线程安全，无状态修改。 */
    public int gmPort() { return gm.port(); }
    /** 返回已成功绑定的监控端口；关闭后保留，未绑定为0。 */
    public synchronized int monitorPort() { return boundMonitorPort; }
    /** 仅反映采样生命周期、新鲜度与探针，不表示业务准入。 */
    public boolean monitorReady() { return monitor.ready(); }

    /** 先关闭 GM 业务准入，再停止监控与共同资源；每一步失败仍继续清理。 */
    @Override public synchronized void close() {
        if (closed) return;
        closed = true;
        Throwable failure = null;
        try { gm.closeAdmission(); } catch (RuntimeException | Error cause) { failure = cause; }
        try { monitor.close(); } catch (RuntimeException | Error cause) { if (failure == null) failure = cause; else failure.addSuppressed(cause); }
        try { monitorResources.close(); } catch (RuntimeException | Error cause) { if (failure == null) failure = cause; else failure.addSuppressed(cause); }
        try { gm.close(); } catch (RuntimeException | Error cause) { if (failure == null) failure = cause; else failure.addSuppressed(cause); }
${configLive ? '''        try { configResources.close(); } catch (RuntimeException | Error cause) { if (failure == null) failure = cause; else failure.addSuppressed(cause); }''' : ''}
        if (failure instanceof Error fatal) throw fatal;
        if (failure instanceof RuntimeException cause) throw cause;
    }

    /** 唯一进程入口；参数仅为0–3600运行秒数，凭据仅从环境读取。 */
    public static void main(String[] args) {
        try {
            if (args.length > ${configLive ? 2 : 1}) throw new IllegalArgumentException("arguments");
            int seconds = ${configLive ? 'args.length == 2 ? Integer.parseInt(args[1]) : 0' : 'args.length == 1 ? Integer.parseInt(args[0]) : 0'};
            if (seconds < 0 || seconds > 3600) throw new IllegalArgumentException("seconds");
            configureHttp();
            try (var app = new $name(${schema.gmHttpPort}, ${schema.monitorHttpPort}, System.getenv("ZERO_GM_OPERATOR_TOKEN"),
                    System.getenv("ZERO_GM_REVIEWER_TOKEN"), System.getenv("ZERO_MONITOR_BEARER_TOKEN")${configLive ? ', Path.of(args.length == 0 ? "config" : args[0])' : ''})) {
                CountDownLatch stopped = new CountDownLatch(1);
                Thread hook = Thread.ofPlatform().name("zero-ops-shutdown").unstarted(() -> {
                    try { app.close(); } catch (RuntimeException failure) { System.err.println("OPS_ERROR ZERO-OPS-CLOSE-FAILED"); }
                    finally { stopped.countDown(); }
                });
                Runtime.getRuntime().addShutdownHook(hook);
                try {
                app.start();
                System.out.println("OPS_LISTEN gm=127.0.0.1:" + app.gmPort() + " monitor=127.0.0.1:" + app.monitorPort());
                if (seconds == 0) stopped.await(); else stopped.await(seconds, TimeUnit.SECONDS);
                } finally {
                try { Runtime.getRuntime().removeShutdownHook(hook); }
                catch (IllegalStateException stopping) { app.close(); }
                }
            }
        } catch (InterruptedException failure) { Thread.currentThread().interrupt(); System.err.println("OPS_ERROR ZERO-OPS-CLOSE-FAILED"); System.exit(1);
        } catch (RuntimeException | Error failure) { System.err.println("OPS_ERROR ZERO-OPS-START-OR-RUN-FAILED"); System.exit(1); }
    }

    private static void requireToken(String value) { if (value == null || !value.matches("[A-Za-z0-9_-]{32,128}")) throw new IllegalArgumentException("credentials"); }
    private static void configureHttp() { System.setProperty("jdk.httpserver.maxConnections", "32"); System.setProperty("sun.net.httpserver.maxReqHeaders", "32"); System.setProperty("sun.net.httpserver.maxReqTime", "5"); System.setProperty("sun.net.httpserver.maxRspTime", "5"); System.setProperty("sun.net.httpserver.idleInterval", "5"); System.setProperty("sun.net.httpserver.clockTick", "1000"); System.setProperty("sun.net.httpserver.timerMillis", "1000"); }
}
''';
}
