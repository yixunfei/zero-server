import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';
import 'service_configuration.dart';

/// 显式 Redis 客户端的连接关系和模块启动配置，解析不取得后端资源。
class RedisCacheModulePlan {
  static const diagnosticCode = 'MODULE-REDIS-CACHE-01';

  final ModuleInstanceSpec spec;
  final BlueprintObject backend;
  final ArchitecturePortLink link;
  final RedisConnectionTarget target;
  String get endpoint => target.seeds.first;
  final Map<String, EffectiveServiceParameter> configuration;

  RedisCacheModulePlan._(this.spec, this.backend, this.link, this.target,
      Map<String, EffectiveServiceParameter> configuration)
      : configuration = Map.unmodifiable(configuration);

  String propertyKey(String path) => '${spec.id}.$path';
  String get materialKey => '${spec.id}.redis.credentialsFile';

  Map<String, Object> toJson() => {
        'id': spec.id,
        'ownerRef': spec.ownerRef,
        'definitionRef': spec.definitionRef,
        'providerRef': spec.providerRef,
        'backendRef': backend.id,
        'linkRef': link.object.id,
        'endpoint': endpoint,
        if (backend.attributes.containsKey(RedisConnectionTarget.field))
          'connection': target.toJson(),
        'materialKey': materialKey,
        'configuration': {
          for (final entry in configuration.entries)
            entry.key: {
              ...entry.value.toJson(),
              'property': propertyKey(entry.key),
              'phase': 'startup',
              'consumer': 'ServiceRedisCacheRuntime.prepare / ServiceRedisCache',
            },
        },
      };

  static RedisCacheModulePlan? resolve(BlueprintDocument blueprint,
      ModuleInstanceSpec spec, ServiceConfiguration? inherited, List<Diagnostic> diagnostics) {
    final graph = blueprint.architecture;
    final start = diagnostics.length;
    void reject(String field, String message, [List<String> ids = const []]) =>
        diagnostics.add(Diagnostic(code: diagnosticCode,
            path: 'architecture.moduleInstances.${spec.id}.$field',
            relatedIds: [spec.id, spec.ownerRef, ...ids],
            severity: DiagnosticSeverity.error, explanation: message, blocking: true));
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
        spec.id == blueprint.project.id ||
        graph.moduleInstances.where((module) => module.id == spec.id).length != 1 ||
        graph.allObjects.any((object) => object.id == spec.id) ||
        graph.ports.any((port) => port.id == spec.id)) {
      reject('id', 'Redis 缓存模块需要唯一稳定 ID 及 schema 2.0.0。');
    }
    if (inherited == null || graph.roles.where((role) => role.id == spec.ownerRef).length != 1) {
      reject('ownerRef', 'Redis 缓存模块需要唯一的有效服务 owner。');
    }
    for (final entry in spec.configuration.entries) {
      final field = RedisCacheModule.fields[entry.key];
      if (field == null || !field.accepts(entry.value)) {
        reject('configuration.${entry.key}',
            field == null ? '未知 Redis 缓存模块参数。' : '需要${field.valueDescription}。');
      } else if (blueprint.configuration.any((value) => value.path == entry.key && !value.allowOverride &&
          (value.scope == ScopeKind.project || (value.scope == ScopeKind.role && value.scopeRef == spec.ownerRef)))) {
        reject('configuration.${entry.key}', '上级配置禁止覆盖。');
      }
    }
    if (start != diagnostics.length || inherited == null) return null;

    final ports = {for (final port in graph.ports) port.id: port};
    final links = graph.links.map(ArchitecturePortLink.read).whereType<ArchitecturePortLink>()
        .where((link) => link.resourceBinding == PortResourceBinding.redisCacheBackend &&
            ports[link.sourcePortRef]?.ownerRef == spec.id).toList();
    if (links.length != 1) {
      reject('portRefs', 'Redis 缓存模块需要一条到外部 Redis 节点的显式后端关系。',
          links.map((link) => link.object.id).toList());
      return null;
    }
    final link = links.single;
    final target = ports[link.targetPortRef];
    final backends = graph.allObjects.where((object) => object.id == target?.ownerRef).toList();
    final backend = backends.length == 1 ? backends.single : null;
    final endpoint = backend?.attributes[ArchitectureDependency.redisEndpointField];
    RedisConnectionTarget? connection;
    try {
      if (backend?.attributes.containsKey(RedisConnectionTarget.field) == true) {
        if (endpoint != null) throw const FormatException('请保留一份 Redis 连接设置。');
        connection = RedisConnectionTarget.fromJson(backend!.attributes[RedisConnectionTarget.field]);
      } else if (endpoint is String) {
        connection = RedisConnectionTarget([endpoint]);
      }
    } on FormatException catch (failure) {
      reject('portRefs', failure.message, [link.object.id, if (backend != null) backend.id]);
      return null;
    }
    if (backend == null || backend.kind != 'component' ||
        ArchitectureDependency.read(backend) != ArchitectureDependency.redis ||
        backend.attributes['runtime'] != 'external' ||
        connection == null ||
        !spec.portRefs.contains(link.sourcePortRef) ||
        validateArchitecturePorts(blueprint).any((issue) => issue.blocking && issue.relatedIds.contains(link.object.id))) {
      reject('portRefs', 'Redis 后端关系需要连接模块消费端口和已配置地址的外部 Redis 提供端口。',
          [link.object.id, if (backend != null) backend.id]);
      return null;
    }
    return RedisCacheModulePlan._(spec, backend, link, connection, {
      for (final key in RedisCacheModule.fields.keys) key: inherited.values[key]!.forModule(spec),
    });
  }
}
