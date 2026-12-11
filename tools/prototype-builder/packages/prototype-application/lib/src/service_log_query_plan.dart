import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';
import 'service_log_collection_plan.dart';

/// Resolves the authorized read relation against the collector's own storage.
final class ServiceLogQueryPlan {
  static const operation = 'readCollectedLogsV1';
  final ArchitecturePortLink link;
  final ServiceLogCollectionPlan collector;
  final String client;
  final String endpoint;

  const ServiceLogQueryPlan._(this.link, this.collector, this.client, this.endpoint);

  String get id => link.object.id;
  String get service => collector.module.ownerRef;
  String get materialKey => '$id.logQuery.credentialsFile';
  PortLogQueryBinding get binding => link.logQueryBinding!;

  Map<String, Object> toJson(String? process) => {
    'id': id,
    'clientRef': client,
    'sourcePortRef': link.sourcePortRef,
    'targetPortRef': link.targetPortRef,
    'targetModuleRef': collector.module.id,
    'ownerService': service,
    if (process != null) 'ownerProcess': process,
    'endpointRef': endpoint,
    'operation': operation,
    'topic': collector.input.topic,
    'materialKey': materialKey,
    ...binding.toJson(),
  };

  static List<ServiceLogQueryPlan> resolve(BlueprintDocument blueprint,
      List<ServiceLogCollectionPlan> collectors, List<Diagnostic> diagnostics) {
    final graph = blueprint.architecture;
    final candidates = graph.links.where((link) =>
        ArchitecturePortLink.isDeclared(link) && link.attributes.containsKey(PortLogQueryBinding.field));
    if (candidates.isEmpty) return const [];
    final invalid = {
      for (final issue in validateArchitecturePorts(blueprint))
        if (issue.blocking) ...issue.relatedIds,
    };
    final ports = {for (final port in graph.ports) port.id: port};
    final clients = {
      for (final component in graph.components)
        if (ArchitectureDependency.read(component) == ArchitectureDependency.externalClient &&
            component.attributes['runtime'] == 'external') component.id,
    };
    final byModule = {for (final collector in collectors) collector.module.id: collector};
    final result = <ServiceLogQueryPlan>[];
    for (final object in candidates) {
      void reject(String explanation) => diagnostics.add(Diagnostic(
        code: 'ARCH-LOG-QUERY-01', path: 'architecture.links.${object.id}.logQueryBinding',
        relatedIds: [object.id, ...object.refs], severity: DiagnosticSeverity.error,
        explanation: explanation, blocking: true,
      ));
      final link = ArchitecturePortLink.read(object);
      if (link == null || invalid.contains(object.id) || object.refs.any(invalid.contains) ||
          blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
        reject('请核对日志读取关系与端口。');
        continue;
      }
      final source = ports[link.sourcePortRef]!;
      final target = ports[link.targetPortRef]!;
      final collector = byModule[target.ownerRef];
      if (!clients.contains(source.ownerRef) || collector == null || collector.output == null) {
        reject('日志读取需要外部客户端及已绑定 ClickHouse 存储的采集模块。');
        continue;
      }
      final endpoint = graph.endpoints.where((entry) => entry.id == target.transportBindingRef &&
          entry.attributes['ownerRef'] == collector.module.ownerRef).firstOrNull;
      if (endpoint == null || endpoint.attributes['transport'] != 'tcp' ||
          endpoint.attributes['security'] != ServiceEndpointSecurity.tls.name) {
        reject('采集模块的提供端口需要选择所属职责的 TLS TCP 监听。');
        continue;
      }
      result.add(ServiceLogQueryPlan._(link, collector, source.ownerRef, endpoint.id));
    }
    return List.unmodifiable(result);
  }
}
