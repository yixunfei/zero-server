/// 生成组合根的生命周期验证；存储关闭探针为受控替身，监听和执行域是真实资源。
const documentHttpLifecycleTest = r'''package group.zn.zero.prototype;

import group.zn.zero.data.json.http.DocumentHttpHandler;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.http.HttpRequest;
import group.zn.zero.net.netty.NettyHttpServer;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.security.AuthenticationProvider;
import group.zn.zero.security.SecurityContext;
import java.net.ServerSocket;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.Function;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotSame;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Isolated owner probes; does not claim external provider failure acceptance. @author zn */
class DocumentHttpLifecycleTest {
    @Test void successfulCloseReleasesOwnerOnceAndPort() throws Exception {
        var closes = new AtomicInteger();
        var fixture = new Fixture(text -> "{\"ok\":true}", closes::incrementAndGet);
        fixture.app.close();
        fixture.app.close();
        assertEquals(1, closes.get());
        assertPortFree(fixture.port);
    }

    @Test void storageFailureRemainsVisibleWithoutRetryingOwner() throws Exception {
        var closes = new AtomicInteger();
        var original = new IllegalStateException("controlled owner failure");
        var fixture = new Fixture(text -> "{\"ok\":true}", () -> {
            closes.incrementAndGet(); throw original;
        });
        var first = assertThrows(RuntimeException.class, fixture.app::close);
        var second = assertThrows(RuntimeException.class, fixture.app::close);
        assertNotSame(first, second);
        assertSame(original, first.getCause());
        assertSame(original, second.getCause());
        assertEquals(1, closes.get());
        assertPortFree(fixture.port);
    }

    @Test void timedOutOperationRetainsStorageUntilLateCompletion() throws Exception {
        var entered = new CountDownLatch(1);
        var finish = new CountDownLatch(1);
        var closes = new AtomicInteger();
        var fixture = new Fixture(text -> {
            entered.countDown();
            boolean interrupted = false;
            long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(15);
            // Controlled uncooperative user operation, released in finally below.
            for (;;) {
                long remaining = deadline - System.nanoTime();
                assertTrue(remaining > 0, "test operation release deadline");
                try { assertTrue(finish.await(remaining, TimeUnit.NANOSECONDS)); break; }
                catch (InterruptedException failure) { interrupted = true; }
            }
            if (interrupted) Thread.currentThread().interrupt();
            return "{\"ok\":true}";
        }, closes::incrementAndGet);
        try {
            var request = new HttpRequest("POST", "/v1/documents/execute",
                    Map.of("authorization", "Bearer " + "t".repeat(43), "content-type", "application/json"),
                    "{\"operation\":\"update\",\"domain\":\"data.players\"}".getBytes(StandardCharsets.UTF_8));
            var response = fixture.handler.handle(request).toCompletableFuture();
            assertTrue(entered.await(3, TimeUnit.SECONDS));
            assertEquals(503, response.get(3, TimeUnit.SECONDS).status());
            assertEquals(1, fixture.handler.activeOperations());
            var first = assertThrows(RuntimeException.class, fixture.app::close);
            assertEquals(0, closes.get(), "active data operation still borrows storage");
            assertEquals(1, fixture.handler.activeOperations());
            assertPortFree(fixture.port);
            finish.countDown();
            assertTrue(fixture.handler.drain(Duration.ofSeconds(3)));
            var second = assertThrows(RuntimeException.class, fixture.app::close);
            assertNotSame(first, second);
            assertSame(first.getCause(), second.getCause());
            assertEquals(1, closes.get());
            assertThrows(RuntimeException.class, fixture.app::close);
            assertEquals(1, closes.get());
        } finally {
            finish.countDown();
            fixture.handler.drain(Duration.ofSeconds(3));
            try { fixture.app.close(); }
            catch (RuntimeException expected) { /* Historical failure remains visible after cleanup. */ }
        }
    }

    private static void assertPortFree(int port) throws Exception {
        try (var socket = new ServerSocket()) {
            socket.setReuseAddress(true);
            socket.bind(new java.net.InetSocketAddress("127.0.0.1", port));
        }
    }

    private static final class Fixture {
        private final DocumentHttpHandler handler;
        private final DocumentHttpServer app;
        private final int port;
        private Fixture(Function<String, String> api, AutoCloseable storage) {
            var runtime = ZeroRuntimeExecutors.remoteIo("document-close-test", Duration.ofMillis(100));
            var now = Instant.now();
            var identity = new SecurityContext("test", now, now.plusSeconds(60), "http", "local", "local",
                    "test", "test", Set.of("data.players:update"), Map.of());
            handler = new DocumentHttpHandler(api, request -> CompletableFuture.completedFuture(
                    AuthenticationProvider.AuthenticationResult.accepted(identity)), runtime.remoteIoExecutor(),
                    runtime.scheduledExecutor("http"), 1, Duration.ofMillis(250), event -> { });
            var server = new NettyHttpServer(ServerOptions.http("127.0.0.1", 0).withIoThreads(1, 1),
                    handler, runtime.remoteIoExecutor());
            try { server.start(); }
            catch (RuntimeException | Error failure) { runtime.close(); throw failure; }
            port = server.boundPort();
            app = new DocumentHttpServer(runtime, storage, handler, server);
        }
    }
}
''';
