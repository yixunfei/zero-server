import 'package:prototype_domain/prototype_domain.dart';

import 'project_generation.dart';

/// 仅本机、无业务状态的独立网络诊断配方。
const networkProbeProfileId = 'network.loopback-probe-v1';

/// 诊断资源 owner；只拥有连接生命周期，不持有业务状态。
const networkProbeOwner = BlueprintObject(
    id: 'role.network-probe',
    kind: 'role',
    name: '本机诊断',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'stateless'});

/// 与运行实现一致的显式契约，避免默认恢复/幂等策略被误当作已实现。
const networkProbeContract = {
  'inputs': ['ProbeRequest'],
  'outputs': ['ProbeResponse'],
  'executionDomainRef': 'managed.remote-io',
  'resourceBudget': {'frameBytes': 65536, 'clientDeadlineMs': 3000},
  'failurePolicy': {
    'normal': 'ping-or-echo',
    'timeout': 'close-no-retry',
    'duplicate': 'independent-stateless-response',
    'failure': 'stable-error-or-close',
    'overload': 'existing-transport-budget',
    'restart': 'new-ephemeral-port',
    'drain': 'stop-listener',
    'close': 'close-connections',
    'recovery': 'not-supported',
    'unknownResult': 'no-business-side-effects',
  },
};

/// 只在选择 UDP 时追加其数据报预算和交付规则，避免向 TCP/WS 宣称 UDP 语义。
Map<String, Object> networkProbeContractFor(List<String> transports) {
  if (!transports.contains('udp') && !transports.contains('kcp'))
    return networkProbeContract;
  return {
    ...networkProbeContract,
    'resourceBudget': {
      ...networkProbeContract['resourceBudget'] as Map<String, int>,
      if (transports.contains('udp')) ...{
        'udpDatagramBytes': 1200,
        'udpPeerContexts': 256,
        'udpIdleMs': 30000,
        'udpInFlight': 64,
      },
      if (transports.contains('kcp')) ...{
        'kcpSessions': 64,
        'kcpQueuedFrames': 16,
        'kcpPendingSegments': 512,
        'kcpFrameBytes': 32768,
        'kcpInboundBytes': 4194304,
        'kcpTicketMs': 60000,
        'kcpControlConnections': 64,
        'kcpControlInFlight': 4,
        'kcpTasks': 64,
        'kcpMtu': 1200,
        'kcpDatagramBytes': 1472,
        'kcpBindMs': 3000,
        'kcpHeartbeatMs': 10000,
        'kcpIdleMs': 30000,
        'kcpProgressMs': 30000,
      },
    },
    'failurePolicy': {
      ...networkProbeContract['failurePolicy'] as Map<String, String>,
      if (transports.contains('udp')) ...{
        'udpDelivery': 'single-send-unreliable-unordered-no-dedup',
        'udpTimeout': 'close-client-delivery-unknown-no-retry',
        'udpInvalidFrame': 'drop-datagram-keep-listener',
        'udpOverload': 'drop-before-submission',
        'udpPeerCapacity': 'evict-least-recently-used',
      },
      if (transports.contains('kcp')) ...{
        'kcpControl': 'tls-verified-service-digest-external-files',
        'kcpProtection': 'chacha20-poly1305-fixed-path-no-fec',
        'kcpRecovery': 'no-app-retry-reconnect-or-fallback',
        'kcpTicket': 'replace-revokes-old-control-bound-absolute-expiry',
        'kcpTimeout': 'close-result-unknown',
        'kcpOverload': 'reject-before-submission',
      },
    },
  };
}

bool _same(Object? a, Object? b) {
  if (a is Map && b is Map)
    return a.length == b.length &&
        a.keys.every((key) => b.containsKey(key) && _same(a[key], b[key]));
  if (a is List && b is List)
    return a.length == b.length &&
        List.generate(a.length, (i) => i).every((i) => _same(a[i], b[i]));
  return a == b;
}

/// 显式选择才启用网络诊断，不能从技术目录推测用户业务。
bool usesNetworkProbe(BlueprintDocument blueprint) => blueprint
    .requirements.nodes
    .any((node) => node.attributes['runtimeProfile'] == networkProbeProfileId);

/// 生成器与 UI 共用的严格边界；错误不允许降级忽略。
class NetworkProbePlan {
  /// 已显式选择的传输，有序且不可变。
  final List<String> transports;

  /// 生成前必须解决的问题，有序且不可变。
  final List<String> blockers;
  const NetworkProbePlan(this.transports, this.blockers);

  factory NetworkProbePlan.resolve(BlueprintDocument blueprint) {
    final issues = <String>[];
    final nodes = blueprint.requirements.nodes;
    final selected = nodes
        .where((node) =>
            node.attributes['runtimeProfile'] == networkProbeProfileId)
        .toList();
    if (selected.length != 1 || nodes.length != 1) {
      return const NetworkProbePlan([], ['网络诊断需要唯一的独立诊断需求，不能混合业务需求。']);
    }
    final node = selected.single;
    final attributes = node.attributes;
    final raw = attributes['transports'];
    final transports =
        raw is List ? raw.whereType<String>().toList() : <String>[];
    if (raw is! List ||
        transports.length != raw.length ||
        transports.isEmpty ||
        transports.toSet().length != transports.length ||
        transports.any(
            (value) => !{'tcp', 'websocket', 'udp', 'kcp'}.contains(value))) {
      issues.add('网络诊断仅支持 TCP/WebSocket/UDP/KCP，至少选择一种且不得重复。');
    }
    if (attributes['host'] != '127.0.0.1' ||
        attributes['frameCodec'] != 'zero-binary-v1' ||
        attributes['payloadCodec'] != 'json-gson' ||
        attributes.keys.any((key) => !{
              'runtimeProfile',
              'transports',
              'host',
              'frameCodec',
              'contract',
              'payloadCodec'
            }.contains(key))) {
      issues.add('网络诊断只允许 loopback、ZeroBinaryFrame 与 JSON payload；未知配置必须先实现。');
    }
    if (node.decision != DecisionState.confirmed ||
        node.ownerRef != networkProbeOwner.id ||
        !_same(attributes['contract'], networkProbeContractFor(transports)) ||
        node.stateRefs.isNotEmpty ||
        node.constraintRefs.isNotEmpty) {
      issues.add('诊断需求须已确认且无玩家、数据域或业务状态绑定。');
    }
    if (blueprint.architecture.protocols.any((item) => [
          900001,
          900002,
          '900001',
          '900002',
          if (transports.contains('kcp')) ...[
            900010,
            900011,
            '900010',
            '900011'
          ]
        ].contains(item.attributes['protocolId']))) {
      issues.add('诊断局部协议 ID 与已选协议冲突，不能覆盖。');
    }
    if (blueprint.architecture.allObjects.length != 1 ||
        !_same(blueprint.architecture.roles.firstOrNull?.toJson(),
            networkProbeOwner.toJson()) ||
        blueprint.selections.isNotEmpty ||
        blueprint.configuration.isNotEmpty ||
        blueprint.contracts.isNotEmpty ||
        blueprint.bindings.any((b) =>
            b.contractRef != 'contract.${node.id}' ||
            b.providerId != 'repository.zero-net-probe' ||
            b.moduleId != 'zero-net-probe' ||
            b.artifactRef != 'repository.working-tree' ||
            b.templateRef != networkProbeProfileId) ||
        blueprint.requirements.edges.isNotEmpty ||
        blueprint.openQuestions.isNotEmpty ||
        blueprint.requirements.openQuestionRefs.isNotEmpty) {
      issues.add('诊断 profile 不装配其他架构、选项、契约或业务配置；请使用独立空白工程。');
    }
    final requiredKinds = {'positive', 'invalid', 'timeout', 'cleanup'};
    final cases = blueprint.requirements.acceptanceCases;
    if (!requiredKinds.every((kind) => cases.any((item) =>
        item.kind == kind &&
        item.requirementRef == node.id &&
        node.acceptanceRefs.contains(item.id)))) {
      issues.add('网络诊断缺少正常、非法报文、超时或资源关闭验收。');
    }
    return NetworkProbePlan(
        List.unmodifiable(transports), List.unmodifiable(issues));
  }
}

/// 写入或更新明确诊断需求，保留已有内容供 readiness 提示冲突，不隐式清空工程。
class NetworkProbeRequirementUseCase {
  const NetworkProbeRequirementUseCase();

  BlueprintDocument apply(
      BlueprintDocument blueprint, List<String> transports) {
    const id = 'network.loopback-probe';
    if (blueprint.requirements.nodes.any((node) =>
        node.id == id &&
        node.attributes['runtimeProfile'] != networkProbeProfileId)) {
      throw const ProjectGenerationException('已有同名需求，不能覆盖。');
    }
    if (blueprint.architecture.diagnostics.isNotEmpty) {
      throw const ProjectGenerationException('请先解决架构推导诊断，再添加网络示例。');
    }
    final existingOwner = blueprint.architecture.allObjects
        .where((o) => o.id == networkProbeOwner.id);
    if (existingOwner.isNotEmpty &&
        !_same(existingOwner.single.toJson(), networkProbeOwner.toJson())) {
      throw const ProjectGenerationException('已有同名诊断 owner，不能覆盖。');
    }
    final cases = [
      for (final item in const [
        ('positive', '所选传输 ping/echo 与 Unicode 回显'),
        ('invalid', '传输边界、非法帧/JSON 与双向预算拒绝'),
        ('timeout', '客户端总期限 3 秒，不自动重试'),
        ('cleanup', '关闭连接与监听后端口释放'),
      ])
        AcceptanceCase(
            id: '$id.${item.$1}',
            requirementRef: id,
            title: item.$2,
            kind: item.$1,
            steps: [item.$2],
            assertions: [item.$2]),
    ];
    final document = blueprint.toJson();
    final architecture = blueprint.architecture.toJson();
    architecture['roles'] = [
      ...blueprint.architecture.roles.map((o) => o.toJson()),
      if (existingOwner.isEmpty) networkProbeOwner.toJson(),
    ];
    document['architecture'] = architecture;
    document['requirements'] = RequirementGraph(
      rawDescription: blueprint.requirements.rawDescription,
      nodes: [
        ...blueprint.requirements.nodes.where((node) => node.id != id),
        RequirementNode(
            id: id,
            description: '本机网络诊断服务与 Java 测试客户端',
            decision: DecisionState.confirmed,
            ownerRef: networkProbeOwner.id,
            acceptanceRefs: cases.map((e) => e.id).toList(),
            attributes: {
              'runtimeProfile': networkProbeProfileId,
              'transports': transports,
              'host': '127.0.0.1',
              'frameCodec': 'zero-binary-v1',
              'payloadCodec': 'json-gson',
              'contract': networkProbeContractFor(transports)
            }),
      ],
      edges: blueprint.requirements.edges,
      openQuestionRefs: blueprint.requirements.openQuestionRefs,
      acceptanceCases: [
        ...blueprint.requirements.acceptanceCases
            .where((item) => item.requirementRef != id),
        ...cases,
      ],
    ).toJson();
    return BlueprintDocument.fromJson(document);
  }
}
