import 'package:prototype_catalog/prototype_catalog.dart' show LocalLogModule;
import 'package:prototype_domain/prototype_domain.dart';

/// 将所属日志模块和一个预先部署的 Kafka 主题关联。
final class ServiceLogExportPlan {
  final ArchitecturePortLink link;
  final ServiceKafkaBroker broker;
  final ModuleInstanceSpec module;

  const ServiceLogExportPlan._(this.link, this.broker, this.module);

  PortLogExportBinding get binding => link.logExportBinding!;
  String get materialKey => '${module.id}.log.kafka.credentialsFile';

  Map<String, Object> toJson(String? process) => {
        'id': link.object.id,
        'moduleRef': module.id,
        'ownerService': module.ownerRef,
        if (process != null) 'ownerProcess': process,
        'sourcePortRef': link.sourcePortRef,
        'targetPortRef': link.targetPortRef,
        'brokerRef': broker.id,
        'materialKey': materialKey,
        ...binding.toJson(),
      };

  static Map<String, ServiceLogExportPlan> resolve(
    BlueprintDocument blueprint,
    Set<String> onlineServices,
    List<Diagnostic> diagnostics,
  ) {
    final graph = blueprint.architecture;
    final candidates = graph.links.where((link) =>
        ArchitecturePortLink.isDeclared(link) &&
        link.attributes.containsKey(PortLogExportBinding.field));
    if (candidates.isEmpty) return const {};
    final invalid = {
      for (final issue in validateArchitecturePorts(blueprint))
        if (issue.blocking) ...issue.relatedIds,
    };
    final ports = {for (final port in graph.ports) port.id: port};
    final modules = {for (final module in graph.moduleInstances) module.id: module};
    final components = {for (final component in graph.components) component.id: component};
    final plans = <String, ServiceLogExportPlan>{};
    for (final object in candidates) {
      void reject(String message) => diagnostics.add(Diagnostic(
        code: 'ARCH-LOG-EXPORT-01',
        path: 'architecture.links.${object.id}.logExportBinding',
        relatedIds: [object.id, ...object.refs],
        severity: DiagnosticSeverity.error,
        explanation: message,
        blocking: true,
      ));
      final link = ArchitecturePortLink.read(object);
      if (link == null || invalid.contains(object.id) ||
          object.refs.any(invalid.contains) ||
          blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
        reject('请核对日志出口关系及两端端口。');
        continue;
      }
      final source = ports[link.sourcePortRef]!;
      final target = ports[link.targetPortRef]!;
      final module = modules[source.ownerRef];
      final component = components[target.ownerRef];
      ServiceKafkaBroker? broker;
      if (component != null) {
        try {
          broker = ServiceKafkaBroker.read(component);
        } on FormatException catch (failure) {
          reject(failure.message);
          continue;
        }
      }
      if (module == null || broker == null ||
          !LocalLogModule.matches(module.definitionRef, module.providerRef) ||
          !onlineServices.contains(module.ownerRef) ||
          module.portRefs.length != 1 || module.portRefs.single != source.id) {
        reject('日志出口需要在线职责的本地日志模块消费端口及外部 Kafka 提供端口。');
        continue;
      }
      if (plans.containsKey(module.id)) {
        reject('每个日志模块只能配置一个 Kafka 出口。');
        continue;
      }
      plans[module.id] = ServiceLogExportPlan._(link, broker, module);
    }
    return Map.unmodifiable(plans);
  }
}
