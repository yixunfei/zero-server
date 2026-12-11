import 'dart:convert';
import 'package:prototype_domain/prototype_domain.dart';

/// 通过真实外部入口调用无监听目标，验证预算、关闭和禁止本地绕过认证。
String serviceInternalCallsTestsJava(ServiceCallLink call) => _tests
    .replaceAll('@SOURCE@', jsonEncode(call.source))
    .replaceAll('@TARGET@', jsonEncode(call.target))
    .replaceAll('@LINK@', jsonEncode(call.id))
    .replaceAll('@OPERATION@', jsonEncode(call.operations.first));

const _tests = r'''
    @Test void internalTargetHasNoListenerAndRetainsActualBudgetUntilCompletion() throws Exception {
        var values = new LinkedHashMap<>(configured().snapshot());
        values.put(@TARGET@ + ".runtime.network.maxInflight", "1");
        values.put(@SOURCE@ + ".runtime.network.requestTimeoutMillis", "20");
        var settings = ServiceSettings.checked(values);
        var actual = new java.util.concurrent.CompletableFuture<com.google.gson.JsonObject>();
        var entered = new java.util.concurrent.CompletableFuture<Void>();
        var count = new java.util.concurrent.atomic.AtomicInteger();
        var app = new ServiceApplication(settings, id -> resources -> ServiceBusiness.asynchronous((subject, request, context) -> {
            assertEquals("alice", subject); assertTrue(Thread.currentThread().isVirtual());
            if (@SOURCE@.equals(id)) {
                var forwarded = new com.google.gson.JsonObject(); forwarded.addProperty("operation", @OPERATION@);
                return context.call(@LINK@, forwarded);
            }
            assertEquals(@TARGET@, id); assertTrue(context.remainingNanos() > 0);
            count.incrementAndGet(); entered.complete(null); return actual;
        }));
        Thread closer = null;
        var closed = new java.util.concurrent.CompletableFuture<Void>();
        try {
            assertTrue(ServiceEndpoints.forService(@TARGET@).isEmpty());
            for (var type : group.zn.zero.net.ServerType.values()) assertEquals(-1, app.port(@TARGET@, type));
            assertThrows(IllegalStateException.class, () -> app.executeLocal(@TARGET@, new com.google.gson.JsonObject()));
            var type = selected(@SOURCE@, settings);
            try (var client = new Client(@SOURCE@, settings, type, app.port(@SOURCE@, type))) {
                client.send(envelope(token, "{\"operation\":\"forward\"}"));
                entered.get(5, java.util.concurrent.TimeUnit.SECONDS);
                assertEquals("REQUEST_DEADLINE_RESULT_UNKNOWN", client.receive().get("errorCode").getAsString());
                client.send(envelope(token, "{\"operation\":\"forward\"}"));
                assertFalse(client.receive().get("ok").getAsBoolean());
                assertEquals(1, count.get()); assertFalse(actual.isDone());
                closer = Thread.startVirtualThread(() -> {
                    try { app.close(); closed.complete(null); }
                    catch (RuntimeException | Error failure) { closed.completeExceptionally(failure); }
                });
                assertThrows(java.util.concurrent.TimeoutException.class,
                    () -> closed.get(50, java.util.concurrent.TimeUnit.MILLISECONDS));
                assertFalse(actual.isCancelled());
                actual.complete(ServiceJson.success(new com.google.gson.JsonObject()));
                closed.get(5, java.util.concurrent.TimeUnit.SECONDS);
            }
        } finally {
            actual.complete(ServiceJson.success(new com.google.gson.JsonObject()));
            if (closer != null) closer.join(5000);
            app.close();
        }
    }
''';
