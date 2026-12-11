import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'service_operation_test_java.dart';
import 'service_kcp_runtime_test_java.dart';
import 'service_runtime_async_test_java.dart';
import 'service_runtime_calls_test_java.dart';
import 'service_runtime_internal_calls_test_java.dart';
import 'service_runtime_state_test_java.dart';
import 'service_runtime_discovery_test_java.dart';
import 'service_runtime_discovered_rpc_test_java.dart';

/// 独立工程中的真实连接/业务替换测试；所选外部能力使用显式测试材料。
String serviceRuntimeTestJava(ServiceAssemblyPlan plan,
    {List<ServiceDesign>? selectedServices}) {
  final services = selectedServices ?? plan.services;
  final kcp = plan.ingress.any((route) => route.transport == 'kcp');
  final web = plan.ingress.any((route) => route.transport == 'http');
  final webRoute = plan.ingress.where((route) => route.transport == 'http' &&
      services.any((service) => service.id == route.service)).firstOrNull;
  final kcpRoute = plan.ingress.where((route) => route.transport == 'kcp' &&
      services.any((service) => service.id == route.service)).firstOrNull;
  bool hasStream(String id) => (plan.endpoints[id] ?? []).any(
      (endpoint) => const {'tcp', 'websocket'}.contains(endpoint.attributes['transport']));
  final calls = plan.calls.where((call) =>
      call.transport == ServiceCallTransport.inProcess &&
      call.operationContract == null &&
      call.stateDomainRef == null &&
      services.any((s) =>
          s.id == call.source && hasStream(s.id)));
  final network = services.any((s) => (plan.endpoints[s.id] ?? []).isNotEmpty);
  final stream = services.any((s) => hasStream(s.id));
  final sameProcessOperations = plan.calls.where((call) =>
      call.transport == ServiceCallTransport.inProcess &&
      call.operationContract != null &&
      call.typedStateOwner == null &&
      services.any((s) => s.id == call.target && s.remote) &&
      services.any((s) => s.id == call.source && s.remote &&
          hasStream(s.id)));
  final onlineOperation = sameProcessOperations
      .where((call) => call.needsUserPortHandler)
      .firstOrNull ?? sameProcessOperations.firstOrNull;
  final discovered = plan.calls
      .where((call) =>
          call.discoverTarget && services.any((s) => s.id == call.source))
      .firstOrNull;
  final remote = services.any((s) => plan.kafkaBrokers.containsKey(s.id)) || plan.calls.any((c) =>
      c.transport == ServiceCallTransport.kafka &&
      services.any((s) => s.id == c.source || s.id == c.target));
  final data =
      services.any((s) => s.features.contains(OnlineCapability.userData));
  final push =
      services.any((s) => s.features.contains(OnlineCapability.statePush));
  final state = plan.stateDomains.isNotEmpty;
  final aliased = plan.materialReferences.values
      .where((reference) => reference.alias != null)
      .map((reference) => jsonEncode(reference.key))
      .toList();
  var rendered = _test
      .replaceAll(
          '@ROUND_TRIP_KEY@',
          aliased.isEmpty
              ? 'defaults.snapshot().keySet().iterator().next()'
              : 'defaults.snapshot().keySet().stream().filter(key -> !Set.of(${aliased.join(', ')}).contains(key)).findFirst().orElseThrow()')
      .replaceAll(
          '@STATE_TEST_SUPPORT@', state ? serviceStateTestFieldsJava : '')
      .replaceAll(
          '@CALL_TESTS@',
          calls.isEmpty
              ? ''
              : !hasStream(calls.first.target)
                  ? serviceInternalCallsTestsJava(calls.first)
                  : serviceCallsTestsJava(calls.first))
      .replaceAll('@ONLINE_OPERATION_TEST@', onlineOperation == null
          ? ''
          : serviceOnlineOperationTestJava(onlineOperation))
      .replaceAll(
          '@DISCOVERED_CALL_TEST@',
          discovered == null
              ? ''
              : serviceDiscoveredCallTestJava(plan, discovered))
      .replaceAll('@HAS_SETTINGS@',
          '${plan.configurations.values.any((configuration) => configuration.values.isNotEmpty) || network}')
      .replaceAll(
          '@NETWORK_TESTS@',
          stream
              ? _networkTests(
                  services.any((s) =>
                      s.remote &&
                      hasStream(s.id) &&
                      s.features.contains(OnlineCapability.statePush)),
                  services.any((s) =>
                      s.remote &&
                      hasStream(s.id) &&
                      s.features.contains(OnlineCapability.userData)))
              : network ? _networkConfiguration : '')
      .replaceAll('@KCP_TESTS@', kcpRoute == null ? '' : serviceKcpRuntimeTests(kcpRoute))
      .replaceAll('@WEB_APPLICATION_TEST@', webRoute == null ? '' : _webApplicationTestJava(webRoute))
      .replaceAll('@DATA_TEST@', data ? _dataTest : '')
      .replaceAll('@PUSH_TEST@', push ? _pushTest : '')
      .replaceAll(
          '@TLS_TESTS@',
          services.any((s) => (plan.endpoints[s.id] ?? []).any((e) =>
                  ServiceEndpointSecurity.read(e) ==
                  ServiceEndpointSecurity.tls))
              ? _tlsPreflightTests
              : '')
      .replaceAll(
          '@CLI_TEST@',
          services.any((s) => s.remote)
              ? ''
              : '''@Test void offlineMainCompletesWithoutListening() throws Exception {
        ServiceApplication.main(new String[0]);
        assertThrows(IllegalArgumentException.class, () -> ServiceApplication.main(new String[]{"a", "b"}));
    }''')
      .replaceAll(
          '@REMOTE_TEST_CONFIGURATION@',
          remote
              ? 'ServiceTestRemote.configure(values, ServiceApplication.SERVICES);'
              : '')
      .replaceAll(
          '@STATE_TEST_CONFIGURATION@',
          state
              ? 'stateTests.configure(values, ServiceApplication.SERVICES);'
              : '')
      .replaceAll('@DISCOVERY_TEST_CONFIGURATION@',
          discoveryTestSetup(plan.discoveryServices.isNotEmpty || plan.nacosDirectDirectories.isNotEmpty || plan.leaseDirectories.isNotEmpty))
      .replaceAll('.filter(ServiceSpec::remote)',
          '.filter(s -> s.remote() && !ServiceEndpoints.forService(s.id()).isEmpty())');
  if (kcp || web) {
    final allowed = [if (kcp) '!prefix.endsWith(".kcp")', if (web) '!prefix.endsWith(".http")'].join(' && ');
    rendered = rendered.replaceAll('!ServiceEndpoints.forService(s.id()).isEmpty()',
        'ServiceEndpoints.forService(s.id()).stream().anyMatch(prefix -> $allowed)');
  }
  if (kcp) {
    rendered = rendered.replaceAll('assertNotNull(bytes); }',
        'if (bytes == null) throw new java.net.SocketTimeoutException("no WebSocket response"); }');
  }
  return stateComponentTests(rendered, state);
}

const _test = r'''package group.zn.zero.prototype;

import java.nio.file.Files;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertNotNull;

/** 所选职责的独立质量契约；本机真实传输和内存，不冒充外部存储验收。 @author zn */
class ServiceRuntimeContractTest {
    @TempDir java.nio.file.Path temporary;
    @STATE_TEST_SUPPORT@
    @Test void strictJsonAndParametersRejectBeforeResources() throws Exception {
        assertEquals("x", ServiceJson.string(ServiceJson.parse("{\"a\":\"x\"}"), "a"));
        for (String invalid : new String[]{"[]", "{} trailing", "{\"a\":1,\"a\":2}", "{\"a\":NaN}", "{"}) {
            assertThrows(IllegalArgumentException.class, () -> ServiceJson.parse(invalid));
        }
        assertThrows(IllegalArgumentException.class, () -> ServiceJson.parse(" ".repeat(131073)));
        assertThrows(IllegalArgumentException.class, () -> ServiceJson.string(ServiceJson.parse("{\"a\":1}"), "a"));
        assertThrows(IllegalArgumentException.class, () -> ServiceJson.string(ServiceJson.parse("{}"), "a"));
        assertNotNull(ServiceJson.parse("{\"values\":[true,false,null,1,\"x\",{}]}"));
        assertThrows(IllegalArgumentException.class, () -> ServiceJson.parse("{\"a\":".repeat(18) + "0" + "}".repeat(18)));
        var defaults = ServiceSettings.load(null);
        assertEquals(@HAS_SETTINGS@, !defaults.snapshot().isEmpty());
        assertThrows(IllegalArgumentException.class, () -> defaults.text("missing"));
        assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(Map.of("unknown", "1")));
        for (String invalid : new String[]{"0", "-1", "1000001", "1.5", "01"}) {
            assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(Map.of("a.runtime.memory.records", invalid)));
        }
        assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(Map.of("a.runtime.unknown", "1")));
        assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(Map.of("a.tcp.host", "0.0.0.0")));
        assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(Map.of("a.tcp.port", "65536")));
        assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(Map.of(
            "a.runtime.topics.maxSubscribersPerTopic", "3", "a.runtime.topics.maxSubscriptions", "2")));
        var file = temporary.resolve("overrides.properties");
        Files.writeString(file, "unknown=1\n");
        assertThrows(IllegalArgumentException.class, () -> ServiceSettings.load(file));
        if (!defaults.snapshot().isEmpty()) {
            String first = @ROUND_TRIP_KEY@;
            Files.writeString(file, first + "=" + defaults.text(first) + "\n" + first + "=" + defaults.text(first));
            assertThrows(IllegalArgumentException.class, () -> ServiceSettings.load(file));
            Files.writeString(file, first + "=" + defaults.text(first) + "\n");
            assertEquals(defaults.text(first), ServiceSettings.load(file).text(first));
        } else {
            Files.writeString(file, "unknown=1\nunknown=1\n");
            assertEquals("duplicate configuration key",
                    assertThrows(IllegalArgumentException.class, () -> ServiceSettings.load(file)).getMessage());
            Files.writeString(file, "# no configuration selected\n");
            assertTrue(ServiceSettings.load(file).snapshot().isEmpty());
        }
        assertFalse(ServiceJson.error("EXAMPLE").get("ok").getAsBoolean());
        String escape = Character.toString((char) 92);
        assertThrows(IllegalArgumentException.class, () -> ServiceJson.parse("{\"value\":\"" + escape + "ud800\"}"));
        assertThrows(IllegalArgumentException.class, () -> ServiceJson.parse("{\"" + escape + "udc00\":1}"));
        var unicode = new com.google.gson.JsonPrimitive("中文/\"/😀");
        assertEquals(unicode.toString().getBytes(java.nio.charset.StandardCharsets.UTF_8).length, ServiceJson.encodedBytes(unicode));
        assertEquals(ServiceJson.TEXT_BYTES + 1, ServiceJson.encodedBytes(new com.google.gson.JsonPrimitive("x".repeat(ServiceJson.TEXT_BYTES))));
    }
    @DATA_TEST@
    @PUSH_TEST@
    @NETWORK_TESTS@
@KCP_TESTS@    @CALL_TESTS@@ONLINE_OPERATION_TEST@@WEB_APPLICATION_TEST@
    @DISCOVERED_CALL_TEST@
    @TLS_TESTS@
    @CLI_TEST@
}
''';

String _webApplicationTestJava(ServiceIngressPlan route) {
  final method = route.link.ingressHttp!.method;
  final call = method == 'GET'
      ? 'request.GET()'
      : 'request.header("Content-Type", "application/json").POST(java.net.http.HttpRequest.BodyPublishers.ofString(${jsonEncode(jsonEncode(operationProbeFields(route.contract.request)))}))';
  final expected = jsonEncode(jsonEncode({'payload': operationProbeFields(route.contract.response)}));
  final bind = route.targetModuleRef == null ? '' :
      'resources.bindRequestPort(${jsonEncode(route.link.targetPortRef)}, ${jsonEncode(route.contract.wireOperation)}, business);';
  return _webApplicationTest
      .replaceAll('@WEB_SERVICE@', jsonEncode(route.service))
      .replaceAll('@WEB_PATH@', jsonEncode(route.link.ingressHttp!.path))
      .replaceAll('@WEB_EXPECTED@', expected)
      .replaceAll('@WEB_BIND@', bind)
      .replaceAll('@WEB_REQUEST@', call);
}

const _webApplicationTest = r'''
    @Test void applicationStartsDeclaredWebListenerAndClosesItsBorrowedExecution() throws Exception {
        var settings = configured();
        String id = @WEB_SERVICE@;
        java.net.http.HttpClient.Builder client = java.net.http.HttpClient.newBuilder()
                .version(java.net.http.HttpClient.Version.HTTP_1_1).connectTimeout(java.time.Duration.ofSeconds(4));
        var tls = ServiceTestTls.client(settings, id + ".http");
        if (tls != null) client.sslContext(tls);
        var expected = ServiceJson.parse(@WEB_EXPECTED@);
        int port;
        try (var http = client.build(); var app = new ServiceApplication(settings, owner -> resources -> {
            if (!id.equals(owner)) return new DefaultServiceBusiness(resources);
            ServiceBusiness business = (subject, payload) -> {
                assertEquals("alice", subject);
                return expected.deepCopy();
            };
            @WEB_BIND@
            return business;
        })) {
            port = app.webPort(id);
            assertTrue(port > 0);
            assertEquals(-1, app.webPort("unselected"));
            assertEquals(-1, app.port("unselected", group.zn.zero.net.ServerType.TCP));
            assertThrows(IllegalStateException.class,
                    () -> app.executeLocal(id, new com.google.gson.JsonObject()));
            var uri = java.net.URI.create((tls == null ? "http" : "https") + "://127.0.0.1:" + port + @WEB_PATH@);
            var request = java.net.http.HttpRequest.newBuilder(uri).timeout(java.time.Duration.ofSeconds(4))
                    .header("Authorization", "Bearer " + token);
            var response = http.send(@WEB_REQUEST@.build(), java.net.http.HttpResponse.BodyHandlers.ofString());
            assertEquals(200, response.statusCode());
            assertEquals(expected, ServiceJson.parse(response.body()));
            app.close();
            assertEquals(-1, app.webPort(id));
        }
        try (var released = new java.net.ServerSocket()) {
            released.bind(new java.net.InetSocketAddress("127.0.0.1", port));
        }
    }
''';

const _tlsPreflightTests = r'''
    @Test void selectedTlsFailurePrecedesRulesBusinessAndAnyListener() throws Exception {
        var settings = configured();
        String prefix = ServiceApplication.SERVICES.stream().flatMap(s -> ServiceEndpoints.forService(s.id()).stream())
                .filter(ServiceEndpoints::tls).findFirst().orElseThrow();
        var values = new LinkedHashMap<>(settings.snapshot());
        values.put(prefix + ".tls.passwordFile", temporary.resolve("missing-tls-password").toString());
        var invalid = ServiceSettings.checked(values);
        var factories = new java.util.concurrent.atomic.AtomicInteger();
        var rules = new java.util.concurrent.atomic.AtomicInteger();
        assertThrows(java.io.UncheckedIOException.class, () -> new ServiceApplication(invalid,
                id -> resources -> { factories.incrementAndGet(); return new DefaultServiceBusiness(resources); },
                id -> { rules.incrementAndGet(); return new ServiceRules() { }; }));
        assertEquals(0, factories.get()); assertEquals(0, rules.get());
        values.put(prefix + ".tls.enabled", "false");
        assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(values));
    }
    @Test void preparedTlsIsBoundToTheReviewedSettingsWithoutAcquiringResources() throws Exception {
        var settings = configured();
        var spec = ServiceApplication.SERVICES.stream().filter(s -> ServiceEndpoints.forService(s.id()).stream()
                .anyMatch(ServiceEndpoints::tls)).findFirst().orElseThrow();
        var prepared = ServiceNetwork.prepare(spec.id(), settings);
        var copied = ServiceSettings.checked(settings.snapshot());
        assertThrows(IllegalArgumentException.class,
                () -> new ServiceNetwork(spec.id(), copied, null, null, null, prepared));
        assertThrows(IllegalArgumentException.class,
                () -> new ServiceNetwork("other", settings, null, null, null, prepared));
    }
''';

const _dataTest =
    r'''@Test void userDataIsolationCasAndBusinessReplacement() throws Exception {
        var original = ServiceApplication.SERVICES.stream().filter(ServiceSpec::userData).findFirst().orElseThrow();
        var spec = new ServiceSpec(original.id(), false, true, false);
        var settings = ServiceSettings.load(null);
        try (var resources = new ServiceResources(spec, settings, Set.of("local"))) {
            var business = new DefaultServiceBusiness(resources);
            var create = ServiceJson.parse("{\"operation\":\"userData\",\"request\":{\"operation\":\"create\",\"key\":\"save\",\"expectedVersion\":\"0\",\"operationId\":\"first\",\"document\":{\"level\":1}}}");
            var first = business.execute("alice", create);
            assertTrue(first.get("ok").getAsBoolean());
            assertEquals(first, business.execute("alice", create));
            assertThrows(RuntimeException.class, () -> business.execute("bob", ServiceJson.parse(
                "{\"operation\":\"userData\",\"request\":{\"operation\":\"read\",\"key\":\"save\"}}")));
            assertThrows(IllegalArgumentException.class, () -> business.execute("alice", ServiceJson.parse("{\"operation\":\"userData\",\"owner\":\"bob\"}")));
            assertFalse(business.execute("alice", ServiceJson.parse("{\"operation\":\"publish\"}")).get("ok").getAsBoolean());
            ServiceBusiness extension = (subject, request) -> {
                var result = business.execute(subject, request); result.addProperty("businessExtension", true); return result;
            };
            assertTrue(extension.execute("alice", create).get("businessExtension").getAsBoolean());
            resources.close(); assertThrows(IllegalStateException.class, resources::documents);
        }
    }''';

const _pushTest =
    r'''@Test void trustedPublicationAndSnapshotResynchronization() throws Exception {
        var original = ServiceApplication.SERVICES.stream().filter(ServiceSpec::statePush).findFirst().orElseThrow();
        var spec = new ServiceSpec(original.id(), false, false, true);
        try (var resources = new ServiceResources(spec, ServiceSettings.load(null), Set.of("local"))) {
            var business = new DefaultServiceBusiness(resources);
            var request = ServiceJson.parse("{\"operation\":\"snapshot\"}");
            assertEquals("0", business.execute("local", request).getAsJsonObject("result").get("version").getAsString());
            var seen = new java.util.ArrayList<Long>();
            try (var subscription = resources.topics().subscribe(ServiceResources.topic("local"), snapshot -> {
                seen.add(snapshot.version()); return java.util.concurrent.CompletableFuture.completedFuture(null);
            })) {
                assertTrue(resources.topics().publish(ServiceResources.topic("local"), 0, new byte[]{1}).applied());
                assertFalse(resources.topics().publish(ServiceResources.topic("local"), 0, new byte[]{2}).applied());
                assertEquals(java.util.List.of(0L, 1L), seen);
            }
            assertEquals("1", business.execute("local", request).getAsJsonObject("result").get("version").getAsString());
            assertThrows(IllegalArgumentException.class, () -> business.execute("local", ServiceJson.parse("{\"operation\":\"snapshot\",\"topic\":\"other\"}")));
            assertThrows(IllegalArgumentException.class, () -> ServiceResources.topic("bad/subject"));
            resources.close(); assertThrows(IllegalStateException.class, resources::topics);
        }
    }''';

String _networkTests(bool push, bool data) => _networkTestsBase
    .replaceAll('@ASYNC_NETWORK_TESTS@', serviceAsyncNetworkTestsJava)
    .replaceAll('@CLOSE_RACE_TESTS@', push ? _closeRaceTests : '')
    .replaceAll('@DATA_NETWORK@', data ? _dataNetworkTest : '')
    .replaceAll(
        '@PUSH_NETWORK@',
        push
            ? r'''
    @Test void realPushAndReconnectCarryCurrentVersion() throws Exception {
        var spec = ServiceApplication.SERVICES.stream().filter(s -> s.remote() && s.statePush()).findFirst();
        if (spec.isEmpty()) return;
        var values = new LinkedHashMap<>(configured().snapshot());
        values.put(spec.get().id() + ".runtime.topics.maxPayloadBytes", "65536");
        var settings = ServiceSettings.checked(values);
        var captured = new java.util.concurrent.atomic.AtomicReference<ServiceResources>();
        try (var app = new ServiceApplication(settings, id -> resource -> {
            if (id.equals(spec.get().id())) captured.set(resource); return new DefaultServiceBusiness(resource);
        })) {
            var transport = selected(spec.get().id(), settings);
            try (var client = new Client(spec.get().id(), settings, transport, app.port(spec.get().id(), transport))) {
                client.send(envelope(token, "{\"operation\":\"subscribe\"}"));
                var first = client.receive(); var second = client.receive();
                assertTrue(first.has("event") || second.has("event"));
                assertTrue(captured.get().topics().publish(ServiceResources.topic("alice"), 0, new byte[65536]).applied());
                var pushed = client.receive();
                assertEquals("1", pushed.get("version").getAsString());
                assertEquals(65536, java.util.Base64.getDecoder().decode(pushed.get("payloadBase64").getAsString()).length);
            }
            try (var client = new Client(spec.get().id(), settings, transport, app.port(spec.get().id(), transport))) {
                client.send(envelope(token, "{\"operation\":\"subscribe\"}"));
                var first = client.receive(); var second = client.receive();
                assertEquals("1", (first.has("event") ? first : second).get("version").getAsString());
            }
        }
    }
'''
            : '');

const _networkConfiguration = r'''
    private String token;
    private ServiceSettings configured() throws Exception {
        var bytes = new byte[32]; new java.security.SecureRandom().nextBytes(bytes);
        token = java.util.Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
        String hash = java.util.HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256")
            .digest(token.getBytes(java.nio.charset.StandardCharsets.UTF_8)));
        var file = temporary.resolve("credentials.txt"); Files.writeString(file, "alice\t" + hash + "\n");
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        for (var spec : ServiceApplication.SERVICES) if (spec.remote()) {
            values.put(spec.id() + ".credentialsFile", file.toString());
            for (String type : java.util.List.of("tcp", "websocket")) {
                if (values.containsKey(spec.id() + "." + type + ".port")) values.put(spec.id() + "." + type + ".port", "0");
            }
        }
        ServiceTestTls.configure(values, temporary, ServiceApplication.SERVICES);
        @REMOTE_TEST_CONFIGURATION@
        @STATE_TEST_CONFIGURATION@@DISCOVERY_TEST_CONFIGURATION@
        return ServiceSettings.checked(values);
    }
''';
const _networkTestsBase = _networkConfiguration + r'''    @Test void listenerReservationsRejectOverlappingAddressesBeforeOpeningSockets() throws Exception {
        var prefix = ServiceApplication.SERVICES.stream()
                .flatMap(spec -> ServiceEndpoints.forService(spec.id()).stream())
                .filter(endpoint -> endpoint.endsWith(".tcp") || endpoint.endsWith(".websocket"))
                .findFirst().orElseThrow();
        var values = new LinkedHashMap<>(configured().snapshot());
        values.put(prefix + ".port", "19764");
        values.put(prefix + ".host", "localhost");
        var settings = ServiceSettings.checked(values);

        var loopback = new ServiceEndpoints.ListenerBindings(settings);
        loopback.configured(prefix, ".host");
        var overlap = assertThrows(IllegalArgumentException.class, () -> loopback.fixed(prefix, "127.0.0.1"));
        assertTrue(overlap.getMessage().contains(prefix + ".host=localhost"));
        assertTrue(overlap.getMessage().contains(prefix + ".port"));

        var ipv6 = new ServiceEndpoints.ListenerBindings(settings);
        ipv6.fixed(prefix, "::1");
        assertThrows(IllegalArgumentException.class, () -> ipv6.configured(prefix, ".host"));
        var wildcard = new ServiceEndpoints.ListenerBindings(settings);
        wildcard.fixed(prefix, "0.0.0.0");
        assertThrows(IllegalArgumentException.class, () -> wildcard.fixed(prefix, "127.0.0.1"));

        var separate = new ServiceEndpoints.ListenerBindings(settings);
        separate.fixed(prefix, "127.0.0.1");
        separate.fixed(prefix, "::1");
        assertThrows(IllegalArgumentException.class, () -> separate.fixed(prefix, "invalid"));
    }

    @Test void unrepresentableWriteResponseStaysUnknownWithoutRetryAndConnectionSurvives() throws Exception {
        var settings = configured(); var writes = new java.util.concurrent.atomic.AtomicInteger();
        var spec = ServiceApplication.SERVICES.stream().filter(s -> s.remote() && !ServiceEndpoints.forService(s.id()).isEmpty()).findFirst().orElseThrow();
        try (var app = new ServiceApplication(settings, ignored -> resources -> (subject, request) -> {
            String operation = ServiceJson.string(request, "operation");
            if ("largeWrite".equals(operation)) {
                writes.incrementAndGet(); return ServiceJson.success(new com.google.gson.JsonPrimitive("x".repeat(ServiceJson.TEXT_BYTES)));
            }
            if ("invalidWrite".equals(operation)) {
                writes.incrementAndGet(); return ServiceJson.success(new com.google.gson.JsonPrimitive(Character.toString((char) 0xD800)));
            }
            var value = new com.google.gson.JsonObject(); value.addProperty("writes", Integer.toString(writes.get()));
            return ServiceJson.success(value);
        })) {
            var transport = selected(spec.id(), settings);
            try (var client = new Client(spec.id(), settings, transport, app.port(spec.id(), transport))) {
                for (String operation : java.util.List.of("largeWrite", "invalidWrite")) {
                    var body = new com.google.gson.JsonObject(); body.addProperty("operation", operation);
                    client.send(envelope(token, body.toString()));
                    var response = client.receive(); assertFalse(response.get("ok").getAsBoolean());
                    assertEquals("RESPONSE_NOT_REPRESENTABLE_RESULT_UNKNOWN", response.get("errorCode").getAsString());
                    assertEquals("response-encoding", response.get("stage").getAsString());
                }
                var query = new com.google.gson.JsonObject(); query.addProperty("operation", "count");
                client.send(envelope(token, query.toString()));
                assertEquals("2", client.receive().getAsJsonObject("result").get("writes").getAsString());
                assertEquals(2, writes.get());
            }
        }
    }
    @Test void realAuthenticationBusinessExtensionAndClose() throws Exception {
        var settings = configured();
        var ports = new java.util.ArrayList<Integer>();
        try (var app = new ServiceApplication(settings, ignored -> resources -> (subject, request) -> {
            assertEquals("alice", subject); assertTrue(Thread.currentThread().isVirtual());
            var result = new com.google.gson.JsonObject(); result.addProperty("extension", true); return ServiceJson.success(result);
        })) {
            for (var spec : ServiceApplication.SERVICES) if (spec.remote()) {
                assertThrows(IllegalStateException.class, () -> app.executeLocal(spec.id(), ServiceJson.parse("{}")));
                assertEquals(-1, app.port(spec.id(), group.zn.zero.net.ServerType.UDP));
                for (var type : java.util.List.of(group.zn.zero.net.ServerType.TCP, group.zn.zero.net.ServerType.WEBSOCKET)) {
                    int port = app.port(spec.id(), type); if (port < 0) continue; ports.add(port);
                    try (var client = new Client(spec.id(), settings, type, port)) {
                        client.send(envelope("x".repeat(43), "{\"operation\":\"custom\"}"));
                        assertFalse(client.receive().get("ok").getAsBoolean());
                        client.send(envelope(token, "{\"operation\":\"custom\"}"));
                        assertTrue(client.receive().getAsJsonObject("result").get("extension").getAsBoolean());
                        client.send("{\"token\":\"" + token + "\",\"subject\":\"alice\",\"request\":{}}");
                        assertFalse(client.receive().get("ok").getAsBoolean());
                    }
                }
            }
            app.close(); app.close();
        }
        for (int port : ports) try (var socket = new java.net.ServerSocket(port, 1, java.net.InetAddress.getLoopbackAddress())) { assertTrue(socket.isBound()); }
        assertThrows(IllegalStateException.class, () -> new ServiceApplication(settings, ignored -> resources -> { throw new IllegalStateException("business failure"); }));
        var spec = ServiceApplication.SERVICES.stream().filter(s -> s.remote() && !ServiceEndpoints.forService(s.id()).isEmpty()).findFirst().orElseThrow();
        var altered = new LinkedHashMap<>(settings.snapshot()); altered.put(spec.id() + ".credentialsFile", "");
        assertThrows(IllegalArgumentException.class, () -> new ServiceApplication(ServiceSettings.checked(altered)));
    }
    @Test void deadlineDoesNotRetryOrReleaseActualWorkEarly() throws Exception {
        var values = new LinkedHashMap<>(configured().snapshot());
        var spec = ServiceApplication.SERVICES.stream().filter(s -> s.remote() && !ServiceEndpoints.forService(s.id()).isEmpty()).findFirst().orElseThrow();
        values.put(spec.id() + ".runtime.network.requestTimeoutMillis", "20");
        values.put(spec.id() + ".runtime.network.maxInflight", "1");
        var settings = ServiceSettings.checked(values);
        var release = new java.util.concurrent.CountDownLatch(1); var entered = new java.util.concurrent.CountDownLatch(1); var calls = new java.util.concurrent.atomic.AtomicInteger();
        try (var app = new ServiceApplication(settings, ignored -> resources -> (subject, request) -> {
            calls.incrementAndGet(); entered.countDown();
            try { assertTrue(release.await(5, java.util.concurrent.TimeUnit.SECONDS)); }
            catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException(failure); }
            return ServiceJson.success(new com.google.gson.JsonObject());
        })) {
            try (var client = new Client(spec.id(), settings, selected(spec.id(), settings), app.port(spec.id(), selected(spec.id(), settings)))) {
                client.send(envelope(token, "{\"operation\":\"custom\"}"));
                assertTrue(entered.await(5, java.util.concurrent.TimeUnit.SECONDS));
                assertEquals("REQUEST_DEADLINE_RESULT_UNKNOWN", client.receive().get("errorCode").getAsString());
                assertEquals(1, calls.get());
            } finally { release.countDown(); }
        }
    }
    @Test void credentialAndProtocolBoundariesAreStrict() throws Exception {
        var settings = configured(); var spec = ServiceApplication.SERVICES.stream().filter(s -> s.remote() && !ServiceEndpoints.forService(s.id()).isEmpty()).findFirst().orElseThrow();
        var credentials = ServiceCredentials.load(settings.text(spec.id() + ".credentialsFile"), 10);
        assertEquals("alice", credentials.authenticate(token));
        assertThrows(IllegalArgumentException.class, () -> credentials.authenticate(null));
        assertThrows(IllegalArgumentException.class, () -> credentials.authenticate("short"));
        assertThrows(IllegalArgumentException.class, () -> ServiceCredentials.load("", 1));
        var invalid = temporary.resolve("invalid.txt"); Files.writeString(invalid, "alice\tbad\n");
        assertThrows(IllegalArgumentException.class, () -> ServiceCredentials.load(invalid.toString(), 1));
        Files.writeString(invalid, ""); assertThrows(IllegalArgumentException.class, () -> ServiceCredentials.load(invalid.toString(), 1));
        assertEquals("{}", ServiceProtocol.decode(ServiceProtocol.encode(1, "{}")).json());
        assertThrows(IllegalArgumentException.class, () -> ServiceProtocol.decode(ServiceProtocol.encode(0, "{}")));
        assertThrows(IllegalArgumentException.class, () -> ServiceProtocol.encode(-1, "{}"));
        assertThrows(IllegalArgumentException.class, () -> ServiceProtocol.encode(1, "x".repeat(131073)));
        assertEquals(131072, ServiceProtocol.decode(ServiceProtocol.encode(1, "x".repeat(131072))).json().length());
        assertThrows(IllegalArgumentException.class, () -> ServiceProtocol.decode(new group.zn.zero.protocol.ProtocolFrame(1, 1, 0, new byte[0], new byte[9])));
    }
    @ASYNC_NETWORK_TESTS@
    @PUSH_NETWORK@
    @CLOSE_RACE_TESTS@
    @DATA_NETWORK@
    private static String envelope(final String token, final String request) { return "{\"token\":\"" + token + "\",\"request\":" + request + "}"; }
    private static group.zn.zero.net.ServerType selected(final String id, final ServiceSettings settings) {
        return settings.has(id + ".tcp.port") ? group.zn.zero.net.ServerType.TCP : group.zn.zero.net.ServerType.WEBSOCKET;
    }
    private static final class Client implements AutoCloseable {
        private final java.net.Socket socket;
        private final java.net.http.HttpClient http;
        private final java.net.http.WebSocket ws;
        private final java.util.concurrent.BlockingQueue<byte[]> messages = new java.util.concurrent.ArrayBlockingQueue<>(16);
        private final group.zn.zero.protocol.codec.ZeroBinaryFrameCodec codec = new group.zn.zero.protocol.codec.ZeroBinaryFrameCodec(0, ServiceProtocol.TEXT_BYTES + 8);
        private Client(final String id, final ServiceSettings settings, final group.zn.zero.net.ServerType type, final int port) throws Exception {
            var tls = ServiceTestTls.client(settings, id + "." + (type == group.zn.zero.net.ServerType.TCP ? "tcp" : "websocket"));
            if (type == group.zn.zero.net.ServerType.TCP) {
                socket = tls == null ? new java.net.Socket("127.0.0.1", port) : tls.getSocketFactory().createSocket("127.0.0.1", port);
                socket.setSoTimeout(5000); http = null; ws = null;
                if (socket instanceof javax.net.ssl.SSLSocket encrypted) {
                    var parameters = encrypted.getSSLParameters(); parameters.setEndpointIdentificationAlgorithm("HTTPS");
                    encrypted.setSSLParameters(parameters); encrypted.startHandshake();
                }
            } else {
                socket = null;
                var builder = java.net.http.HttpClient.newBuilder(); if (tls != null) builder.sslContext(tls);
                http = builder.build();
                ws = http.newWebSocketBuilder().buildAsync(java.net.URI.create((tls == null ? "ws" : "wss") + "://127.0.0.1:" + port + "/services"),
                    new java.net.http.WebSocket.Listener() {
                        private final java.io.ByteArrayOutputStream fragments = new java.io.ByteArrayOutputStream();
                        @Override public void onOpen(final java.net.http.WebSocket value) { value.request(1); }
                        @Override public java.util.concurrent.CompletionStage<?> onBinary(final java.net.http.WebSocket value, final java.nio.ByteBuffer data, final boolean last) {
                            var bytes = new byte[data.remaining()]; data.get(bytes); fragments.writeBytes(bytes);
                            if (last) { assertTrue(messages.offer(fragments.toByteArray())); fragments.reset(); }
                            value.request(1); return java.util.concurrent.CompletableFuture.completedFuture(null);
                        }
                    }).get(5, java.util.concurrent.TimeUnit.SECONDS);
            }
        }
        private void send(final String text) throws Exception {
            var bytes = codec.encode(ServiceProtocol.encode(1, text));
            if (socket != null) {
                var out = new java.io.DataOutputStream(socket.getOutputStream()); out.writeInt(bytes.length); out.write(bytes); out.flush();
            } else ws.sendBinary(java.nio.ByteBuffer.wrap(bytes), true).get(5, java.util.concurrent.TimeUnit.SECONDS);
        }
        private com.google.gson.JsonObject receive() throws Exception {
            byte[] bytes;
            if (socket != null) {
                var in = new java.io.DataInputStream(socket.getInputStream()); int length = in.readInt();
                assertTrue(length > 0 && length < ServiceProtocol.FRAME_BYTES); bytes = in.readNBytes(length);
            } else { bytes = messages.poll(5, java.util.concurrent.TimeUnit.SECONDS); assertNotNull(bytes); }
            var payload = java.nio.ByteBuffer.wrap(codec.decode(bytes).payload()); payload.getLong();
            return ServiceJson.parse(java.nio.charset.StandardCharsets.UTF_8.decode(payload).toString());
        }
        @Override public void close() throws Exception {
            if (socket != null) socket.close();
            if (ws != null) ws.abort();
            if (http != null) http.close();
        }
    }
''';

const _closeRaceTests =
    r'''@Test void transportCloseDuringFirstSendReleasesLateSubscriptionWithoutStateLock() throws Exception {
        var spec = ServiceApplication.SERVICES.stream().filter(s -> s.remote() && s.statePush()).findFirst().orElseThrow();
        var settings = configured();
        var credentials = ServiceCredentials.load(settings.text(spec.id() + ".credentialsFile"), 100);
        try (var resources = new ServiceResources(spec, settings, credentials.subjects());
             var network = new ServiceNetwork(spec.id(), settings, credentials, resources, new DefaultServiceBusiness(resources))) {
            var connection = new ControlledConnection();
            var closedDuringSend = new java.util.concurrent.CompletableFuture<Void>();
            connection.sender = ignored -> {
                // 首帧在独立受管任务发送；IO报告断线不能等待持有state锁的请求线程。
                try {
                    java.util.concurrent.CompletableFuture.runAsync(() -> network.onClose(connection))
                        .get(1, java.util.concurrent.TimeUnit.SECONDS);
                    closedDuringSend.complete(null);
                } catch (Exception failure) {
                    closedDuringSend.completeExceptionally(failure); throw new IllegalStateException(failure);
                }
                return new java.util.concurrent.CompletableFuture<>();
            };
            network.onOpen(connection);
            long deadline = System.nanoTime() + java.util.concurrent.TimeUnit.SECONDS.toNanos(5);
            network.handle(connection, ServiceProtocol.encode(1, envelope(token, "{\"operation\":\"subscribe\"}")))
                .toCompletableFuture().get(Math.max(0, deadline - System.nanoTime()), java.util.concurrent.TimeUnit.NANOSECONDS);
            closedDuringSend.get(Math.max(0, deadline - System.nanoTime()), java.util.concurrent.TimeUnit.NANOSECONDS);
            assertEquals(0, resources.topics().retainedSubscriptions());
            assertEquals(0, connection.closes.get());
            assertEquals(0, network.connectionCloseFailureCount());
            var topics = resources.topics(); resources.close();
            topics.drained().toCompletableFuture().get(1, java.util.concurrent.TimeUnit.SECONDS);
        }
    }
    @Test void ordinaryTopicCloseRequestsTransportOnceAndReportsNoFailure() throws Exception {
        var spec = ServiceApplication.SERVICES.stream().filter(s -> s.remote() && s.statePush()).findFirst().orElseThrow();
        var settings = configured();
        var credentials = ServiceCredentials.load(settings.text(spec.id() + ".credentialsFile"), 100);
        try (var resources = new ServiceResources(spec, settings, credentials.subjects());
             var network = new ServiceNetwork(spec.id(), settings, credentials, resources, new DefaultServiceBusiness(resources))) {
            var connection = new ControlledConnection();
            connection.closer = () -> {
                network.onClose(connection); return java.util.concurrent.CompletableFuture.completedFuture(null);
            };
            network.onOpen(connection);
            network.handle(connection, ServiceProtocol.encode(1, envelope(token, "{\"operation\":\"subscribe\"}")))
                .toCompletableFuture().get(5, java.util.concurrent.TimeUnit.SECONDS);
            var topics = resources.topics();
            topics.close(); topics.drained().toCompletableFuture().get(1, java.util.concurrent.TimeUnit.SECONDS);
            assertEquals(0, topics.retainedSubscriptions()); assertEquals(1, connection.closes.get());
            network.onClose(connection); network.close();
            network.connectionCloseFailure().toCompletableFuture().get(1, java.util.concurrent.TimeUnit.SECONDS);
            assertEquals(0, network.connectionCloseFailureCount());
        }
    }
    @Test void failedTransportCloseIsObservableAndAggregatedAfterOtherCleanup() throws Exception {
        var spec = ServiceApplication.SERVICES.stream().filter(s -> s.remote() && s.statePush()).findFirst().orElseThrow();
        var settings = configured();
        var credentials = ServiceCredentials.load(settings.text(spec.id() + ".credentialsFile"), 100);
        try (var resources = new ServiceResources(spec, settings, credentials.subjects())) {
            var network = new ServiceNetwork(spec.id(), settings, credentials, resources, new DefaultServiceBusiness(resources));
            IllegalStateException firstCloseFailure = null;
            try {
                var connection = new ControlledConnection();
                connection.closer = () -> java.util.concurrent.CompletableFuture.failedFuture(new IllegalStateException("controlled close failure"));
                network.onOpen(connection);
                network.handle(connection, ServiceProtocol.encode(1, envelope(token, "{\"operation\":\"subscribe\"}")))
                    .toCompletableFuture().get(5, java.util.concurrent.TimeUnit.SECONDS);
                var topics = resources.topics(); topics.close();
                assertThrows(java.util.concurrent.ExecutionException.class,
                    () -> network.connectionCloseFailure().toCompletableFuture().get(1, java.util.concurrent.TimeUnit.SECONDS));
                assertEquals(1, network.connectionCloseFailureCount()); assertEquals(1, connection.closes.get());
                network.onClose(connection);
                assertEquals(0, topics.retainedSubscriptions());
                firstCloseFailure = assertThrows(IllegalStateException.class, network::close);
            } finally {
                if (firstCloseFailure == null) network.close();
                else {
                    var repeated = assertThrows(IllegalStateException.class, network::close);
                    assertTrue(repeated != firstCloseFailure);
                    assertEquals(firstCloseFailure.getCause(), repeated.getCause());
                }
            }
        }
    }
    /** 已完成传输初始化的受控连接；真实期限由Netty/provider用例单独验证。 */
    private static final class ControlledConnection implements group.zn.zero.net.IConnection, group.zn.zero.net.ConnectionInitialization {
        private final String id = java.util.UUID.randomUUID().toString();
        private final group.zn.zero.net.ConnectionAttributes attributes = new group.zn.zero.net.DefaultConnectionAttributes();
        private final java.util.concurrent.atomic.AtomicInteger closes = new java.util.concurrent.atomic.AtomicInteger();
        @Override public boolean completeInitialization() { return closes.get() == 0; }
        private java.util.function.Function<Object, java.util.concurrent.CompletionStage<Void>> sender = ignored -> java.util.concurrent.CompletableFuture.completedFuture(null);
        private java.util.function.Supplier<java.util.concurrent.CompletionStage<Void>> closer = () -> java.util.concurrent.CompletableFuture.completedFuture(null);
        @Override public String connectionId() { return id; }
        @Override public group.zn.zero.net.ServerType serverType() { return group.zn.zero.net.ServerType.TCP; }
        @Override public java.net.SocketAddress remoteAddress() { return null; }
        @Override public java.net.SocketAddress localAddress() { return null; }
        @Override public group.zn.zero.net.ConnectionAttributes attributes() { return attributes; }
        @Override public java.util.concurrent.CompletionStage<Void> send(final Object message) { return sender.apply(message); }
        @Override public java.util.concurrent.CompletionStage<Void> close() { closes.incrementAndGet(); return closer.get(); }
    }
''';

const _dataNetworkTest =
    r'''@Test void realPrivateDocumentRequestsUseAuthenticatedSubject() throws Exception {
        var spec = ServiceApplication.SERVICES.stream().filter(s -> s.remote() && s.userData()).findFirst().orElseThrow();
        var settings = configured();
        try (var app = new ServiceApplication(settings)) {
            var transport = selected(spec.id(), settings);
            try (var client = new Client(spec.id(), settings, transport, app.port(spec.id(), transport))) {
                String create = "{\"operation\":\"userData\",\"request\":{\"operation\":\"create\",\"key\":\"remote\",\"expectedVersion\":\"0\",\"operationId\":\"first\",\"document\":{\"level\":1}}}";
                client.send(envelope(token, create)); var written = client.receive(); assertTrue(written.get("ok").getAsBoolean());
                client.send(envelope(token, create)); assertEquals(written, client.receive());
                client.send(envelope(token, "{\"operation\":\"userData\",\"request\":{\"operation\":\"read\",\"key\":\"remote\",\"owner\":\"bob\"}}"));
                assertFalse(client.receive().get("ok").getAsBoolean());
            }
            try (var client = new Client(spec.id(), settings, transport, app.port(spec.id(), transport))) {
                client.send(envelope(token, "{\"operation\":\"userData\",\"request\":{\"operation\":\"read\",\"key\":\"remote\"}}"));
                assertEquals("1", client.receive().getAsJsonObject("result").get("version").getAsString());
            }
        }
    }''';
