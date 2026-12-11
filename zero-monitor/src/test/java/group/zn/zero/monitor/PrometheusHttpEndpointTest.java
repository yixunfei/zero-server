package group.zn.zero.monitor;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Focused contract tests for the embedded endpoint. */
class PrometheusHttpEndpointTest {
    /** 测试显式管理请求执行器。 */
    private final java.util.concurrent.ExecutorService executor =
            java.util.concurrent.Executors.newVirtualThreadPerTaskExecutor();

    /** 测试完成后释放执行器。 */
    @org.junit.jupiter.api.AfterEach
    void closeExecutor() {
        executor.shutdownNow();
    }

    /** JDK HTTP 停止不得吞掉调用方已有中断，后续资源关闭仍需观察它。 */
    @Test
    void stopPreservesCallerInterruptAndReleasesPort() throws Exception {
        try (var endpoint = new PrometheusHttpEndpoint(new InetSocketAddress("127.0.0.1", 0),
                new InMemoryMetricRegistry(), executor)) {
            endpoint.start();
            int port = endpoint.address().getPort();
            Thread.currentThread().interrupt();
            try {
                endpoint.stop();
                assertTrue(Thread.currentThread().isInterrupted());
                endpoint.stop();
                assertTrue(Thread.currentThread().isInterrupted());
            } finally { Thread.interrupted(); }
            assertFalse(endpoint.isRunning());
            try (var probe = new java.net.ServerSocket()) {
                probe.bind(new InetSocketAddress("127.0.0.1", port));
                assertTrue(probe.isBound());
            }
        }
    }

    /** 非回环需要 token，两个端点对缺失/错误 token 均返回 401。 */
    @Test
    void protectsBothEndpointsAndRejectsUnsafeBind() throws Exception {
        assertThrows(IllegalArgumentException.class, () -> new PrometheusHttpEndpoint(
                new InetSocketAddress("0.0.0.0", 0), new InMemoryMetricRegistry(), executor));
        try (var endpoint = new PrometheusHttpEndpoint(new InetSocketAddress("127.0.0.1", 0),
                new InMemoryMetricRegistry(), executor, "test-token"); var client = HttpClient.newHttpClient()) {
            endpoint.start();
            for (String path : List.of("/metrics", "/health")) {
                URI uri = URI.create("http://127.0.0.1:" + endpoint.address().getPort() + path);
                assertEquals(401, client.send(HttpRequest.newBuilder(uri).GET().build(),
                        HttpResponse.BodyHandlers.ofString()).statusCode());
                assertEquals(401, client.send(HttpRequest.newBuilder(uri).header("Authorization", "Bearer wrong")
                        .GET().build(), HttpResponse.BodyHandlers.ofString()).statusCode());
                assertEquals(200, client.send(HttpRequest.newBuilder(uri).header("Authorization", "Bearer test-token")
                        .GET().build(), HttpResponse.BodyHandlers.ofString()).statusCode());
            }
        }
    }

    /** 阻塞中的抓取不占 acceptor，健康检查可同时完成。 */
    @Test
    void slowScrapeDoesNotBlockHealth() throws Exception {
        var entered = new java.util.concurrent.CountDownLatch(1);
        var release = new java.util.concurrent.CountDownLatch(1);
        MetricRegistry registry = (MetricRegistry) java.lang.reflect.Proxy.newProxyInstance(
                MetricRegistry.class.getClassLoader(), new Class<?>[] {MetricRegistry.class}, (proxy, method, args) -> {
                    if (method.getName().equals("definitions")) {
                        entered.countDown();
                        if (!release.await(3, java.util.concurrent.TimeUnit.SECONDS)) throw new IllegalStateException("timeout");
                    }
                    return List.of();
                });
        try (var endpoint = new PrometheusHttpEndpoint(new InetSocketAddress("127.0.0.1", 0), registry, executor);
                var client = HttpClient.newHttpClient()) {
            endpoint.start();
            String base = "http://127.0.0.1:" + endpoint.address().getPort();
            var scrape = client.sendAsync(HttpRequest.newBuilder(URI.create(base + "/metrics")).GET().build(),
                    HttpResponse.BodyHandlers.ofString());
            try {
                assertTrue(entered.await(2, java.util.concurrent.TimeUnit.SECONDS));
                var health = client.sendAsync(HttpRequest.newBuilder(URI.create(base + "/health")).GET().build(),
                        HttpResponse.BodyHandlers.ofString());
                assertEquals(200, health.get(2, java.util.concurrent.TimeUnit.SECONDS).statusCode());
                assertFalse(scrape.isDone());
            } finally {
                release.countDown();
            }
            assertEquals(200, scrape.get(2, java.util.concurrent.TimeUnit.SECONDS).statusCode());
        }
    }

    @Test
    void lifecycleAndResponsesShouldBeDeterministic() throws Exception {
        InMemoryMetricRegistry registry = new InMemoryMetricRegistry();
        registry.register(new MetricDefinition("zero_requests_total", "requests", "count", List.of("result"), group.zn.zero.monitor.MetricType.COUNTER));
        registry.record(new MetricSample("zero_requests_total", 2D, Map.of("result", "ok"), Instant.parse("2026-08-04T00:00:00Z")));
        registry.record(new MetricSample("zero_requests_total", 3D, Map.of("result", "ok"), Instant.parse("2026-08-04T00:00:01Z")));
        PrometheusHttpEndpoint endpoint = new PrometheusHttpEndpoint(new InetSocketAddress("127.0.0.1", 0), registry, executor);

        assertFalse(endpoint.isRunning());
        endpoint.start();
        assertTrue(endpoint.isRunning());
        int port = endpoint.address().getPort();
        HttpClient client = HttpClient.newHttpClient();
        HttpResponse<String> metrics = client.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/metrics")).GET().build(), HttpResponse.BodyHandlers.ofString());
        HttpResponse<String> health = client.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/health")).GET().build(), HttpResponse.BodyHandlers.ofString());

        assertEquals(200, metrics.statusCode());
        assertEquals("text/plain; version=0.0.4; charset=utf-8", metrics.headers().firstValue("Content-Type").orElseThrow());
        assertTrue(metrics.body().contains("# TYPE zero_requests_total counter\n"));
        assertEquals(1, metrics.body().lines().filter(line -> line.startsWith("zero_requests_total{")).count());
        assertTrue(metrics.body().contains("zero_requests_total{result=\"ok\"} 3.0 1785801601000\n"));
        assertEquals(200, health.statusCode());
        assertEquals("ok\n", health.body());
        endpoint.start();
        endpoint.stop();
        endpoint.stop();
        assertFalse(endpoint.isRunning());
        assertThrows(IOException.class, () -> client.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/health")).GET().build(), HttpResponse.BodyHandlers.ofString()));
    }

    @Test
    void occupiedPortShouldFailAndClosingShouldReleaseIt() throws Exception {
        try (java.net.ServerSocket socket = new java.net.ServerSocket(0, 1, java.net.InetAddress.getByName("127.0.0.1"))) {
            int port = socket.getLocalPort();
            PrometheusHttpEndpoint endpoint = new PrometheusHttpEndpoint(new InetSocketAddress("127.0.0.1", port), new InMemoryMetricRegistry(), executor);
            assertThrows(IOException.class, endpoint::start);
            assertFalse(endpoint.isRunning());
        }

        try (PrometheusHttpEndpoint endpoint = new PrometheusHttpEndpoint(new InetSocketAddress("127.0.0.1", 0), new InMemoryMetricRegistry(), executor)) {
            endpoint.start();
            int port = endpoint.address().getPort();
            endpoint.close();
            assertFalse(endpoint.isRunning());
            try (java.net.ServerSocket rebound = new java.net.ServerSocket(port, 1, java.net.InetAddress.getByName("127.0.0.1"))) {
                assertEquals(port, rebound.getLocalPort());
            }
        }
    }

    /** 就绪状态随业务快照变化，存活独立；鉴权、路由和失败关闭保持有效。 */
    @Test
    void readinessTracksBusinessAndFailsClosed() throws Exception {
        var ready = new java.util.concurrent.atomic.AtomicBoolean();
        var broken = new java.util.concurrent.atomic.AtomicBoolean();
        try (var endpoint = new PrometheusHttpEndpoint(new InetSocketAddress("127.0.0.1", 0),
                new InMemoryMetricRegistry(), executor, "test-token", () -> {
                    if (broken.get()) throw new IllegalStateException("private dependency information");
                    return ready.get();
                }); var client = HttpClient.newHttpClient()) {
            endpoint.start();
            String base = "http://127.0.0.1:" + endpoint.address().getPort();
            var uri = URI.create(base + "/ready");
            assertEquals(401, client.send(HttpRequest.newBuilder(uri).GET().build(),
                    HttpResponse.BodyHandlers.ofString()).statusCode());
            var request = HttpRequest.newBuilder(uri).header("Authorization", "Bearer test-token").GET().build();
            assertEquals(503, client.send(request, HttpResponse.BodyHandlers.ofString()).statusCode());
            ready.set(true);
            assertEquals(200, client.send(request, HttpResponse.BodyHandlers.ofString()).statusCode());
            ready.set(false);
            assertEquals(503, client.send(request, HttpResponse.BodyHandlers.ofString()).statusCode());
            assertEquals(200, client.send(HttpRequest.newBuilder(URI.create(base + "/health"))
                    .header("Authorization", "Bearer test-token").GET().build(), HttpResponse.BodyHandlers.ofString()).statusCode());
            broken.set(true);
            var failed = client.send(request, HttpResponse.BodyHandlers.ofString());
            assertEquals(503, failed.statusCode());
            assertFalse(failed.body().contains("private"));
            for (String path : List.of("/ready/extra", "/readyness")) {
                assertEquals(404, client.send(HttpRequest.newBuilder(URI.create(base + path))
                        .header("Authorization", "Bearer test-token").GET().build(), HttpResponse.BodyHandlers.ofString()).statusCode());
            }
            assertEquals(405, client.send(HttpRequest.newBuilder(uri).header("Authorization", "Bearer test-token")
                    .POST(HttpRequest.BodyPublishers.noBody()).build(), HttpResponse.BodyHandlers.ofString()).statusCode());
        }
        try (var endpoint = new PrometheusHttpEndpoint(new InetSocketAddress("127.0.0.1", 0),
                new InMemoryMetricRegistry(), executor); var client = HttpClient.newHttpClient()) {
            endpoint.start();
            assertEquals(503, client.send(HttpRequest.newBuilder(URI.create(
                    "http://127.0.0.1:" + endpoint.address().getPort() + "/ready")).GET().build(),
                    HttpResponse.BodyHandlers.ofString()).statusCode());
        }
    }
}
