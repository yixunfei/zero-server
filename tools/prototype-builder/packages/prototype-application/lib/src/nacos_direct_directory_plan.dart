import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';
import 'service_call_plan.dart';

/// Nacos is an optional control-plane dependency of a typed direct call.
class NacosDirectDirectoryPlan {
  final String id;
  final NacosDirectoryTarget target;

  const NacosDirectDirectoryPlan(this.id, this.target);

  static const diagnosticCode = 'SERVICE-NACOS-DIRECT-01';

  static String materialKey(String role) => '$role.nacosDirect.credentialsFile';

  static Set<String> candidates(ArchitectureBlueprint architecture) {
    final ports = ServiceCallPlan.requestPortServiceOwners(architecture);
    return {
      for (final object in architecture.links)
        if (ArchitecturePortLink.read(object) case final link?
            when link.requestBinding?.routing == PortRequestRouting.nacosDirectory) ...[
          if (ports[link.sourcePortRef] case final owner?) owner,
          if (ports[link.targetPortRef] case final owner?) owner,
        ],
    };
  }

  static Map<String, NacosDirectDirectoryPlan> resolve(
      ArchitectureBlueprint architecture,
      List<ServiceCallLink> calls,
      List<ServiceDesign> services,
      List<Diagnostic> diagnostics) {
    final byRole = <String, NacosDirectDirectoryPlan>{};
    final roles = {for (final service in services) service.id: service};
    for (final call in calls) {
      final ref = call.nacosDirectoryRef;
      if (ref == null) continue;
      final components =
          architecture.components.where((object) => object.id == ref);
      final component = components.length == 1 ? components.single : null;
      final target = NacosDirectoryTarget.read(
          component?.attributes[NacosDirectoryTarget.field]);
      final participants = [call.source, call.target];
      final incompatible = participants.any((id) =>
          roles[id]?.nacosDiscovery == true ||
          (byRole.containsKey(id) && byRole[id]!.id != ref));
      if (component == null ||
          architecture.allObjects.where((object) => object.id == ref).length !=
              1 ||
          component.kind != 'component' ||
          component.scope != ScopeKind.project ||
          component.scopeRef != null ||
          component.refs.isNotEmpty ||
          component.attributes['runtime'] != 'external' ||
          ArchitectureDependency.read(component) !=
              ArchitectureDependency.nacos ||
          target == null ||
          incompatible) {
        diagnostics.add(Diagnostic(
            code: diagnosticCode,
            path: 'architecture.links.${call.id}.requestBinding.discoveryRef',
            relatedIds: [call.id, ref],
            severity: DiagnosticSeverity.error,
            explanation:
                '请选择有公开回环地址和命名空间的唯一 Nacos 节点。每个职责只接一个直连目录，现有发现开关需独立配置。',
            blocking: true));
        continue;
      }
      final directory = NacosDirectDirectoryPlan(ref, target);
      for (final role in participants) {
        byRole[role] = directory;
      }
    }
    return Map.unmodifiable(byRole);
  }

  Map<String, Object> toJson() => {'id': id, ...target.toJson()};
}
