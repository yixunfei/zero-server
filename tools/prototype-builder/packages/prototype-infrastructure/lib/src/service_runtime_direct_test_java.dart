import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'service_operation_test_java.dart';

String serviceDirectTestSupportJava(ServiceAssemblyPlan plan) {
  final encrypted = plan.directCalls.where((call) => call.transport.encrypted);
  final addresses = {
    for (final call in encrypted)
      ...call.direct!.addressProperties(call.target).keys,
  };
  final signing =
      plan.directCalls.expand(ServiceMaterialReference.directSigningKeys);
  final tls = encrypted.expand(ServiceMaterialReference.callKeys).toSet()
    ..removeAll(signing);
  final crossPorts = {
    for (final call in encrypted.where(plan.requiresNonLoopback))
      '${call.target}.${plan.directListenerKind(call.transport)}.port',
  };
  final staticTargets = <String, Set<String>>{};
  for (final call in plan.directCalls) {
    if (call.staticDirectoryKey case final key?) {
      staticTargets.putIfAbsent(key, () => {}).add(call.target);
    }
  }
  final replicas = plan.staticReplicas;
  final hasReplicas = replicas.isNotEmpty;
  final replicaSetup = hasReplicas ? '''
        var replicas = new java.util.LinkedHashMap<String, List<String>>();
${replicas.map((replica) =>
    '        replica(values, used, replicas, ${jsonEncode(replica.service)}, '
    '${jsonEncode(replica.memberKey)}, List.of(${_literals(_fixtureMembers(replica.group))}));').join('\n')}''' : '';
  return _support
      .replaceAll('@KEYS@', _literals(signing))
      .replaceAll(
          '@PORTS@',
          plan.directCalls
              .map((call) =>
                  '${call.target}.${plan.directListenerKind(call.transport)}.port')
              .toSet()
              .map(jsonEncode)
              .join(', '))
      .replaceAll('@TLS_FIXTURE@', encrypted.isEmpty ? '' : _tlsFixture)
      .replaceAll('@STATIC_DIRECTORIES@', replicaSetup + staticTargets.entries.map((entry) =>
          '''
        staticDirectory(values, temporary, ${jsonEncode(entry.key)}, List.of(${_literals(entry.value)})${hasReplicas ? ', replicas' : ''});''').join()
          + [...plan.nacosReplicas, ...plan.leaseReplicas].map((replica) =>
              '\n        values.put(${jsonEncode(replica.memberKey)}, ${jsonEncode(_fixtureMembers(replica.group).first)});').join())
      .replaceAll('@STATIC_DIRECTORY_FIXTURE@',
          staticTargets.isEmpty ? '' : _staticDirectoryFixture
            .replaceAll('@FIXTURE_REPLICAS_PARAMETER@',
                hasReplicas ? ', final Map<String, List<String>> replicas' : '')
            .replaceAll('@FIXTURE_DIRECTORY_LINES@', hasReplicas
                ? 'targets.stream().flatMap(target -> replicas.getOrDefault(target, List.of(target + "=127.0.0.1:" + values.get(target + ".tcpRpc.port"))).stream()).toList()'
                : 'targets.stream().map(target -> target + "=127.0.0.1:" + values.get(target + ".tcpRpc.port")).toList()')
            .replaceAll('@FIXTURE_REPLICA_SETUP@', hasReplicas ? _replicaFixture : ''))
      .replaceAll('@ADDRESSES@', _literals(addresses))
      .replaceAll(
          '@CROSS_PORTS@',
          crossPorts.isEmpty
              ? ''
              : _crossPortSetup.replaceAll('@KEYS@', _literals(crossPorts)))
      .replaceAll(
          '@CHOOSE_PORT@',
          crossPorts.isEmpty
              ? 'port()'
              : 'crossPorts.contains(portKey) ? port(crossHost) : port()')
      .replaceAll(
          '@CROSS_ADDRESSES@',
          crossPorts.isEmpty
              ? ''
              : _crossAddressSetup.replaceAll(
                  '@KEYS@', _literals(plan.nonLoopbackDirectAddresses)))
      .replaceAll(
          '@CROSS_TEST_ADDRESS@', crossPorts.isEmpty ? '' : _crossTestAddress)
      .replaceAll('@TLS_KEYS@', _literals(tls));
}

Iterable<String> _fixtureMembers(StatelessReplicaGroup group) {
  if (group.memberWeights.isEmpty) return group.members;
  final primary = group.members.reduce((best, member) =>
      group.memberWeights[member]! > group.memberWeights[best]! ? member : best);
  return [primary, ...group.members.where((member) => member != primary)];
}

String _literals(Iterable<String> values) => values.map(jsonEncode).join(', ');

String serviceDirectTestClass(ServiceCallTransport transport,
        {bool typed = false}) =>
    'Service${switch (transport) {
      ServiceCallTransport.http => 'Http',
      ServiceCallTransport.https => 'Https',
      ServiceCallTransport.grpc => 'Grpc',
      ServiceCallTransport.grpcTls => 'GrpcTls',
      ServiceCallTransport.tcp => 'Tcp',
      ServiceCallTransport.websocket => 'WebSocket',
      _ => throw StateError('invalid direct transport'),
    }}${typed ? 'Operation' : ''}AssemblyTest';

String serviceDirectAssemblyTestJava(
    ServiceAssemblyPlan plan, ServiceCallLink call) {
  final grpc = call.transport.grpcFamily;
  final websocket = call.transport == ServiceCallTransport.websocket;
  final framed = call.transport.frameFamily;
  final tls = call.transport.encrypted;
  final anyTls = plan.directCalls.any((call) => call.transport.encrypted);
  final contract = call.operationContract;
  final modulePort = call.targetModuleRef == null
      ? null
      : jsonEncode(call.portLink!.targetPortRef);
  final crossAddressKeys = plan.directCalls
      .where((other) =>
          other.transport == call.transport && plan.requiresNonLoopback(other))
      .expand((other) => other.direct!.addressProperties(other.target).keys)
      .toSet();
  return _test
      .replaceFirst('@TARGET_HANDLER_START@',
          modulePort == null ? 'target.register(spec.id(), ' : 'var handler = ')
      .replaceFirst('@TARGET_HANDLER_END@',
          modulePort == null ? ', Set.of("alice"));' : _moduleHandlerSetup
              .replaceAll('@PORT@', modulePort))
      .replaceAll(
          '@RESULT_BODY@',
          contract == null
              ? _legacyResult
              : 'var result = ServiceJson.parse(${_probeJson({
                      'payload': operationProbeFields(contract.response)
                    })});')
      .replaceAll(
          '@CALL_BODY@',
          contract == null
              ? _legacyCall
              : _typedCall
                  .replaceFirst(
                      '@REQUEST@',
                      _probeJson({
                        'operation': contract.wireOperation,
                        'payload': operationProbeFields(contract.request),
                      }))
                  .replaceFirst(
                      '@RESPONSE@',
                      _probeJson({
                        'payload': operationProbeFields(contract.response)
                      })))
      .replaceAll('@INVALID_PAYLOAD@', contract == null ? '' : _invalidPayload)
      .replaceAll('@CLASS@',
          serviceDirectTestClass(call.transport, typed: contract != null))
      .replaceAll('@KIND@', jsonEncode(call.transport.name))
      .replaceAll(
          '@METHOD@',
          grpc
              ? '"Inspect"'
              : framed
                  ? '"FRAME"'
                  : '"POST"')
      .replaceAll('@PATH@', grpc ? '"/quality.Service/Inspect"' : '"/quality"')
      .replaceAll(
          '@RAW_CLIENT@',
          switch (call.transport) {
            ServiceCallTransport.tcp => _tcpClient,
            ServiceCallTransport.websocket => _websocketClient,
            _ => grpc ? _grpcClient : _httpClient,
          })
      .replaceAll(
          '@GRPC_ARGUMENT_STATUS@',
          grpc && contract != null
              ? '\n                    case INVALID_ARGUMENT -> 400;'
              : '')
      .replaceAll('@WIRE_ARGS@', tls ? ', settings' : '')
      .replaceAll(
          '@WIRE_SETTINGS@', tls ? ', final ServiceSettings settings' : '')
      .replaceAll(
          '@START_FAILURE@',
          grpc
              ? 'IllegalStateException'
              : 'group.zn.zero.core.error.ZeroException')
      .replaceAll(
          '@START_FAILURE_CODE@',
          grpc
              ? ''
              : '\n                assertEquals("ZERO-NET-START-FAILED", failure.code());')
      .replaceAll(
          '@GRPC_SECURITY@',
          tls
              ? '.sslContext(ServiceGrpcEndpoint.clientTls(ServiceDirectTls.loadTrust(settings, TRUST)))'
              : '.usePlaintext()')
      .replaceAll(
          '@HTTP_SECURITY@',
          tls
              ? '.sslContext(ServiceDirectTls.httpClient(ServiceDirectTls.loadTrust(settings, TRUST)))'
              : '')
      .replaceAll('@SCHEME@', tls ? 'https' : 'http')
      .replaceAll('@TLS_FIELDS@', tls ? _tlsFields : '')
      .replaceAll('@TLS_PREFLIGHT_TEST@', tls ? _tlsPreflightTest : '')
      .replaceAll('@TLS_ADDRESS_TEST@', tls ? _tlsAddressTest : '')
      .replaceAll(
          '@LISTENER_PREFLIGHT_TEST@',
          plan.endpoints[call.target]?.isNotEmpty == true
              ? _listenerPreflightTest.replaceAll(
                  '@WILDCARD_OVERRIDE@',
                  tls
                      ? '\n        values.put(direct + ".listenAddress", "::");'
                      : '')
              : '')
      .replaceAll(
          '@CROSS_ADDRESS_TEST@',
          crossAddressKeys.isEmpty
              ? ''
              : _crossAddressTest.replaceAll(
                  '@KEYS@', _literals(crossAddressKeys)))
      .replaceAll('@TLS_DESTINATION_TEST@', tls ? _tlsDestinationTest : '')
      .replaceAll('@TCP_FRAME_TEST@', framed ? _tcpFrameTest : '')
      .replaceAll('@WEBSOCKET_TEST@', websocket ? _websocketTest : '')
      .replaceAll(
          '@PREPARED_WEBSOCKET@',
          plan.directCalls.any(
                  (call) => call.transport == ServiceCallTransport.websocket)
              ? ', 1200, 1200'
              : '')
      .replaceAll('@LISTENER_KIND@',
          plan.directListenerKind(call.transport) == call.transport.name
              ? 'KIND'
              : jsonEncode(plan.directListenerKind(call.transport)))
      .replaceAll(
          '@PREPARED_TLS@',
          tls
              ? ', ServiceDirectTls.load(role, KIND, outbound, inbound, settings)'
              : anyTls
                  ? ', null'
                  : '')
      .replaceAll('@SOURCE@', jsonEncode(call.source))
      .replaceAll('@TARGET@', jsonEncode(call.target))
      .replaceAll('@CALL@', jsonEncode(call.id))
      .replaceAll('@OPERATION@', jsonEncode(call.direct!.operation))
      .replaceAll('@SOURCE_PROCESS@', jsonEncode(plan.processFor(call.source)))
      .replaceAll('@TARGET_PROCESS@', jsonEncode(plan.processFor(call.target)));
}

String _probeJson(Map<String, Object> value) => jsonEncode(jsonEncode(value));

const _legacyResult = r'''var result = new JsonObject();
                    result.addProperty("subject", subject);
                    result.add("request", request.deepCopy());''';

const _legacyCall =
    r'''var body = new JsonObject(); body.addProperty("operation", OPERATION); body.addProperty("query", "房间");
            long end = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
            var result = java.util.Objects.requireNonNull(entry).executeAsync("alice", body,
                    new ServiceCallContext(() -> end - System.nanoTime(), null)).toCompletableFuture().get(6, TimeUnit.SECONDS);
            assertEquals("alice", result.get("subject").getAsString());
            assertEquals(body, result.getAsJsonObject("request"));''';

const _moduleHandlerSetup = r''';
                target.register(spec.id(), (subject, request) -> {
                    throw new AssertionError("module request reached role fallback");
                }, Set.of("alice"));
                if (spec.id().equals(TARGET)) {
                    var ports = new ServiceRequestPorts(spec.id());
                    assertThrows(IllegalArgumentException.class, () -> ports.bind("unknown", OPERATION, handler));
                    assertThrows(IllegalArgumentException.class, () -> ports.bind(@PORT@, "unknown", handler));
                    ports.bind(@PORT@, OPERATION, handler);
                    assertThrows(IllegalArgumentException.class, () -> ports.bind(@PORT@, OPERATION, handler));
                    target.requestPorts(spec.id(), ports.seal());
                    assertThrows(IllegalStateException.class, () -> ports.bind(@PORT@, OPERATION, handler));
                }''';

const _typedCall = r'''var body = ServiceJson.parse(@REQUEST@);
            long end = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
            var link = ServiceCallRuntime.links().stream().filter(item -> LINK.equals(item.id())).findFirst().orElseThrow();
            // This transport fixture uses its own fixed test route and deadline.
            var result = sender.call(link, "alice", body, new ServiceCallContext(() -> end - System.nanoTime(), null), "")
                    .toCompletableFuture().get(6, TimeUnit.SECONDS);
            assertEquals(ServiceJson.parse(@RESPONSE@), result);''';

const _invalidPayload = r'''
            var invalid = body.deepCopy();
            invalid.addProperty("payload", "invalid");
            byte[] invalidBytes = ServiceDirectProof.encode(invalid);
            var invalidMessage = message(invalidBytes);
            assertEquals(400, client.status(route.path(), invalidBytes,
                    callerProof.sign(route, false, "alice", invalidMessage)));
            assertEquals(1, actual.get());
''';

const _support = r'''package group.zn.zero.prototype;

import java.io.IOException;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.SecureRandom;
import java.util.List;
import java.util.Map;

/** 只为独立 JUnit 使用临时端口与随机材料。 @author zn */
final class ServiceTestDirect {
    private ServiceTestDirect() { }
    static void configure(final Map<String, String> values, final Path temporary) throws Exception {
        var material = key(temporary);
        var used = new java.util.HashSet<Integer>();
@CROSS_PORTS@        for (String portKey : List.of(@PORTS@)) {
            int port;
            do { port = @CHOOSE_PORT@; } while (!used.add(port));
            values.put(portKey, Integer.toString(port));
        }
        for (String key : List.of(@KEYS@)) values.put(key, material.toString());@STATIC_DIRECTORIES@@TLS_FIXTURE@
    }
    static Path key(final Path temporary) throws IOException {
        var file = Files.createTempFile(temporary, "http-test-", ".key");
        byte[] bytes = new byte[32];
        new SecureRandom().nextBytes(bytes);
        try { Files.write(file, bytes); }
        finally { java.util.Arrays.fill(bytes, (byte) 0); }
        return file;
    }
    static int port() throws IOException {
        return port(InetAddress.getByName("127.0.0.1"));
    }
    private static int port(final InetAddress address) throws IOException {
        try (var socket = new ServerSocket(0, 1, address)) { return socket.getLocalPort(); }
    }
@CROSS_TEST_ADDRESS@@STATIC_DIRECTORY_FIXTURE@
}
''';

const _staticDirectoryFixture = r'''
    private static void staticDirectory(final Map<String, String> values, final Path temporary,
            final String key, final List<String> targets@FIXTURE_REPLICAS_PARAMETER@) throws IOException {
        var file = Files.createTempFile(temporary, "static-directory-", ".properties");
        var lines = @FIXTURE_DIRECTORY_LINES@;
        Files.write(file, lines);
        values.put(key, file.toString());
    }@FIXTURE_REPLICA_SETUP@
''';

const _replicaFixture = r'''
    private static void replica(final Map<String, String> values, final java.util.Set<Integer> used,
            final Map<String, List<String>> replicas, final String service, final String key,
            final List<String> members) throws IOException {
        var lines = new java.util.ArrayList<String>();
        values.put(key, members.getFirst());
        int address = Integer.parseInt(values.get(service + ".tcpRpc.port"));
        for (var member : members) {
            lines.add(service + "@" + member + "=127.0.0.1:" + address);
            if (lines.size() < members.size()) {
                do { address = port(); } while (!used.add(address));
            }
        }
        replicas.put(service, List.copyOf(lines));
    }''';

const _crossPortSetup = '''
        var crossHost = crossNodeTestAddress();
        var crossPorts = java.util.Set.of(@KEYS@);
''';

const _crossAddressSetup = '''
        for (String key : List.of(@KEYS@)) {
            // 组合根测试只启动直连端点，真实协议测试用独立的回环路由。
            values.put(key, key.endsWith(".listenAddress") ? crossHost.getHostAddress() : "192.0.2.1");
        }
''';

const _crossTestAddress = r'''
    /** 选当前机器的单个有效地址。只有回环或链路本地接口时使用 IPv4 通配。 */
    private static InetAddress crossNodeTestAddress() throws IOException {
        var selected = java.net.NetworkInterface.networkInterfaces()
                .flatMap(java.net.NetworkInterface::inetAddresses)
                .filter(address -> !address.isLoopbackAddress() && !address.isLinkLocalAddress()
                        && !address.isAnyLocalAddress() && !address.isMulticastAddress())
                .min(java.util.Comparator.comparingInt(address -> address.isSiteLocalAddress() ? 0 : 1));
        return selected.isPresent() ? InetAddress.getByAddress(selected.orElseThrow().getAddress())
                : InetAddress.getByName("0.0.0.0");
    }
''';

const _tlsFixture = r'''
        for (String key : List.of(@ADDRESSES@)) values.put(key, "127.0.0.1");
@CROSS_ADDRESSES@        var identity = ServiceTestTls.identity(temporary);
        var trust = temporary.resolve("tls-test.pem");
        String pem = java.util.Base64.getMimeEncoder(64, new byte[] {'\n'}).encodeToString(identity.certificate().getEncoded());
        Files.writeString(trust, "-----BEGIN CERTIFICATE-----\n" + pem + "\n-----END CERTIFICATE-----\n");
        for (String key : List.of(@TLS_KEYS@)) {
            var file = key.endsWith(".keyStoreFile") ? identity.store()
                    : key.endsWith(".passwordFile") ? identity.password() : trust;
            values.put(key, file.toString());
        }''';

const _test = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 真实回环请求与签名边界。固定测试路由的期限独立于用户设计的时间预算。 @author zn */
class @CLASS@ {
    private static final String SOURCE = @SOURCE@, TARGET = @TARGET@, LINK = @CALL@, OPERATION = @OPERATION@;
    private static final String KIND = @KIND@;
    private static final String OUTBOUND = SOURCE + "." + KIND + "." + LINK + ".outbound.credentialsFile";
    private static final String INBOUND = TARGET + "." + KIND + "." + LINK + ".inbound.credentialsFile";@TLS_FIELDS@
    @TempDir Path temporary;
@TLS_ADDRESS_TEST@
@CROSS_ADDRESS_TEST@@LISTENER_PREFLIGHT_TEST@    @Test void rejectsInvalidKeyAndLoadsOnlySelectedSide() throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        ServiceTestDirect.configure(values, temporary);
        var subjects = temporary.resolve("allowed");
        Files.writeString(subjects, "alice\t" + "a".repeat(64) + "\n");
        // 此处直接检查已选服务材料预检，其他选配模块不需要真实基础设施。
        var selected = ServiceProcesses.services(@SOURCE_PROCESS@);
        var identity = ServiceCredentials.load(subjects.toString(), 10);
        var identities = new LinkedHashMap<String, ServiceCredentials>();
        selected.forEach(spec -> identities.put(spec.id(), identity));
        var missing = temporary.resolve("missing.key");
        var oversized = Files.write(temporary.resolve("oversized.key"), new byte[33]);
        var undersized = Files.write(temporary.resolve("undersized.key"), new byte[31]);
        for (String value : new String[] {"", "relative.key", missing.toString(), oversized.toString(), undersized.toString()}) {
            values.put(OUTBOUND, value);
            var settings = ServiceSettings.checked(values);
            assertThrows(java.io.IOException.class, () -> ServiceDirectRuntime.prepare(selected, settings, identities));
        }
        values.put(OUTBOUND, ServiceTestDirect.key(temporary).toString());
        values.put(INBOUND, missing.toString());
        var settings = ServiceSettings.checked(values);
        assertTrue(ServiceDirectRuntime.prepare(selected, settings, identities).containsKey(new ServiceDirectRuntime.PeerKey(SOURCE, KIND)));
        @TLS_PREFLIGHT_TEST@
        values.put(TARGET + "." + @LISTENER_KIND@ + ".port", "0");
        assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(values));
    }

    @Test void dispatchesSignedJsonAndRejectsTamperingAndReplay() throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        ServiceTestDirect.configure(values, temporary);
        var settings = ServiceSettings.checked(values);
        var callerProof = ServiceDirectProof.load(settings, OUTBOUND);
        var targetProof = ServiceDirectProof.load(settings, INBOUND);
        var route = new ServiceDirectRuntime.Route(LINK, SOURCE, TARGET, KIND, @METHOD@, @PATH@, ServiceTestDirect.port(), 4000,
                OPERATION, "outbound", "inbound");
        var target = new ServiceCallRuntime(settings);
        var source = new ServiceCallRuntime(settings);
        var actual = new java.util.concurrent.atomic.AtomicInteger();
        try (var execution = ZeroRuntimeExecutors.remoteIo("direct-http-test");
                var receiver = runtime(TARGET, target, execution, route, targetProof@WIRE_ARGS@);
                var sender = runtime(SOURCE, source, execution, route, callerProof@WIRE_ARGS@);
                var client = new WireClient(route.port()@WIRE_ARGS@)) {
            for (var spec : ServiceProcesses.services(@TARGET_PROCESS@)) {
                @TARGET_HANDLER_START@ServiceBusiness.asynchronous((subject, request, context) -> {
                    actual.incrementAndGet();
                    @RESULT_BODY@
                    return CompletableFuture.completedFuture(result);
                })@TARGET_HANDLER_END@
                target.executor(spec.id(), execution.remoteIoExecutor());
            }
            ServiceBusiness entry = null;
            for (var spec : ServiceProcesses.services(@SOURCE_PROCESS@)) {
                var registered = source.register(spec.id(), ServiceBusiness.asynchronous((subject, request, context) ->
                        context.call(LINK, request)), Set.of("alice"));
                if (spec.id().equals(SOURCE)) entry = registered;
                source.executor(spec.id(), execution.remoteIoExecutor());
            }
            target.direct(receiver); source.direct(sender);
            receiver.start(); sender.start(); target.publish(); source.publish();
            assertEquals(route.port(), receiver.port(TARGET, KIND));
            assertEquals(-1, sender.port(SOURCE, KIND));
            @CALL_BODY@
            assertEquals(1, actual.get());@INVALID_PAYLOAD@

            byte[] bytes = ServiceDirectProof.encode(body);
            assertEquals(401, client.status(route.path(), bytes, null));
            assertEquals(404, client.status("/quality.Service/Unknown", bytes, null));
            var message = message(bytes);
            String proof = callerProof.sign(route, false, "alice", message);
            assertEquals(403, client.status(route.path(), new byte[] {1}, proof));
            assertEquals(403, client.status(route.path(), bytes, callerProof.sign(route, false, "unknown", message)));
            assertEquals(403, client.status(route.path(), bytes, callerProof.sign(route, true, "alice", message)));
            @TLS_DESTINATION_TEST@@TCP_FRAME_TEST@
            assertEquals(200, client.status(route.path(), bytes, proof));
            assertEquals(409, client.status(route.path(), bytes, proof));
            assertEquals(2, actual.get());@WEBSOCKET_TEST@

            receiver.stop();
            receiver.await(TARGET, System.nanoTime() + TimeUnit.SECONDS.toNanos(3));
            assertEquals(-1, receiver.port(TARGET, KIND));
        }
        try (var rebound = new java.net.ServerSocket(route.port(), 1, java.net.InetAddress.getByName("127.0.0.1"))) {
            assertEquals(route.port(), rebound.getLocalPort());
        }
    }

    @Test void occupiedListenerReportsTheEndpointAndKeepsTheBindCause() throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        ServiceTestDirect.configure(values, temporary);
        var settings = ServiceSettings.checked(values);
        var proof = ServiceDirectProof.load(settings, INBOUND);
        String host = ServiceDirectRuntime.HOST;
        try (var socket = new java.net.ServerSocket(0, 1, java.net.InetAddress.getByName(host));
                var execution = ZeroRuntimeExecutors.remoteIo("direct-bind-test")) {
            int port = socket.getLocalPort();
            var route = new ServiceDirectRuntime.Route(LINK, SOURCE, TARGET, KIND, @METHOD@, @PATH@, port, 4000,
                    OPERATION, "outbound", "inbound");
            try (var receiver = runtime(TARGET, new ServiceCallRuntime(settings), execution, route, proof@WIRE_ARGS@)) {
                var failure = assertThrows(@START_FAILURE@.class, receiver::start);@START_FAILURE_CODE@
                String message = failure.getMessage();
                assertTrue(message.contains(route.endpointPrefix() + " at " + host + ":" + port), message);
                assertTrue(message.contains(route.endpointPrefix() + ".port"), message);
                assertEquals(route.encrypted(), message.contains(route.endpointPrefix() + ".listenAddress"), message);
                Throwable cause = failure;
                while (cause != null && !(cause instanceof java.net.BindException)) cause = cause.getCause();
                assertTrue(cause != null, failure::toString);
            }
        }
    }

    private static ServiceDirectRuntime runtime(final String role, final ServiceCallRuntime calls,
            final ZeroRuntimeExecutors execution, final ServiceDirectRuntime.Route route,
            final ServiceDirectProof proof@WIRE_SETTINGS@) throws java.io.IOException {
        var binding = new ServiceDirectRuntime.Binding(route, proof);
        var outbound = role.equals(SOURCE) ? Map.of(LINK, binding) : Map.<String, ServiceDirectRuntime.Binding>of();
        var inbound = role.equals(TARGET) ? Map.of(route.key(), binding) : Map.<String, ServiceDirectRuntime.Binding>of();
        var config = new ServiceDirectRuntime.Prepared(
                outbound, inbound, Set.of("alice"), 4, 8, 5000, 3000@PREPARED_TLS@@PREPARED_WEBSOCKET@);
        return new ServiceDirectRuntime(Map.of(new ServiceDirectRuntime.PeerKey(role, KIND), config), Map.of(role, execution), calls);
    }
    private static ServiceDirectProof.Message message(final byte[] bytes) {
        return new ServiceDirectProof.Message(UUID.randomUUID().toString(), "test", "",
                Instant.now().plusSeconds(3).truncatedTo(ChronoUnit.MILLIS), bytes);
    }
    @RAW_CLIENT@
}
''';

const _httpClient =
    r'''private static final class WireClient implements AutoCloseable {
        private final java.net.http.HttpClient client;
        private final int port;
        WireClient(final int port@WIRE_SETTINGS@) throws java.io.IOException {
            this.port = port;
            client = java.net.http.HttpClient.newBuilder().proxy(java.net.ProxySelector.of(null))@HTTP_SECURITY@.build();
        }
        int status(final String path, final byte[] bytes, final String proof) throws Exception {
            var request = java.net.http.HttpRequest.newBuilder(java.net.URI.create("@SCHEME@://127.0.0.1:" + port + path))
                    .timeout(Duration.ofSeconds(5)).header("content-type", "application/json")
                    .POST(java.net.http.HttpRequest.BodyPublishers.ofByteArray(bytes));
            if (proof != null) request.header(ServiceDirectProof.HEADER, proof);
            return client.send(request.build(), java.net.http.HttpResponse.BodyHandlers.discarding()).statusCode();
        }
        @Override public void close() { client.close(); }
    }''';

const _tcpClient =
    r'''private static final class WireClient implements AutoCloseable {
        private final int port;
        WireClient(final int port) { this.port = port; }
        int status(final String path, final byte[] bytes, final String proof) throws Exception {
            return exchange(ServiceTcpEndpoint.requestFrame(path, proof, "", bytes));
        }
        int wrongFrameVersion(final String path, final byte[] bytes, final String proof) throws Exception {
            var request = ServiceTcpEndpoint.requestFrame(path, proof, "", bytes);
            return exchange(new group.zn.zero.protocol.ProtocolFrame(
                    request.protocolId(), 2, 0, new byte[0], request.payload()));
        }
        private int exchange(final group.zn.zero.protocol.ProtocolFrame request) throws Exception {
            try (var socket = new java.net.Socket(ServiceDirectRuntime.HOST, port)) {
                socket.setSoTimeout(5000);
                ServiceTcpEndpoint.write(socket, request);
                return ServiceTcpEndpoint.readResponse(socket).status();
            }
        }
        @Override public void close() { }
    }''';

const _tcpFrameTest = r'''
            assertEquals(400, client.wrongFrameVersion(route.path(), bytes, proof));
            var wrongOperation = body.deepCopy();
            wrongOperation.addProperty("operation", OPERATION + ":other-version");
            var wrongBytes = ServiceDirectProof.encode(wrongOperation);
            assertEquals(400, client.status(route.path(), wrongBytes,
                    callerProof.sign(route, false, "alice", message(wrongBytes))));
            assertEquals(1, actual.get());''';

const _websocketTest = r'''
            client.rejectsClientPath();
            client.rejectsNonBinaryAndOversizedMessages();
            client.closesIncompleteMessage();
            assertEquals(2, actual.get());''';

const _websocketClient =
    r'''private static final class WireClient implements AutoCloseable {
        private final java.net.http.HttpClient client = java.net.http.HttpClient.newBuilder()
                .proxy(java.net.ProxySelector.of(null)).build();
        private final int port;
        WireClient(final int port) { this.port = port; }

        int status(final String path, final byte[] bytes, final String proof) throws Exception {
            return exchange(ServiceDirectFrames.requestFrame(path, proof, "", bytes));
        }

        int wrongFrameVersion(final String path, final byte[] bytes, final String proof) throws Exception {
            var request = ServiceDirectFrames.requestFrame(path, proof, "", bytes);
            return exchange(new group.zn.zero.protocol.ProtocolFrame(
                    request.protocolId(), 2, 0, new byte[0], request.payload()));
        }

        void rejectsClientPath() {
            var rejected = assertThrows(java.util.concurrent.ExecutionException.class,
                    () -> open("/services", new Reply()));
            assertTrue(rejected.getCause() instanceof java.io.IOException);
        }

        void closesIncompleteMessage() throws Exception {
            var reply = new Reply();
            var socket = open(ServiceWebSocketEndpoint.PATH, reply);
            try {
                socket.sendBinary(java.nio.ByteBuffer.wrap(new byte[] {1}), false).get(5, TimeUnit.SECONDS);
                assertTrue(reply.closed.get(5, TimeUnit.SECONDS));
                assertTrue(!reply.result.isDone());
            } finally { socket.abort(); }
        }

        void rejectsNonBinaryAndOversizedMessages() throws Exception {
            var text = new Reply();
            var socket = open(ServiceWebSocketEndpoint.PATH, text);
            try {
                socket.sendText("not a binary request", true).get(5, TimeUnit.SECONDS);
                assertTrue(text.closed.get(5, TimeUnit.SECONDS));
                assertTrue(!text.result.isDone());
            } finally { socket.abort(); }

            var large = new Reply();
            socket = open(ServiceWebSocketEndpoint.PATH, large);
            try {
                int half = ServiceDirectFrames.FRAME_BYTES / 2 + 1;
                socket.sendBinary(java.nio.ByteBuffer.allocate(half), false).get(5, TimeUnit.SECONDS);
                socket.sendBinary(java.nio.ByteBuffer.allocate(half), true).get(5, TimeUnit.SECONDS);
                assertTrue(large.closed.get(5, TimeUnit.SECONDS));
                assertTrue(!large.result.isDone());
            } finally { socket.abort(); }
        }

        private int exchange(final group.zn.zero.protocol.ProtocolFrame frame) throws Exception {
            var reply = new Reply();
            var socket = open(ServiceWebSocketEndpoint.PATH, reply);
            try {
                byte[] encoded = ServiceDirectFrames.CODEC.encode(frame);
                int split = encoded.length / 2;
                socket.sendBinary(java.nio.ByteBuffer.wrap(encoded, 0, split), false).get(5, TimeUnit.SECONDS);
                socket.sendBinary(java.nio.ByteBuffer.wrap(encoded, split, encoded.length - split), true).get(5, TimeUnit.SECONDS);
                return ServiceDirectFrames.decodeResponse(reply.result.get(5, TimeUnit.SECONDS)).status();
            } finally { socket.abort(); }
        }

        private java.net.http.WebSocket open(final String path, final Reply reply) throws Exception {
            return client.newWebSocketBuilder().connectTimeout(Duration.ofSeconds(5))
                    .buildAsync(java.net.URI.create("ws://" + ServiceDirectRuntime.HOST + ":" + port + path), reply)
                    .get(5, TimeUnit.SECONDS);
        }

        @Override public void close() { client.close(); }

        private static final class Reply implements java.net.http.WebSocket.Listener {
            private final java.io.ByteArrayOutputStream bytes = new java.io.ByteArrayOutputStream();
            private final CompletableFuture<byte[]> result = new CompletableFuture<>();
            private final CompletableFuture<Boolean> closed = new CompletableFuture<>();

            @Override public java.util.concurrent.CompletionStage<?> onBinary(final java.net.http.WebSocket peer,
                    final java.nio.ByteBuffer data, final boolean last) {
                byte[] part = new byte[data.remaining()];
                data.get(part);
                bytes.writeBytes(part);
                if (last) result.complete(bytes.toByteArray());
                peer.request(1);
                return null;
            }

            @Override public java.util.concurrent.CompletionStage<?> onClose(final java.net.http.WebSocket peer,
                    final int code, final String reason) {
                closed.complete(true);
                return null;
            }

            @Override public void onError(final java.net.http.WebSocket peer, final Throwable failure) {
                closed.complete(true);
            }
        }
    }''';

const _grpcClient =
    r'''private static final class WireClient implements AutoCloseable {
        private final io.grpc.ManagedChannel channel;
        WireClient(final int port@WIRE_SETTINGS@) throws java.io.IOException {
            channel = io.grpc.netty.shaded.io.grpc.netty.NettyChannelBuilder
                    .forAddress(ServiceDirectRuntime.HOST, port)@GRPC_SECURITY@.build();
        }
        int status(final String path, final byte[] bytes, final String proof) {
            var metadata = new io.grpc.Metadata();
            if (proof != null) metadata.put(ServiceGrpcEndpoint.ASSERTION, proof);
            var client = io.grpc.ClientInterceptors.intercept(channel, io.grpc.stub.MetadataUtils.newAttachHeadersInterceptor(metadata));
            try {
                io.grpc.stub.ClientCalls.blockingUnaryCall(client, ServiceGrpcEndpoint.descriptor(path),
                        io.grpc.CallOptions.DEFAULT.withDeadlineAfter(5, TimeUnit.SECONDS),
                        com.google.protobuf.BytesValue.of(com.google.protobuf.ByteString.copyFrom(bytes)));
                return 200;
            } catch (io.grpc.StatusRuntimeException failure) {
                return switch (failure.getStatus().getCode()) {
                    case UNAUTHENTICATED -> 401;@GRPC_ARGUMENT_STATUS@
                    case PERMISSION_DENIED -> 403;
                    case UNIMPLEMENTED -> 404;
                    case ALREADY_EXISTS -> 409;
                    default -> throw failure;
                };
            }
        }
        @Override public void close() throws InterruptedException {
            channel.shutdownNow();
            assertTrue(channel.awaitTermination(3, TimeUnit.SECONDS));
        }
    }''';

const _tlsFields = '''
    private static final String TRUST = SOURCE + "." + KIND + ".trust." + TARGET + ".certificateFile";''';

const _tlsAddressTest = '''
    @Test void normalizesTlsEndpointAddresses() {
        String prefix = TARGET + "." + KIND + ".";
        var settings = ServiceSettings.checked(Map.of(
                prefix + "listenAddress", "2001:0DB8:0:0:1:0:0:1",
                prefix + "destination", "0:0:0:0:0:FFFF:C000:0201"));
        assertEquals("2001:db8::1:0:0:1", settings.text(prefix + "listenAddress"));
        assertEquals("::ffff:192.0.2.1", settings.text(prefix + "destination"));
    }
''';

const _listenerPreflightTest = '''
    @Test void rejectsOverlappingListenersBeforeOpeningMaterialsOrFactories() throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        String ingress = ServiceEndpoints.forService(TARGET).getFirst();
        String direct = TARGET + "." + @LISTENER_KIND@;
        int candidate = 1;
        while (values.containsValue(Integer.toString(candidate))) candidate++;
        String port = Integer.toString(candidate);
        values.put(ingress + ".host", "localhost");
        values.put(ingress + ".port", port);
        values.put(direct + ".port", port);@WILDCARD_OVERRIDE@
        var settings = ServiceSettings.checked(values);
        var failure = assertThrows(IllegalArgumentException.class, () -> ServiceApplication.forProcess(@TARGET_PROCESS@, settings,
                id -> { throw new AssertionError("business factory entered before listener validation"); }));
        assertTrue(failure.getMessage().contains("listener address overlap on port " + port));
        assertTrue(failure.getMessage().contains(ingress + ".port"));
        assertTrue(failure.getMessage().contains(direct + ".port"));
    }

''';

const _crossAddressTest = '''
    @Test void rejectsLoopbackOverridesForCrossNodeListeners() {
        for (String key : java.util.List.of(@KEYS@)) {
            for (String value : java.util.List.of("127.8.9.10", "0:0:0:0:0:0:0:1", "::ffff:7f00:9", "localhost")) {
                var failure = assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(Map.of(key, value)));
                assertEquals("cross-node direct address must be non-loopback: " + key, failure.getMessage());
            }
            if (key.endsWith(".destination")) {
                var failure = assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(Map.of(key, "worker.LocalHost")));
                assertEquals("cross-node direct address must be non-loopback: " + key, failure.getMessage());
                assertEquals("127.example.test", ServiceSettings.checked(Map.of(key, "127.example.test")).text(key));
            } else {
                assertEquals("::", ServiceSettings.checked(Map.of(key, "0:0:0:0:0:0:0:0")).text(key));
            }
        }
    }

''';

const _tlsPreflightTest = '''
        values.put(TRUST, oversized.toString());
        var invalidTrust = ServiceSettings.checked(values);
        assertThrows(java.io.IOException.class, () -> ServiceDirectRuntime.prepare(selected, invalidTrust, identities));
        var invalidAddress = new LinkedHashMap<>(settings.snapshot());
        invalidAddress.put(TARGET + "." + KIND + ".destination", "https://localhost");
        assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(invalidAddress));
        invalidAddress.put(TARGET + "." + KIND + ".destination", "0.0.0.0");
        assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(invalidAddress));''';

const _tlsDestinationTest = '''
            var mismatched = new ServiceDirectRuntime.Route(LINK, SOURCE, TARGET, KIND, route.method(), route.path(),
                    route.port(), route.timeoutMillis(), OPERATION, "outbound", "inbound", route.listenAddress(), "localhost");
            assertEquals(403, client.status(route.path(), bytes, callerProof.sign(mismatched, false, "alice", message)));''';
