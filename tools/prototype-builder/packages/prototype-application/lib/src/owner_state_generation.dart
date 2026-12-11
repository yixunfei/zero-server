import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'project_generation.dart';
import 'discovery_runtime_configuration.dart';

/// 两个明确支持的有主资源组合，不代表账号/房间已经分布式化。
const ownerStateStaticProfileId = 'ownership.kafka-static-v1';
const ownerStateNacosProfileId = 'ownership.kafka-nacos-v1';
const ownerStateProfileIds = {
  ownerStateStaticProfileId,
  ownerStateNacosProfileId
};

/// 该职责只拥有原型的显式资源，不隐式接管其他数据域。
const ownerStateOwner = BlueprintObject(
    id: 'role.owned-state',
    kind: 'role',
    name: '有主资源状态服务',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'explicit-resource-lease'});

/// 生成工程固定契约；外部材料仅改变精确实例/资源，不改变一致性语义。
Map<String, Object> ownerStateContract(String discovery) => {
      'inputs': ['OwnedStateCommand'],
      'outputs': ['CommitResult'],
      'executionDomainRef': 'managed.remote-io',
      'stateOwnership': 'resource-generation-process-incarnation-epoch',
      'resourceBudget': {
        'valueBytes': 4096,
        'envelopeBytes': 8192,
        'inflight': 64,
        'leaseMillis': '5000..300000',
        'requestMillis': '100..30000'
      },
      'failurePolicy': {
        'normal': 'ack-after-fenced-postgresql-commit',
        'routing': 'authoritative-owner-exclusive-incarnation-topic',
        'receive': 'exact-resource-process-incarnation-and-authoritative-lease',
        'storage': 'atomic-lease-fence-cas-request-receipt',
        'duplicate': 'same-request-version-value-replay-otherwise-reject',
        'unknownResult': 'result-unknown-no-automatic-retry',
        'timeout': 'deadline-reject-or-result-unknown',
        'close': 'stop-admission-and-release-owned-resources',
        'recovery': 'restore-durable-state-and-request-receipts',
        'restart': 'explicit-claim-restore-before-publish',
        'failure': 'stable-error-no-fallback-no-automatic-retry',
        'overload': 'reject',
        'renewalFailure': 'stop-admission',
        'drain': 'stop-drain-withdraw-release-unregister-transport-executors',
        'security': 'sasl-ssl-acl-metadata-hmac-service-permission',
        'discovery': discovery,
      },
    };

/// 唯一能力入口；选择 Kafka 或数据库本身不等于同意此业务。
bool usesOwnerState(BlueprintDocument blueprint) =>
    blueprint.requirements.nodes.any((node) =>
        ownerStateProfileIds.contains(node.attributes['runtimeProfile']));

/// 准入结果由 UI/CLI/renderer 共用，不依赖 IO。
class OwnerStatePlan {
  final String profileId;
  final List<String> contractBlockers;
  final List<Diagnostic> configurationDiagnostics;
  const OwnerStatePlan(this.profileId, this.contractBlockers,
      [this.configurationDiagnostics = const []]);
  List<String> get blockers => List.unmodifiable([
        ...contractBlockers,
        ...configurationDiagnostics
            .where((d) => d.blocking)
            .map((d) => d.explanation),
      ]);
  bool get nacos => profileId == ownerStateNacosProfileId;

  factory OwnerStatePlan.resolve(BlueprintDocument blueprint) {
    final nodes = blueprint.requirements.nodes;
    if (nodes.length != 1 || !usesOwnerState(blueprint)) {
      return const OwnerStatePlan('', ['有主资源原型需要唯一独立需求，不支持静默合并其他业务。']);
    }
    final node = nodes.single;
    final profile = node.attributes['runtimeProfile'] as String;
    final issues = <String>[];
    final discovery = profile == ownerStateNacosProfileId ? 'nacos' : 'static';
    if (node.decision != DecisionState.confirmed ||
        node.ownerRef != ownerStateOwner.id ||
        !_same(node.attributes, {
          'runtimeProfile': profile,
          'contract': ownerStateContract(discovery)
        }) ||
        node.stateRefs.isNotEmpty ||
        node.constraintRefs.isNotEmpty) {
      issues.add('有主资源只支持已确认的精确路由、双层 fencing、CAS/幂等和提交后回执；未知字段或弱化策略拒绝。');
    }
    if (blueprint.architecture.allObjects.length != 1 ||
        !_same(blueprint.architecture.roles.firstOrNull?.toJson(),
            ownerStateOwner.toJson()) ||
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
            b.providerId != 'repository.zero-ownership-prototype' ||
            b.moduleId != 'zero-ownership-prototype' ||
            b.artifactRef != 'repository.working-tree' ||
            b.templateRef != profile ||
            !_same(b.generatedFiles, [
              'src/main/java/group/zn/zero/prototype/OwnerStateMain.java'
            ]) ||
            b.verificationRefs.isNotEmpty)) {
      issues.add('有主资源组合不能忽略其他架构、配置或实现绑定；请在独立工程中审查。');
    }
    for (final kind in ownerStateAcceptance.keys) {
      if (!blueprint.requirements.acceptanceCases.any((item) =>
          item.kind == kind &&
          item.requirementRef == node.id &&
          node.acceptanceRefs.contains(item.id))) {
        issues.add('有主资源缺少 $kind 验收。');
      }
    }
    return OwnerStatePlan(
        profile,
        List.unmodifiable(issues),
        List.unmodifiable([
          for (final value in blueprint.configuration)
            if (discovery != 'nacos' ||
                !value.path.startsWith('runtime.discovery.'))
              Diagnostic(
                  code: 'DISCOVERY-CONFIG-03',
                  severity: DiagnosticSeverity.error,
                  path: 'configuration.${value.path}',
                  relatedIds: [ownerStateOwner.id],
                  explanation: '当前组合没有消费这项参数；请选择实际使用它的能力或移除此项。',
                  blocking: true),
          if (discovery == 'nacos')
            ...DiscoveryRuntimeConfiguration.resolve(
                    blueprint, ownerStateOwner.id)
                .diagnostics,
        ]));
  }
}

/// 当前实际装配Nacos的职责；配置解析器不依赖特定样本或profile。
Set<String> discoveryRuntimeServiceIds(BlueprintDocument blueprint) => {
      for (final node in blueprint.requirements.nodes)
        if (node.attributes['runtimeProfile'] == ownerStateNacosProfileId &&
            node.ownerRef != null)
          node.ownerRef!,
    };

/// 承诺行为和失败场景，既用于添加需求也用于准入。
const ownerStateAcceptance = {
  'positive': '两实例中精确 owner 提交并在持久化后回执',
  'invalid': '错实例、旧 incarnation/epoch/generation 和超长信封拒绝',
  'duplicate': '同请求重放，内容或 CAS 冲突明确拒绝',
  'recovery': '排队/接收后交接时旧 owner 拒写，新进程恢复耐久状态',
  'unknownResult': '丢回包后结果未知，显式原命令重放收敛',
  'permission': '认证、TLS、ACL 和服务方法权限拒绝',
  'cleanup': '过载、续约失败、启动回滚、关闭排空和资源释放',
};

/// 添加或更换明确发现组合，不清空用户已有其他需求。
class OwnerStateRequirementUseCase {
  const OwnerStateRequirementUseCase();
  BlueprintDocument apply(BlueprintDocument blueprint, {required bool nacos}) {
    const id = 'ownership.state';
    final profile =
        nacos ? ownerStateNacosProfileId : ownerStateStaticProfileId;
    if (blueprint.requirements.nodes.any((node) =>
            node.id == id &&
            !ownerStateProfileIds
                .contains(node.attributes['runtimeProfile'])) ||
        blueprint.architecture.diagnostics.isNotEmpty ||
        blueprint.bindings.isNotEmpty) {
      throw const ProjectGenerationException('请先解决设计冲突或重新审查已绑定来源，不能覆盖现有内容。');
    }
    final owners = blueprint.architecture.allObjects
        .where((o) => o.id == ownerStateOwner.id);
    if (owners.isNotEmpty &&
        (owners.length != 1 ||
            !_same(owners.single.toJson(), ownerStateOwner.toJson()))) {
      throw const ProjectGenerationException('已有同名 owner，不能覆盖。');
    }
    final cases = [
      for (final item in ownerStateAcceptance.entries)
        AcceptanceCase(
            id: '$id.${item.key}',
            requirementRef: id,
            title: item.value,
            kind: item.key,
            steps: [item.value],
            assertions: [item.value])
    ];
    final json = blueprint.toJson();
    final architecture = blueprint.architecture.toJson();
    architecture['roles'] = [
      ...blueprint.architecture.roles.map((o) => o.toJson()),
      if (owners.isEmpty) ownerStateOwner.toJson()
    ];
    json['architecture'] = architecture;
    json['requirements'] = RequirementGraph(
        rawDescription: blueprint.requirements.rawDescription,
        nodes: [
          ...blueprint.requirements.nodes.where((node) => node.id != id),
          RequirementNode(
              id: id,
              description:
                  '有主资源状态命令、双层 fencing 与${nacos ? 'Nacos 精确发现' : '静态精确端点'}',
              decision: DecisionState.confirmed,
              ownerRef: ownerStateOwner.id,
              acceptanceRefs: cases.map((c) => c.id).toList(),
              attributes: {
                'runtimeProfile': profile,
                'contract': ownerStateContract(nacos ? 'nacos' : 'static')
              })
        ],
        edges: blueprint.requirements.edges,
        openQuestionRefs: blueprint.requirements.openQuestionRefs,
        acceptanceCases: [
          ...blueprint.requirements.acceptanceCases
              .where((c) => c.requirementRef != id),
          ...cases
        ]).toJson();
    return BlueprintDocument.fromJson(json);
  }
}

bool _same(Object? a, Object? b) {
  if (a is Map && b is Map)
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && _same(a[k], b[k]));
  if (a is List && b is List)
    return a.length == b.length &&
        List.generate(a.length, (i) => i).every((i) => _same(a[i], b[i]));
  return a == b;
}
