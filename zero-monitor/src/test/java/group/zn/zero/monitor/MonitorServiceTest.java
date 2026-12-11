package group.zn.zero.monitor;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.time.Instant;
import java.util.EnumMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.ScheduledThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;

/** 真实HTTP及可控单调时钟验证生命周期、过期、恢复和迟到发布。 @author zn */
class MonitorServiceTest {
    /** 仅测试合成token，不是用户凭据。 */
    private static final String TOKEN = "synthetic-test-token-00000000000000";

    @Test
    void additionalFailureRetainsJvmAuthenticationAndReadiness() throws Exception {
        try (var timer = new ManualTimer(); var http = Executors.newFixedThreadPool(2);
                var client = HttpClient.newHttpClient()) {
            AtomicLong calls = new AtomicLong();
            var definition = new MetricDefinition("extra_count", "Extra count", "count", List.of());
            try (var service = new MonitorService(() -> frame(false), Duration.ofSeconds(1), timer, http,
                    0, TOKEN, System::nanoTime, List.of(definition), () -> {
                        if (calls.getAndIncrement() == 0) throw new IllegalStateException("secret-canary");
                        return List.of(new MetricSample("extra_count", 2, Map.of(), Instant.now()));
                    })) {
                service.start();
                timer.tick.run();
                assertEquals(401, send(client, service, "/metrics", "GET", null).statusCode());
                assertEquals(0, calls.get());
                String failed = get(client, service, "/metrics").body();
                assertTrue(failed.contains("zero_jvm_loaded_class_count 7.0"));
                assertTrue(failed.contains("zero_monitor_additional_metrics_up 0.0"));
                assertFalse(failed.contains("secret-canary"));
                assertEquals(200, get(client, service, "/ready").statusCode());
                String recovered = get(client, service, "/metrics").body();
                assertTrue(recovered.contains("extra_count 2.0"));
                assertTrue(recovered.contains("zero_monitor_additional_metrics_up 1.0"));
                assertTrue(recovered.contains("zero_monitor_additional_metrics_failures_total 1.0"));
            }
        }
    }

    @Test
    void freshnessFailureAndRecoveryThroughRealHttp() throws Exception {
        try (var timer = new ManualTimer(); var http = Executors.newFixedThreadPool(2);
                var client = HttpClient.newHttpClient()) {
            AtomicLong nanos = new AtomicLong();
            AtomicReference<MonitorSnapshot> result = new AtomicReference<>(frame(false));
            try (var service = new MonitorService(result::get, Duration.ofSeconds(1), timer, http, 0, TOKEN, nanos::get)) {
                assertTrue(service.snapshot().isEmpty());
                service.start();
                assertEquals(503, get(client, service, "/ready").statusCode());
                assertEquals(200, get(client, service, "/health").statusCode());
                timer.tick.run();
                assertTrue(service.ready());
                String fresh = get(client, service, "/metrics").body();
                assertTrue(fresh.contains("zero_jvm_loaded_class_count 7.0\n"));
                assertFalse(fresh.contains("7.0 0\n"));
                nanos.set(3_000_000_001L);
                assertFalse(service.ready());
                String stale = get(client, service, "/metrics").body();
                assertFalse(stale.contains("zero_jvm_loaded_class_count 7.0"));
                assertTrue(stale.contains("zero_monitor_ready 0.0"));
                result.set(frame(true));
                timer.tick.run();
                assertEquals(503, get(client, service, "/ready").statusCode());
                assertTrue(get(client, service, "/metrics").body().contains("zero_monitor_sampling_failures_total 1.0"));
                result.set(frame(false));
                timer.tick.run();
                assertEquals(200, get(client, service, "/ready").statusCode());
            }
            assertFalse(timer.isShutdown());
            assertFalse(http.isShutdown());
        }
    }

    @Test
    void strictPermissionsRoutingAndConcurrentScrapes() throws Exception {
        try (var timer = new ManualTimer(); var http = Executors.newFixedThreadPool(2);
                var client = HttpClient.newHttpClient();
                var service = new MonitorService(() -> frame(false), Duration.ofSeconds(1), timer, http, 0, TOKEN, System::nanoTime)) {
            service.start();
            timer.tick.run();
            for (String path : List.of("/metrics", "/health", "/ready")) {
                assertEquals(401, send(client, service, path, "GET", null).statusCode());
                assertEquals(401, send(client, service, path, "GET", "wrong").statusCode());
                assertEquals(405, send(client, service, path, "POST", TOKEN).statusCode());
                assertEquals(400, get(client, service, path + "?x=1").statusCode());
            }
            assertEquals(404, get(client, service, "/metrics-extra").statusCode());
            assertEquals(404, get(client, service, "/%6detrics").statusCode());
            var duplicate = HttpRequest.newBuilder(uri(service, "/metrics"))
                    .header("Authorization", "Bearer " + TOKEN).header("Authorization", "Bearer " + TOKEN).build();
            assertEquals(401, client.send(duplicate, HttpResponse.BodyHandlers.ofString()).statusCode());
            var requests = java.util.stream.IntStream.range(0, 8).mapToObj(i -> client.sendAsync(
                    HttpRequest.newBuilder(uri(service, "/metrics")).header("Authorization", "Bearer " + TOKEN).build(),
                    HttpResponse.BodyHandlers.ofString())).toList();
            for (var request : requests) {
                var response = request.get(5, TimeUnit.SECONDS);
                assertEquals(200, response.statusCode());
                assertEquals("no-store", response.headers().firstValue("Cache-Control").orElseThrow());
            }
        }
    }

    @Test
    void closePreventsLatePublicationAndRestart() throws Exception {
        CountDownLatch entered = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        try (var timer = new ManualTimer(); var http = Executors.newFixedThreadPool(2)) {
            var service = new MonitorService(() -> {
                entered.countDown();
                try { assertTrue(release.await(5, TimeUnit.SECONDS)); }
                catch (InterruptedException failure) { throw new IllegalStateException(failure); }
                return frame(false);
            }, Duration.ofSeconds(1), timer, http, 0, TOKEN, System::nanoTime);
            service.start();
            Thread sampling = Thread.ofPlatform().start(timer.tick);
            try {
                assertTrue(entered.await(2, TimeUnit.SECONDS));
                service.close();
                assertFalse(service.ready());
                release.countDown();
                sampling.join(2000);
                assertFalse(sampling.isAlive());
                assertTrue(service.snapshot().isEmpty());
                assertThrows(ZeroException.class, service::start);
                service.close();
            } finally { release.countDown(); service.close(); sampling.join(2000); }
        }
    }

    @Test
    void rejectedSchedulingClosesBoundEndpointAndUnexpectedFailureRecovers() throws Exception {
        try (var timer = new ManualTimer(); var http = Executors.newFixedThreadPool(2)) {
            timer.shutdown();
            try (var service = new MonitorService(() -> frame(false), Duration.ofSeconds(1), timer, http, 0, TOKEN, System::nanoTime)) {
                assertEquals("ZERO-MONITOR-SCHEDULING-FAILED", assertThrows(ZeroException.class, service::start).code());
                assertFalse(service.ready());
                assertThrows(ZeroException.class, service::start);
            }
        }
        try (var timer = new ManualTimer(); var http = Executors.newFixedThreadPool(2)) {
            AtomicLong calls = new AtomicLong();
            try (var service = new MonitorService(() -> {
                if (calls.getAndIncrement() == 0) { throw new IllegalStateException("sensitive canary"); }
                return frame(false);
            }, Duration.ofSeconds(1), timer, http, 0, TOKEN, System::nanoTime)) {
                service.start();
                timer.tick.run();
                assertFalse(service.ready());
                assertTrue(service.snapshot().orElseThrow().failed());
                timer.tick.run();
                assertTrue(service.ready());
            }
        }
    }

    private static MonitorSnapshot frame(final boolean failed) {
        var states = new EnumMap<MonitorSnapshot.Probe, MonitorSnapshot.ProbeStatus>(MonitorSnapshot.Probe.class);
        for (var p : MonitorSnapshot.Probe.values()) { states.put(p, MonitorSnapshot.ProbeStatus.SUCCESS); }
        if (failed) { states.put(MonitorSnapshot.Probe.MEMORY, MonitorSnapshot.ProbeStatus.FAILED); }
        return new MonitorSnapshot(Instant.EPOCH,
                failed ? List.of() : List.of(new MetricSample("zero_jvm_loaded_class_count", 7, Map.of(), Instant.EPOCH)), states);
    }

    private static URI uri(final MonitorService service, final String path) {
        return URI.create("http://127.0.0.1:" + service.address().getPort() + path);
    }

    private static HttpResponse<String> get(final HttpClient client, final MonitorService service,
            final String path) throws Exception { return send(client, service, path, "GET", TOKEN); }

    private static HttpResponse<String> send(final HttpClient client, final MonitorService service,
            final String path, final String method, final String token) throws Exception {
        var builder = HttpRequest.newBuilder(uri(service, path)).timeout(Duration.ofSeconds(3));
        if (token != null) { builder.header("Authorization", "Bearer " + token); }
        return client.send(builder.method(method, HttpRequest.BodyPublishers.noBody()).build(), HttpResponse.BodyHandlers.ofString());
    }

    /** 不执行实际timer的测试调度器；保留真实取消/拒绝语义。 */
    private static final class ManualTimer extends ScheduledThreadPoolExecutor {
        /** 测试显式驱动的唯一周期任务。 */
        private Runnable tick;
        ManualTimer() { super(1); }
        @Override
        public ScheduledFuture<?> scheduleWithFixedDelay(final Runnable command, final long initialDelay,
                final long delay, final TimeUnit unit) {
            tick = command;
            return super.scheduleWithFixedDelay(() -> { }, 1, 1, TimeUnit.DAYS);
        }
    }
}
