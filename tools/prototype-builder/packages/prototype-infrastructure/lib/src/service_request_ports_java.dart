import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

String serviceRequestPortsJava(
    Iterable<ServiceCallLink> calls, Iterable<ServiceMessagePlan> messages,
    Iterable<ServiceIngressPlan> ingress) {
  final selected = <String, Map<String, String>>{};
  final routes = <String>[];
  for (final (id, target, port, operation) in [
    for (final call in calls.where((call) => call.needsUserPortHandler))
      (call.id, call.target, call.portLink!.targetPortRef, call.operationContract!.wireOperation),
    for (final route in messages.where((route) => route.targetModuleRef != null))
      (route.id, route.target.id, route.link.targetPortRef, 'message:${route.contract.wireMessage}'),
  ]) {
    (selected[target] ??= {})[port] = operation;
    routes.add('case ${jsonEncode(id)} -> ${jsonEncode(port)};');
  }
  for (final route in ingress) {
    (selected[route.service] ??= {})[route.link.targetPortRef] =
        route.contract.wireOperation;
  }
  final services = [
    for (final entry in selected.entries)
      'case ${jsonEncode(entry.key)} -> Map.ofEntries(${entry.value.entries.map((port) => 'Map.entry(${jsonEncode(port.key)}, ${jsonEncode(port.value)})').join(', ')});',
  ];
  return _requestPorts
      .replaceFirst('@ROUTES@', routes.join('\n            '))
      .replaceFirst('@SERVICES@', services.join('\n            '));
}

const _requestPorts = r'''package group.zn.zero.prototype;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;

/** 组合根在职责工厂阶段收集端口处理器，发布后只读。 @author zn */
final class ServiceRequestPorts {
    private static final ServiceBusiness UNBOUND = (subject, request) -> {
        throw new UnsupportedOperationException("OPERATION_NOT_IMPLEMENTED");
    };
    private final Map<String, String> selected;
    private final Map<String, ServiceBusiness> handlers = new LinkedHashMap<>();
    private boolean sealed;

    ServiceRequestPorts(final String service) {
        selected = switch (service) {
            @SERVICES@
            default -> Map.of();
        };
    }

    synchronized void bind(final String port, final String operation, final ServiceBusiness handler) {
        if (sealed) throw new IllegalStateException("request port registration closed");
        if (port == null || !Objects.requireNonNull(operation).equals(selected.get(port))) {
            throw new IllegalArgumentException("request port or operation not selected for service");
        }
        if (handlers.putIfAbsent(port, Objects.requireNonNull(handler)) != null) {
            throw new IllegalArgumentException("request port already bound");
        }
    }

    synchronized Map<String, ServiceBusiness> seal() {
        sealed = true;
        return Map.copyOf(handlers);
    }

    static ServiceBusiness handler(final String link, final Map<String, ServiceBusiness> handlers,
            final ServiceBusiness fallback) {
        String port = switch (link) {
            @ROUTES@
            default -> null;
        };
        return port == null ? fallback : handlers.getOrDefault(port, UNBOUND);
    }
}
''';
