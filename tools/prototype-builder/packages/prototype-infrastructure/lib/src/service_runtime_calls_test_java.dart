import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'service_operation_test_java.dart' show operationProbeFields;

/// 在已选真实入口验证调用链；借用同一网络测试客户端和临时身份材料。
String serviceCallsTestsJava(ServiceCallLink call) {
  var forbidden = 'not-selected-operation';
  while (call.operations.contains(forbidden)) {
    forbidden += 'x';
  }
  return _tests
      .replaceAll('@SOURCE@', jsonEncode(call.source))
      .replaceAll('@TARGET@', jsonEncode(call.target))
      .replaceAll('@LINK@', jsonEncode(call.id))
      .replaceAll('@FORBIDDEN@', jsonEncode(forbidden))
      .replaceAll('@OPERATION@', jsonEncode(call.operations.first));
}

String serviceCallReturnBoundaryTestJava(
    ServiceAssemblyPlan plan, ServiceCallLink call) {
  final local = call.transport == ServiceCallTransport.inProcess;
  final contract = call.operationContract;
  final module = call.needsUserPortHandler;
  final requestPayload = contract == null ? '' :
      '            request.add("payload", ServiceJson.parse(${jsonEncode(jsonEncode(operationProbeFields(contract.request)))}));\n';
  final expected = contract == null ? null : jsonEncode(jsonEncode({
    'payload': operationProbeFields(contract.response),
  }));
  return _returnBoundaryTest
      .replaceAll('@SOURCE@', jsonEncode(call.source))
      .replaceAll('@TARGET@', jsonEncode(call.target))
      .replaceAll('@LINK@', jsonEncode(call.id))
      .replaceAll('@OPERATION@', jsonEncode(call.operations.first))
      .replaceAll('@PROCESS@', jsonEncode(plan.processFor(call.target)))
      .replaceAll('@REGISTER_START@', module
          ? 'var handler = ServiceBusiness.asynchronous('
          : 'var entry = runtime.register(id, ServiceBusiness.asynchronous(')
      .replaceAll('@REGISTER_END@', module
          ? '});\n                var entry = runtime.register(id, handler, java.util.Set.of("alice"));\n'
              '                runtime.requestPorts(id, java.util.Map.of(${jsonEncode(call.portLink!.targetPortRef)}, handler));'
          : '}), java.util.Set.of("alice"));')
      .replaceAll('@REPLY@', expected == null ? _legacyReturnReply :
          'return ServiceJson.parse($expected);')
      .replaceAll('@REQUEST_PAYLOAD@', requestPayload)
      .replaceAll('@ASSERT_REPLY@', expected == null
          ? 'assertEquals(TARGET, result.get(5, TimeUnit.SECONDS).get("receiver").getAsString());'
          : 'assertEquals(ServiceJson.parse($expected), result.get(5, TimeUnit.SECONDS));')
      .replaceAll(
          '@ENTER@',
          local
              ? 'active.get(SOURCE).executeAsync("alice", request, new ServiceCallContext(remaining, null, trace))'
              : '''CompletableFuture.supplyAsync(() ->
                    runtime.receive(LINK, "alice", request, remaining, trace${plan.tracedServices.isNotEmpty ? ', ""' : ''}), executor)
                    .thenCompose(stage -> stage)''');
}

const _legacyReturnReply = '''var response = new JsonObject();
                        response.addProperty("receiver", id);
                        return response;''';

const _returnBoundaryTest = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.function.LongSupplier;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNotSame;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 独立异步续段依然使用接收关系的调用约束。 @author zn */
class ServiceCallReturnBoundaryTest {
    private static final String SOURCE = @SOURCE@, TARGET = @TARGET@, LINK = @LINK@;

    @Test void receivingRequestKeepsDeadlineAndRejectsNestedWorkAfterHandoff() throws Exception {
        var runtime = new ServiceCallRuntime(ServiceSettings.load(null));
        var entered = new CompletableFuture<Thread>();
        var release = new CompletableFuture<Void>();
        String trace = "return-boundary-test";
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(10);
        LongSupplier remaining = () -> deadline - System.nanoTime();
        try (var executor = Executors.newSingleThreadExecutor()) {
            var active = new java.util.LinkedHashMap<String, ServiceBusiness>();
            for (var spec : ServiceProcesses.services(@PROCESS@)) {
                String id = spec.id();
                @REGISTER_START@(subject, request, context) -> {
                    if (SOURCE.equals(id)) return context.call(LINK, request);
                    assertEquals(TARGET, id);
                    assertEquals("alice", subject);
                    var returned = release.thenCompose(ignored -> {
                        assertNotSame(entered.join(), Thread.currentThread());
                        assertEquals(trace, context.traceId());
                        assertTrue(context.remainingNanos() > 0);
                        assertTrue(context.remainingNanos() <= TimeUnit.SECONDS.toNanos(10));
                        return context.call("unselected-downstream", request);
                    }).handle((value, failure) -> {
                        var cause = failure instanceof CompletionException wrapped ? wrapped.getCause() : failure;
                        var rejected = assertInstanceOf(ZeroException.class, cause);
                        assertSame(ServiceCallContext.AdmissionFailure.NESTED_CALL_FORBIDDEN, rejected.errorCode());
                        @REPLY@
                    });
                    entered.complete(Thread.currentThread());
                    return returned;
                @REGISTER_END@
                runtime.executor(id, executor);
                active.put(id, entry);
            }
            assertTrue(active.containsKey(TARGET));
            runtime.publish();
            var request = new JsonObject();
            request.addProperty("operation", @OPERATION@);
@REQUEST_PAYLOAD@            var result = @ENTER@.toCompletableFuture();
            entered.get(5, TimeUnit.SECONDS);
            assertFalse(result.isDone());
            release.complete(null);
            @ASSERT_REPLY@
        } finally {
            release.complete(null);
            runtime.seal().forEach(runtime::await);
        }
    }
}
''';

const _tests = r'''
    @Test void explicitCallRoutesToTargetStateAndPreservesTrustedIdentityAndDeadline() throws Exception {
        var settings = configured();
        var targetCalls = new java.util.concurrent.atomic.AtomicInteger();
        var contextRef = new java.util.concurrent.atomic.AtomicReference<ServiceCallContext>();
        var remaining = new java.util.concurrent.atomic.AtomicLong();
        try (var app = new ServiceApplication(settings, id -> resources -> ServiceBusiness.asynchronous((subject, request, context) -> {
            assertEquals("alice", subject); assertTrue(Thread.currentThread().isVirtual());
            if (@SOURCE@.equals(id)) {
                contextRef.set(context); remaining.set(context.remainingNanos());
                var forwarded = new com.google.gson.JsonObject();
                forwarded.addProperty("operation", "forbidden".equals(ServiceJson.string(request, "operation")) ? @FORBIDDEN@ : @OPERATION@);
                var result = context.call(@LINK@, forwarded);
                forwarded.addProperty("afterSubmission", "must-not-reach-target");
                return result;
            }
            assertEquals(@TARGET@, id); assertFalse(request.has("afterSubmission"));
            assertTrue(context.remainingNanos() > 0); assertTrue(context.remainingNanos() <= remaining.get());
            var response = new com.google.gson.JsonObject(); response.addProperty("owner", id);
            response.addProperty("version", targetCalls.incrementAndGet());
            return java.util.concurrent.CompletableFuture.completedFuture(ServiceJson.success(response));
        }))) {
            var transport = selected(@SOURCE@, settings);
            try (var client = new Client(@SOURCE@, settings, transport, app.port(@SOURCE@, transport))) {
                for (int i = 1; i <= 2; i++) {
                    client.send(envelope(token, "{\"operation\":\"forward\"}"));
                    var response = client.receive(); assertTrue(response.get("ok").getAsBoolean());
                    assertEquals(@TARGET@, response.getAsJsonObject("result").get("owner").getAsString());
                    assertEquals(i, response.getAsJsonObject("result").get("version").getAsInt());
                }
                assertThrows(IllegalStateException.class, () -> contextRef.get().call(@LINK@, new com.google.gson.JsonObject()));
                client.send(envelope(token, "{\"operation\":\"forbidden\"}"));
                assertEquals("SERVICE_UNAVAILABLE_RESULT_UNKNOWN", client.receive().get("errorCode").getAsString());
                assertEquals(2, targetCalls.get());
            }
        }
    }
    @Test void targetActualBudgetIsSharedWithNetworkAndDrainWaitsForLateCompletion() throws Exception {
        var values = new LinkedHashMap<>(configured().snapshot());
        values.put(@TARGET@ + ".runtime.network.maxInflight", "1");
        values.put(@SOURCE@ + ".runtime.network.requestTimeoutMillis", "20");
        var settings = ServiceSettings.checked(values);
        var actual = new java.util.concurrent.CompletableFuture<com.google.gson.JsonObject>();
        var entered = new java.util.concurrent.CompletableFuture<Void>();
        var calls = new java.util.concurrent.atomic.AtomicInteger();
        var app = new ServiceApplication(settings, id -> resources -> ServiceBusiness.asynchronous((subject, request, context) -> {
            if (@SOURCE@.equals(id)) {
                var body = new com.google.gson.JsonObject(); body.addProperty("operation", @OPERATION@);
                return context.call(@LINK@, body);
            }
            assertEquals(@TARGET@, id); calls.incrementAndGet(); entered.complete(null); return actual;
        }));
        var stopped = new java.util.concurrent.CompletableFuture<Void>();
        Thread closer = null;
        try {
            var transport = selected(@SOURCE@, settings);
            try (var client = new Client(@SOURCE@, settings, transport, app.port(@SOURCE@, transport))) {
                client.send(envelope(token, "{\"operation\":\"forward\"}"));
                entered.get(5, java.util.concurrent.TimeUnit.SECONDS);
                assertEquals("REQUEST_DEADLINE_RESULT_UNKNOWN", client.receive().get("errorCode").getAsString());
                var targetTransport = selected(@TARGET@, settings);
                try (var direct = new Client(@TARGET@, settings, targetTransport, app.port(@TARGET@, targetTransport))) {
                    direct.send(envelope(token, "{\"operation\":\"custom\"}"));
                    assertFalse(direct.receive().get("ok").getAsBoolean());
                    assertEquals(1, calls.get()); assertFalse(actual.isDone());
                }
                closer = Thread.startVirtualThread(() -> {
                    try { app.close(); stopped.complete(null); }
                    catch (RuntimeException | Error failure) { stopped.completeExceptionally(failure); }
                });
                assertThrows(java.util.concurrent.TimeoutException.class, () -> stopped.get(50, java.util.concurrent.TimeUnit.MILLISECONDS));
                assertFalse(actual.isCancelled());
                actual.complete(ServiceJson.success(new com.google.gson.JsonObject()));
                stopped.get(5, java.util.concurrent.TimeUnit.SECONDS); assertEquals(1, calls.get());
            }
        } finally {
            actual.complete(ServiceJson.success(new com.google.gson.JsonObject()));
            if (closer != null) closer.join(5000);
            app.close();
        }
    }
    @Test void targetIdentityMismatchRejectsBeforeTargetBusiness() throws Exception {
        var values = new LinkedHashMap<>(configured().snapshot());
        var path = temporary.resolve("target-identities");
        String digest = java.util.HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256")
                .digest(token.getBytes(java.nio.charset.StandardCharsets.UTF_8)));
        Files.writeString(path, "bob\t" + digest + "\n");
        values.put(@TARGET@ + ".credentialsFile", path.toString());
        var settings = ServiceSettings.checked(values); var calls = new java.util.concurrent.atomic.AtomicInteger();
        try (var app = new ServiceApplication(settings, id -> resources -> ServiceBusiness.asynchronous((subject, request, context) -> {
            if (@SOURCE@.equals(id)) {
                var body = new com.google.gson.JsonObject(); body.addProperty("operation", @OPERATION@);
                return context.call(@LINK@, body);
            }
            calls.incrementAndGet(); return java.util.concurrent.CompletableFuture.completedFuture(ServiceJson.success(new com.google.gson.JsonObject()));
        }))) {
            var transport = selected(@SOURCE@, settings);
            try (var client = new Client(@SOURCE@, settings, transport, app.port(@SOURCE@, transport))) {
                client.send(envelope(token, "{\"operation\":\"forward\"}"));
                assertEquals("SERVICE_UNAVAILABLE_RESULT_UNKNOWN", client.receive().get("errorCode").getAsString());
                assertEquals(0, calls.get());
            }
        }
    }
''';
