import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';

String serviceLocalMetricsRuntimeJava(List<LocalMetricsModulePlan> metrics, {bool online = false}) =>
    _runtime.replaceFirst('@OWNER_FILTER@', online ? '' : '.filter(spec -> !spec.remote())')
        .replaceFirst(
        '@SPECS@',
        metrics
            .map((module) =>
                'new Spec(${jsonEncode(module.spec.id)}, ${jsonEncode(module.spec.ownerRef)}, '
                '${jsonEncode(module.propertyKey(LocalMetricsModule.capacityPath))})')
            .join(',\n        '));

const _runtime = r'''package group.zn.zero.prototype;

import group.zn.zero.monitor.InMemoryMetricRegistry;
import group.zn.zero.monitor.MetricLabelPolicy;
import group.zn.zero.monitor.MetricRegistry;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

/** Creates the independent registries belonging to the selected local services. @author zn */
final class ServiceLocalMetricsRuntime {
    private static final MetricLabelPolicy LABEL_POLICY = new MetricLabelPolicy() { };
    private static final List<Spec> SPECS = List.of(
        @SPECS@);

    private record Spec(String id, String owner, String capacityKey) { }

    private ServiceLocalMetricsRuntime() { }

    static Map<String, Map<String, MetricRegistry>> prepare(final List<ServiceSpec> services, final ServiceSettings settings) {
        var selected = services.stream()@OWNER_FILTER@.map(ServiceSpec::id)
                .collect(Collectors.toUnmodifiableSet());
        var registries = new LinkedHashMap<String, Map<String, MetricRegistry>>();
        for (var spec : SPECS) {
            if (!selected.contains(spec.owner())) continue;
            var registry = new InMemoryMetricRegistry(LABEL_POLICY, settings.number(spec.capacityKey()));
            registries.computeIfAbsent(spec.owner(), ignored -> new LinkedHashMap<>()).put(spec.id(), registry);
        }
        registries.replaceAll((owner, modules) -> Map.copyOf(modules));
        return Map.copyOf(registries);
    }
}
''';
