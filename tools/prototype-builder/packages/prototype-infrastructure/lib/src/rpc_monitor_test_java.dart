/// 不依赖 Kafka 的生命周期与真实回环监控边界测试。
const rpcMonitorTest = r'''package group.zn.zero.prototype;

import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 真实监控监听及可控查询资源验证组合根。 @author zn */
class RpcMonitorContractTest {
    private static final String TOKEN = "01234567890123456789012345678901";
    @Test void monitorAndClose() throws Exception {
        var closes = new AtomicInteger();
        var app = new RpcMonitorMain(0, TOKEN, () -> () -> closes.incrementAndGet());
        int port = app.port();
        var client = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(2)).build();
        var uri = URI.create("http://127.0.0.1:" + port + "/metrics");
        var denied = HttpRequest.newBuilder(uri).timeout(Duration.ofSeconds(2)).GET().build();
        assertEquals(401, client.send(denied, HttpResponse.BodyHandlers.discarding()).statusCode());
        var allowed = HttpRequest.newBuilder(uri).timeout(Duration.ofSeconds(2))
                .header("Authorization", "Bearer " + TOKEN).GET().build();
        assertEquals(200, client.send(allowed, HttpResponse.BodyHandlers.discarding()).statusCode());
        for (int i = 0; i < 30 && !app.ready(); i++) { Thread.sleep(100); }
        assertTrue(app.ready());
        app.close();
        app.close();
        assertEquals(2, closes.get());
        try (var socket = new ServerSocket()) { socket.bind(new InetSocketAddress("127.0.0.1", port)); }
    }
    @Test void lateTraceCompletionClosesExporterThroughMonitorOwner() throws Exception {
        var exported = new AtomicInteger(); var closed = new AtomicInteger();
        var actual = new java.util.concurrent.CompletableFuture<Void>();
        var exporter = new group.zn.zero.log.TraceExporter() {
            @Override public java.util.concurrent.CompletionStage<Void> export(final group.zn.zero.log.SpanData span) {
                assertEquals(0, closed.get()); exported.incrementAndGet();
                return actual;
            }
            @Override public void close() { closed.incrementAndGet(); }
        };
        var trace = new group.zn.zero.log.BoundedTraceExporter(exporter, 1, Duration.ofMillis(10));
        var runtime = new group.zn.zero.log.TraceRuntime(group.zn.zero.log.TraceSampler.always(), trace);
        try (var span = runtime.startSpan("fixture", group.zn.zero.log.TraceSpanKind.INTERNAL)) {
            assertFalse(span.context().traceId().isEmpty());
        }
        var app = new RpcMonitorMain(0, TOKEN, () -> trace);
        int port = app.port();
        var first = assertThrows(group.zn.zero.core.error.ZeroException.class, app::close);
        assertEquals(1, trace.snapshot().inFlight()); assertEquals(0, closed.get());
        try (var socket = new ServerSocket()) { socket.bind(new InetSocketAddress("127.0.0.1", port)); }
        actual.complete(null);
        var second = assertThrows(group.zn.zero.core.error.ZeroException.class, app::close);
        org.junit.jupiter.api.Assertions.assertSame(first.getCause(), second.getCause());
        assertEquals(0, trace.snapshot().inFlight()); assertEquals(1, exported.get());
        assertTrue(trace.snapshot().delegateClosed()); assertEquals(1, closed.get());
        assertThrows(group.zn.zero.core.error.ZeroException.class, app::close);
        assertEquals(1, closed.get());
    }
    @Test void rejectsAndRollsBack() throws Exception {
        assertThrows(IllegalArgumentException.class, () -> new RpcMonitorMain(null, null, 0, TOKEN));
        assertThrows(IllegalArgumentException.class, () -> new RpcMonitorMain(-1, TOKEN, () -> () -> { }));
        assertThrows(IllegalArgumentException.class, () -> new RpcMonitorMain(65536, TOKEN, () -> () -> { }));
        assertThrows(IllegalArgumentException.class, () -> new RpcMonitorMain(0, "bad", () -> () -> { }));
        assertThrows(IllegalArgumentException.class, () -> new RpcMonitorMain(0, null, () -> () -> { }));
        assertThrows(IllegalArgumentException.class, () -> new RpcMonitorMain(0, TOKEN, null));
        int port;
        try (var socket = new ServerSocket(0, 1, java.net.InetAddress.getLoopbackAddress())) {
            port = socket.getLocalPort();
            assertThrows(RuntimeException.class, () -> new RpcMonitorMain(port, TOKEN, () -> () -> { }));
        }
        assertThrows(IllegalStateException.class, () -> new RpcMonitorMain(port, TOKEN, () -> { throw new IllegalStateException(); }));
        try (var socket = new ServerSocket()) { socket.bind(new InetSocketAddress("127.0.0.1", port)); }
        assertThrows(NullPointerException.class, () -> new RpcMonitorMain(port, TOKEN, () -> null));
        assertThrows(AssertionError.class, () -> new RpcMonitorMain(port, TOKEN, () -> { throw new AssertionError(); }));
        var app = new RpcMonitorMain(0, TOKEN, () -> () -> { throw new IllegalStateException("closed"); });
        var firstClose = assertThrows(group.zn.zero.core.error.ZeroException.class, app::close);
        var repeatedClose = assertThrows(group.zn.zero.core.error.ZeroException.class, app::close);
        assertEquals("ZERO-RUNTIME-RESOURCE-CLOSE-FAILED", firstClose.code());
        org.junit.jupiter.api.Assertions.assertNotSame(firstClose, repeatedClose);
        org.junit.jupiter.api.Assertions.assertSame(firstClose.getCause(), repeatedClose.getCause());
        var checked = new RpcMonitorMain(0, TOKEN, () -> () -> { throw new java.io.IOException("closed"); });
        assertThrows(group.zn.zero.core.error.ZeroException.class, checked::close);
        var fatal = new RpcMonitorMain(0, TOKEN, () -> () -> { throw new AssertionError("closed"); });
        int fatalPort = fatal.port();
        assertThrows(Error.class, fatal::close);
        try (var socket = new ServerSocket()) { socket.bind(new InetSocketAddress("127.0.0.1", fatalPort)); }
        assertEquals(1, RpcMonitorMain.execute(new String[]{}));
        assertEquals(1, RpcMonitorMain.execute(new String[]{"provider", "0", "extra"}));
        assertEquals(1, RpcMonitorMain.execute(new String[]{"wrong", "0"}));
        assertEquals(1, RpcMonitorMain.execute(new String[]{"caller", "0"}));
        assertEquals(1, RpcMonitorMain.execute(new String[]{"provider", "0"}));
        assertFalse(app.ready());
    }
}
''';
