import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';
import 'service_configuration.dart';
import 'repository_module_resolution.dart';

/// 一个服务独立拥有的 PostgreSQL 连接与 Repository 工厂配置。
class PostgresqlRepositoryModulePlan {
  static const diagnosticCode = 'MODULE-POSTGRESQL-REPOSITORY-01';

  final ModuleInstanceSpec spec;
  final BlueprintObject backend;
  final ArchitecturePortLink link;
  final PostgresqlRepositoryTarget target;
  final Map<String, EffectiveServiceParameter> configuration;

  PostgresqlRepositoryModulePlan._(this.spec, this.backend, this.link,
      this.target, Map<String, EffectiveServiceParameter> configuration)
      : configuration = Map.unmodifiable(configuration);

  String propertyKey(String path) => '${spec.id}.$path';
  String get materialKey => '${spec.id}.postgresql.credentialsFile';

  Map<String, Object> toJson() => {
        'id': spec.id,
        'ownerRef': spec.ownerRef,
        'definitionRef': spec.definitionRef,
        'providerRef': spec.providerRef,
        'backendRef': backend.id,
        'linkRef': link.object.id,
        'target': target.toJson(),
        if (link.postgresqlTable != null)
          'tableSource': 'architecture.links.${link.object.id}.attributes.resourceBinding.table',
        'materialKey': materialKey,
        'configuration': {
          for (final entry in configuration.entries)
            entry.key: {
              ...entry.value.toJson(),
              'property': propertyKey(entry.key),
              'phase': 'startup',
              'consumer': 'ServicePostgresqlRepositoryRuntime',
            },
        },
      };

  static PostgresqlRepositoryModulePlan? resolve(
      BlueprintDocument blueprint,
      ModuleInstanceSpec spec,
      ServiceConfiguration? inherited,
      List<Diagnostic> diagnostics) {
    final resolved = resolveRepositoryModule(
        blueprint, spec, inherited, diagnostics,
        diagnosticCode: diagnosticCode,
        dependency: ArchitectureDependency.postgresql,
        binding: PortResourceBinding.postgresqlRepositoryBackend,
        fields: PostgresqlRepositoryModule.fields,
        readTarget: (backend) => PostgresqlRepositoryTarget.read(
            backend?.attributes[PostgresqlRepositoryTarget.field]),
        invalidTargetMessage: '连接 PostgreSQL 模块消费端口与已配置地址、数据库及表的外部提供端口。');
    if (resolved == null) return null;
    return PostgresqlRepositoryModulePlan._(spec, resolved.backend,
        resolved.link, resolved.target.withTable(resolved.link.postgresqlTable),
        resolved.configuration);
  }
}
