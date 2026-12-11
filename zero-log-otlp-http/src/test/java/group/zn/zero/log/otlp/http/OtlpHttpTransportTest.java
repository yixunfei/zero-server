package group.zn.zero.log.otlp.http;

import com.google.gson.JsonParser;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import group.zn.zero.log.SpanData;
import group.zn.zero.log.TraceContext;
import group.zn.zero.log.TraceFailure;
import group.zn.zero.log.TraceSpanKind;
import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class OtlpHttpTransportTest {
    private static final TraceContext CONTEXT = new TraceContext("1234567890abcdef1234567890abcdef",
            "fedcba9876543210", "1234567890abcdef");
    private static final SpanData SPAN = new SpanData(CONTEXT, "service.rpc.test", TraceSpanKind.CLIENT,
            Instant.ofEpochSecond(1, 5), Instant.ofEpochSecond(2, 6), Map.of("operation", "attribute-marker"),
            TraceFailure.TIMEOUT);

    @Test
    void sendsOnlyFixedFieldsToTheLoopbackTraceReceiver() throws Exception {
        var captured = new CompletableFuture<String>();
        try (var server = receiver(exchange -> {
            assertEquals("POST", exchange.getRequestMethod());
            assertEquals("/v1/traces", exchange.getRequestURI().toString());
            assertEquals("application/json", exchange.getRequestHeaders().getFirst("Content-Type"));
            captured.complete(new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8));
            respond(exchange, 200, "{\"partialSuccess\":{}}");
        }); var transport = transport(server, Duration.ofSeconds(3))) {
            transport.send(SPAN).toCompletableFuture().get(3, TimeUnit.SECONDS);
            String body = captured.get(1, TimeUnit.SECONDS);
            assertFalse(body.contains("attribute-marker"));
            var group = JsonParser.parseString(body).getAsJsonObject().getAsJsonArray("resourceSpans")
                    .get(0).getAsJsonObject();
            var resource = group.getAsJsonObject("resource").getAsJsonArray("attributes").get(0).getAsJsonObject();
            assertEquals("service.name", resource.get("key").getAsString());
            assertEquals("edge-1", resource.getAsJsonObject("value").get("stringValue").getAsString());
            var span = group.getAsJsonArray("scopeSpans").get(0).getAsJsonObject().getAsJsonArray("spans")
                    .get(0).getAsJsonObject();
            assertEquals(CONTEXT.traceId(), span.get("traceId").getAsString());
            assertEquals(CONTEXT.spanId(), span.get("spanId").getAsString());
            assertEquals(CONTEXT.parentSpanId(), span.get("parentSpanId").getAsString());
            assertEquals(1, span.get("flags").getAsInt());
            assertEquals(3, span.get("kind").getAsInt());
            assertEquals("1000000005", span.get("startTimeUnixNano").getAsString());
            assertEquals("2000000006", span.get("endTimeUnixNano").getAsString());
            assertEquals(2, span.getAsJsonObject("status").get("code").getAsInt());
            assertEquals("TIMEOUT", span.getAsJsonObject("status").get("message").getAsString());
        }
    }

    @Test
    void rejectsHttpPartialMalformedAndOversizedResponsesWithoutExposingBodiesOrFollowingRedirects() throws Exception {
        var requests = new AtomicInteger();
        try (var server = receiver(exchange -> {
            switch (requests.incrementAndGet()) {
                case 1 -> {
                    exchange.getResponseHeaders().set("Location", "/v1/traces?unexpected");
                    respond(exchange, 307, "collector-marker");
                }
                case 2 -> respond(exchange, 200, "{\"partialSuccess\":{\"rejectedSpans\":\"1\","
                        + "\"errorMessage\":\"collector-marker\"}}");
                case 3 -> respond(exchange, 200, "{\"partialSuccess\":{\"rejectedSpans\":[0]}}");
                case 4 -> respond(exchange, 200, "{}" + " ".repeat(4095));
                default -> respond(exchange, 200, "{}");
            }
        }); var transport = transport(server, Duration.ofSeconds(3))) {
            assertFailure(transport, "OTLP HTTP response status 307");
            assertFailure(transport, "OTLP HTTP collector rejected a span");
            assertFailure(transport, "invalid OTLP HTTP response body");
            assertFailure(transport, "OTLP HTTP exchange failed");
            transport.send(SPAN).toCompletableFuture().get(3, TimeUnit.SECONDS);
            assertEquals(5, requests.get());
        }
    }

    @Test
    void timesOutWhileReadingBodyAndReleasesTheTransport() throws Exception {
        var headersSent = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        try (var server = receiver(exchange -> {
            exchange.getResponseHeaders().set("Content-Type", "application/json");
            exchange.sendResponseHeaders(200, 2);
            exchange.getResponseBody().write('{');
            exchange.getResponseBody().flush();
            headersSent.countDown();
            try {
                release.await(5, TimeUnit.SECONDS);
            } catch (InterruptedException interrupted) {
                Thread.currentThread().interrupt();
            }
        }); var transport = transport(server, Duration.ofSeconds(1))) {
            var pending = transport.send(SPAN).toCompletableFuture();
            try {
                assertTrue(headersSent.await(3, TimeUnit.SECONDS));
                var failure = assertThrows(ExecutionException.class, () -> pending.get(3, TimeUnit.SECONDS));
                assertEquals("OTLP HTTP exchange timed out", failure.getCause().getMessage());
                transport.close();
                assertFailure(transport, "OTLP HTTP transport is closed");
            } finally {
                release.countDown();
            }
        }
    }

    @Test
    void batchesActualSpansAndKeepsTheCapacityUntilCollectorResponse() throws Exception {
        var received = new CompletableFuture<String>();
        var release = new CountDownLatch(1);
        var requests = new AtomicInteger();
        var child = new SpanData(new TraceContext(CONTEXT.traceId(), "0123456789abcdef", CONTEXT.spanId()),
                "service.rpc.child", TraceSpanKind.SERVER, SPAN.startedAt(), SPAN.endedAt(), Map.of(), null);
        try (var server = receiver(exchange -> {
            if (requests.incrementAndGet() == 1) {
                received.complete(new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8));
                try {
                    if (!release.await(4, TimeUnit.SECONDS)) throw new IOException("test response gate timed out");
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                    throw new IOException("test response gate interrupted", interrupted);
                }
                respond(exchange, 200, "{\"partialSuccess\":{\"rejectedSpans\":1}}");
            } else {
                exchange.getRequestBody().readAllBytes();
                respond(exchange, 200, "{}");
            }
        }); var transport = batchedTransport(server, 2)) {
            var parentStage = transport.send(SPAN);
            var childStage = transport.send(child);
            try {
                var resource = JsonParser.parseString(received.get(3, TimeUnit.SECONDS)).getAsJsonObject()
                        .getAsJsonArray("resourceSpans");
                assertEquals(1, resource.size());
                var spans = resource.get(0).getAsJsonObject().getAsJsonArray("scopeSpans")
                        .get(0).getAsJsonObject().getAsJsonArray("spans");
                assertEquals(2, spans.size());
                assertEquals(CONTEXT.spanId(), spans.get(0).getAsJsonObject().get("spanId").getAsString());
                assertEquals(CONTEXT.spanId(), spans.get(1).getAsJsonObject().get("parentSpanId").getAsString());
                assertTrue(parentStage.toCompletableFuture().cancel(false));
                assertFalse(parentStage.toCompletableFuture().isDone());
                assertFalse(childStage.toCompletableFuture().isDone());
                assertFailure(transport, "OTLP HTTP span capacity exhausted");
            } finally {
                release.countDown();
            }
            assertFailure(parentStage, "OTLP HTTP collector rejected a span");
            assertFailure(childStage, "OTLP HTTP collector rejected a span");
            // 低流量时只有一条待发，定时提交后应释放全部实际名额。
            transport.send(SPAN).toCompletableFuture().get(3, TimeUnit.SECONDS);
            assertEquals(2, requests.get());
        }
    }

    @Test
    void closesWithoutLeavingAQueuedCompletionUnresolved() throws Exception {
        try (var server = receiver(exchange -> exchange.getRequestBody().readAllBytes());
                var transport = batchedTransport(server, 4)) {
            var pending = transport.send(SPAN).toCompletableFuture();
            transport.close();
            assertThrows(ExecutionException.class, () -> pending.get(3, TimeUnit.SECONDS));
            assertFailure(transport, "OTLP HTTP transport is closed");
        }
    }

    @Test
    void includesBatchWaitInTheExportDeadline() throws Exception {
        var headersSent = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        var timeout = Duration.ofSeconds(2);
        try (var server = receiver(exchange -> {
            exchange.getRequestBody().readAllBytes();
            exchange.getResponseHeaders().set("Content-Type", "application/json");
            exchange.sendResponseHeaders(200, 2);
            exchange.getResponseBody().write('{');
            exchange.getResponseBody().flush();
            headersSent.countDown();
            try {
                release.await(5, TimeUnit.SECONDS);
            } catch (InterruptedException interrupted) {
                Thread.currentThread().interrupt();
            }
        }); var transport = new OtlpHttpTransport("edge-1", server.server().getAddress().getPort(),
                timeout, Duration.ofSeconds(3), 4)) {
            long started = System.nanoTime();
            var pending = transport.send(SPAN).toCompletableFuture();
            try {
                assertTrue(headersSent.await(2, TimeUnit.SECONDS));
                long elapsed = System.nanoTime() - started;
                assertTrue(elapsed >= TimeUnit.MILLISECONDS.toNanos(250));
                long remaining = timeout.plusMillis(200).toNanos() - elapsed;
                var failure = assertThrows(ExecutionException.class, () -> pending.get(remaining, TimeUnit.NANOSECONDS));
                assertEquals("OTLP HTTP exchange timed out", failure.getCause().getMessage());
            } finally {
                release.countDown();
            }
        }
    }

    private static void assertFailure(final OtlpHttpTransport transport, final String expected) {
        assertFailure(transport.send(SPAN), expected);
    }

    private static void assertFailure(final CompletionStage<Void> stage, final String expected) {
        var failure = assertThrows(ExecutionException.class,
                () -> stage.toCompletableFuture().get(3, TimeUnit.SECONDS));
        assertEquals(expected, failure.getCause().getMessage());
        assertNull(failure.getCause().getCause());
    }

    private static Receiver receiver(final Handler handler) throws IOException {
        var server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/v1/traces", exchange -> {
            try (exchange) {
                handler.accept(exchange);
            }
        });
        server.start();
        return new Receiver(server);
    }

    private static OtlpHttpTransport transport(final Receiver receiver, final Duration timeout) {
        return new OtlpHttpTransport("edge-1", receiver.server().getAddress().getPort(), timeout, Duration.ofSeconds(3));
    }

    private static OtlpHttpTransport batchedTransport(final Receiver receiver, final int capacity) {
        return new OtlpHttpTransport("edge-1", receiver.server().getAddress().getPort(),
                Duration.ofSeconds(6), Duration.ofSeconds(3), capacity);
    }

    private static void respond(final HttpExchange exchange, final int status, final String body) throws IOException {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().set("Content-Type", "application/json");
        exchange.sendResponseHeaders(status, bytes.length);
        exchange.getResponseBody().write(bytes);
    }

    @FunctionalInterface
    private interface Handler {
        void accept(HttpExchange exchange) throws IOException;
    }

    private record Receiver(HttpServer server) implements AutoCloseable {
        @Override
        public void close() {
            server.stop(0);
        }
    }
}
