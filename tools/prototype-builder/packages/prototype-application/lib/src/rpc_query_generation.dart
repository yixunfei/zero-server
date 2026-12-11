import 'rpc_runtime_configuration.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'project_generation.dart';

/// 仅覆盖已审查的本机认证 Kafka 只读调用。
const rpcQueryProfileId = 'rpc.kafka-query-v1';

/// profile 只拥有生命周期，不拥有游戏数据。
const rpcQueryOwner = BlueprintObject(
    id: 'role.rpc-query',
    kind: 'role',
    name: '跨服务只读查询',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'stateless'});

/// 固定契约，未知字段或语义弱化必须阻断。
const rpcQueryContract = {
  'inputs': ['EchoRequest'],
  'outputs': ['EchoResponse'],
  'executionDomainRef': 'managed.remote-io',
  'resourceBudget': {
    'textBytes': 4096,
    'deadlineMs': 3000,
    'pending': 64,
    'handlerInflight': 64
  },
  'failurePolicy': {
    'normal': 'authenticated-readonly-echo',
    'timeout': 'result-unknown-no-app-retry',
    'duplicate': 'independent-readonly-execution',
    'delivery': 'kafka-at-least-once',
    'failure': 'stable-rpc-error-no-fallback',
    'overload': 'reject',
    'restart': 'unique-reply-topic',
    'drain': 'stop-admission',
    'close': 'binding-transport-managed-executors',
    'recovery': 'no-application-resend',
    'unknownResult': 'no-business-side-effects',
    'security':
        'sasl-ssl-hostname-verification-acl-metadata-hmac-method-permission',
    'discovery': 'static',
  },
};

bool _same(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((key) => b.containsKey(key) && _same(a[key], b[key]));
  }
  if (a is List && b is List) {
    return a.length == b.length &&
        List.generate(a.length, (i) => i).every((i) => _same(a[i], b[i]));
  }
  return a == b;
}

/// 仅显式需求启用；不从 Kafka 候选推断已同意 RPC 业务。
bool usesRpcQuery(BlueprintDocument blueprint) => blueprint.requirements.nodes
    .any((node) => node.attributes['runtimeProfile'] == rpcQueryProfileId);

/// 应用层唯一准入规则，生成器与 UI 共用。
class RpcQueryPlan {
  /// 有序不可变缺口列表，空表示本 profile 满足。
  /// 契约缺口与结构化配置诊断分开保存；完整消息投影用于现有生成调用方。
  final List<String> contractBlockers;
  final List<Diagnostic> configurationDiagnostics;
  List<String> get blockers => List.unmodifiable([
        ...configurationDiagnostics
            .where((d) => d.blocking)
            .map((d) => d.explanation),
        ...contractBlockers,
      ]);
  const RpcQueryPlan(this.contractBlockers,
      {this.configurationDiagnostics = const []});

  factory RpcQueryPlan.resolve(BlueprintDocument blueprint) {
    final nodes = blueprint.requirements.nodes;
    if (nodes.length != 1 || !usesRpcQuery(blueprint)) {
      return const RpcQueryPlan(['RPC 查询需要唯一独立需求，不能静默合并其他业务。']);
    }
    final node = nodes.single;
    final configurationDiagnostics =
        rpcOnlyConfigurationDiagnostics(blueprint, rpcQueryOwner.id);
    final issues = <String>[];
    if (node.decision != DecisionState.confirmed ||
        node.ownerRef != rpcQueryOwner.id ||
        !_same(node.attributes, {
          'runtimeProfile': rpcQueryProfileId,
          'contract': rpcQueryContract
        }) ||
        node.stateRefs.isNotEmpty ||
        node.constraintRefs.isNotEmpty) {
      issues.add('RPC 查询仅支持已确认的只读和认证 Kafka 契约（请求期限由运行参数确定）；未知字段或策略必须先实现。');
    }
    if (blueprint.architecture.allObjects.length != 1 ||
        !_same(blueprint.architecture.roles.firstOrNull?.toJson(),
            rpcQueryOwner.toJson()) ||
        blueprint.architecture.diagnostics.isNotEmpty ||
        blueprint.selections.isNotEmpty ||
        blueprint.contracts.isNotEmpty ||
        blueprint.requirements.edges.isNotEmpty ||
        blueprint.openQuestions.isNotEmpty ||
        blueprint.requirements.openQuestionRefs.isNotEmpty ||
        !GenerationDefaultScheme.hasOnlyDefaultExtension(blueprint) ||
        blueprint.repositories.isNotEmpty ||
        blueprint.bindings.length > 1 ||
        blueprint.artifacts.length != blueprint.bindings.length ||
        blueprint.artifacts.any((a) =>
            a.id != 'repository.working-tree' ||
            a.kind != SourceKind.local ||
            a.relativeRoot != 'vendor' ||
            !_same(
                a.metadata, {'manifest': 'reports/repository-source.json'})) ||
        blueprint.bindings.any((b) =>
            b.contractRef != 'contract.${node.id}' ||
            b.providerId != 'repository.zero-rpc-query' ||
            b.moduleId != 'zero-rpc-query' ||
            b.artifactRef != 'repository.working-tree' ||
            b.templateRef != rpcQueryProfileId)) {
      issues.add('RPC 查询 profile 不能忽略其他架构、配置或实现绑定；请使用独立空白工程。');
    }
    for (final kind in [
      'positive',
      'invalid',
      'timeout',
      'duplicate',
      'permission',
      'cleanup'
    ]) {
      if (!blueprint.requirements.acceptanceCases.any((item) =>
          item.kind == kind &&
          item.requirementRef == node.id &&
          node.acceptanceRefs.contains(item.id))) {
        issues.add('RPC 查询缺少 $kind 验收。');
      }
    }
    return RpcQueryPlan(List.unmodifiable(issues),
        configurationDiagnostics: configurationDiagnostics);
  }
}

/// 添加显式查询需求；不清空其他设计，用准入报告展示冲突。
class RpcQueryRequirementUseCase {
  const RpcQueryRequirementUseCase();

  /// 返回新蓝图，无文件 IO；同名非本 profile 对象拒绝覆盖。
  BlueprintDocument apply(BlueprintDocument blueprint) {
    const id = 'rpc.kafka-query';
    if (blueprint.requirements.nodes.any((node) =>
            node.id == id &&
            node.attributes['runtimeProfile'] != rpcQueryProfileId) ||
        blueprint.architecture.diagnostics.isNotEmpty) {
      throw const ProjectGenerationException('请先解决需求或架构冲突，不能覆盖现有内容。');
    }
    final owners = blueprint.architecture.allObjects
        .where((item) => item.id == rpcQueryOwner.id);
    if (owners.isNotEmpty &&
        (owners.length != 1 ||
            !_same(owners.single.toJson(), rpcQueryOwner.toJson()))) {
      throw const ProjectGenerationException('已有同名 RPC owner，不能覆盖。');
    }
    final cases = [
      for (final item in const [
        ('positive', '真实认证 Kafka 双 JVM UTF-8 查询'),
        ('invalid', '非法文本与超限载荷拒绝'),
        ('timeout', '配置的请求期限，未知结果且无业务自动重试'),
        ('duplicate', '重复只读调用可独立执行'),
        ('permission', '错误身份、TLS、ACL 和方法权限拒绝'),
        ('cleanup', '取消、部分初始化失败和关闭资源回收'),
      ])
        AcceptanceCase(
            id: '$id.${item.$1}',
            requirementRef: id,
            title: item.$2,
            kind: item.$1,
            steps: [item.$2],
            assertions: [item.$2]),
    ];
    final json = blueprint.toJson();
    final architecture = blueprint.architecture.toJson();
    architecture['roles'] = [
      ...blueprint.architecture.roles.map((o) => o.toJson()),
      if (owners.isEmpty) rpcQueryOwner.toJson()
    ];
    json['architecture'] = architecture;
    json['requirements'] = RequirementGraph(
      rawDescription: blueprint.requirements.rawDescription,
      nodes: [
        ...blueprint.requirements.nodes.where((node) => node.id != id),
        RequirementNode(
            id: id,
            description: '认证 Kafka 跨服务只读查询与 Java 客户端',
            decision: DecisionState.confirmed,
            ownerRef: rpcQueryOwner.id,
            acceptanceRefs: cases.map((e) => e.id).toList(),
            attributes: {
              'runtimeProfile': rpcQueryProfileId,
              'contract': rpcQueryContract
            })
      ],
      edges: blueprint.requirements.edges,
      openQuestionRefs: blueprint.requirements.openQuestionRefs,
      acceptanceCases: [
        ...blueprint.requirements.acceptanceCases
            .where((item) => item.requirementRef != id),
        ...cases
      ],
    ).toJson();
    return BlueprintDocument.fromJson(json);
  }
}
