import 'package:prototype_application/prototype_application.dart';

/// 独立组合根；环境凭据仅在运行时读取，所有出口都关闭自有资源。
String monitorMain(MonitorSchema s) =>
    '''package group.zn.zero.prototype.monitor;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.monitor.JvmMetricSampler;
import group.zn.zero.monitor.MonitorService;
import group.zn.zero.runtime.bootstrap.MonitoringExecutors;
import java.time.Duration;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** 独立 JVM 监控组合根；不自动启用旧 runtime provider。 @author zn */
public final class MonitorMain implements AutoCloseable {
    /** 本组合根拥有的执行器。 */
    private final MonitoringExecutors resources = new MonitoringExecutors();
    /** 本组合根拥有的监控生命周期。 */
    private final MonitorService service;
    /** 同步信号关闭与正常退出；关闭资源仅执行一次。 */
    private final AtomicBoolean closed = new AtomicBoolean();
    /** 正常/信号退出的等待闸门。 */
    private final CountDownLatch stop = new CountDownLatch(1);

    private MonitorMain(final int port, final String token) {
        service = new MonitorService(new JvmMetricSampler(), Duration.ofMillis(${s.sampleIntervalMillis}),
                resources.scheduler(), resources.httpExecutor(), port, token);
    }

    /** 运行 port [runSeconds]；0秒持续运行，测试可设置有界运行。线程仅由组合根持有。 */
    public static void main(final String[] args) {
        int result = execute(args);
        if (result != 0) { System.exit(result); }
    }

    private static int execute(final String[] args) {
        try {
            if (args.length < 1 || args.length > 2) { throw new IllegalArgumentException(); }
            int port = Integer.parseInt(args[0]);
            int seconds = args.length == 2 ? Integer.parseInt(args[1]) : 0;
            String token = System.getenv("ZERO_MONITOR_BEARER_TOKEN");
            if (port < 0 || port > 65535 || seconds < 0 || seconds > 3600 || token == null
                    || !token.matches("[A-Za-z0-9_-]{32,128}")) { throw new IllegalArgumentException(); }
            configureHttp();
            return run(port, seconds, token);
        } catch (IllegalArgumentException failure) {
            error("ZERO-MONITOR-CONFIG-INVALID");
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt();
            error("ZERO-MONITOR-CLOSE-FAILED");
        } catch (ZeroException failure) {
            error(failure.code().startsWith("ZERO-MONITOR-") ? failure.code() : "ZERO-MONITOR-CLOSE-FAILED");
        } catch (RuntimeException failure) {
            error("ZERO-MONITOR-START-FAILED");
        }
        return 1;
    }

    private static int run(final int port, final int seconds, final String token) throws InterruptedException {
        try (var app = new MonitorMain(port, token)) {
            Thread hook = Thread.ofPlatform().name("zero-monitor-shutdown").unstarted(() -> {
                try { app.close(); }
                catch (RuntimeException failure) { error("ZERO-MONITOR-CLOSE-FAILED"); }
                finally { app.stop.countDown(); }
            });
            Runtime.getRuntime().addShutdownHook(hook);
            try {
                app.service.start();
                System.out.println("MONITOR_LISTEN 127.0.0.1:" + app.service.address().getPort());
                if (seconds == 0) { app.stop.await(); }
                else { app.stop.await(seconds, TimeUnit.SECONDS); }
            } finally {
                try { Runtime.getRuntime().removeShutdownHook(hook); }
                catch (IllegalStateException stopping) { app.stop.await(); }
            }
        }
        return 0;
    }

    private static void configureHttp() {
        System.setProperty("jdk.httpserver.maxConnections", "32");
        System.setProperty("sun.net.httpserver.maxReqHeaders", "32");
        System.setProperty("sun.net.httpserver.maxReqTime", "5");
        System.setProperty("sun.net.httpserver.maxRspTime", "5");
        System.setProperty("sun.net.httpserver.idleInterval", "5");
        System.setProperty("sun.net.httpserver.clockTick", "1000");
        System.setProperty("sun.net.httpserver.timerMillis", "1000");
    }

    private static void error(final String code) { System.err.println("MONITOR_ERROR " + code); }

    /** 永久关闭service，再累计3秒await自有执行器；线程安全、幂等，失败向上抛出。 */
    @Override
    public synchronized void close() {
        if (!closed.compareAndSet(false, true)) { return; }
        RuntimeException failure = null;
        try { service.close(); } catch (RuntimeException cause) { failure = cause; }
        try { resources.close(); }
        catch (RuntimeException cause) {
            if (failure == null) { failure = cause; } else { failure.addSuppressed(cause); }
        }
        if (failure != null) { throw failure; }
    }
}
''';

/// 生成工程运行实际资源和实际 HTTP，不依赖仓库测试制品。
const monitorContractTest = '''package group.zn.zero.prototype.monitor;

import group.zn.zero.monitor.JvmMetricSampler;
import group.zn.zero.monitor.MonitorService;
import group.zn.zero.runtime.bootstrap.MonitoringExecutors;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertFalse;

/** 独立工程真实采样、认证、关闭与端口复用验收。 @author zn */
class MonitorContractTest {
    /** 仅测试合成凭据；不是使用者运行凭据。 */
    private static final String TOKEN = "synthetic-generated-test-0000000000";
    @Test void lifecycleAndPortReuse() throws Exception {
        int port;
        try (var pools = new MonitoringExecutors(); var client = HttpClient.newHttpClient();
                var service = new MonitorService(new JvmMetricSampler(), Duration.ofSeconds(1),
                    pools.scheduler(), pools.httpExecutor(), 0, TOKEN)) {
            service.start();
            port = service.address().getPort();
            long deadline = System.nanoTime() + Duration.ofSeconds(5).toNanos();
            while (!service.ready() && System.nanoTime() < deadline) { Thread.sleep(10); }
            assertTrue(service.ready());
            var uri = URI.create("http://127.0.0.1:" + port + "/metrics");
            assertEquals(401, client.send(HttpRequest.newBuilder(uri).build(), HttpResponse.BodyHandlers.ofString()).statusCode());
            var response = client.send(HttpRequest.newBuilder(uri).header("Authorization", "Bearer " + TOKEN).build(),
                HttpResponse.BodyHandlers.ofString());
            assertEquals(200, response.statusCode());
            assertTrue(response.body().contains("zero_monitor_ready 1.0"));
            assertTrue(response.body().contains("zero_jvm_memory_used_bytes{area=\\"heap\\"}"));
            assertFalse(response.body().contains(TOKEN));
            assertTrue(response.body().lines().filter(l -> !l.startsWith("#") && !l.isBlank()).count() <= 17);
        }
        try (var pools = new MonitoringExecutors();
                var service = new MonitorService(new JvmMetricSampler(), Duration.ofSeconds(1),
                    pools.scheduler(), pools.httpExecutor(), port, TOKEN)) { service.start(); }
    }
}
''';
