import 'package:prototype_domain/prototype_domain.dart';

import 'service_assembly_plan.dart';

enum LocalContainerProvider {
  kafka('Kafka', 19092),
  nacos('Nacos', 18848),
  redis('Redis', 16379);

  const LocalContainerProvider(this.label, this.defaultPort);
  final String label;
  final int defaultPort;
}

/// 本地开发拓扑。服务器材料仍由部署者提供，蓝图只保存公开端口与拓扑参数。
final class LocalContainerResource {
  final LocalContainerProvider provider;
  final int port;
  final int nodes;
  final int partitions;
  final int replicationFactor;
  final int minInSyncReplicas;
  final int replicasPerShard;

  LocalContainerResource(this.provider,
      {required this.port,
      this.nodes = 1,
      this.partitions = 1,
      this.replicationFactor = 1,
      this.minInSyncReplicas = 1,
      this.replicasPerShard = 0}) {
    if (port < 1 || hostPorts.any((number) => number > 65535)) {
      throw FormatException('${provider.label} 主机端口及连续分配范围须在 1–65535 内。');
    }
    switch (provider) {
      case LocalContainerProvider.kafka:
        if (!const {1, 3, 5}.contains(nodes) ||
            partitions < 1 ||
            partitions > 64 ||
            replicationFactor < 1 ||
            replicationFactor > nodes ||
            minInSyncReplicas < 1 ||
            minInSyncReplicas > replicationFactor) {
          throw const FormatException(
              'Kafka 使用 1、3 或 5 个 broker，分区 1–64，并满足最小同步副本数 ≤ 副本因子 ≤ broker 数。');
        }
      case LocalContainerProvider.nacos:
        if (!const {1, 3, 5}.contains(nodes)) {
          throw const FormatException('Nacos 使用单节点或 3、5 节点的嵌入式存储开发集群。');
        }
      case LocalContainerProvider.redis:
        if (nodes != 1 && (nodes < 3 || nodes > 6) ||
            replicasPerShard < 0 ||
            replicasPerShard > 2 ||
            nodes == 1 && replicasPerShard != 0) {
          throw const FormatException(
              'Redis 使用单节点或 3–6 个分片的 Cluster，每分片可选 0–2 个副本。');
        }
    }
  }

  factory LocalContainerResource.fromJson(Object? value) {
    if (value is! Map) throw const FormatException('资源部署需要对象配置。');
    final provider = LocalContainerProvider.values
        .where((item) => item.name == value['provider'])
        .firstOrNull;
    if (provider == null)
      throw const FormatException('本地 Compose 仅接受 Kafka、Nacos 和 Redis 资源。');
    final rawPort = value['port'];
    final rawNodes = value['nodes'];
    final keys = switch (provider) {
      LocalContainerProvider.kafka => const {
          'partitions',
          'replicationFactor',
          'minInSyncReplicas'
        },
      LocalContainerProvider.nacos => const <String>{},
      LocalContainerProvider.redis => const {'replicasPerShard'},
    };
    if (rawPort is! int ||
        rawNodes is! int ||
        value.length != 3 + keys.length ||
        keys.any((key) => value[key] is! int)) {
      throw FormatException('${provider.label} 本地拓扑缺少端口、节点数或所需的拓扑参数。');
    }
    return LocalContainerResource(provider,
        port: rawPort,
        nodes: rawNodes,
        partitions: value['partitions'] as int? ?? 1,
        replicationFactor: value['replicationFactor'] as int? ?? 1,
        minInSyncReplicas: value['minInSyncReplicas'] as int? ?? 1,
        replicasPerShard: value['replicasPerShard'] as int? ?? 0);
  }

  bool get redisCluster =>
      provider == LocalContainerProvider.redis && nodes > 1;
  int get serverCount => redisCluster ? nodes * (replicasPerShard + 1) : nodes;
  int get containerPort => switch (provider) {
        LocalContainerProvider.kafka => 9092,
        LocalContainerProvider.nacos => 8848,
        LocalContainerProvider.redis => 6379,
      };

  Iterable<int> get hostPorts sync* {
    if (redisCluster) return;
    for (var index = 0; index < nodes; index++) {
      yield port + index;
      if (provider == LocalContainerProvider.nacos) yield port + index + 1000;
    }
  }

  String serviceName(String id, int index) =>
      '${containerServiceName(provider.name, id)}-${index + 1}';
  String hostAddress() =>
      List.generate(nodes, (index) => '127.0.0.1:${port + index}').join(',');
  String containerAddress(String id) => List.generate(
          serverCount, (index) => '${serviceName(id, index)}:$containerPort')
      .join(',');

  Map<String, Object> toJson() => {
        'provider': provider.name,
        'port': port,
        'nodes': nodes,
        if (provider == LocalContainerProvider.kafka) ...{
          'partitions': partitions,
          'replicationFactor': replicationFactor,
          'minInSyncReplicas': minInSyncReplicas,
        },
        if (provider == LocalContainerProvider.redis)
          'replicasPerShard': replicasPerShard,
      };
}

String containerServiceName(String prefix, String id) {
  var hash = 0x811c9dc5;
  for (final unit in id.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  final chars = id.toLowerCase().replaceAll(RegExp(r'[^a-z0-9-]+'), '-');
  final label = chars.length > 36 ? chars.substring(0, 36) : chars;
  return '$prefix-$label-${hash.toRadixString(16).padLeft(8, '0')}';
}

typedef ContainerIngress = ({
  String process,
  String role,
  String transport,
  String name,
  int port,
});

/// 可选容器交付设置。未列出的进程无 Dockerfile，未列出的资源连接已有服务。
final class ServiceContainerSettings {
  static const extensionKey = 'containerDeployment';
  static const diagnosticCode = 'SERVICE-CONTAINER-01';

  final Set<String> processes;
  final Map<String, LocalContainerResource> resources;
  final Map<String, int> hostIngress;

  ServiceContainerSettings(
      {Iterable<String> processes = const [],
      Map<String, LocalContainerResource> resources = const {},
      Map<String, int> hostIngress = const {}})
      : processes = Set.unmodifiable(processes),
        resources = Map.unmodifiable(resources),
        hostIngress = Map.unmodifiable(hostIngress);

  static ServiceContainerSettings read(BlueprintDocument blueprint) {
    if (!blueprint.extensions.containsKey(extensionKey))
      return ServiceContainerSettings();
    final raw = blueprint.extensions[extensionKey];
    if (raw is! Map ||
        raw.keys.any((key) => !const {
              'version',
              'processes',
              'resources',
              'hostIngress'
            }.contains(key)) ||
        raw['version'] != 1 ||
        raw['processes'] is! List ||
        raw['resources'] is! Map ||
        (raw.containsKey('hostIngress') && raw['hostIngress'] is! Map)) {
      throw const FormatException('容器交付需要版本 1、应用进程清单和资源拓扑。');
    }
    final processes = (raw['processes'] as List).map(_stableId).toList();
    if (processes.toSet().length != processes.length)
      throw const FormatException('容器交付的进程 ID 须唯一。');
    final hostIngress = raw['hostIngress'] as Map? ?? const {};
    return ServiceContainerSettings(
      processes: processes,
      resources: {
        for (final entry in (raw['resources'] as Map).entries)
          _stableId(entry.key): _readResource(entry.key, entry.value),
      },
      hostIngress: {
        for (final entry in hostIngress.entries)
          _stableId(entry.key): _readPort(entry.key, entry.value),
      },
    );
  }

  /// 设计仍可编辑，格式错误的部署扩展由审查单独定位和修复。
  static ServiceContainerSettings? tryRead(BlueprintDocument blueprint) {
    try {
      return read(blueprint);
    } on FormatException {
      return null;
    }
  }

  static List<String> removedResources(
      BlueprintDocument before, BlueprintDocument after) {
    final previous = tryRead(before);
    final next = tryRead(after);
    if (previous == null || next == null) return const [];
    return [
      for (final id in previous.resources.keys)
        if (!next.resources.containsKey(id)) id,
    ];
  }

  static int _readPort(Object? id, Object? value) {
    if (value is int && value >= 1 && value <= 65535) return value;
    throw FormatException('应用入口 $id 的主机端口需要 1–65535 的整数。');
  }

  static LocalContainerResource _readResource(Object? id, Object? value) {
    try {
      return LocalContainerResource.fromJson(value);
    } on FormatException catch (failure) {
      throw FormatException('资源 $id。${failure.message}');
    }
  }

  static String _stableId(Object? value) {
    if (value is String && ModuleInstanceSpec.isValidId(value)) return value;
    throw const FormatException('容器交付需要有效进程与资源 ID。');
  }

  bool get active =>
      processes.isNotEmpty || resources.isNotEmpty || hostIngress.isNotEmpty;

  Map<String, Object> toJson() => {
        'version': 1,
        'processes': processes.toList()..sort(),
        'resources': {
          for (final id in resources.keys.toList()..sort())
            id: resources[id]!.toJson()
        },
        if (hostIngress.isNotEmpty)
          'hostIngress': {
            for (final id in hostIngress.keys.toList()..sort())
              id: hostIngress[id]!
          },
      };

  BlueprintDocument install(BlueprintDocument blueprint) {
    final extensions = {...blueprint.extensions}..remove(extensionKey);
    if (active) extensions[extensionKey] = toJson();
    return BlueprintDocument.fromJson(
        {...blueprint.toJson(), 'extensions': extensions});
  }

  static Map<String, LocalContainerProvider> available(
          ServiceAssemblyPlan assembly) =>
      {
        for (final broker in assembly.kafkaBrokers.values)
          broker.id: LocalContainerProvider.kafka,
        for (final publication in assembly.nacosPublications.values)
          publication.nodeRef: LocalContainerProvider.nacos,
        for (final entry in assembly.nacosDirectDirectories.values)
          entry.id: LocalContainerProvider.nacos,
        for (final csv in assembly.csvConfigModules)
          if (csv.nacosSource case final source?)
            source.backend.id: LocalContainerProvider.nacos,
        for (final cache in assembly.redisCacheModules)
          cache.backend.id: LocalContainerProvider.redis,
      };

  static Map<String, ContainerIngress> publishable(
          ServiceAssemblyPlan assembly) =>
      {
        for (final entry in assembly.endpoints.entries)
          if (assembly.processFor(entry.key) case final process?)
            for (final endpoint in entry.value)
              if (endpoint.attributes
                  case {
                    'transport': final String transport,
                    'security': 'tls',
                    'bind': {'address': '0.0.0.0', 'port': final int port},
                  }
                  when port > 0 &&
                      port <= 65535 &&
                      const {'tcp', 'websocket', 'http'}.contains(transport))
                if (!assembly.nacosPublications.containsKey(entry.key) &&
                    !assembly.nacosDirectDirectories.containsKey(entry.key) &&
                    !assembly.discoveryServices.contains(entry.key))
                  endpoint.id: (
                    process: process,
                    role: entry.key,
                    transport: transport,
                    name: endpoint.name,
                    port: port
                  ),
      };

  static Diagnostic? validate(
      BlueprintDocument blueprint, ServiceAssemblyPlan? assembly) {
    if (!blueprint.extensions.containsKey(extensionKey)) return null;
    Diagnostic reject(String text, {String? id, List<String> related = const []}) => Diagnostic(
          code: diagnosticCode,
          path: id == null
              ? 'extensions.$extensionKey'
              : 'extensions.$extensionKey.$id',
          relatedIds: {if (id != null) id, ...related}.toList(),
          severity: DiagnosticSeverity.error,
          explanation: text,
          blocking: true,
          suggestions: const ['打开生成审查的容器产物，检查进程、资源和端口。'],
        );
    try {
      final selection = read(blueprint);
      if (!selection.active) return null;
      if (assembly == null) return reject('容器产物需要使用独立服务工程生成方案。');
      final availableResources = available(assembly);
      for (final id in selection.processes) {
        if (!assembly.processes.containsKey(id))
          return reject('进程 $id 未进入运行装配。', id: id);
      }
      for (final (owner, resource, address) in _externalConnections(assembly)) {
        final process = assembly.processFor(owner);
        if (!selection.processes.contains(process) ||
            selection.resources.containsKey(resource)) continue;
        if (address == null || _hasLocalAddress(address)) {
          return reject(
              '进程 $process 的服务 $owner 使用资源 $resource。请配置容器可路由的地址及匹配的认证与 TLS 材料，或为此资源启用同一 Compose 的本地部署。',
              id: resource, related: [process!, owner]);
        }
      }
      final ports = <int, String>{};
      for (final entry in selection.resources.entries) {
        final id = entry.key;
        final item = entry.value;
        if (availableResources[id] != item.provider)
          return reject('资源 $id 未被当前能力实际消费。', id: id);
        if (item.provider == LocalContainerProvider.nacos) {
          if (assembly.nacosPublications.values
                  .any((entry) => entry.nodeRef == id && entry.target.tls) ||
              assembly.nacosDirectDirectories.values
                  .any((entry) => entry.id == id && entry.target.tls)) {
            return reject('资源 $id 选择了 TLS 发现。请连接已有的 TLS Nacos；本地模板使用回环入口与专用网络。',
                id: id);
          }
          final allowed =
              item.hostAddress().split(',').map((address) => 'http://$address');
          for (final csv in assembly.csvConfigModules) {
            final source = csv.nacosSource;
            if (source == null || source.backend.id != id) continue;
            if (!allowed.contains(source.selection.endpoint)) {
              return reject(
                  '资源 $id 的 CSV 关系 ${source.link.object.id} 需要所选本地 Nacos 的 HTTP 回环入口。选择 HTTPS 外部配置时，请连接已有集群。',
                  id: id);
            }
          }
        }
        if (item.provider == LocalContainerProvider.redis &&
            assembly.redisCacheModules.any((cache) =>
                cache.backend.id == id &&
                (cache.target.tls ||
                    cache.target.cluster && !item.redisCluster))) {
          return reject('资源 $id 的本地 Redis 拓扑需要与连接模式匹配。本地开发模板使用独立网络和 ACL。',
              id: id);
        }
        for (final port in item.hostPorts) {
          final occupied = ports.putIfAbsent(port, () => id);
          if (occupied != id)
            return reject('资源 $id 与 $occupied 使用相同主机端口 $port。', id: id);
        }
        final selected = _hostConstraints(assembly, id, item.provider)
            .where((address) =>
                address != item.hostAddress() &&
                address != item.hostAddress().split(',').first)
            .firstOrNull;
        if (selected != null && !item.redisCluster) {
          return reject(
              '资源 $id 的公开地址 $selected 与本地拓扑 ${item.hostAddress()} 不一致。',
              id: id);
        }
      }
      final ingress = publishable(assembly);
      for (final entry in selection.hostIngress.entries) {
        final endpoint = ingress[entry.key];
        if (endpoint == null ||
            !selection.processes.contains(endpoint.process)) {
          return reject(
              '应用入口 ${entry.key} 需要已选进程、固定容器端口和 0.0.0.0 上的 TLS TCP、WebSocket 或 HTTPS 监听。使用发现发布的监听仍需具体 IP。',
              id: entry.key);
        }
        final occupied = ports.putIfAbsent(entry.value, () => entry.key);
        if (occupied != entry.key) {
          return reject(
              '应用入口 ${entry.key} 与 $occupied 使用相同主机端口 ${entry.value}。',
              id: entry.key);
        }
      }
      return null;
    } on FormatException catch (failure) {
      return reject(failure.message);
    }
  }

  // 逐个检查种子，避免容器仍随机选中指向自身的入口。
  static bool _hasLocalAddress(String address) =>
      address.split(',').any((value) {
        final host = Uri.tryParse(value.contains('://') ? value : '//$value')
            ?.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
        if (host == null || host.isEmpty) return true;
        final ipv4Number = int.tryParse(host);
        return host == 'localhost' || host.endsWith('.localhost') ||
            RegExp(r'^127(\.\d+){1,3}$').hasMatch(host) ||
            ipv4Number != null && (ipv4Number == 0 || ipv4Number >> 24 == 127) ||
            host == '0.0.0.0' || host == '::1' || host == '::' ||
            host.startsWith('::ffff:127.');
      });

  static Iterable<(String, String, String?)> _externalConnections(
      ServiceAssemblyPlan assembly) sync* {
    for (final entry in assembly.kafkaBrokers.entries) {
      yield (entry.key, entry.value.id, entry.value.bootstrap);
    }
    for (final entry in assembly.nacosPublications.entries) {
      yield (entry.key, entry.value.nodeRef, entry.value.target.serverAddr);
    }
    for (final owner in assembly.discoveryServices) {
      if (!assembly.nacosPublications.containsKey(owner)) {
        yield (owner, owner, null);
      }
    }
    for (final entry in assembly.nacosDirectDirectories.entries) {
      yield (entry.key, entry.value.id, entry.value.target.serverAddr);
    }
    for (final csv in assembly.csvConfigModules) {
      if (csv.nacosSource case final source?) {
        yield (csv.spec.ownerRef, source.backend.id, source.selection.endpoint);
      }
    }
    for (final cache in assembly.redisCacheModules) {
      yield (cache.spec.ownerRef, cache.backend.id, cache.target.seeds.join(','));
    }
  }

  static Iterable<String> _hostConstraints(ServiceAssemblyPlan assembly,
          String id, LocalContainerProvider provider) =>
      switch (provider) {
        LocalContainerProvider.kafka => assembly.kafkaBrokers.values
            .where((item) => item.id == id)
            .map((item) => item.bootstrap)
            .nonNulls,
        LocalContainerProvider.nacos => [
            for (final item in assembly.nacosPublications.values)
              if (item.nodeRef == id) item.target.serverAddr,
            for (final item in assembly.nacosDirectDirectories.values)
              if (item.id == id) item.target.serverAddr,
          ],
        LocalContainerProvider.redis => assembly.redisCacheModules
            .where((item) => item.backend.id == id)
            .map((item) => item.endpoint),
      };
}
