import 'dart:convert';

import 'package:prototype_domain/prototype_domain.dart';
import 'service_operation_test_java.dart';
import 'service_runtime_discovery_test_java.dart';

/// 外部通信测试明确要求部署材料；缺失时失败，不跳过、不使用内存替身。
const serviceRemoteTestSupportJava = r'''package group.zn.zero.prototype;

import java.nio.file.Path;
import java.util.List;
import java.util.Map;

/** 测试仅从显式配置读取所选服务的外部材料路径；不将秘密放进JVM参数。 @author zn */
final class ServiceTestRemote {
    private ServiceTestRemote() { }
    static void configure(final Map<String, String> values, final List<ServiceSpec> selected) throws Exception {
        String file = System.getProperty("service.test.settingsFile");
        if (file == null || file.isBlank()) throw new IllegalArgumentException(
                "Kafka assembly tests require -Dservice.test.settingsFile=<protected settings file>; see README");
        var external = ServiceSettings.load(Path.of(file));
        for (var spec : selected) {
            String key = spec.id() + ".rpc.credentialsFile";
            if (values.containsKey(key)) values.put(key, external.text(key));
            for (String candidate : java.util.List.copyOf(values.keySet())) {
                if (candidate.startsWith(spec.id() + ".stateQuery.") && candidate.endsWith(".credentialsFile")) {
                    values.put(candidate, external.text(candidate));
                }
            }
        }
    }
}
''';

String serviceRemoteAssemblyTestJava(
        {required bool ordinaryCalls,
        ServiceCallLink? typedCall,
        bool discovery = false,
        bool discoveredCalls = false}) =>
    _remoteAssemblyTest
        .replaceAll(
            '@ORDINARY_TEST@',
            [
              if (ordinaryCalls) _remoteTest(excludeTyped: typedCall != null),
              if (typedCall != null) _remoteTest(call: typedCall),
            ].join('\n'))
        .replaceAll('@FIXED_ONLY@',
            discoveredCalls ? ' && !value.discoverTarget()' : '')
        .replaceAll(
            '@DISCOVERY_TEST_CONFIGURATION@', discoveryTestSetup(discovery));

const _remoteAssemblyTest = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.nio.file.Files;
import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 使用真实Kafka验证生成组合；另以独立JVM验收进程隔离，不将本测试称为跨进程证明。 @author zn */
class ServiceRemoteAssemblyTest {
    @TempDir java.nio.file.Path temporary;
    @Test void invalidMaterialsAndEnvelopeFailBeforeBusinessOrResources() throws Exception {
        var defaults = ServiceSettings.load(null);
        assertTrue(ServiceRemoteRuntime.prepare(java.util.List.of(), defaults, Map.of()).isEmpty());
        assertThrows(RuntimeException.class, () -> ServiceRemoteRuntime.prepare(ServiceApplication.SERVICES, defaults, Map.of()));
        var link = ServiceCallRuntime.links().stream().filter(ServiceCallRuntime.Link::remote).findFirst().orElseThrow();
        var values = new LinkedHashMap<>(defaults.snapshot());
        values.put(link.source() + ".runtime.rpc.connection.bufferBytes", "16384");
        assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(values));
        assertThrows(IllegalArgumentException.class, () -> ServiceRemoteRuntime.decode(new byte[]{(byte) 0xc3, (byte) 0x28}));
        assertThrows(IllegalArgumentException.class, () -> ServiceRemoteRuntime.decode(new byte[ServiceJson.TEXT_BYTES + 1]));
        var settings = configured();
        for (var process : ServiceProcesses.ASSIGNMENTS.keySet()) {
            var broken = new LinkedHashMap<>(settings.snapshot());
            for (var spec : ServiceProcesses.services(process)) if (broken.containsKey(spec.id() + ".rpc.credentialsFile")) {
                broken.put(spec.id() + ".rpc.credentialsFile", temporary.resolve("missing-deployment.properties").toString());
            }
            if (broken.equals(settings.snapshot())) continue;
            var calls = new java.util.concurrent.atomic.AtomicInteger();
            var invalid = ServiceSettings.checked(broken);
            assertThrows(RuntimeException.class, () -> ServiceApplication.forProcess(process, invalid,
                    id -> { calls.incrementAndGet(); return DefaultServiceBusiness::new; },
                    id -> { calls.incrementAndGet(); return new ServiceRules() { }; }));
            assertEquals(0, calls.get());
        }
    }
    @ORDINARY_TEST@
    private static ServiceCallContext context() {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
        return new ServiceCallContext(() -> Math.max(0, deadline - System.nanoTime()), null);
    }
    private ServiceSettings configured() throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        ServiceTestRemote.configure(values, ServiceApplication.SERVICES);@DISCOVERY_TEST_CONFIGURATION@
        var bytes = new byte[32]; new java.security.SecureRandom().nextBytes(bytes);
        String hash = java.util.HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256").digest(bytes));
        var credentials = temporary.resolve("subjects.txt"); Files.writeString(credentials, "alice\t" + hash + "\n");
        for (var spec : ServiceApplication.SERVICES) if (spec.remote()) values.put(spec.id() + ".credentialsFile", credentials.toString());
        ServiceTestTls.configure(values, temporary, ServiceApplication.SERVICES);
        return ServiceSettings.checked(values);
    }
}
''';

String _remoteTest({ServiceCallLink? call, bool excludeTyped = false}) {
  final contract = call?.operationContract;
  final modulePort = call?.targetModuleRef == null
      ? null
      : jsonEncode(call!.portLink!.targetPortRef);
  final template = _remoteTestTemplate
      .replaceFirst(
          '@HANDLER_START@',
          modulePort == null
              ? 'var registered = calls.register(spec.id(), '
              : 'var handler = ')
      .replaceFirst(
          '@HANDLER_END@',
          modulePort == null
              ? ', Set.of("alice"));'
              : _moduleRegistration.replaceFirst('@PORT@', modulePort));
  if (contract == null) {
    final filter = excludeTyped
        ? ' && ServiceOperationDispatch.binding(value.id()) == null'
        : '';
    return template
        .replaceAll('@TEST_NAME@',
            'declaredReadOnlyCallUsesKafkaTrustedSubjectTraceAndOriginalDeadline')
        .replaceAll('@LINK_FILTER@',
            'value.remote() && value.stateDomainRef() == null@FIXED_ONLY@$filter')
        .replaceAll('@TYPED_SETUP@', '')
        .replaceAll('@OUTBOUND_BODY@', 'request')
        .replaceAll('@WAIT@', 'request.has("wait")')
        .replaceAll('@TARGET_RESULT@', _legacyTargetResult)
        .replaceAll('@REQUEST@',
            'var body = new JsonObject(); body.addProperty("operation", link.operations().iterator().next());')
        .replaceAll('@ASSERT_RESULT@', _legacyResultAssertions)
        .replaceAll('@FORBIDDEN@',
            'var forbidden = new JsonObject(); forbidden.addProperty("operation", "not-selected");')
        .replaceAll('@HOLD@', 'body.addProperty("wait", true);')
        .replaceAll('@RELEASE@', 'new JsonObject()');
  }
  String envelope(Map<String, Object> data) =>
      'ServiceJson.parse(${jsonEncode(jsonEncode(data))})';
  final request = envelope({
    'operation': contract.wireOperation,
    'payload': operationProbeFields(contract.request),
  });
  final response =
      envelope({'payload': operationProbeFields(contract.response)});
  return template
      .replaceAll(
          '@TEST_NAME@', 'typedReadOnlyCallUsesKafkaAndValidatesItsContract')
      .replaceAll('@LINK_FILTER@', 'value.id().equals(${jsonEncode(call!.id)})')
      .replaceAll('@TYPED_SETUP@', _typedTestSetup)
      .replaceAll('@OUTBOUND_BODY@', 'request.getAsJsonObject("bound")')
      .replaceAll('@WAIT@', 'hold.get()')
      .replaceAll('@TARGET_RESULT@',
          'receivedTrace.set(context.traceId());\n                    return CompletableFuture.completedFuture($response);')
      .replaceAll('@REQUEST@',
          'var body = new JsonObject(); body.add("bound", $request);')
      .replaceAll('@ASSERT_RESULT@',
          'assertEquals($response, response);\n            assertEquals(captured.get().traceId(), receivedTrace.get());')
      .replaceAll('@FORBIDDEN@', _typedForbidden)
      .replaceAll('@HOLD@', 'hold.set(true);')
      .replaceAll('@RELEASE@', response);
}

const _legacyTargetResult =
    r'''var result = new JsonObject(); result.addProperty("trace", context.traceId());
                    result.addProperty("service", spec.id()); return CompletableFuture.completedFuture(result);''';

const _legacyResultAssertions =
    r'''assertEquals(link.target(), response.get("service").getAsString());
            assertEquals(captured.get().traceId(), response.get("trace").getAsString());''';

const _typedTestSetup = r'''
        var hold = new java.util.concurrent.atomic.AtomicBoolean();
        var receivedTrace = new java.util.concurrent.atomic.AtomicReference<String>();''';

const _typedForbidden = r'''var forbidden = body.deepCopy();
            forbidden.getAsJsonObject("bound").remove("payload");''';

const _moduleRegistration = r''';
                boolean targetRole = spec.id().equals(link.target());
                var registered = calls.register(spec.id(), targetRole ? (subject, request) -> {
                    throw new AssertionError("module request reached role fallback");
                } : handler, Set.of("alice"));
                if (targetRole) {
                    var ports = new ServiceRequestPorts(spec.id());
                    ports.bind(@PORT@, link.operations().iterator().next(), handler);
                    calls.requestPorts(spec.id(), ports.seal());
                }''';

const _remoteTestTemplate = r'''    @Test void @TEST_NAME@() throws Exception {
        var link = ServiceCallRuntime.links().stream().filter(value -> @LINK_FILTER@).findFirst().orElseThrow();
        var values = new LinkedHashMap<>(configured().snapshot());
        values.put(link.source() + ".runtime.rpc.maxInflight", "1");
        var settings = ServiceSettings.checked(values);
        var calls = new ServiceCallRuntime(settings);
        var executions = new LinkedHashMap<String, ZeroRuntimeExecutors>();
        var credentials = new LinkedHashMap<String, ServiceCredentials>();
        var captured = new java.util.concurrent.atomic.AtomicReference<ServiceCallContext>();
        var targetCalls = new java.util.concurrent.atomic.AtomicInteger();
        var work = new CompletableFuture<JsonObject>();
        var entered = new CompletableFuture<Void>();@TYPED_SETUP@
        ServiceRemoteRuntime remote = null;
        try {
            ServiceBusiness caller = null;
            for (var spec : ServiceApplication.SERVICES) if (spec.remote()) {
                var execution = ZeroRuntimeExecutors.remoteIo("test-" + spec.id(), Duration.ofSeconds(5));
                executions.put(spec.id(), execution);
                credentials.put(spec.id(), ServiceCredentials.load(settings.text(spec.id() + ".credentialsFile"), 10));
                @HANDLER_START@ServiceBusiness.asynchronous((subject, request, context) -> {
                    assertEquals("alice", subject);
                    if (spec.id().equals(link.source())) { captured.set(context); return context.call(link.id(), @OUTBOUND_BODY@); }
                    assertEquals(link.target(), spec.id()); assertFalse(context.traceId().isBlank());
                    targetCalls.incrementAndGet();
                    if (@WAIT@) { entered.complete(null); return work; }
                    @TARGET_RESULT@
                })@HANDLER_END@
                calls.executor(spec.id(), execution.remoteIoExecutor());
                if (spec.id().equals(link.source())) caller = registered;
            }
            // 仅本组件测试把两个进程的peer装在同一JVM；真实根仍拒绝合并物理进程。
            var startups = new LinkedHashMap<String, ServiceProcesses.Startup>();
            for (var spec : ServiceApplication.SERVICES) if (spec.remote()) startups.putAll(ServiceProcesses.startup(java.util.List.of(spec)));
            remote = new ServiceRemoteRuntime(ServiceRemoteRuntime.prepare(ServiceApplication.SERVICES, settings, startups), executions, credentials);
            calls.remote(remote); remote.bind(calls); calls.publish();
            @REQUEST@
            var response = caller.executeAsync("alice", body, context()).toCompletableFuture().get(5, TimeUnit.SECONDS);
            @ASSERT_RESULT@
            assertThrows(IllegalStateException.class, () -> captured.get().call(link.id(), body));
            final var active = caller;
            assertThrows(RuntimeException.class, () -> active.executeAsync("not-allowed", body, context()).toCompletableFuture().join());
            assertEquals(1, targetCalls.get());
            @FORBIDDEN@
            assertThrows(RuntimeException.class, () -> active.executeAsync("alice", forbidden, context()).toCompletableFuture().join());
            assertEquals(1, targetCalls.get());
            @HOLD@
            var observer = caller.executeAsync("alice", body, context()).toCompletableFuture();
            entered.get(5, TimeUnit.SECONDS); observer.cancel(false);
            var overloaded = assertThrows(java.util.concurrent.ExecutionException.class,
                    () -> active.executeAsync("alice", body, context()).toCompletableFuture().get(5, TimeUnit.SECONDS));
            assertEquals(ServiceCallContext.AdmissionFailure.OUTBOUND_CAPACITY_EXCEEDED,
                    ((group.zn.zero.core.error.ZeroException) overloaded.getCause()).errorCode());
            var deadlines = calls.seal(); remote.stop();
            assertThrows(IllegalStateException.class, () -> calls.await(link.target(), System.nanoTime()));
            work.complete(@RELEASE@);
            for (var entry : deadlines.entrySet()) { calls.await(entry.getKey(), entry.getValue()); remote.await(entry.getKey(), entry.getValue()); }
            assertEquals(2, targetCalls.get()); remote.close(); remote.close();
        } finally {
            work.complete(@RELEASE@); calls.seal();
            try { if (remote != null) remote.close(); }
            finally { for (var execution : new java.util.ArrayList<>(executions.values()).reversed()) execution.close(); }
        }
    }
''';
