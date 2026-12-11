import 'dart:convert';
import 'generation_contract_comparison.dart';
import 'gm_generation.dart';
import 'monitor_generation.dart';
import 'operations_schema.dart';
import 'config_csv_schema.dart' show configCsvSame;
import 'project_generation.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';

const localOperationsProfileId = 'ops.local-v1';
const localOperationsRequirementId = 'ops.local';

const localOperationsOwner = BlueprintObject(
  id: 'role.ops-local',
  kind: 'role',
  name: '本机运维组合',
  scope: ScopeKind.role,
  attributes: {'stateModel': 'single-owner-cas'},
);

const localOperationsContract = {
  'inputs': ['AuthenticatedGmOperation', 'FixedJvmBeans'],
  'outputs': [
    'MaintenanceStatus',
    'TrafficDecision',
    'ImmutableMonitorSnapshot',
    'AuthenticatedPrometheus'
  ],
  'executionDomainRef': 'managed.ops-local-root',
  'resourceBudget': {
    'gmNettyConnections': 32,
    'monitorConnections': 32,
    'closeAwaitMillis': 11000
  },
  'failurePolicy': {
    'normal': 'one-composition-root-two-loopback-listeners',
    'timeout': 'component-specific-bounded-await',
    'duplicate': 'reject-repeated-fields-and-credential-reuse',
    'failure': 'rollback-all-acquired-resources',
    'overload': 'component-bounded-reject',
    'restart': 'maintenance-off-revision-zero',
    'drain': 'close-gm-admission-before-network',
    'recovery': 'next-sample-or-explicit-gm-operation',
    'unknownResult': 'query-before-retry',
    'startup': 'rollback-all-acquired-resources',
    'close': 'gm-admission-monitor-gm-resources',
    'credentials': 'three-distinct-env-bearers'
  },
};

bool usesLocalOperations(BlueprintDocument b) => b.requirements.nodes.any((n) =>
    n.id == localOperationsRequirementId ||
    n.attributes['runtimeProfile'] == localOperationsProfileId);

BlueprintObject localOperationsGmComponent(LocalOperationsSchema s) =>
    BlueprintObject(
        id: 'ops.local.gm',
        kind: 'gm-operation',
        name: '组合维护开关',
        scope: ScopeKind.project,
        refs: [
          localOperationsOwner.id
        ],
        attributes: {
          'profile': gmMaintenanceProfileId,
          'schema': s.toJson()['gm']
        });

BlueprintObject localOperationsMonitorComponent(LocalOperationsSchema s) =>
    BlueprintObject(
        id: 'ops.local.monitor',
        kind: 'observability',
        name: '组合 JVM 监控',
        scope: ScopeKind.project,
        refs: [
          localOperationsOwner.id
        ],
        attributes: {
          'profile': monitorProfileId,
          'schema': s.toJson()['monitor']
        });

List<AcceptanceCase> localOperationsAcceptance() => [
      for (final item in const [
        ('positive', '同一 JVM 的维护探针与监控端点'),
        ('invalid', '组合配置与凭据错误拒绝'),
        ('duplicate', '跨端口凭据和固定端口冲突拒绝'),
        ('recovery', '维护关闭后探针恢复且监控继续采样'),
        ('unknownResult', '任一启动失败完整回滚并非零退出'),
      ])
        AcceptanceCase(
            id: '$localOperationsRequirementId.${item.$1}',
            requirementRef: localOperationsRequirementId,
            title: item.$2,
            kind: item.$1,
            steps: [item.$2],
            assertions: [item.$2])
    ];

class LocalOperationsPlan {
  final LocalOperationsSchema? schema;
  final List<String> blockers;
  const LocalOperationsPlan(this.schema, this.blockers);

  factory LocalOperationsPlan.resolve(BlueprintDocument b) {
    final issues = <String>[];
    if (b.schema != 'zero.prototype.blueprint' || b.schemaVersion != '1.2.0')
      issues.add('本机运维蓝图 schema/version 不受支持。');
    LocalOperationsSchema? schema;
    try {
      if (b.architecture.components.length != 2)
        throw const ProjectGenerationException('本机运维需要两个固定 component。');
      final gm =
          b.architecture.components.singleWhere((c) => c.id == 'ops.local.gm');
      final monitor = b.architecture.components
          .singleWhere((c) => c.id == 'ops.local.monitor');
      schema = LocalOperationsSchema.parse(jsonEncode({
        'gm': gm.attributes['schema'],
        'monitor': monitor.attributes['schema']
      }));
      if (!configCsvSame(
              gm.toJson(), localOperationsGmComponent(schema).toJson()) ||
          !configCsvSame(monitor.toJson(),
              localOperationsMonitorComponent(schema).toJson())) {
        issues.add('本机运维 component 包含未知属性、策略或引用。');
      }
    } on StateError catch (_) {
      issues.add('本机运维需要 ops.local.gm 与 ops.local.monitor 两个 component。');
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    }
    final cases = localOperationsAcceptance();
    if (b.requirements.nodes.length != 1 || !usesLocalOperations(b)) {
      issues.add('本机运维需要唯一 ops.local 需求。');
    } else if (!configCsvSame(
        b.requirements.nodes.single.toJson(), _requirement(cases).toJson())) {
      issues.add('本机运维需求、契约或验收引用被改写。');
    }
    if (!sameIdentifiedContractObjects(
        b.requirements.acceptanceCases.map((c) => c.toJson()),
        cases.map((c) => c.toJson()))) {
      issues.add('本机运维验收必须为固定五项。');
    }
    if (_unsupported(b)) issues.add('本机运维不能忽略额外架构、选择、配置、来源或绑定。');
    return LocalOperationsPlan(schema, List.unmodifiable(issues));
  }
}

bool _unsupported(BlueprintDocument b) =>
    b.architecture.allObjects.length != 3 ||
    b.architecture.roles.length != 1 ||
    !configCsvSame(
        b.architecture.roles.single.toJson(), localOperationsOwner.toJson()) ||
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
        p.contractRef != 'contract.ops.local' ||
        p.providerId != 'repository.zero-ops.local' ||
        p.moduleId != 'zero-gm-rest' ||
        p.artifactRef != 'repository.working-tree' ||
        p.templateRef != localOperationsProfileId ||
        !configCsvSame(p.generatedFiles, [
          'src/main/java/group/zn/zero/prototype/ops/LocalOperationsMain.java',
          'src/test/java/group/zn/zero/prototype/ops/LocalOperationsContractTest.java'
        ]));

RequirementNode _requirement(List<AcceptanceCase> cases) => RequirementNode(
        id: localOperationsRequirementId,
        description: '同一 JVM 的本机维护开关与 JVM 监控',
        decision: DecisionState.confirmed,
        ownerRef: localOperationsOwner.id,
        acceptanceRefs: cases.map((c) => c.id).toList(),
        attributes: {
          'runtimeProfile': localOperationsProfileId,
          'contract': localOperationsContract,
          'componentRefs': ['ops.local.gm', 'ops.local.monitor']
        });

class LocalOperationsRequirementUseCase {
  const LocalOperationsRequirementUseCase();
  BlueprintDocument apply(BlueprintDocument b, LocalOperationsSchema schema) {
    final existing = usesLocalOperations(b);
    if (existing && LocalOperationsPlan.resolve(b).blockers.isNotEmpty) {
      throw const ProjectGenerationException('本机运维同 ID 设计或既有契约冲突，不能覆盖。');
    }
    if (!existing &&
        (b.requirements.nodes
                .any((n) => n.id == localOperationsRequirementId) ||
            b.architecture.allObjects.any((o) => const {
                  'role.ops-local',
                  'ops.local.gm',
                  'ops.local.monitor'
                }.contains(o.id)))) {
      throw const ProjectGenerationException('本机运维同 ID 设计或既有契约冲突，不能覆盖。');
    }
    final cases = localOperationsAcceptance();
    final json = b.toJson();
    final architecture = b.architecture.toJson();
    architecture['roles'] = [
      ...b.architecture.roles
          .where((o) => o.id != localOperationsOwner.id)
          .map((o) => o.toJson()),
      localOperationsOwner.toJson()
    ];
    architecture['components'] = [
      ...b.architecture.components
          .where((o) => o.id != 'ops.local.gm' && o.id != 'ops.local.monitor')
          .map((o) => o.toJson()),
      localOperationsGmComponent(schema).toJson(),
      localOperationsMonitorComponent(schema).toJson()
    ];
    json['architecture'] = architecture;
    json['requirements'] = RequirementGraph(
        rawDescription: b.requirements.rawDescription,
        nodes: [
          ...b.requirements.nodes
              .where((n) => n.id != localOperationsRequirementId),
          _requirement(cases)
        ],
        edges: b.requirements.edges,
        openQuestionRefs: b.requirements.openQuestionRefs,
        acceptanceCases: [
          ...b.requirements.acceptanceCases
              .where((c) => c.requirementRef != localOperationsRequirementId),
          ...cases
        ]).toJson();
    return BlueprintDocument.fromJson(json);
  }
}
