package group.zn.zero.data.json.http;

import group.zn.zero.data.json.BoundedDocumentMemoryStore;
import group.zn.zero.data.json.JsonDocumentApi;
import group.zn.zero.data.json.JsonDocumentRepository;
import group.zn.zero.net.http.HttpRequest;
import group.zn.zero.net.http.HttpResponse;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayDeque;
import java.util.Deque;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 真实文档 API、安全拒绝及确定性超时竞争验证。 @author zn */
class DocumentHttpHandlerTest {
    /** 外部配置临时目录。 */
    @TempDir Path directory;

    @Test void authorizesExactDomainAndOperationBeforeAccessingData() throws Exception {
        AtomicInteger calls = new AtomicInteger();
        try (var runtime = ZeroRuntimeExecutors.remoteIo("test-http");
             var handler = new DocumentHttpHandler(text -> { calls.incrementAndGet(); return "{\"ok\":true,\"result\":{}}"; },
                     HttpTestSupport.auth(directory, "\"read\""), runtime.remoteIoExecutor(), runtime.scheduledExecutor("http"),
                     64, Duration.ofSeconds(3), event -> { })) {
            assertEquals(200, send(handler, HttpTestSupport.body("read", "data.players")).status());
            assertEquals(403, send(handler, HttpTestSupport.body("delete", "data.players")).status());
            assertEquals(403, send(handler, HttpTestSupport.body("read", "hidden.domain")).status());
            var missing = new HttpRequest("POST", "/v1/documents/execute", Map.of(), new byte[0]);
            assertEquals(401, handler.handle(missing).toCompletableFuture().get().status());
            assertEquals(1, calls.get());
        }
    }

    @Test void validatesTransportAndStrictJsonWithoutCallingStore() throws Exception {
        AtomicInteger calls = new AtomicInteger();
        try (var runtime = ZeroRuntimeExecutors.remoteIo("test-http");
             var handler = new DocumentHttpHandler(text -> { calls.incrementAndGet(); return "{}"; },
                     HttpTestSupport.auth(directory, "\"read\""), runtime.remoteIoExecutor(), runtime.scheduledExecutor("http"),
                     64, Duration.ofSeconds(3), event -> { })) {
            var good = HttpTestSupport.request(HttpTestSupport.body("read", "data.players"));
            assertEquals(404, await(handler, new HttpRequest("POST", "/wrong", good.headers(), good.body())).status());
            assertEquals(405, await(handler, new HttpRequest("GET", good.uri(), good.headers(), good.body())).status());
            assertEquals(415, await(handler, new HttpRequest("POST", good.uri(), Map.of("authorization", "Bearer " + HttpTestSupport.TOKEN), good.body())).status());
            assertEquals(413, await(handler, new HttpRequest("POST", good.uri(), good.headers(), new byte[65537])).status());
            assertEquals(400, await(handler, new HttpRequest("POST", good.uri(), good.headers(), new byte[]{(byte) 0xc3, 0x28})).status());
            assertEquals(400, send(handler, "{\"operation\":\"read\",\"operation\":\"delete\"}").status());
            assertEquals(400, send(handler, HttpTestSupport.body("unknown", "data.players")).status());
            assertEquals(0, calls.get());
        }
    }

    @Test void crudPreservesReplayCasAndTombstones() throws Exception {
        var api = new JsonDocumentApi(Map.of("data.players", new JsonDocumentRepository("http-v1", "data.players",
                new BoundedDocumentMemoryStore(100, 1_048_576))));
        try (var runtime = ZeroRuntimeExecutors.remoteIo("test-http");
             var handler = new DocumentHttpHandler(api::execute, HttpTestSupport.auth(directory, "\"read\",\"create\",\"update\",\"delete\""),
                     runtime.remoteIoExecutor(), runtime.scheduledExecutor("http"), 64, Duration.ofSeconds(3), event -> { })) {
            String create = """
                    {"operation":"create","domain":"data.players","id":"p1","expectedVersion":"0","operationId":"op1","document":{"score":1}}
                    """;
            assertEquals(200, send(handler, create).status());
            assertEquals(200, send(handler, create).status());
            assertEquals(409, send(handler, create.replace("score\":1", "score\":2")).status());
            assertEquals(409, send(handler, create.replace("create", "update").replace("op1", "op2")
                    .replace("expectedVersion\":\"0", "expectedVersion\":\"2")).status());
            String delete = """
                    {"operation":"delete","domain":"data.players","id":"p1","expectedVersion":"1","operationId":"op3"}
                    """;
            assertEquals(200, send(handler, delete).status());
            assertTrue(new String(send(handler, HttpTestSupport.body("read", "data.players")).body(), StandardCharsets.UTF_8).contains("\"deleted\":true"));
            assertEquals(409, send(handler, create).status());
        }
    }

    @Test void invalidUserResponsesNeverBecomeSuccessOrUnexecutedWrites() throws Exception {
        for (String output : new String[] {
                "{\"ok\":true,\"result\":\"" + "x".repeat(65_536) + "\"}",
                "{\"ok\":true,\"result\":\"" + "界".repeat(22_000) + "\"}",
                "{\"ok\":\"true\"}", "{\"ok\":true,\"ok\":false}", "{\"ok\":false,\"errorCode\":1}"}) {
            var queue = new ArrayDeque<Runnable>();
            try (var runtime = ZeroRuntimeExecutors.remoteIo("test-http");
                 var handler = new DocumentHttpHandler(text -> output,
                         HttpTestSupport.auth(directory, "\"read\",\"create\""), queue::add,
                         runtime.scheduledExecutor("http"), 1, Duration.ofSeconds(3), event -> { })) {
                var read = sendQueued(handler, queue, "read");
                assertEquals(500, read.status());
                assertTrue(new String(read.body(), StandardCharsets.UTF_8).contains("ZERO-DOCUMENT-HTTP-INTERNAL"));
                var write = sendQueued(handler, queue, "create");
                assertEquals(503, write.status());
                assertTrue(new String(write.body(), StandardCharsets.UTF_8).contains("ZERO-DOCUMENT-WRITE-UNKNOWN"));
                assertTrue(write.body().length < 1024);
                assertTrue(handler.drain(Duration.ofSeconds(1)));
            }
        }
    }

    @Test void timedOutWriteRetainsPermitUntilRealCompletion() throws Exception {
        CountDownLatch entered = new CountDownLatch(1);
        CountDownLatch finish = new CountDownLatch(1);
        try (var runtime = ZeroRuntimeExecutors.remoteIo("test-http");
             var handler = new DocumentHttpHandler(text -> {
                 entered.countDown();
                 try { assertTrue(finish.await(5, TimeUnit.SECONDS)); }
                 catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException(failure); }
                 return "{\"ok\":true,\"result\":{}}";
             }, HttpTestSupport.auth(directory, "\"update\""), runtime.remoteIoExecutor(), runtime.scheduledExecutor("http"),
                     1, Duration.ofMillis(250), event -> { })) {
            var first = handler.handle(HttpTestSupport.request(HttpTestSupport.body("update", "data.players"))).toCompletableFuture();
            assertTrue(entered.await(3, TimeUnit.SECONDS));
            assertEquals(1, handler.activeOperations());
            var response = first.get(3, TimeUnit.SECONDS);
            assertEquals(503, response.status());
            assertTrue(new String(response.body(), StandardCharsets.UTF_8).contains("WRITE-UNKNOWN"));
            assertEquals(429, send(handler, HttpTestSupport.body("update", "data.players")).status());
            assertFalse(handler.drain(Duration.ofMillis(20)));
            assertEquals(1, handler.activeOperations());
            finish.countDown();
            assertTrue(handler.drain(Duration.ofSeconds(3)));
            assertEquals(0, handler.activeOperations());
            assertEquals(503, send(handler, HttpTestSupport.body("update", "data.players")).status());
        } finally { finish.countDown(); }
    }

    @Test void deadlineBeforeDispatchNeverWrites() throws Exception {
        var queue = new java.util.concurrent.ConcurrentLinkedQueue<Runnable>();
        AtomicInteger calls = new AtomicInteger();
        try (var runtime = ZeroRuntimeExecutors.remoteIo("test-http");
             var handler = new DocumentHttpHandler(text -> { calls.incrementAndGet(); return "{}"; },
                     HttpTestSupport.auth(directory, "\"update\""), queue::add, runtime.scheduledExecutor("http"),
                     1, Duration.ofMillis(50), event -> { })) {
            assertEquals(503, send(handler, HttpTestSupport.body("update", "data.players")).status());
            queue.forEach(Runnable::run);
            assertEquals(0, calls.get());
            assertTrue(handler.drain(Duration.ofMillis(50)));
        }
    }

    @Test void cancellingCallerFutureDoesNotLeakAdmission() throws Exception {
        var queue = new java.util.concurrent.ConcurrentLinkedQueue<Runnable>();
        AtomicInteger calls = new AtomicInteger();
        try (var runtime = ZeroRuntimeExecutors.remoteIo("test-http");
             var handler = new DocumentHttpHandler(text -> { calls.incrementAndGet(); return "{\"ok\":true,\"result\":{}}"; },
                     HttpTestSupport.auth(directory, "\"read\""), queue::add, runtime.scheduledExecutor("http"),
                     1, Duration.ofSeconds(3), event -> { })) {
            var caller = handler.handle(HttpTestSupport.request(HttpTestSupport.body("read", "data.players"))).toCompletableFuture();
            assertTrue(caller.cancel(false));
            Runnable task;
            while ((task = queue.poll()) != null) task.run();
            assertEquals(1, calls.get());
            assertTrue(handler.drain(Duration.ofMillis(100)));
        }
    }

    @Test void rejectedExecutorsReleaseCapacityAndNeverWrite() throws Exception {
        AtomicInteger calls = new AtomicInteger();
        try (var runtime = ZeroRuntimeExecutors.remoteIo("test-http");
             var handler = new DocumentHttpHandler(text -> { calls.incrementAndGet(); return "{}"; },
                     HttpTestSupport.auth(directory, "\"read\""), task -> { throw new java.util.concurrent.RejectedExecutionException(); },
                     runtime.scheduledExecutor("http"), 1, Duration.ofSeconds(3), event -> { })) {
            assertEquals(503, send(handler, HttpTestSupport.body("read", "data.players")).status());
            assertEquals(503, send(handler, HttpTestSupport.body("read", "data.players")).status());
            assertTrue(handler.drain(Duration.ofMillis(100)));
            assertEquals(0, calls.get());
        }
    }

    @Test void expiryBetweenAuthenticationAndDispatchRejectsWithoutWriting() throws Exception {
        var queue = new java.util.concurrent.ConcurrentLinkedQueue<Runnable>();
        AtomicInteger calls = new AtomicInteger();
        var now = java.time.Instant.now();
        var identity = new group.zn.zero.security.SecurityContext("test", now, now.plusMillis(200),
                "http", "unavailable", "unavailable", "trace", "trace", java.util.Set.of("data.players:read"), Map.of());
        try (var runtime = ZeroRuntimeExecutors.remoteIo("test-http");
             var handler = new DocumentHttpHandler(text -> { calls.incrementAndGet(); return "{}"; },
                     request -> java.util.concurrent.CompletableFuture.completedFuture(
                             group.zn.zero.security.AuthenticationProvider.AuthenticationResult.accepted(identity)),
                     queue::add, runtime.scheduledExecutor("http"), 1, Duration.ofSeconds(3), event -> { })) {
            var response = handler.handle(HttpTestSupport.request(HttpTestSupport.body("read", "data.players"))).toCompletableFuture();
            queue.remove().run();
            Thread.sleep(250);
            queue.remove().run();
            assertEquals(401, response.get(3, TimeUnit.SECONDS).status());
            assertEquals(0, calls.get());
        }
    }

    private static HttpResponse send(final DocumentHttpHandler handler, final String body) throws Exception {
        return await(handler, HttpTestSupport.request(body));
    }

    private static HttpResponse sendQueued(final DocumentHttpHandler handler, final Deque<Runnable> queue,
            final String operation) throws Exception {
        var response = handler.handle(HttpTestSupport.request(HttpTestSupport.body(operation, "data.players")))
                .toCompletableFuture();
        while (!queue.isEmpty()) queue.removeFirst().run();
        return response.get(5, TimeUnit.SECONDS);
    }
    private static HttpResponse await(final DocumentHttpHandler handler, final HttpRequest request) throws Exception {
        return handler.handle(request).toCompletableFuture().get(5, TimeUnit.SECONDS);
    }
}
