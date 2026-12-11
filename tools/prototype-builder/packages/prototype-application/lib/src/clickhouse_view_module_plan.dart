import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';
import 'repository_module_resolution.dart';
import 'service_configuration.dart';

/// One selected ClickHouse view, owned by the service hosting the consuming module.
final class ClickHouseViewModulePlan {
  final ModuleInstanceSpec spec;
  final ArchitecturePortLink link;
  final BlueprintObject backend;
  final ClickHouseViewSelection view;

  const ClickHouseViewModulePlan._(this.spec, this.link, this.backend, this.view);

  String get materialKey => '${spec.id}.clickhouseView.credentialsFile';

  Map<String, Object> toJson(String? process) => {
    'id': spec.id,
    'ownerRef': spec.ownerRef,
    if (process != null) 'ownerProcess': process,
    'backendRef': backend.id,
    'linkRef': link.object.id,
    'sourcePortRef': link.sourcePortRef,
    'targetPortRef': link.targetPortRef,
    'configurationSource': 'architecture.links.${link.object.id}.attributes.resourceBinding.view',
    'runtimeConsumer': 'ServiceClickHouseView',
    'materialKey': materialKey,
    'view': view.toJson(),
  };

  static ClickHouseViewModulePlan? resolve(
    BlueprintDocument blueprint,
    ModuleInstanceSpec spec,
    ServiceConfiguration? inherited,
    List<Diagnostic> diagnostics,
  ) {
    final resolved = resolveRepositoryModule(
      blueprint, spec, inherited, diagnostics,
      diagnosticCode: 'MODULE-CLICKHOUSE-VIEW-01',
      dependency: ArchitectureDependency.clickhouse,
      binding: PortResourceBinding.clickHouseView,
      fields: const {},
      readTarget: (backend) => backend,
      invalidTargetMessage: '请把只读视图模块的消费端口连接到外部 ClickHouse 的提供端口。',
    );
    if (resolved == null) return null;
    if (spec.portRefs.length != 1) {
      diagnostics.add(Diagnostic(code: 'MODULE-CLICKHOUSE-VIEW-01',
        path: 'architecture.moduleInstances.${spec.id}.portRefs',
        relatedIds: [spec.id, ...spec.portRefs],
        severity: DiagnosticSeverity.error, blocking: true,
        explanation: '每个只读视图模块有一个资源消费端口。添加其他视图时请建立独立实例。',
      ));
      return null;
    }
    return ClickHouseViewModulePlan._(spec, resolved.link, resolved.backend,
        resolved.link.clickHouseView!);
  }
}
