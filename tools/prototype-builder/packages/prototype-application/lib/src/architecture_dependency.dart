import 'package:prototype_domain/prototype_domain.dart';

import 'config_csv_schema.dart' show configCsvSame;
import 'project_generation.dart';
import 'service_editing_ids.dart';
import 'service_kafka_editing.dart';

/// 外部资源目录用于记录拓扑及部署意图。实际接线继续由各能力装配负责。
enum ArchitectureDependency {
  postgresql('PostgreSQL', '数据库名或部署材料别名', 'PostgreSQL / JDBC'),
  mongo('MongoDB', '数据库与集合名称', 'MongoDB wire protocol'),
  clickhouse('ClickHouse', '日志库和表', 'ClickHouse HTTP / HTTPS'),
  hadoop('Hadoop', 'HDFS 归档目录', 'WebHDFS HTTPS'),
  redis('Redis', '键空间或用途', 'RESP'),
  mysql('MySQL / MariaDB', '数据库名', 'MySQL wire protocol'),
  kafka('Kafka', '主题及消费者组', 'Kafka protocol'),
  nacos('Nacos', '命名空间与服务组', 'Nacos discovery'),
  leaseRegistry('自定义租约目录', '注册目录用途', 'Lease directory HTTP'),
  objectStorage('对象存储', '存储桶与前缀', 'HTTPS / S3 API'),
  proxy('负载均衡 / 代理', '路由名称与转发目标', 'TCP / HTTPS'),
  externalApi('外部服务 / 自定义', '服务用途或材料别名', 'HTTPS'),
  externalClient('外部客户端', '客户端用途', 'TCP / WebSocket');

  const ArchitectureDependency(this.label, this.settingLabel, this.protocol);
  final String label;
  final String settingLabel;
  final String protocol;

  static const marker = 'architectureDraftDependency';
  static const linkKind = ServiceDirectRoute.linkKind;
  static const redisEndpointField = 'redisCacheEndpoint';
  static final _loopbackEndpoint = RegExp(r'^127\.0\.0\.1:([1-9][0-9]{0,4})$');

  static bool acceptsRedisEndpoint(String value) =>
      !value.contains(',') && ServiceKafkaBroker.acceptsBootstrap(value);

  static bool acceptsLoopbackEndpoint(String value) {
    final match = _loopbackEndpoint.firstMatch(value);
    return match != null && match.end == value.length && int.parse(match.group(1)!) <= 65535;
  }

  static ArchitectureDependency? read(BlueprintObject object) => values
      .where((kind) => object.attributes[marker] == kind.name)
      .firstOrNull;

  static bool isDraft(BlueprintObject object) =>
      object.attributes.containsKey(marker) ||
      object.attributes['kind'] == linkKind;

  static bool isHttpRequest(BlueprintObject object) =>
      ArchitectureInterface.read(object) == ArchitectureInterface.http;
}

/// 公开连接设置。授权材料以模块配置文件另行注入。
final class RedisConnectionTarget {
  static const field = 'redisConnectionTarget';
  final List<String> seeds;
  final bool cluster;
  final bool readReplicas;
  final bool tls;

  RedisConnectionTarget(Iterable<String> seeds, {this.cluster = false,
      this.readReplicas = false, this.tls = false}) : seeds = List.unmodifiable(seeds) {
    if (!this.seeds.every(ArchitectureDependency.acceptsRedisEndpoint)) {
      throw const FormatException('Redis 地址使用 host:port，端口须为 1–65535。');
    }
    if (this.seeds.isEmpty || this.seeds.length > 16 ||
        this.seeds.toSet().length != this.seeds.length ||
        !cluster && (this.seeds.length != 1 || readReplicas)) {
      throw const FormatException('Redis 单节点使用一个地址，Cluster 使用 1–16 个唯一种子。仅 Cluster 可读取副本。');
    }
  }

  factory RedisConnectionTarget.fromJson(Object? value) {
    if (value is! Map || value.length != 4 || value['seeds'] is! List ||
        (value['seeds'] as List).any((item) => item is! String) ||
        value['cluster'] is! bool || value['readReplicas'] is! bool || value['tls'] is! bool) {
      throw const FormatException('Redis 目标需声明种子、拓扑、读策略及传输。');
    }
    return RedisConnectionTarget((value['seeds'] as List).cast<String>(),
        cluster: value['cluster'] as bool, readReplicas: value['readReplicas'] as bool, tls: value['tls'] as bool);
  }

  Map<String, Object> toJson() => {'seeds': seeds, 'cluster': cluster, 'readReplicas': readReplicas, 'tls': tls};
}

bool isExternalReferenceClient(ArchitectureBlueprint architecture, String id) {
  final element = architecture.allObjects.where((entry) => entry.id == id).singleOrNull;
  return element != null && element.kind == 'component' &&
      element.attributes['runtime'] == 'external' &&
      ArchitectureDependency.read(element) == ArchitectureDependency.externalClient;
}

/// 部署者预建的单一 PostgreSQL 信封表。蓝图只保存公开目标。
class PostgresqlRepositoryTarget {
  static const field = 'postgresqlRepositoryTarget';

  final String endpoint;
  final String database;
  final String table;

  const PostgresqlRepositoryTarget._(this.endpoint, this.database, this.table);

  static PostgresqlRepositoryTarget? read(Object? value) {
    if (value case {'endpoint': String endpoint, 'database': String database, 'table': String table}
        when value.length == 3 &&
            ArchitectureDependency.acceptsLoopbackEndpoint(endpoint) &&
            _acceptsRepositoryIdentifier(database) && _acceptsRepositoryIdentifier(table)) {
      return PostgresqlRepositoryTarget._(endpoint, database, table);
    }
    return null;
  }

  PostgresqlRepositoryTarget withTable(String? selected) {
    if (selected == null) return this;
    if (!_acceptsRepositoryIdentifier(selected)) {
      throw const FormatException('PostgreSQL 表名不合法。');
    }
    return PostgresqlRepositoryTarget._(endpoint, database, selected);
  }

  Map<String, String> toJson() => {
        'endpoint': endpoint,
        'database': database,
        'table': table,
      };
}

/// 单一 MongoDB 数据库的公开连接目标，业务按 Repository 元数据选择集合。
class MongoRepositoryTarget {
  static const field = 'mongoRepositoryTarget';

  final String endpoint;
  final String database;

  const MongoRepositoryTarget._(this.endpoint, this.database);

  static MongoRepositoryTarget? read(Object? value) {
    if (value case {'endpoint': String endpoint, 'database': String database}
        when value.length == 2 &&
            ArchitectureDependency.acceptsLoopbackEndpoint(endpoint) &&
            _acceptsRepositoryIdentifier(database) &&
            !const {'admin', 'config', 'local'}.contains(database)) {
      return MongoRepositoryTarget._(endpoint, database);
    }
    return null;
  }

  Map<String, String> toJson() => {'endpoint': endpoint, 'database': database};
}

final _repositoryIdentifier = RegExp(r'^[a-z_][a-z0-9_]{0,62}$');

bool _acceptsRepositoryIdentifier(String value) =>
    _repositoryIdentifier.firstMatch(value)?.end == value.length;

/// Public identity of the explicitly selected Nacos directory.
class NacosDirectoryTarget {
  static const field = 'nacosDirectoryTarget';
  static final _namespace = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$');

  final String serverAddr;
  final String namespace;
  final String? group;
  final bool tls;

  const NacosDirectoryTarget._(this.serverAddr, this.namespace, this.group, this.tls);

  static NacosDirectoryTarget? read(Object? value) {
    final group = value is Map ? value['group'] : null;
    final transport = value is Map ? value['transport'] : null;
    if (value case {'serverAddr': final String address, 'namespace': final String namespace}
        when value.length == 2 + (group == null ? 0 : 1) + (transport == null ? 0 : 1) &&
            (transport == null || const {'grpc', 'tls'}.contains(transport)) &&
            ServiceKafkaBroker.acceptsBootstrap(address) &&
            _namespace.stringMatch(namespace) == namespace &&
            (group == null || group is String && _namespace.stringMatch(group) == group)) {
      return NacosDirectoryTarget._(address, namespace, group as String?, transport == 'tls');
    }
    return null;
  }

  Map<String, String> toJson() => {
    'serverAddr': serverAddr,
    'namespace': namespace,
    if (group != null) 'group': group!,
    if (tls) 'transport': 'tls',
  };
}

class LeaseRegistryTarget {
  static const field = 'leaseRegistryTarget';

  final String serverAddr;
  final int leaseMillis;
  final int heartbeatMillis;
  final int requestTimeoutMillis;
  final int? watchCapacity;
  final int? minRefreshMillis;

  const LeaseRegistryTarget._(this.serverAddr, this.leaseMillis,
      this.heartbeatMillis, this.requestTimeoutMillis,
      this.watchCapacity, this.minRefreshMillis);

  static LeaseRegistryTarget? read(Object? value) {
    if (value case {
      'serverAddr': final String address,
      'leaseMillis': final int lease,
      'heartbeatMillis': final int heartbeat,
      'requestTimeoutMillis': final int timeout,
    } when value.keys.every(_fields.contains) &&
        ArchitectureDependency.acceptsLoopbackEndpoint(address) &&
        lease >= 1000 && lease <= 60000 &&
        heartbeat >= 150 && heartbeat * 3 <= lease &&
        timeout >= 100 && timeout < heartbeat && timeout <= 5000) {
      final watch = value['watchCapacity'];
      final refresh = value['minRefreshMillis'];
      if (value.containsKey('watchCapacity') &&
          (watch is! int || watch < 1 || watch > 32 || timeout < 250)) {
        return null;
      }
      if (value.containsKey('minRefreshMillis') &&
          (refresh is! int || refresh < 100 || refresh > 60000)) {
        return null;
      }
      return LeaseRegistryTarget._(address, lease, heartbeat, timeout,
          watch as int?, refresh as int?);
    }
    return null;
  }

  static const _fields = {
    'serverAddr', 'leaseMillis', 'heartbeatMillis', 'requestTimeoutMillis',
    'watchCapacity', 'minRefreshMillis',
  };

  int get port => int.parse(serverAddr.split(':').last);

  Map<String, Object> toJson() => {
        'serverAddr': serverAddr,
        'leaseMillis': leaseMillis,
        'heartbeatMillis': heartbeatMillis,
        'requestTimeoutMillis': requestTimeoutMillis,
        if (watchCapacity case final capacity?) 'watchCapacity': capacity,
        if (minRefreshMillis case final interval?) 'minRefreshMillis': interval,
      };
}

/// 直连协议只需要两端服务。运行准入对每个规划协议保留独立诊断。
enum ArchitectureInterface {
  http(ServiceDirectRoute.httpType, 'HTTP / HTTPS', ['HTTPS', 'HTTP']),
  grpc(ServiceDirectRoute.grpcType, 'gRPC', ['TLS', 'h2c']);

  const ArchitectureInterface(this.id, this.label, this.protocols);
  final String id;
  final String label;
  final List<String> protocols;

  static const diagnosticCode = 'ARCH-INTERFACE-01';
  String pendingMessage(BlueprintObject link) => '“${link.name}”是 $label 直连规划。'
      '${this == http ? 'HTTP/HTTPS 的 GET、POST 只读调用可在关系配置中启用运行。' : 'gRPC 的 h2c 或 TLS 一元只读调用可在关系配置中启用运行。'}';

  static const httpMethods = [
    'GET',
    'HEAD',
    'POST',
    'PUT',
    'PATCH',
    'DELETE',
    'OPTIONS',
  ];
  static const grpcModes = {
    ServiceDirectRoute.grpcUnaryMode: '一元调用',
    'serverStreaming': '服务端流',
    'clientStreaming': '客户端流',
    'bidirectionalStreaming': '双向流',
  };

  static ArchitectureInterface? read(BlueprintObject object) =>
      object.kind == 'link' &&
              object.attributes['kind'] == ArchitectureDependency.linkKind
          ? values
              .where((type) => type.id == object.attributes['connectionType'])
              .firstOrNull
          : null;

  String summary(BlueprintObject object) {
    final a = object.attributes;
    return switch (this) {
      http => '${a['method'] ?? 'HTTP'} ${a['path'] ?? '待配置路径'}',
      grpc => '${a['service'] ?? '待配置服务'}/${a['method'] ?? '待配置方法'}',
    };
  }
}

/// 移除预览保留仍须修复的对象及需求引用，让编辑入口使用同一解释。
final class ArchitectureRemovalImpact {
  final List<BlueprintObject> removed;
  final List<BlueprintObject> referenced;
  final List<RequirementNode> requirements;

  const ArchitectureRemovalImpact._(this.removed, this.referenced, this.requirements);

  factory ArchitectureRemovalImpact.between(BlueprintDocument source, BlueprintDocument next) {
    final remaining = next.architecture.allObjects.map((item) => item.id).toSet();
    final removed = source.architecture.allObjects
        .where((item) => !remaining.contains(item.id)).toList();
    final removedIds = removed.map((item) => item.id).toSet();
    return ArchitectureRemovalImpact._(
      List.unmodifiable(removed),
      List.unmodifiable(next.architecture.allObjects.where((item) =>
          item.refs.any(removedIds.contains) || removedIds.contains(item.scopeRef))),
      List.unmodifiable(next.requirements.nodes.where((node) =>
          removedIds.contains(node.ownerRef) ||
          node.stateRefs.any(removedIds.contains) ||
          node.constraintRefs.any(removedIds.contains))),
    );
  }
}

/// 草图资源与关系使用正式蓝图的组件、连线集合，和表单共享引用及撤销记录。
class ArchitectureDependencyEditing {
  const ArchitectureDependencyEditing();

  BlueprintDocument add(
      BlueprintDocument blueprint, ArchitectureDependency type) {
    final object = BlueprintObject(
      id: _id(blueprint, 'component.draft'),
      kind: 'component',
      name: type.label,
      scope: ScopeKind.project,
      attributes: {
        'runtime': 'external',
        ArchitectureDependency.marker: type.name
      },
    );
    return _write(blueprint,
        components: [...blueprint.architecture.components, object]);
  }

  BlueprintDocument connect(
      BlueprintDocument blueprint, String source, String target) {
    final from = _object(blueprint, source);
    final to = _object(blueprint, target);
    final type =
        ArchitectureDependency.read(to) ?? ArchitectureDependency.read(from);
    if (source == target || type == null) {
      throw const ProjectGenerationException('请选择两个不同节点，其中至少一个是外部规划组件。');
    }
    return _connect(blueprint, source, target, type.protocol);
  }

  BlueprintDocument _connect(
      BlueprintDocument blueprint, String source, String target, String name) {
    final link = BlueprintObject(
      id: _id(blueprint, 'link.dependency'),
      kind: 'link',
      name: name,
      scope: ScopeKind.project,
      refs: [source, target],
      attributes: {
        'kind': ArchitectureDependency.linkKind,
        'sourceRef': source,
        'targetRef': target,
      },
    );
    return _write(blueprint, links: [...blueprint.architecture.links, link]);
  }

  /// 校验后一次提交接口及方向。普通接口编辑保留标识和附加字段。
  /// [convertServiceCall] 显式替换同一个只读调用，使用新的直连配置。
  BlueprintDocument saveInterface(
    BlueprintDocument blueprint, {
    String? id,
    required ArchitectureInterface type,
    required String source,
    required String target,
    required String name,
    required String protocol,
    required String method,
    String path = '',
    String service = '',
    String rpcMode = ServiceDirectRoute.grpcUnaryMode,
    int? port,
    int? timeoutMillis,
    bool assemble = false,
    String operation = '',
    bool? returnDirectly,
    String outboundMaterial = '',
    String inboundMaterial = '',
    String listenAddress = '',
    String destination = '',
    String setting = '',
    bool synchronizeListener = false,
    bool convertServiceCall = false,
  }) {
    final object = id == null ? null : _object(blueprint, id);
    final converted = convertServiceCall && object != null
        ? ServiceCallLink.read(object)
        : null;
    if (convertServiceCall) {
      if (converted?.canConvertToDirect != true || !assemble) {
        throw const ProjectGenerationException(
            '只有未绑定状态域、仅声明一个只读操作的调用可切换到已启用的直连。');
      }
    } else if (object != null && ArchitectureInterface.read(object) == null) {
      throw const ProjectGenerationException('该接口规划已变化，请重新选择。');
    }
    if (source == target ||
        _object(blueprint, source).kind != 'role' ||
        _object(blueprint, target).kind != 'role') {
      throw const ProjectGenerationException('请选择两个不同的服务器作为调用方和接收方。');
    }
    if (name.trim().isEmpty) {
      throw const ProjectGenerationException('请填写接口关系名称。');
    }
    if (!type.protocols.contains(protocol)) {
      throw const ProjectGenerationException('请选择有效的传输协议。');
    }
    final encrypted = protocol == 'HTTPS' || protocol == 'TLS';
    final listen = listenAddress.trim();
    final dial = destination.trim().toLowerCase();
    if (encrypted &&
        ((listen.isNotEmpty &&
                !ServiceEndpointSecurity.tls.acceptsAddress(listen)) ||
            (dial.isNotEmpty &&
                !ServiceDirectRoute.acceptsDestination(dial)))) {
      throw const ProjectGenerationException(
          '监听地址请填 IP 或 localhost，调用目标请填证书覆盖的主机名或具体 IP。');
    }
    if (port != null && (port < 1 || port > 65535)) {
      throw const ProjectGenerationException('接收端端口应为 1–65535。');
    }
    if (timeoutMillis != null &&
        (timeoutMillis < 1 || timeoutMillis > 300000)) {
      throw const ProjectGenerationException('请求期限应为 1–300000 毫秒。');
    }
    final request = _interfaceRequest(
        type, method.trim(), path.trim(), service.trim(), rpcMode);
    final materialAlias = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,79}$');
    final outbound = outboundMaterial.trim();
    final inbound = inboundMaterial.trim();
    if ([outbound, inbound]
        .any((alias) => alias.isNotEmpty && !materialAlias.hasMatch(alias))) {
      throw const ProjectGenerationException('请使用由字母、数字、点、下划线或连字符组成的材料别名。');
    }
    final allocation =
        object == null ? ServiceEditingIds.allocate(blueprint, 'call') : null;
    final original = object != null && converted == null
        ? object
        : BlueprintObject(
            id: object?.id ?? allocation!.id,
            kind: 'link',
            name: name.trim(),
            scope: ScopeKind.project,
            status: object?.status ?? const ObjectStatus(),
          );
    final attributes = {...original.attributes}
      ..remove('path')
      ..remove('service')
      ..remove('rpcMode')
      ..remove('port')
      ..remove('timeoutMillis')
      ..remove('runtime')
      ..remove('operation')
      ..remove(ServiceCallLink.returnDirectlyField)
      ..remove('listenAddress')
      ..remove('destination');
    final next = original.copyWith(
        name: name.trim(),
        refs: {
          source,
          target,
          for (final ref in original.refs)
            if (ref != original.attributes['sourceRef'] &&
                ref != original.attributes['targetRef'])
              ref,
        }.toList(),
        attributes: {
          ...attributes,
          'kind': ArchitectureDependency.linkKind,
          'connectionType': type.id,
          'sourceRef': source,
          'targetRef': target,
          'protocol': protocol,
          ...request,
          if (port != null) 'port': port,
          if (timeoutMillis != null) 'timeoutMillis': timeoutMillis,
          if (encrypted && listen.isNotEmpty) 'listenAddress': listen,
          if (encrypted && dial.isNotEmpty) 'destination': dial,
          if (assemble) ...{
            'runtime': ServiceDirectRoute.runtimeFor(type.id, protocol)!,
            'operation': operation.trim(),
            if (returnDirectly ??
                converted?.returnsDirectly ??
                (original.attributes[ServiceCallLink.returnDirectlyField] ==
                    true))
              ServiceCallLink.returnDirectlyField: true,
          },
          'outboundMaterial': outbound,
          'inboundMaterial': inbound,
          'setting': setting.trim(),
        });
    if (assemble) ServiceDirectRoute.read(next);
    final listenerUpdates = synchronizeListener
        ? _synchronizeListener(blueprint, next, type, protocol, target)
        : const <BlueprintObject, BlueprintObject>{};
    if (listenerUpdates.isEmpty &&
        object != null &&
        configCsvSame(object.toJson(), next.toJson())) {
      return blueprint;
    }
    final saved = _write(blueprint,
        links: [
          for (final link in blueprint.architecture.links)
            link.id == id ? next : listenerUpdates[link] ?? link,
          if (id == null) next,
        ],
        extensions: allocation?.extensions);
    return const ServiceKafkaEditing().prune(saved, converted?.brokerRef);
  }

  /// 同一接收服务上共用监听的其他已启用关系。规划和其他协议不参与同步。
  Iterable<BlueprintObject> sharedListenerLinks(BlueprintDocument blueprint,
      {String? excluding,
      required String target,
      required ArchitectureInterface type,
      required String protocol}) {
    final runtime = ServiceDirectRoute.runtimeFor(type.id, protocol);
    if (runtime == null) return const [];
    return blueprint.architecture.links.where((link) =>
        link.id != excluding &&
        link.attributes['targetRef'] == target &&
        link.attributes['runtime'] == runtime &&
        ServiceDirectRoute.isEnabled(link));
  }

  Map<BlueprintObject, BlueprintObject> _synchronizeListener(
      BlueprintDocument blueprint,
      BlueprintObject source,
      ArchitectureInterface type,
      String protocol,
      String target) {
    if (!ServiceDirectRoute.isEnabled(source)) {
      throw const ProjectGenerationException('启用运行后才能同步此接收端的监听设置。');
    }
    const fields = ['port', 'listenAddress', 'destination'];
    final updates = <BlueprintObject, BlueprintObject>{};
    for (final link in sharedListenerLinks(blueprint,
        excluding: source.id, target: target, type: type, protocol: protocol)) {
      final attributes = {...link.attributes};
      for (final field in fields) {
        if (source.attributes.containsKey(field)) {
          attributes[field] = source.attributes[field];
        } else {
          attributes.remove(field);
        }
      }
      final updated = link.copyWith(attributes: attributes);
      try {
        ServiceDirectRoute.read(updated);
      } on FormatException catch (failure) {
        throw ProjectGenerationException(
            '无法同步关系“${link.name}”。${failure.message}');
      }
      if (!configCsvSame(link.attributes, attributes)) updates[link] = updated;
    }
    return updates;
  }

  Map<String, String> _interfaceRequest(ArchitectureInterface type,
      String method, String path, String service, String rpcMode) {
    if (type == ArchitectureInterface.http) {
      if (!ArchitectureInterface.httpMethods.contains(method)) {
        throw const ProjectGenerationException('请选择 HTTP 请求方法。');
      }
      if (!path.startsWith('/') ||
          path.startsWith('//') ||
          RegExp(r'[\s?#\\]').hasMatch(path)) {
        throw const ProjectGenerationException('请填写以 / 开头的接口路径，可使用 {id} 路径参数。');
      }
      return {'method': method, 'path': path};
    }
    final identifier = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');
    if (!service.split('.').every(identifier.hasMatch) ||
        !identifier.hasMatch(method) ||
        !ArchitectureInterface.grpcModes.containsKey(rpcMode)) {
      throw const ProjectGenerationException(
          '请填写 gRPC 服务与方法名称并选择流模式，例如 game.v1.RoomService / Inspect。');
    }
    return {'service': service, 'method': method, 'rpcMode': rpcMode};
  }

  BlueprintDocument update(
      BlueprintDocument blueprint, String id, String name, String setting) {
    final object = _object(blueprint, id);
    if (!ArchitectureDependency.isDraft(object) || name.trim().isEmpty) {
      throw const ProjectGenerationException('请填写规划节点名称或通信协议。');
    }
    final next = object.copyWith(name: name.trim(), attributes: {
      ...object.attributes,
      'setting': setting.trim(),
    });
    return object.kind == 'link'
        ? _write(blueprint, links: [
            for (final link in blueprint.architecture.links)
              link.id == id ? next : link
          ])
        : _write(blueprint, components: [
            for (final component in blueprint.architecture.components)
              component.id == id ? next : component
          ]);
  }

  BlueprintDocument configureRedisEndpoint(BlueprintDocument blueprint, String id, String endpoint) {
    final object = _object(blueprint, id);
    final address = endpoint.trim();
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
        object.kind != 'component' || ArchitectureDependency.read(object) != ArchitectureDependency.redis ||
        (address.isNotEmpty && !ArchitectureDependency.acceptsRedisEndpoint(address))) {
      throw const FormatException('Redis 后端地址需要使用 host:port。');
    }
    final attributes = {...object.attributes}
      ..remove(ArchitectureDependency.redisEndpointField)
      ..remove(RedisConnectionTarget.field);
    if (address.isNotEmpty) attributes[ArchitectureDependency.redisEndpointField] = address;
    return _write(blueprint, components: [
      for (final component in blueprint.architecture.components)
        component.id == id ? object.copyWith(attributes: attributes) : component,
    ]);
  }

  BlueprintDocument configureRedisConnection(BlueprintDocument blueprint, String id, RedisConnectionTarget target) {
    final cleaned = configureRedisEndpoint(blueprint, id, '');
    return _configureTarget(cleaned, id, ArchitectureDependency.redis, RedisConnectionTarget.field, target.toJson());
  }

  BlueprintDocument configurePostgresqlRepositoryTarget(
          BlueprintDocument blueprint, String id, PostgresqlRepositoryTarget? target) =>
      _configureTarget(blueprint, id, ArchitectureDependency.postgresql,
          PostgresqlRepositoryTarget.field, target?.toJson());

  BlueprintDocument configureMongoRepositoryTarget(
          BlueprintDocument blueprint, String id, MongoRepositoryTarget? target) =>
      _configureTarget(blueprint, id, ArchitectureDependency.mongo,
          MongoRepositoryTarget.field, target?.toJson());

  BlueprintDocument configureNacosDirectoryTarget(
          BlueprintDocument blueprint, String id, NacosDirectoryTarget? target) =>
      _configureTarget(blueprint, id, ArchitectureDependency.nacos,
          NacosDirectoryTarget.field, target?.toJson());

  BlueprintDocument configureLeaseRegistryTarget(
          BlueprintDocument blueprint, String id, LeaseRegistryTarget? target) =>
      _configureTarget(blueprint, id, ArchitectureDependency.leaseRegistry,
          LeaseRegistryTarget.field, target?.toJson());

  BlueprintDocument _configureTarget(BlueprintDocument blueprint, String id,
      ArchitectureDependency kind, String field, Map<String, Object>? target) {
    final object = _object(blueprint, id);
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
        object.kind != 'component' ||
        ArchitectureDependency.read(object) != kind) {
      throw FormatException('请选择 schema 2.0.0 中的外部 ${kind.label} 节点。');
    }
    final attributes = {...object.attributes}..remove(field);
    if (target != null) attributes[field] = target;
    return _write(blueprint, components: [
      for (final component in blueprint.architecture.components)
        component.id == id ? object.copyWith(attributes: attributes) : component,
    ]);
  }

  /// 移除唯一外部依赖及其规划连线，保留端口和运行关系的现有保护。
  BlueprintDocument removeExternal(BlueprintDocument blueprint, String id) {
    final object = _object(blueprint, id);
    if (object.kind != 'component' || object.attributes['runtime'] != 'external' ||
        ArchitectureDependency.read(object) == null) {
      throw const ProjectGenerationException('请选择唯一的外部依赖节点。');
    }
    return remove(blueprint, id);
  }

  BlueprintDocument remove(BlueprintDocument blueprint, String id) {
    final object = _object(blueprint, id);
    if (!ArchitectureDependency.isDraft(object)) {
      throw const ProjectGenerationException('请选择一个规划组件或规划连线。');
    }
    if (blueprint.architecture.ports.any((port) => port.ownerRef == id)) {
      throw const ProjectGenerationException('该组件仍拥有设计端口，请先移除端口及其关系。');
    }
    if (object.kind == 'component' &&
        blueprint.architecture.links.any((link) =>
            ArchitecturePortLink.isDeclared(link) &&
            (link.refs.contains(id) || link.attributes['viaRef'] == id))) {
      throw const ProjectGenerationException('该组件仍被端口关系引用，请先解除引用。');
    }
    return _write(
      blueprint,
      components: blueprint.architecture.components
          .where((component) => component.id != id),
      links: blueprint.architecture.links.where((link) =>
          link.id != id &&
          !(object.kind == 'component' &&
              link.attributes['kind'] == ArchitectureDependency.linkKind &&
              link.refs.contains(id))),
      extensions: ArchitectureInterface.read(object) != null
          ? ServiceEditingIds.retire(blueprint, 'call', id)
          : null,
    );
  }

  String _id(BlueprintDocument blueprint, String prefix) {
    final graph = blueprint.architecture;
    final reserved = {
      blueprint.project.id,
      for (final object in graph.allObjects) ...[
        object.id,
        ...object.refs,
        if (object.scopeRef case final scope?) scope,
      ],
      for (final port in graph.ports) ...[
        port.id,
        port.ownerRef,
        if (port.contractRef case final ref?) ref,
        if (port.transportBindingRef case final ref?) ref,
      ],
      for (final module in graph.moduleInstances) ...[
        module.id,
        module.ownerRef,
        ...module.portRefs,
      ],
      for (final node in blueprint.requirements.nodes) ...[
        node.id,
        if (node.ownerRef case final owner?) owner,
        ...node.stateRefs,
        ...node.constraintRefs,
      ],
      ...blueprint.requirements.acceptanceCases.map((item) => item.id),
    };
    var index = 1;
    while (reserved.contains('$prefix$index')) {
      index++;
    }
    return '$prefix$index';
  }

  BlueprintObject _object(BlueprintDocument blueprint, String id) {
    final matches =
        blueprint.architecture.allObjects.where((object) => object.id == id);
    if (matches.length != 1) {
      throw const ProjectGenerationException('对象已变化或标识重复，请重新选择。');
    }
    return matches.single;
  }

  BlueprintDocument _write(
    BlueprintDocument blueprint, {
    Iterable<BlueprintObject>? components,
    Iterable<BlueprintObject>? links,
    Map<String, dynamic>? extensions,
  }) {
    final json = blueprint.toJson();
    final architecture = json['architecture'] as Map<String, dynamic>;
    if (components != null) {
      architecture['components'] =
          components.map((item) => item.toJson()).toList();
    }
    if (links != null) {
      architecture['links'] = links.map((item) => item.toJson()).toList();
    }
    if (extensions != null) json['extensions'] = extensions;
    return BlueprintDocument.fromJson(json);
  }
}
