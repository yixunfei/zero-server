import 'models.dart';

/// 服务器对外暴露方式。
///
/// 暴露方式描述“谁能连到这个服务器”，与职责无关：同一职责可以只在本机、
/// 只在内网或对外可达；反过来，对外可达也不代表它承担游戏逻辑。
abstract final class ServerExposure {
  /// 外部可达：客户端或外部系统能直接建立连接。
  static const external = '外部可达';

  /// 仅内部：只接受内网服务间调用。
  static const internal = '仅内部';

  /// 仅本机：绑定 loopback，供本机进程或运维隧道访问。
  static const loopback = '仅本机';

  static const values = [external, internal, loopback];

  static bool isValid(String value) => values.contains(value);

  static bool isExternal(String value) => value == external;
}

/// 服务器监听端口的访问限制。
///
/// 限制是“连接被允许之前必须满足什么”，不等于服务间验证方式：
/// 服务间验证说明调用方如何证明身份，限制说明网络层还额外拦了什么。
abstract final class ServerRestriction {
  /// 没有任何额外限制；对外可达时属于阻断项。
  static const none = '无限制';

  static const ipAllowList = 'IP 白名单';
  static const tlsAuth = 'TLS+鉴权';
  static const mtls = 'mTLS';
  static const serviceToken = '服务 Token';
  static const localOnly = '仅本机访问';
  static const networkIsolation = '网络隔离';

  static const values = [
    none,
    ipAllowList,
    tlsAuth,
    mtls,
    serviceToken,
    localOnly,
    networkIsolation,
  ];

  /// 是否构成实际限制；空值与 [none] 都表示没有限制。
  static bool isRestrictive(String value) =>
      value.trim().isNotEmpty && value != none;
}

/// 服务器职能划分。
///
/// 职能回答“这台服务器在拓扑里扮演什么”，比定位更细：定位只有业务/支撑等
/// 粗分类，职能要能区分游戏逻辑、战斗房间、匹配、中心与纯部署位置。
abstract final class ServerLogicRole {
  static const gateway = '接入网关';
  static const login = '登录与会话';
  static const game = '游戏逻辑';
  static const battle = '战斗与房间';
  static const match = '匹配';
  static const social = '社交与经济';
  static const center = '中心部署';
  static const directory = '区服目录';
  static const ranking = '排行与世界 Boss';
  static const coordination = '协调';
  static const actor = '全局 Actor';
  static const channel = '发行渠道';
  static const admin = 'GM 管理';
  static const audit = '审计';
  static const worker = '定时任务';
  static const observability = '观测与运维';

  static const values = [
    gateway,
    login,
    game,
    battle,
    match,
    social,
    center,
    directory,
    ranking,
    coordination,
    actor,
    channel,
    admin,
    audit,
    worker,
    observability,
  ];

  /// 定位的默认职能；只是起点，用户可以在服务器配置里改成更细的划分。
  static String defaultForPosition(String position) => switch (position) {
        'gateway' => gateway,
        'login' => login,
        'business' => game,
        'support' => social,
        'center' => center,
        'worker' => worker,
        'management' => admin,
        'observability' => observability,
        _ => center,
      };

  /// 能力带来的补充职能；能力决定职责，不按部署定位反推。
  static String? forCapability(String capabilityId) => switch (capabilityId) {
        'global.userActor' => actor,
        'match.queue' => match,
        'room.allocate' || 'room.own' => battle,
        'coord.registry' || 'coord.lease' || 'coord.allocation' => coordination,
        'realm.catalog' || 'realm.status' => directory,
        'ranking.read' || 'worldBoss.state' => ranking,
        'session.issue' => login,
        'admin.accountOps' => admin,
        'audit.write' => audit,
        'channel.adapter' => channel,
        _ => null,
      };

  static bool isGameLogic(String role) => role == game;
}

/// 一台服务器上的一个监听。
///
/// 监听是服务器配置的一部分：协议、端口、暴露方式与访问限制必须一起声明。
/// 端口只描述“监听在哪里”，不描述链路上跑哪个消息族。
class ServerListener {
  /// 监听类别：client / external / admin / internal。
  final String kind;
  final String protocol;
  final int port;
  final String exposure;
  final String restriction;

  const ServerListener({
    required this.kind,
    required this.protocol,
    required this.port,
    required this.exposure,
    required this.restriction,
  });

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'protocol': protocol,
        'port': port,
        'exposure': exposure,
        'restriction': restriction,
      };

  factory ServerListener.fromJson(Map<String, dynamic> json) => ServerListener(
        kind: json['kind'] as String? ?? 'unknown',
        protocol: json['protocol'] as String? ?? '',
        port: (json['port'] as num?)?.toInt() ?? 0,
        exposure: json['exposure'] as String? ?? ServerExposure.internal,
        restriction: json['restriction'] as String? ?? '',
      );
}

/// 一条监听的可读标签：类别 + 协议 + 端口。
///
/// 校验、总览和快速开局共用同一份标签，避免同一条监听在三处写法不同，
/// 也避免冲突说明只报“两个同类监听”而看不出具体是哪两条。
String serverListenerLabel(ServerListener listener) {
  final kind = switch (listener.kind) {
    'client' => '客户端',
    'external' => '对外',
    'admin' => '管理',
    'internal' => '内部',
    _ => listener.kind.trim().isEmpty ? '未分类' : listener.kind,
  };
  final protocol = listener.protocol.trim();
  final named = protocol.isEmpty ? '$kind 未声明协议' : '$kind $protocol';
  return listener.port > 0 ? '$named:${listener.port}' : named;
}

/// 从蓝图派生的服务器连接边。
///
/// 只有服务器之间的边（client / server / integration）才进入连接矩阵；
/// 数据访问边单独标记，避免把“数据 owner 在哪台服务器”误读成网络调用。
class ServerTopologyEdge {
  final String linkRef;
  final String sourceRef;
  final String targetRef;
  final String? sourceDeploymentRef;
  final String? targetDeploymentRef;
  final String kind;
  final String? transport;
  final String? security;
  final String? exposure;
  final int? targetPort;
  final List<String> messageRefs;

  const ServerTopologyEdge({
    required this.linkRef,
    required this.sourceRef,
    required this.targetRef,
    this.sourceDeploymentRef,
    this.targetDeploymentRef,
    required this.kind,
    this.transport,
    this.security,
    this.exposure,
    this.targetPort,
    this.messageRefs = const [],
  });

  /// 是否属于服务器之间的连接矩阵。
  bool get isServerEdge => kind == 'client' || kind == 'server';
}

/// 读取蓝图里的服务器连接边；不依赖生成器，导入的蓝图同样可用。
List<ServerTopologyEdge> serverTopologyEdges(
    ArchitectureBlueprint architecture) {
  // 一个对象可以属于多台服务器（多区域放置、数据域 deploymentRefs）；
  // 关系矩阵必须保留全部部署对，不能只取第一个。
  final deploymentOf = <String, Set<String>>{};
  final deploymentIds = {for (final item in architecture.deployments) item.id};
  bool known(String? ref) => ref != null && deploymentIds.contains(ref);

  void assign(String ref, String? deploymentRef) {
    if (!known(deploymentRef)) return;
    deploymentOf.putIfAbsent(ref, () => <String>{}).add(deploymentRef!);
  }

  final placedRoles = <String>{
    for (final placement in architecture.placements)
      if (placement.attributes['roleRef'] != null)
        placement.attributes['roleRef'].toString(),
  };
  for (final role in architecture.roles) {
    if (placedRoles.contains(role.id)) continue;
    assign(
      role.id,
      role.attributes['deploymentRef']?.toString() ?? _firstRef(role.refs),
    );
  }
  for (final placement in architecture.placements) {
    final roleRef = placement.attributes['roleRef']?.toString();
    final deploymentRef = placement.attributes['deploymentRef']?.toString();
    if (roleRef == null) continue;
    assign(roleRef, deploymentRef);
  }
  for (final data in architecture.dataDomains) {
    assign(data.id, data.attributes['deploymentRef']?.toString());
    for (final value
        in (data.attributes['deploymentRefs'] as List?) ?? const []) {
      assign(data.id, value.toString());
    }
    final owner = data.attributes['ownerRef']?.toString();
    if (owner != null) {
      for (final deployment in deploymentOf[owner] ?? const <String>{}) {
        assign(data.id, deployment);
      }
    }
  }
  for (final endpoint in architecture.endpoints) {
    assign(endpoint.id, endpoint.attributes['deploymentRef']?.toString());
  }
  for (final integration in architecture.integrations) {
    final owner = integration.attributes['ownerRef']?.toString();
    if (owner == null) continue;
    for (final deployment in deploymentOf[owner] ?? const <String>{}) {
      assign(integration.id, deployment);
    }
  }

  Set<String?> deploymentRefs(String ref) {
    final refs = deploymentOf[ref];
    if (refs == null || refs.isEmpty) return <String?>{null};
    return refs.cast<String?>();
  }

  String kind(String source, String target) {
    if (source.startsWith('data.') || target.startsWith('data.')) return 'data';
    if (source.startsWith('integration.') ||
        target.startsWith('integration.')) {
      return 'integration';
    }
    if (source.startsWith('endpoint.') || target.startsWith('endpoint.')) {
      return 'client';
    }
    return 'server';
  }

  final edges = <ServerTopologyEdge>[];
  for (final link in architecture.links) {
    final source = link.attributes['sourceRef']?.toString() ?? '';
    final target = link.attributes['targetRef']?.toString() ?? '';
    if (source.isEmpty || target.isEmpty) continue;
    final linkKind =
        link.attributes['kind']?.toString() ?? kind(source, target);
    final declaredSource = link.attributes['sourceDeploymentRef']?.toString();
    final declaredTarget = link.attributes['targetDeploymentRef']?.toString();
    final sourceDeployments = declaredSource != null
        ? <String?>{declaredSource}
        : linkKind == 'client'
            ? <String?>{null}
            : deploymentRefs(source);
    final targetDeployments = declaredTarget != null
        ? <String?>{declaredTarget}
        : deploymentRefs(target);
    for (final sourceDeployment in sourceDeployments) {
      for (final targetDeployment in targetDeployments) {
        edges.add(
          ServerTopologyEdge(
            linkRef: link.id,
            sourceRef: source,
            targetRef: target,
            sourceDeploymentRef: sourceDeployment,
            targetDeploymentRef: targetDeployment,
            kind: linkKind,
            transport: link.attributes['transport']?.toString(),
            security: link.attributes['security']?.toString(),
            exposure: link.attributes['exposure']?.toString(),
            targetPort: (link.attributes['targetPort'] as num?)?.toInt(),
            messageRefs: [
              for (final value
                  in (link.attributes['messageRefs'] as List?) ?? const [])
                value.toString(),
            ],
          ),
        );
      }
    }
  }
  edges.sort((a, b) {
    final byLink = a.linkRef.compareTo(b.linkRef);
    if (byLink != 0) return byLink;
    final bySource =
        (a.sourceDeploymentRef ?? '').compareTo(b.sourceDeploymentRef ?? '');
    if (bySource != 0) return bySource;
    return (a.targetDeploymentRef ?? '').compareTo(b.targetDeploymentRef ?? '');
  });
  return List.unmodifiable(edges);
}

String? _firstRef(List<String> refs) => refs.isEmpty ? null : refs.first;

/// 从服务器链路方向派生的启动依赖。
///
/// 一条有向服务器链路 `A -> B` 表示 A 调用 B，因此 B 必须先就绪；启动边是
/// `B -> A`。双向链路不能推断先后，返回 `ambiguous`，由组合层报缺口。
class DeploymentStartDependency {
  /// 必须先启动的部署。
  final String beforeRef;

  /// 依赖方部署。
  final String afterRef;

  /// 支撑这条依赖的服务器链路。
  final List<String> linkRefs;

  /// 同一对部署存在双向链路，无法推断顺序。
  final bool ambiguous;

  const DeploymentStartDependency({
    required this.beforeRef,
    required this.afterRef,
    required this.linkRefs,
    this.ambiguous = false,
  });
}

/// 从服务器链路派生部署启动依赖；不修改蓝图，导入的蓝图同样可用。
///
/// 只使用 `kind == 'server'` 的边；客户端接入、数据访问和外部集成不构成
/// 服务器启动先后关系。同一对部署的双向链路只返回一条 `ambiguous` 结果。
List<DeploymentStartDependency> derivedDeploymentStartDependencies(
  ArchitectureBlueprint architecture,
) {
  final directions = <String, List<ServerTopologyEdge>>{};
  for (final edge in serverTopologyEdges(architecture)) {
    if (edge.kind != 'server') continue;
    final source = edge.sourceDeploymentRef;
    final target = edge.targetDeploymentRef;
    if (source == null || target == null || source == target) continue;
    directions.putIfAbsent('$source|$target', () => []).add(edge);
  }
  final result = <DeploymentStartDependency>[];
  final visited = <String>{};
  for (final entry in directions.entries) {
    final parts = entry.key.split('|');
    final source = parts[0];
    final target = parts[1];
    final unordered =
        source.compareTo(target) < 0 ? '$source|$target' : '$target|$source';
    if (!visited.add(unordered)) continue;
    final forward =
        directions['$source|$target'] ?? const <ServerTopologyEdge>[];
    final reverse =
        directions['$target|$source'] ?? const <ServerTopologyEdge>[];
    final linkRefs = [
      ...forward.map((edge) => edge.linkRef),
      ...reverse.map((edge) => edge.linkRef),
    ]..sort();
    if (forward.isNotEmpty && reverse.isNotEmpty) {
      result.add(
        DeploymentStartDependency(
          beforeRef: source,
          afterRef: target,
          linkRefs: linkRefs,
          ambiguous: true,
        ),
      );
    } else if (forward.isNotEmpty) {
      result.add(
        DeploymentStartDependency(
          beforeRef: target,
          afterRef: source,
          linkRefs: linkRefs,
        ),
      );
    } else if (reverse.isNotEmpty) {
      result.add(
        DeploymentStartDependency(
          beforeRef: source,
          afterRef: target,
          linkRefs: linkRefs,
        ),
      );
    }
  }
  result.sort((a, b) {
    final byBefore = a.beforeRef.compareTo(b.beforeRef);
    if (byBefore != 0) return byBefore;
    return a.afterRef.compareTo(b.afterRef);
  });
  return List.unmodifiable(result);
}

/// 承担游戏逻辑的部署；空列表表示没有任何服务器声明该职能。
List<BlueprintObject> gameLogicDeployments(ArchitectureBlueprint architecture) {
  return [
    for (final deployment in architecture.deployments)
      if (_stringList(deployment.attributes['logicRoles'])
          .any(ServerLogicRole.isGameLogic))
        deployment,
  ];
}

/// 某台服务器声明的监听；导入的蓝图没有该属性时按空列表读取。
List<ServerListener> serverListeners(BlueprintObject deployment) {
  final raw = deployment.attributes['listeners'];
  if (raw is! List) return const [];
  return [
    for (final value in raw)
      if (value is Map)
        ServerListener.fromJson(Map<String, dynamic>.from(value)),
  ];
}

/// 某台服务器声明的内部监听；链路协议必须能对上其中一条。
List<ServerListener> serverInternalListeners(BlueprintObject deployment) => [
      for (final listener in serverListeners(deployment))
        if (listener.kind == 'internal') listener,
    ];

List<String> _stringList(Object? value) => value is List
    ? [for (final item in value) item.toString()]
    : const <String>[];
