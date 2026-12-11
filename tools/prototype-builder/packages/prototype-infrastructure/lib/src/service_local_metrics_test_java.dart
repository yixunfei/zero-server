import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';

String serviceLocalMetricsAssemblyTestJava(List<LocalMetricsModulePlan> modules) =>
    _test
        .replaceFirst('@CAPACITY@', LocalMetricsModule.capacityPath)
        .replaceFirst(
            '@OWNERS@',
            modules
                .map((module) =>
                    'Map.entry(${jsonEncode(module.spec.id)}, ${jsonEncode(module.spec.ownerRef)})')
                .join(',\n        '));

String serviceMetricObservationTestJava(List<ServiceMetricObservationPlan> routes) {
  final first = routes.first;
  final selected = routes.where((route) => route.service == first.service);
  return _observationTest
      .replaceFirst('@OWNER@', jsonEncode(first.service))
      .replaceFirst('@MODULE@', jsonEncode(first.module))
      .replaceFirst('@SETTINGS@', selected.map((route) =>
          'values.put(${jsonEncode(route.portKey)}, "0");\n'
          '        values.put(${jsonEncode(route.tokenFileKey)}, material.toString());'
      ).join('\n        '));
}

const _observationTest = r'''package group.zn.zero.prototype;

import group.zn.zero.monitor.MetricDefinition;
import group.zn.zero.monitor.MetricSample;
import group.zn.zero.monitor.MetricType;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Selected observation material, real HTTP admission and release. @author zn */
class ServiceMetricObservationTest {
    private static final String OWNER = @OWNER@;
    private static final String MODULE = @MODULE@;
    @TempDir Path temporary;

    @Test void publishesSelectedRegistryWithVerifiedMaterialAndReleasesTheListener() throws Exception {
        var selected = ServiceApplication.SERVICES.stream().filter(service -> OWNER.equals(service.id())).toList();
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        var random = new byte[32];
        new java.security.SecureRandom().nextBytes(random);
        String token = java.util.Base64.getUrlEncoder().withoutPadding().encodeToString(random);
        Path material = temporary.resolve("observation.txt");
        @SETTINGS@
        var settings = ServiceSettings.checked(values);
        assertTrue(ServiceMetricObservationRuntime.prepare(List.of(), settings).isEmpty());
        assertThrows(IllegalArgumentException.class, () -> ServiceMetricObservationRuntime.prepare(selected, settings));
        Files.writeString(material, "invalid\n");
        assertThrows(IllegalArgumentException.class, () -> ServiceMetricObservationRuntime.prepare(selected, settings));
        Files.writeString(material, token + "\n");
        var prepared = ServiceMetricObservationRuntime.prepare(selected, settings);
        var registries = ServiceLocalMetricsRuntime.prepare(selected, settings);
        var registry = registries.get(OWNER).get(MODULE);
        registry.register(new MetricDefinition("selected_observation_probe", "Selected observation", "count", List.of(), MetricType.GAUGE));
        registry.record(new MetricSample("selected_observation_probe", 23, Map.of(), Instant.now()));
        int port;
        try (var runtime = ZeroRuntimeExecutors.remoteIo("metrics-test", Duration.ofSeconds(3));
                var observation = new ServiceMetricObservationRuntime(); var client = HttpClient.newHttpClient()) {
            assertEquals(-1, observation.port(MODULE));
            observation.start(prepared, registries, Map.of(OWNER, runtime));
            port = observation.port(MODULE);
            assertTrue(port > 0);
            assertEquals(port, observation.ports().get(MODULE));
            var uri = URI.create("http://127.0.0.1:" + port + "/metrics");
            var request = HttpRequest.newBuilder(uri).timeout(Duration.ofSeconds(4));
            assertEquals(401, client.send(request.build(), HttpResponse.BodyHandlers.discarding()).statusCode());
            var response = client.send(request.header("Authorization", "Bearer " + token).build(), HttpResponse.BodyHandlers.ofString());
            assertEquals(200, response.statusCode());
            assertTrue(response.body().contains("selected_observation_probe 23"));
        }
        try (var rebound = new ServerSocket()) {
            rebound.setReuseAddress(true);
            rebound.bind(new InetSocketAddress("127.0.0.1", port));
        }
    }
}
''';

const _test = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.monitor.MetricDefinition;
import group.zn.zero.monitor.MetricRegistry;
import group.zn.zero.monitor.MetricSample;
import group.zn.zero.monitor.MetricType;
import java.io.IOException;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Checks owner scoping, capacity, isolation and clean state on a new application. @author zn */
class ServiceLocalMetricsAssemblyTest {
    private static final Map<String, String> OWNERS = Map.ofEntries(
        @OWNERS@);

    @Test void isolatedMetricRegistriesRetainOnlyTheirConfiguredHistory() throws Exception {
        var settings = ServiceSettings.load(null);
        assertTrue(ServiceLocalMetricsRuntime.prepare(List.of(), settings).isEmpty());
        var values = new LinkedHashMap<>(settings.snapshot());
        OWNERS.keySet().forEach(module -> values.put(module + ".@CAPACITY@", "1"));
        var limited = ServiceSettings.checked(values);
        var registries = new LinkedHashMap<String, MetricRegistry>();
        var scopes = new LinkedHashMap<String, ServiceResources>();
        try (var app = open(limited, registries, scopes)) {
            assertEquals(OWNERS.keySet(), registries.keySet());
            int index = 0;
            for (var registry : registries.values()) {
                assertTrue(registry.definitions().isEmpty());
                assertTrue(registry.samples().isEmpty());
                var name = "prototype_metrics_sample";
                registry.register(new MetricDefinition(name, "Synthetic metric", "count", List.of(), MetricType.GAUGE));
                registry.record(new MetricSample(name, -1D, Map.of(), Instant.EPOCH));
                registry.record(new MetricSample(name, index++, Map.of(), Instant.EPOCH));
            }
            int expected = 0;
            for (var registry : registries.values()) {
                assertEquals(1, registry.samples().size());
                assertEquals((double) expected++, registry.samples().getFirst().value());
            }
        }
        OWNERS.forEach((module, owner) ->
                assertThrows(IllegalStateException.class, () -> scopes.get(owner).metrics(module)));
        var reopened = new LinkedHashMap<String, MetricRegistry>();
        try (var app = open(limited, reopened, new LinkedHashMap<>())) {
            assertEquals(OWNERS.keySet(), reopened.keySet());
            reopened.values().forEach(registry -> assertTrue(registry.definitions().isEmpty()));
        }
    }

    private static ServiceApplication open(final ServiceSettings settings, final Map<String, MetricRegistry> registries,
            final Map<String, ServiceResources> scopes) throws IOException {
        return ServiceApplication.forLocal(settings, id -> resources -> {
            scopes.put(id, resources);
            assertThrows(IllegalArgumentException.class, () -> resources.metrics(null));
            OWNERS.forEach((module, owner) -> {
                if (id.equals(owner)) registries.put(module, resources.metrics(module));
                else assertThrows(IllegalArgumentException.class, () -> resources.metrics(module));
            });
            return (subject, request) -> new JsonObject();
        });
    }
}
''';
