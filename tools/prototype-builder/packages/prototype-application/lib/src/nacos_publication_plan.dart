import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';

/// One selected registration destination for a framework discovery module.
final class NacosPublicationPlan {
  final ArchitecturePortLink link;
  final String nodeRef;
  final NacosDirectoryTarget target;

  const NacosPublicationPlan(this.link, this.nodeRef, this.target);

  static Map<String, NacosPublicationPlan> resolve(
    ArchitectureBlueprint architecture,
    List<Diagnostic> diagnostics,
  ) {
    final ports = {for (final port in architecture.ports) port.id: port};
    final modules = {for (final spec in architecture.moduleInstances) spec.id: spec};
    final components = {for (final node in architecture.components) node.id: node};
    final plans = <String, NacosPublicationPlan>{};
    for (final object in architecture.links) {
      final link = ArchitecturePortLink.read(object);
      if (link == null || link.resourceBinding != PortResourceBinding.nacosPublication) {
        continue;
      }
      final module = modules[ports[link.sourcePortRef]?.ownerRef];
      final node = components[ports[link.targetPortRef]?.ownerRef];
      final target = NacosDirectoryTarget.read(node?.attributes[NacosDirectoryTarget.field]);
      if (module == null ||
          !module.isNacosDiscovery ||
          module.portRefs.length != 1 ||
          module.portRefs.single != link.sourcePortRef ||
          node == null ||
          node.kind != 'component' ||
          node.scope != ScopeKind.project ||
          node.scopeRef != null ||
          node.refs.isNotEmpty ||
          node.attributes['runtime'] != 'external' ||
          ArchitectureDependency.read(node) != ArchitectureDependency.nacos ||
          target == null ||
          plans.containsKey(module.ownerRef)) {
        diagnostics.add(Diagnostic(
          code: 'SERVICE-NACOS-PUBLICATION-01',
          severity: DiagnosticSeverity.error,
          path: 'architecture.links.${object.id}.attributes.resourceBinding',
          relatedIds: [object.id, link.sourcePortRef, link.targetPortRef,
            if (module != null) module.id, if (node != null) node.id],
          explanation: 'Nacos 发布需要发现模块的唯一消费端口及一个已配置地址和命名空间的外部 Nacos 节点。',
          blocking: true,
        ));
        continue;
      }
      plans[module.ownerRef] = NacosPublicationPlan(link, node.id, target);
    }
    return Map.unmodifiable(plans);
  }

  Map<String, Object> toJson() => {
    'linkRef': link.object.id,
    'nodeRef': nodeRef,
    ...target.toJson(),
  };
}
