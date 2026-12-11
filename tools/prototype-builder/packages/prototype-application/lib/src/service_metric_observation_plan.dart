import 'package:prototype_catalog/prototype_catalog.dart' show LocalMetricsModule;
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';

/// A selected external observer reads exactly one module's metrics on loopback.
final class ServiceMetricObservationPlan {
  final ArchitecturePortLink link;
  final String observer;
  final String service;
  final String module;

  const ServiceMetricObservationPlan._(
    this.link,
    this.observer,
    this.service,
    this.module,
  );

  static const address = '127.0.0.1';
  int get port => link.observationBinding!.port;
  String get portKey => '$module.metrics.http.port';
  String get tokenFileKey => '$module.metrics.http.tokenFile';

  Map<String, Object> toJson(String? process) => {
        'id': link.object.id,
        'observerRef': observer,
        'sourcePortRef': link.sourcePortRef,
        'targetPortRef': link.targetPortRef,
        'ownerService': service,
        if (process != null) 'ownerProcess': process,
        'targetModuleRef': module,
        'transport': PortObservationBinding.kind,
        'address': address,
        'port': port,
        'portKey': portKey,
        'tokenFileKey': tokenFileKey,
        'path': '/metrics',
      };

  static Map<String, ServiceMetricObservationPlan> resolve(
    BlueprintDocument blueprint,
    Set<String> onlineServices,
    List<Diagnostic> diagnostics,
  ) {
    final graph = blueprint.architecture;
    final candidates = graph.links.where((link) =>
        ArchitecturePortLink.isDeclared(link) &&
        link.attributes.containsKey(PortObservationBinding.field));
    if (candidates.isEmpty) return const {};
    final invalid = {
      for (final issue in validateArchitecturePorts(blueprint))
        if (issue.blocking) ...issue.relatedIds,
    };
    final ports = {for (final port in graph.ports) port.id: port};
    final modules = {for (final module in graph.moduleInstances) module.id: module};
    final observers = {
      for (final object in graph.components)
        if (object.attributes['runtime'] == 'external' &&
            ArchitectureDependency.read(object) ==
                ArchitectureDependency.externalClient)
          object.id,
    };
    final plans = <String, ServiceMetricObservationPlan>{};
    for (final object in candidates) {
      void reject(String message) => diagnostics.add(Diagnostic(
        code: 'ARCH-OBSERVATION-01',
        path: 'architecture.links.${object.id}.observationBinding',
        relatedIds: [object.id, ...object.refs],
        severity: DiagnosticSeverity.error,
        explanation: message,
        blocking: true,
      ));
      final link = ArchitecturePortLink.read(object);
      if (link == null || invalid.contains(object.id) ||
          object.refs.any(invalid.contains) ||
          blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
        reject('请核对指标轮询关系和端口。');
        continue;
      }
      final source = ports[link.sourcePortRef]!;
      final target = ports[link.targetPortRef]!;
      final module = modules[target.ownerRef];
      if (!observers.contains(source.ownerRef) || module == null ||
          !LocalMetricsModule.matches(module.definitionRef, module.providerRef) ||
          !onlineServices.contains(module.ownerRef) ||
          module.portRefs.length != 1 || module.portRefs.single != target.id) {
        reject('指标轮询需要独立外部观察端，以及在线职责所拥有的指标模块提供端口。');
        continue;
      }
      if (plans.containsKey(module.id)) {
        reject('同一指标模块只能配置一个观察监听。');
        continue;
      }
      plans[module.id] = ServiceMetricObservationPlan._(
        link, source.ownerRef, module.ownerRef, module.id,
      );
    }
    return plans;
  }
}
