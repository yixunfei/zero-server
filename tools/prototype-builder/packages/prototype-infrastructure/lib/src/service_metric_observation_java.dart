import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceMetricObservationRuntimeJava(
  Iterable<ServiceMetricObservationPlan> observations,
) =>
    _runtime.replaceFirst('@SPECS@', observations.map((route) => 'new Spec('
        '${jsonEncode(route.module)}, ${jsonEncode(route.service)}, '
        '${jsonEncode(route.portKey)}, ${jsonEncode(route.tokenFileKey)})')
        .join(',\n        '));

const _runtime = r'''package group.zn.zero.prototype;

import group.zn.zero.monitor.MetricRegistry;
import group.zn.zero.monitor.PrometheusExporter;
import group.zn.zero.monitor.PrometheusHttpEndpoint;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Publishes only the selected owner registries and uses their managed executors. @author zn */
final class ServiceMetricObservationRuntime implements AutoCloseable {
    private static final List<Spec> SPECS = List.of(
        @SPECS@);
    private record Spec(String module, String owner, String portKey, String tokenKey) { }
    record Prepared(String module, String owner, int port, String token) {
        @Override public String toString() { return "Prepared observation " + module; }
    }

    private final Map<String, PrometheusHttpEndpoint> endpoints = new LinkedHashMap<>();
    private volatile boolean ready;

    static List<Prepared> prepare(final List<ServiceSpec> services, final ServiceSettings settings) {
        var selected = services.stream().map(ServiceSpec::id).collect(java.util.stream.Collectors.toUnmodifiableSet());
        var result = new ArrayList<Prepared>();
        for (var spec : SPECS) {
            if (!selected.contains(spec.owner())) continue;
            int port = settings.number(spec.portKey());
            if (port > 65535) throw new IllegalArgumentException("invalid observation port: " + spec.module());
            result.add(new Prepared(spec.module(), spec.owner(), port, token(settings.text(spec.tokenKey()), spec.module())));
        }
        return List.copyOf(result);
    }

    private static String token(final String material, final String module) {
        try {
            var path = Path.of(material);
            if (!path.isAbsolute() || !Files.isRegularFile(path)) throw new IllegalArgumentException();
            try (var input = Files.newInputStream(path)) {
                var bytes = input.readNBytes(131);
                var value = new String(bytes, StandardCharsets.US_ASCII).replaceFirst("\\r?\\n\\z", "");
                if (value.matches("[A-Za-z0-9_-]{43,128}")) return value;
            }
        } catch (IOException | IllegalArgumentException failure) {
            throw new IllegalArgumentException("invalid observation token material: " + module);
        }
        throw new IllegalArgumentException("invalid observation token material: " + module);
    }

    void start(final List<Prepared> prepared, final Map<String, Map<String, MetricRegistry>> registries,
            final Map<String, ZeroRuntimeExecutors> executors) {
        var exporter = new PrometheusExporter();
        for (var spec : prepared) {
            var registry = registries.get(spec.owner()).get(spec.module());
            var endpoint = PrometheusHttpEndpoint.snapshot(spec.port(), () -> exporter.export(registry),
                    executors.get(spec.owner()).remoteIoExecutor(), spec.token(), () -> ready);
            try {
                endpoint.start();
            } catch (IOException failure) {
                throw new IllegalStateException("observation listener could not start: " + spec.module(), failure);
            }
            endpoints.put(spec.module(), endpoint);
        }
        ready = true;
    }

    int port(final String module) {
        var endpoint = endpoints.get(module);
        return endpoint == null ? -1 : endpoint.address().getPort();
    }

    Map<String, Integer> ports() {
        var result = new LinkedHashMap<String, Integer>();
        endpoints.forEach((id, endpoint) -> result.put(id, endpoint.address().getPort()));
        return result;
    }

    @Override public void close() {
        ready = false;
        for (var endpoint : new ArrayList<>(endpoints.values()).reversed()) endpoint.close();
        endpoints.clear();
    }
}
''';
