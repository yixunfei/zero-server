import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

import 'service_operation_test_java.dart' show operationProbeFields;

String serviceWebIngressTestJava(List<ServiceIngressPlan> routes) {
  String literal(Map<String, Object> json) => jsonEncode(jsonEncode(json));
  final declarations = [
    for (final route in routes)
      'new Route(${jsonEncode(route.service)}, ${jsonEncode(route.link.ingressHttp!.method)}, ${jsonEncode(route.link.ingressHttp!.path)}, ${jsonEncode(route.contract.wireOperation)}, ${jsonEncode(route.targetModuleRef == null ? null : route.link.targetPortRef)}, ${literal(operationProbeFields(route.contract.request))}, ${literal({'payload': operationProbeFields(route.contract.response)})})',
  ];
  return _webTest.replaceFirst('@ROUTES@', declarations.join(',\n        '))
      .replaceFirst('@BIND@', routes.any((route) => route.targetModuleRef != null)
          ? 'if (route.port() != null) resources.bindRequestPort(route.port(), route.operation(), business);'
          : '');
}

const _webTest = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.net.ServerType;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.time.Duration;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 已选 Web 路由的真实监听、身份、无界等待拒绝及资源释放探针。 @author zn */
class ServiceWebIngressTest {
    private static final List<Route> ROUTES = List.of(
        @ROUTES@);
    private static final Duration TIMEOUT = Duration.ofSeconds(4);
    @TempDir Path temporary;

    @Test void authenticatesAndValidatesTheDeclaredMethodPathAndBody() throws Exception {
        for (var route : ROUTES) {
            try (var fixture = open(route)) {
                var request = fixture.request(route.path(), false);
                assertEquals(401, fixture.send(publish(route, request)).statusCode());
                request = fixture.request(route.path(), false).header("authorization", "Basic invalid");
                assertEquals(401, fixture.send(publish(route, request)).statusCode());
                request = fixture.request(route.path(), false).header("authorization", "Bearer " + "x".repeat(43));
                assertEquals(401, fixture.send(publish(route, request)).statusCode());
                request = fixture.request(route.path(), true).header("authorization", "Bearer " + fixture.token);
                assertEquals(401, fixture.send(publish(route, request)).statusCode());
                assertEquals(404, fixture.send(publish(route, fixture.request(route.path() + "?extra=1", true))).statusCode());
                // 不选择 PUT，即使未来另一条已选关系在同一路径使用另一种可选方法。
                request = fixture.request(route.path(), true).method("PUT", HttpRequest.BodyPublishers.noBody());
                assertEquals(405, fixture.send(request.build()).statusCode());
                if ("POST".equals(route.method())) {
                    request = fixture.request(route.path(), true).POST(HttpRequest.BodyPublishers.ofString(route.input()));
                    assertEquals(415, fixture.send(request.build()).statusCode());
                    request = fixture.request(route.path(), true).header("content-type", "application/json; charset=utf-8")
                            .POST(HttpRequest.BodyPublishers.ofByteArray(new byte[]{(byte) 0xC3, 0x28}));
                    assertEquals(400, fixture.send(request.build()).statusCode());
                    request = fixture.request(route.path(), true).header("content-type", "application/json")
                            .POST(HttpRequest.BodyPublishers.ofString("{\"field\":1,\"field\":2}"));
                    assertEquals(400, fixture.send(request.build()).statusCode());
                } else {
                    request = fixture.request(route.path(), true).method("GET", HttpRequest.BodyPublishers.ofString("{}"));
                    assertEquals(400, fixture.send(request.build()).statusCode());
                }
                assertEquals(0, fixture.calls.get());
                var response = fixture.send(publish(route, fixture.request(route.path(), true)));
                assertEquals(200, response.statusCode());
                assertEquals(ServiceJson.parse(route.output()), ServiceJson.parse(response.body()));
                assertEquals(1, fixture.calls.get());
            }
        }
    }

    @Test void timeoutRetainsAdmissionUntilActualWorkCompletesAndPortCanBeRebound() throws Exception {
        var route = ROUTES.getFirst();
        int port;
        try (var fixture = open(route)) {
            port = fixture.port;
            var task = new CompletableFuture<JsonObject>();
            fixture.actual.set(task);
            try {
                var admitted = fixture.client.sendAsync(publish(route, fixture.request(route.path(), true)),
                        HttpResponse.BodyHandlers.ofString());
                fixture.started.get(2, TimeUnit.SECONDS);
                assertEquals(1, fixture.network.activeRequests());
                assertEquals(503, fixture.send(publish(route, fixture.request(route.path(), true))).statusCode());
                assertEquals(504, admitted.get(3, TimeUnit.SECONDS).statusCode());
                assertEquals(1, fixture.network.activeRequests());
                task.complete(ServiceJson.parse(route.output()));
                assertEquals(200, fixture.send(publish(route, fixture.request(route.path(), true))).statusCode());
                assertEquals(2, fixture.calls.get());
            } finally { task.complete(ServiceJson.parse(route.output())); }
        }
        try (var portProbe = new ServerSocket()) {
            portProbe.setReuseAddress(true);
            portProbe.bind(new InetSocketAddress("127.0.0.1", port));
        }
    }

    @Test void unavailableHandlersAndMalformedResultsAreObservableAndCapacityRecovers() throws Exception {
        var route = ROUTES.getFirst();
        try (var fixture = open(route)) {
            fixture.actual.set(CompletableFuture.failedFuture(new ServiceOperationDispatch.Unimplemented()));
            assertEquals(501, fixture.send(publish(route, fixture.request(route.path(), true))).statusCode());
            fixture.actual.set(CompletableFuture.completedFuture(new JsonObject()));
            assertEquals(500, fixture.send(publish(route, fixture.request(route.path(), true))).statusCode());
            fixture.actual.set(null);
            assertEquals(200, fixture.send(publish(route, fixture.request(route.path(), true))).statusCode());
        }
    }

    @Test void rejectsInvalidAddressPortAndMaterialBeforeStartingAndCanRestartAfterBindFailure() throws Exception {
        var route = ROUTES.getFirst();
        String prefix = route.service() + ".http";
        for (String port : List.of("-1", "01", "65536", "not-a-number")) {
            assertThrows(IllegalArgumentException.class, () -> ServiceEndpoints.validateSetting(prefix + ".port", port));
        }
        ServiceEndpoints.validateSetting(prefix + ".host", "::1");
        ServiceEndpoints.validateSetting(prefix + ".host", "localhost");
        assertThrows(IllegalArgumentException.class, () -> ServiceEndpoints.validateSetting(prefix + ".host", "https://localhost"));
        assertThrows(IllegalArgumentException.class, () -> ServiceEndpoints.validateSetting(prefix + ".unknown", "0"));
        assertThrows(IllegalArgumentException.class, () -> ServiceEndpoints.validateSetting(prefix + ".tls.keyStoreFile", "line\nbreak"));
        try (var occupied = new ServerSocket()) {
            occupied.bind(new InetSocketAddress("127.0.0.1", 0));
            int port = occupied.getLocalPort();
            assertThrows(group.zn.zero.core.error.ZeroException.class, () -> open(route, port));
        }
        try (var recovered = open(route)) {
            assertEquals(200, recovered.send(publish(route, recovered.request(route.path(), true))).statusCode());
        }
    }

    @Test void fixedWebListenerRejectsNormalizedAddressCollisionsBeforeBind() throws Exception {
        var prefix = ROUTES.getFirst().service() + ".http";
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        values.put(prefix + ".port", "19091");
        for (String alias : List.of("127.0.0.1", "::ffff:127.0.0.1", "localhost", "0.0.0.0", "::")) {
            values.put(prefix + ".host", "127.0.0.1");
            var settings = ServiceSettings.checked(values);
            var webFirst = new ServiceEndpoints.ListenerBindings(settings);
            webFirst.configured(prefix, ".host");
            var conflict = assertThrows(IllegalArgumentException.class, () -> webFirst.fixed(prefix, alias));
            assertTrue(conflict.getMessage().contains(prefix + ".port"));
            assertTrue(conflict.getMessage().contains(prefix + ".host=127.0.0.1"));
            var webSecond = new ServiceEndpoints.ListenerBindings(settings);
            webSecond.fixed(prefix, alias);
            assertThrows(IllegalArgumentException.class, () -> webSecond.configured(prefix, ".host"));
        }
        values.put(prefix + ".host", "localhost");
        var dualLoopback = new ServiceEndpoints.ListenerBindings(ServiceSettings.checked(values));
        dualLoopback.fixed(prefix, "::1");
        assertThrows(IllegalArgumentException.class, () -> dualLoopback.configured(prefix, ".host"));
        var separate = new ServiceEndpoints.ListenerBindings(ServiceSettings.checked(values));
        separate.configured(prefix, ".host");
        separate.fixed(prefix, "192.0.2.1");
    }

    private Fixture open(final Route route) throws Exception {
        return open(route, 0);
    }

    private Fixture open(final Route route, final int port) throws Exception {
        Path location = Files.createTempDirectory(temporary, "web-route-");
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        var id = route.service();
        var spec = ServiceApplication.SERVICES.stream().filter(row -> row.id().equals(id)).findFirst().orElseThrow();
        ServiceTestTls.configure(values, location, List.of(spec));
        values.put(id + ".http.port", Integer.toString(port));
        values.put(id + ".runtime.network.maxInflight", "1");
        values.put(id + ".runtime.network.requestTimeoutMillis", "700");
        values.put(id + ".runtime.network.totalRequestTimeoutMillis", "4000");
        var settings = ServiceSettings.checked(values);
        var bytes = new byte[32]; new java.security.SecureRandom().nextBytes(bytes);
        var token = java.util.Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
        var hash = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(token.getBytes(StandardCharsets.UTF_8)));
        Path file = location.resolve("identity.sha256"); Files.writeString(file, "probe\t" + hash + "\n");
        var credentials = ServiceCredentials.load(file.toString(), 2);
        var actual = new AtomicReference<CompletableFuture<JsonObject>>();
        var started = new CompletableFuture<Void>();
        var count = new AtomicInteger();
        var business = ServiceBusiness.asynchronous((subject, body, context) -> {
            assertEquals("probe", subject);
            assertEquals(ServiceJson.parse(route.input()), body.getAsJsonObject("payload"));
            assertTrue(context.remainingNanos() > 0);
            count.incrementAndGet();
            var held = actual.get();
            if (held != null) { started.complete(null); return held; }
            return CompletableFuture.completedStage(ServiceJson.parse(route.output()));
        });
        var resources = new ServiceResources(new ServiceSpec(id, true, false, false), settings, Set.of("probe"));
        try {
            @BIND@
            var builder = HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).connectTimeout(TIMEOUT);
            var ssl = ServiceTestTls.client(settings, id + ".http");
            if (ssl != null) builder.sslContext(ssl);
            var client = builder.build();
            try {
                var network = new ServiceNetwork(id, settings, credentials, resources, business);
                return new Fixture(network.port(ServerType.HTTP), ssl != null, token, client, network, resources,
                        count, actual, started);
            } catch (RuntimeException | Error failure) { client.close(); throw failure; }
        } catch (Exception | Error failure) { resources.close(); throw failure; }
    }

    private static HttpRequest publish(final Route route, final HttpRequest.Builder request) {
        return "GET".equals(route.method()) ? request.GET().build()
                : request.header("content-type", "application/json").POST(HttpRequest.BodyPublishers.ofString(route.input())).build();
    }

    private record Route(String service, String method, String path, String operation, String port, String input, String output) { }

    private record Fixture(int port, boolean tls, String token, HttpClient client, ServiceNetwork network,
            ServiceResources resources, AtomicInteger calls, AtomicReference<CompletableFuture<JsonObject>> actual,
            CompletableFuture<Void> started) implements AutoCloseable {
        private HttpRequest.Builder request(final String path, final boolean authenticate) {
            var builder = HttpRequest.newBuilder(URI.create((tls ? "https" : "http") + "://127.0.0.1:" + port + path)).timeout(TIMEOUT);
            return authenticate ? builder.header("authorization", "Bearer " + token) : builder;
        }
        private HttpResponse<String> send(final HttpRequest request) throws IOException, InterruptedException {
            return client.send(request, HttpResponse.BodyHandlers.ofString());
        }
        @Override public void close() {
            try { network.close(); } finally {
                try { client.close(); } finally { resources.close(); }
            }
        }
    }
}
''';
