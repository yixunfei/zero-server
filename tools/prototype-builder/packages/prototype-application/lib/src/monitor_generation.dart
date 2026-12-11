import 'dart:convert';
import 'generation_contract_comparison.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart' show configCsvSame;
import 'monitor_schema.dart';
import 'project_generation.dart';

/// 独立、自监控、固定指标的首个 profile。
const monitorProfileId = 'monitor.jvm-local-v1';

/// 稳定需求及 component ID。
const monitorRequirementId = 'monitor.jvm-local';

/// 唯一无状态 owner。
const monitorOwner = BlueprintObject(
    id: 'role.monitor-local',
    kind: 'role',
    name: '本机 JVM 监控',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'stateless'});

/// 审查后的固定生命周期、权限和预算；不接受自由探针/PromQL。
const monitorContract = {
  'inputs': ['FixedJvmBeans'],
  'outputs': ['ImmutableMonitorSnapshot', 'AuthenticatedPrometheus'],
  'executionDomainRef': 'managed.monitor-sampler',
  'resourceBudget': {
    'samplerThreads': 1,
    'httpThreads': 2,
    'httpQueue': 16,
    'connections': 32,
    'series': 64,
    'responseBytes': 65536,
    'closeAwaitMillis': 3000
  },
  'failurePolicy': {
    'normal': 'fixed-delay-atomic-frame',
    'timeout': 'monotonic-stale-after-three-intervals',
    'duplicate': 'reject-authorization-and-series',
    'failure': 'failed-group-discard-not-ready',
    'overload': 'bounded-reject-no-inline',
    'restart': 'new-instance-counters-reset',
    'drain': 'permanent-not-ready',
    'close': 'cancel-stop-shared-three-second-await',
    'recovery': 'next-sample',
    'unknownResult': 'fail-closed-no-old-jvm-data',
    'authorization': 'loopback-all-three-get-endpoints-bearer-env',
    'alerts': 'external-prometheus-only',
  },
};

/// 识别显式选择（包括 ID 冲突，交给严格准入解释）。
bool usesMonitor(BlueprintDocument b) => b.requirements.nodes.any((n) =>
    n.id == monitorRequirementId ||
    n.attributes['runtimeProfile'] == monitorProfileId);

/// 唯一 component 形状。
BlueprintObject monitorComponent(MonitorSchema schema) => BlueprintObject(
    id: monitorRequirementId,
    kind: 'observability',
    name: 'JVM 本机监控',
    scope: ScopeKind.project,
    refs: [monitorOwner.id],
    attributes: {'profile': monitorProfileId, 'schema': schema.toJson()});

/// 固定验收；使用精确集合防止未知/重复案例或引用被忽略。
List<AcceptanceCase> monitorAcceptance() => [
      for (final item in const [
        ('positive', '固定 JVM 帧与三个只读端点'),
        ('invalid', '非法配置与占用端口安全退出'),
        ('authorization', '三个端点强制认证与严格路由'),
        ('freshness', '单调过期移除 JVM 数据'),
        ('recovery', '探针失败后下周期恢复'),
        ('cleanup', '有界关闭、拒绝迟到发布与端口复用')
      ])
        AcceptanceCase(
            id: '$monitorRequirementId.${item.$1}',
            requirementRef: monitorRequirementId,
            title: item.$2,
            kind: item.$1,
            steps: [item.$2],
            assertions: [item.$2])
    ];

/// 无 IO 的严格准入，全部未知设计在 writer 前阻断。
class MonitorPlan {
  /// 校验通过的不可变配置；失败可空。
  final MonitorSchema? schema;

  /// 不可变阻断原因。
  final List<String> blockers;
  const MonitorPlan(this.schema, this.blockers);
  factory MonitorPlan.resolve(BlueprintDocument b) {
    final issues = <String>[];
    if (b.schema != 'zero.prototype.blueprint' || b.schemaVersion != '1.2.0') {
      issues.add('监控蓝图 schema/version 不受支持。');
    }
    MonitorSchema? schema;
    final components = b.architecture.components;
    try {
      if (components.length != 1)
        throw const ProjectGenerationException('监控需要唯一 component。');
      schema = MonitorSchema.parse(
          jsonEncode(components.single.attributes['schema']));
      if (!configCsvSame(
          components.single.toJson(), monitorComponent(schema).toJson())) {
        issues.add('监控 component 包含未知属性、策略或引用。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    }
    final cases = monitorAcceptance();
    if (b.requirements.nodes.length != 1 || !usesMonitor(b)) {
      issues.add('监控需要唯一独立需求；业务、CSV、RPC 与其他 profile 的组合尚未实现。');
    } else {
      final n = b.requirements.nodes.single;
      final expected = _requirement(cases);
      if (!configCsvSame(n.toJson(), expected.toJson()))
        issues.add('监控需求、确认状态、固定契约或验收引用被改写。');
    }
    if (!sameIdentifiedContractObjects(
        b.requirements.acceptanceCases.map((c) => c.toJson()),
        cases.map((c) => c.toJson()))) issues.add('监控验收必须为固定六项，禁止未知/重复案例或引用。');
    if (_unsupported(b)) issues.add('监控不能忽略额外架构、选择、配置、来源或绑定。');
    return MonitorPlan(schema, List.unmodifiable(issues));
  }
}

bool _unsupported(BlueprintDocument b) =>
    b.architecture.allObjects.length != 2 ||
    b.architecture.roles.length != 1 ||
    !configCsvSame(
        b.architecture.roles.single.toJson(), monitorOwner.toJson()) ||
    b.architecture.diagnostics.isNotEmpty ||
    b.selections.isNotEmpty ||
    b.configuration.isNotEmpty ||
    b.contracts.isNotEmpty ||
    b.requirements.edges.isNotEmpty ||
    b.requirements.openQuestionRefs.isNotEmpty ||
    b.openQuestions.isNotEmpty ||
    !GenerationDefaultScheme.hasOnlyDefaultExtension(b) ||
    b.repositories.isNotEmpty ||
    b.bindings.length > 1 ||
    b.artifacts.length != b.bindings.length ||
    b.artifacts.any((a) =>
        a.id != 'repository.working-tree' ||
        a.kind != SourceKind.local ||
        a.relativeRoot != 'vendor' ||
        a.repositoryId != null ||
        a.url != null ||
        a.ref != null ||
        a.credentialRef != null ||
        a.license != 'MIT' ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(a.digest) ||
        a.version.isEmpty ||
        !configCsvSame(
            a.metadata, {'manifest': 'reports/repository-source.json'})) ||
    b.bindings.any((p) =>
        p.verificationRefs.isNotEmpty ||
        p.contractRef != 'contract.$monitorRequirementId' ||
        p.providerId != 'repository.zero-monitor.jvm-local' ||
        p.moduleId != 'zero-monitor' ||
        p.artifactRef != 'repository.working-tree' ||
        p.templateRef != monitorProfileId ||
        !configCsvSame(p.generatedFiles, [
          'src/main/java/group/zn/zero/prototype/monitor/MonitorMain.java'
        ]));

RequirementNode _requirement(List<AcceptanceCase> cases) => RequirementNode(
        id: monitorRequirementId,
        description: '固定 JVM 本机监控与外部告警资产',
        decision: DecisionState.confirmed,
        ownerRef: monitorOwner.id,
        acceptanceRefs: cases.map((c) => c.id).toList(),
        attributes: {
          'runtimeProfile': monitorProfileId,
          'contract': monitorContract,
          'componentRef': monitorRequirementId
        });

/// 显式应用 schema，仅重编辑自己完整拥有的合法对象，冲突拒绝。
class MonitorRequirementUseCase {
  const MonitorRequirementUseCase();

  /// 返回新蓝图，不改原对象；允许保留其他需求，但生成时会显示组合缺口。
  BlueprintDocument apply(BlueprintDocument b, MonitorSchema schema) {
    final existing = b.requirements.nodes
        .where((n) => n.id == monitorRequirementId)
        .toList();
    final owned = b.architecture.allObjects
        .where((o) => o.id == monitorOwner.id || o.id == monitorRequirementId)
        .toList();
    if (existing.isEmpty && owned.isNotEmpty ||
        existing.length > 1 ||
        b.architecture.diagnostics.isNotEmpty) _conflict();
    if (existing.isNotEmpty) {
      // 对自己的对象、需求和案例做隔离验证；外部设计保留，不借重编辑覆盖。
      final json = b.toJson();
      json['architecture'] = ArchitectureBlueprint(
              roles: b.architecture.roles
                  .where((o) => o.id == monitorOwner.id)
                  .toList(),
              components: b.architecture.components
                  .where((o) => o.id == monitorRequirementId)
                  .toList())
          .toJson();
      json['requirements'] = RequirementGraph(
              nodes: existing,
              acceptanceCases: b.requirements.acceptanceCases
                  .where((c) => c.requirementRef == monitorRequirementId)
                  .toList())
          .toJson();
      for (final key in [
        'selections',
        'configuration',
        'contracts',
        'bindings',
        'artifacts',
        'repositories',
        'openQuestions'
      ]) {
        json.remove(key);
      }
      json.remove('extensions');
      if (MonitorPlan.resolve(BlueprintDocument.fromJson(json))
              .blockers
              .isNotEmpty ||
          owned.length != 2) _conflict();
    }
    final cases = monitorAcceptance();
    if (b.requirements.acceptanceCases.any((c) =>
        cases.any((e) => e.id == c.id) &&
        c.requirementRef != monitorRequirementId)) _conflict();
    final json = b.toJson();
    final architecture = b.architecture.toJson();
    architecture['roles'] = [
      ...b.architecture.roles
          .where((o) => o.id != monitorOwner.id)
          .map((o) => o.toJson()),
      monitorOwner.toJson()
    ];
    architecture['components'] = [
      ...b.architecture.components
          .where((o) => o.id != monitorRequirementId)
          .map((o) => o.toJson()),
      monitorComponent(schema).toJson()
    ];
    json['architecture'] = architecture;
    json['requirements'] = RequirementGraph(
        rawDescription: b.requirements.rawDescription,
        nodes: [
          ...b.requirements.nodes.where((n) => n.id != monitorRequirementId),
          _requirement(cases)
        ],
        edges: b.requirements.edges,
        openQuestionRefs: b.requirements.openQuestionRefs,
        acceptanceCases: [
          ...b.requirements.acceptanceCases
              .where((c) => c.requirementRef != monitorRequirementId),
          ...cases
        ]).toJson();
    return BlueprintDocument.fromJson(json);
  }

  static Never _conflict() =>
      throw const ProjectGenerationException('监控同 ID 设计或既有契约冲突，不能覆盖。');
}
