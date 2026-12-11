import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';
import 'repository_module_resolution.dart';
import 'service_configuration.dart';

/// 一个服务拥有的 MongoDB 目标及 Repository 启动配置。
class MongoRepositoryModulePlan {
  static const diagnosticCode = 'MODULE-MONGO-REPOSITORY-01';

  final ModuleInstanceSpec spec;
  final BlueprintObject backend;
  final ArchitecturePortLink link;
  final MongoRepositoryTarget target;
  final Map<String, EffectiveServiceParameter> configuration;

  MongoRepositoryModulePlan._(this.spec, this.backend, this.link, this.target,
      Map<String, EffectiveServiceParameter> configuration)
      : configuration = Map.unmodifiable(configuration);

  String propertyKey(String path) => '${spec.id}.$path';
  String get materialKey => '${spec.id}.mongo.credentialsFile';

  Map<String, Object> toJson() => {
        'id': spec.id,
        'ownerRef': spec.ownerRef,
        'definitionRef': spec.definitionRef,
        'providerRef': spec.providerRef,
        'backendRef': backend.id,
        'linkRef': link.object.id,
        'target': target.toJson(),
        'materialKey': materialKey,
        'configuration': {
          for (final entry in configuration.entries)
            entry.key: {
              ...entry.value.toJson(),
              'property': propertyKey(entry.key),
              'phase': 'startup',
              'consumer': 'ServiceMongoRepositoryRuntime',
            },
        },
      };

  static MongoRepositoryModulePlan? resolve(
      BlueprintDocument blueprint,
      ModuleInstanceSpec spec,
      ServiceConfiguration? inherited,
      List<Diagnostic> diagnostics) {
    final resolved = resolveRepositoryModule(
        blueprint, spec, inherited, diagnostics,
        diagnosticCode: diagnosticCode,
        dependency: ArchitectureDependency.mongo,
        binding: PortResourceBinding.mongoRepositoryBackend,
        fields: MongoRepositoryModule.fields,
        readTarget: (backend) => MongoRepositoryTarget.read(
            backend?.attributes[MongoRepositoryTarget.field]),
        invalidTargetMessage: '连接 MongoDB 模块消费端口与已配置地址和数据库的外部提供端口。');
    if (resolved == null) return null;
    return MongoRepositoryModulePlan._(spec, resolved.backend, resolved.link,
        resolved.target, resolved.configuration);
  }
}
