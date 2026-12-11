const serviceLogQueryTestJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import com.sun.net.httpserver.HttpServer;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Verifies query budgets, authorization and bounded response decoding. @author zn */
class ServiceLogQueryTest {
    private static final String READER = "reader";
    private static final String OWNER = "collector";
    private static final String ERROR = "errorCode";
    private static final ServiceCallContext CONTEXT =
            new ServiceCallContext(() -> TimeUnit.SECONDS.toNanos(4), null);

    @Test void validatesAccessAndDecodesOnlyBoundedPages() throws Exception {
        var body = new AtomicReference<>(row(2, 1) + row(7, 1) + row(9, 1));
        var uri = new AtomicReference<String>();
        var sql = new AtomicReference<String>();
        var user = new AtomicReference<String>();
        var http = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        http.createContext("/", exchange -> {
            try (exchange) {
                uri.set(exchange.getRequestURI().getQuery());
                sql.set(new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8));
                user.set(exchange.getRequestHeaders().getFirst("X-ClickHouse-User"));
                var bytes = body.get().getBytes(StandardCharsets.UTF_8);
                exchange.sendResponseHeaders(200, bytes.length);
                exchange.getResponseBody().write(bytes);
            }
        });
        http.start();
        try (var runtime = runtime(http)) {
            assertError("LOG_QUERY_FORBIDDEN", runtime.read("other", READER, request(2), CONTEXT));
            assertError("LOG_QUERY_FORBIDDEN", runtime.read(OWNER, "other", request(2), CONTEXT));
            assertError("LOG_QUERY_INVALID_REQUEST", runtime.read(OWNER, READER, request(3), CONTEXT));
            assertError("LOG_QUERY_DEADLINE", runtime.read(OWNER, READER, request(2),
                    new ServiceCallContext(() -> 0, null)));
            var page = runtime.read(OWNER, READER, request(2), CONTEXT).toCompletableFuture()
                    .get(4, TimeUnit.SECONDS).getAsJsonObject("result");
            assertEquals(2, page.getAsJsonArray("records").size());
            assertEquals("9", page.get("nextOffset").getAsString());
            assertEquals(READER, user.get());
            assertTrue(uri.get().contains("param_topic=fixture.logs"));
            assertTrue(sql.get().contains("FROM fixture.logs WHERE topic={topic:String}"));
            body.set(row(2, 2));
            assertError("LOG_QUERY_COORDINATE_CONFLICT", runtime.read(OWNER, READER, request(2), CONTEXT));
            body.set(row(7, 1) + row(2, 1));
            assertError("LOG_QUERY_INVALID_STORAGE_RESPONSE", runtime.read(OWNER, READER, request(2), CONTEXT));
            body.set("x".repeat(131073));
            assertError("LOG_QUERY_LIMIT_EXCEEDED", runtime.read(OWNER, READER, request(2), CONTEXT));
        } finally {
            http.stop(0);
        }
    }

    @Test void rejectsConcurrentWorkAndTimesOutDuringBodyTransfer() throws Exception {
        var started = new CountDownLatch(1);
        var finish = new CountDownLatch(1);
        var http = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        http.createContext("/", exchange -> {
            try (exchange) {
                exchange.sendResponseHeaders(200, 0);
                exchange.getResponseBody().write(row(2, 1).getBytes(StandardCharsets.UTF_8));
                exchange.getResponseBody().flush();
                started.countDown();
                try {
                    finish.await(4, TimeUnit.SECONDS);
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                }
            }
        });
        http.start();
        try (var runtime = runtime(http)) {
            var first = runtime.read(OWNER, READER, request(1), CONTEXT);
            assertTrue(started.await(2, TimeUnit.SECONDS));
            assertError("LOG_QUERY_BUSY", runtime.read(OWNER, READER, request(1), CONTEXT));
            assertError("LOG_QUERY_DEADLINE", first);
            finish.countDown();
            assertTrue(runtime.read(OWNER, READER, request(1), CONTEXT).toCompletableFuture()
                    .get(4, TimeUnit.SECONDS).get("ok").getAsBoolean());
        } finally {
            finish.countDown();
            http.stop(0);
        }
    }

    private static ServiceLogQueryRuntime runtime(final HttpServer http) {
        var runtime = new ServiceLogQueryRuntime();
        var spec = new ServiceLogQueryRuntime.Spec("query", OWNER, "material",
                "http://127.0.0.1:" + http.getAddress().getPort(), "fixture.logs", "fixture.logs",
                Set.of(READER), 2, 3000, 1);
        runtime.start(List.of(new ServiceLogQueryRuntime.Prepared(spec,
                new ServiceClickHouseLogWriter.Access(READER, "test-only"))));
        return runtime;
    }

    private static JsonObject request(final int limit) {
        return ServiceJson.parse("""
                {"operation":"readCollectedLogsV1","relation":"query","partition":"0","offset":"2","limit":"%d"}
                """.formatted(limit));
    }

    private static String row(final int offset, final int variants) {
        var row = new JsonObject();
        row.addProperty("offset", Integer.toString(offset));
        row.addProperty("payload", "{\"schemaVersion\":\"1\"}");
        row.addProperty("variants", Integer.toString(variants));
        return row + "\n";
    }

    private static void assertError(final String code, final java.util.concurrent.CompletionStage<JsonObject> stage)
            throws Exception {
        assertEquals(code, stage.toCompletableFuture().get(4, TimeUnit.SECONDS).get(ERROR).getAsString());
    }
}
''';
