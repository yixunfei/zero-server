import 'dart:convert';
import 'generation_contract_comparison.dart';

import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';

import 'config_csv_schema.dart' show configCsvSame;
import 'gm_schema.dart';
import 'project_generation.dart';

/// 本机维护开关的独立生成 profile。
const gmMaintenanceProfileId = 'gm.maintenance-local-v1';

/// 稳定需求与组件标识。
const gmMaintenanceRequirementId = 'gm.maintenance-local';

/// 唯一状态 owner；维护状态只由生成的组合根管理。
const gmMaintenanceOwner = BlueprintObject(
  id: 'role.gm-local',
  kind: 'role',
  name: '本机 GM 运维',
  scope: ScopeKind.role,
  attributes: {'stateModel': 'single-owner-cas'},
);

/// 已确认的权限、审批、审计、线程和协议边界。
const gmMaintenanceContract = {
  'inputs': ['AuthenticatedGmOperation', 'MaintenanceRevision'],
  'outputs': ['MaintenanceStatus', 'TrafficDecision', 'SafeAuditPage'],
  'executionDomainRef': 'managed.gm-remote-io',
  'resourceBudget': {
    'httpBodyBytes': 65536,
    'httpQueue': 16,
    'connections': 32,
    'closeAwaitMillis': 3000,
    'nettyCloseAwaitMillis': 5000,
    'httpRequestMillis': 5000,
    'inFlight': 32,
    'approvalRecords': 4096,
    'auditRecords': 10000,
    'auditWriteMillis': 3000,
  },
  'failurePolicy': {
    'normal': 'compare-and-set-maintenance-revision',
    'timeout': 'unknown-no-blind-retry',
    'duplicate': 'idempotent-same-fingerprint-only',
    'failure': 'stable-error-no-state-change',
    'overload': 'bounded-reject-no-inline',
    'restart': 'off-revision-zero-no-recovery',
    'drain': 'reject-new-before-close',
    'close': 'managed-executor-bounded-await',
    'recovery': 'next-explicit-request',
    'unknownResult': 'fail-closed-query-required',
    'authorization': 'loopback-bearer-env-string-permission',
    'approval': 'one-time-full-request-bound-dual-review',
    'audit': 'append-only-local-file-safe-fields',
  },
};

/// 识别 GM 需求；显式冲突交由严格计划处理。
bool usesGmMaintenance(BlueprintDocument blueprint) =>
    blueprint.requirements.nodes.any((node) =>
        node.id == gmMaintenanceRequirementId ||
        node.attributes['runtimeProfile'] == gmMaintenanceProfileId);

/// 固定组件形状。
BlueprintObject gmMaintenanceComponent(GmMaintenanceSchema schema) =>
    BlueprintObject(
      id: gmMaintenanceRequirementId,
      kind: 'gm-operation',
      name: '本机维护开关',
      scope: ScopeKind.project,
      refs: [gmMaintenanceOwner.id],
      attributes: {
        'profile': gmMaintenanceProfileId,
        'schema': schema.toJson(),
      },
    );

/// 固定验收案例覆盖正常、输入、授权、重复、恢复和未知结果。
List<AcceptanceCase> gmMaintenanceAcceptance() => [
      for (final item in const [
        ('positive', '维护开关真实改变接入探针决策'),
        ('invalid', '严格 JSON、路由和预算拒绝'),
        ('authorization', 'Bearer、权限、回环和双人审批拒绝'),
        ('duplicate', '相同幂等键重放且不同指纹冲突'),
        ('recovery', '显式关闭后探针恢复接受'),
        ('unknownResult', '提交或审计不确定时禁止盲重试'),
        ('cleanup', '关闭拒绝新请求并可复用端口'),
      ])
        AcceptanceCase(
          id: '$gmMaintenanceRequirementId.${item.$1}',
          requirementRef: gmMaintenanceRequirementId,
          title: item.$2,
          kind: item.$1,
          steps: [item.$2],
          assertions: [item.$2],
        ),
    ];

/// 严格校验 GM profile，未知架构和组合对象一律阻断生成。
class GmMaintenancePlan {
  final GmMaintenanceSchema? schema;
  final List<String> blockers;

  const GmMaintenancePlan(this.schema, this.blockers);

  factory GmMaintenancePlan.resolve(BlueprintDocument blueprint) {
    final issues = <String>[];
    if (blueprint.schema != 'zero.prototype.blueprint' ||
        blueprint.schemaVersion != '1.2.0') {
      issues.add('GM 蓝图 schema/version 不受支持。');
    }
    GmMaintenanceSchema? schema;
    try {
      if (blueprint.architecture.components.length != 1) {
        throw const ProjectGenerationException('GM 需要唯一 component。');
      }
      schema = GmMaintenanceSchema.parse(jsonEncode(
          blueprint.architecture.components.single.attributes['schema']));
      if (!configCsvSame(blueprint.architecture.components.single.toJson(),
          gmMaintenanceComponent(schema).toJson())) {
        issues.add('GM component 包含未知属性、策略或引用。');
      }
    } on ProjectGenerationException catch (error) {
      issues.add(error.message);
    }
    final cases = gmMaintenanceAcceptance();
    if (blueprint.requirements.nodes.length != 1 ||
        !usesGmMaintenance(blueprint)) {
      issues.add('GM 需要唯一独立需求；玩家/资产及其他 profile 组合尚未实现。');
    } else {
      final node = blueprint.requirements.nodes.single;
      if (!configCsvSame(node.toJson(), _requirement(cases).toJson())) {
        issues.add('GM 需求、固定契约或验收引用被改写。');
      }
    }
    if (!sameIdentifiedContractObjects(
        blueprint.requirements.acceptanceCases
            .map((item) => item.toJson())
            .toList(),
        cases.map((item) => item.toJson()).toList())) {
      issues.add('GM 验收必须为固定七项，禁止未知、重复或跨需求引用。');
    }
    if (_unsupported(blueprint)) {
      issues.add('GM 不能忽略额外架构、选择、配置、来源或绑定。');
    }
    return GmMaintenancePlan(schema, List.unmodifiable(issues));
  }
}

bool _unsupported(BlueprintDocument blueprint) =>
    blueprint.architecture.allObjects.length != 2 ||
    blueprint.architecture.roles.length != 1 ||
    !configCsvSame(blueprint.architecture.roles.single.toJson(),
        gmMaintenanceOwner.toJson()) ||
    blueprint.architecture.diagnostics.isNotEmpty ||
    blueprint.selections.isNotEmpty ||
    blueprint.configuration.isNotEmpty ||
    blueprint.contracts.isNotEmpty ||
    blueprint.requirements.edges.isNotEmpty ||
    blueprint.requirements.openQuestionRefs.isNotEmpty ||
    blueprint.openQuestions.isNotEmpty ||
    !GenerationDefaultScheme.hasOnlyDefaultExtension(blueprint) ||
    blueprint.repositories.isNotEmpty ||
    blueprint.bindings.length > 1 ||
    blueprint.artifacts.length != blueprint.bindings.length ||
    blueprint.artifacts.any((artifact) =>
        artifact.id != 'repository.working-tree' ||
        artifact.kind != SourceKind.local ||
        artifact.relativeRoot != 'vendor' ||
        artifact.repositoryId != null ||
        artifact.url != null ||
        artifact.ref != null ||
        artifact.credentialRef != null ||
        artifact.license != 'MIT' ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(artifact.digest) ||
        artifact.version.isEmpty ||
        !configCsvSame(artifact.metadata,
            {'manifest': 'reports/repository-source.json'})) ||
    blueprint.bindings.any((binding) =>
        binding.verificationRefs.isNotEmpty ||
        binding.contractRef != 'contract.$gmMaintenanceRequirementId' ||
        binding.providerId != 'repository.zero-gm.maintenance-local' ||
        binding.moduleId != 'zero-gm-rest' ||
        binding.artifactRef != 'repository.working-tree' ||
        binding.templateRef != gmMaintenanceProfileId ||
        !configCsvSame(binding.generatedFiles, [
          'src/main/java/group/zn/zero/prototype/gm/GmMain.java',
          'src/test/java/group/zn/zero/prototype/gm/GmContractTest.java',
        ]));

RequirementNode _requirement(List<AcceptanceCase> cases) => RequirementNode(
      id: gmMaintenanceRequirementId,
      description: '本机维护开关与 GM 运维安全边界',
      decision: DecisionState.confirmed,
      ownerRef: gmMaintenanceOwner.id,
      acceptanceRefs: cases.map((item) => item.id).toList(),
      attributes: {
        'runtimeProfile': gmMaintenanceProfileId,
        'contract': gmMaintenanceContract,
        'componentRef': gmMaintenanceRequirementId,
      },
    );

/// 将固定 GM 需求加入蓝图；已有同 ID 设计必须精确匹配才允许重用。
class GmMaintenanceRequirementUseCase {
  const GmMaintenanceRequirementUseCase();

  /// 返回新蓝图，不覆盖用户的其他需求或设计；冲突时抛出生成异常。
  BlueprintDocument apply(
      BlueprintDocument blueprint, GmMaintenanceSchema schema) {
    final existing = blueprint.requirements.nodes
        .where((node) => node.id == gmMaintenanceRequirementId)
        .toList();
    final owned = blueprint.architecture.allObjects
        .where((object) =>
            object.id == gmMaintenanceOwner.id ||
            object.id == gmMaintenanceRequirementId)
        .toList();
    if ((existing.isEmpty && owned.isNotEmpty) ||
        existing.length > 1 ||
        blueprint.architecture.diagnostics.isNotEmpty) {
      _conflict();
    }
    if (existing.isNotEmpty) {
      final json = blueprint.toJson();
      json['architecture'] = ArchitectureBlueprint(
              roles: blueprint.architecture.roles
                  .where((object) => object.id == gmMaintenanceOwner.id)
                  .toList(),
              components: blueprint.architecture.components
                  .where((object) => object.id == gmMaintenanceRequirementId)
                  .toList())
          .toJson();
      json['requirements'] = RequirementGraph(
              nodes: existing,
              acceptanceCases: blueprint.requirements.acceptanceCases
                  .where((item) =>
                      item.requirementRef == gmMaintenanceRequirementId)
                  .toList())
          .toJson();
      for (final key in [
        'selections',
        'configuration',
        'contracts',
        'bindings',
        'artifacts',
        'repositories',
        'openQuestions',
      ]) {
        json.remove(key);
      }
      json.remove('extensions');
      if (GmMaintenancePlan.resolve(BlueprintDocument.fromJson(json))
              .blockers
              .isNotEmpty ||
          owned.length != 2) {
        _conflict();
      }
    }
    final cases = gmMaintenanceAcceptance();
    if (blueprint.requirements.acceptanceCases.any((item) =>
        cases.any((expected) => expected.id == item.id) &&
        item.requirementRef != gmMaintenanceRequirementId)) {
      _conflict();
    }
    final json = blueprint.toJson();
    final architecture = blueprint.architecture.toJson();
    architecture['roles'] = [
      ...blueprint.architecture.roles
          .where((object) => object.id != gmMaintenanceOwner.id)
          .map((object) => object.toJson()),
      gmMaintenanceOwner.toJson(),
    ];
    architecture['components'] = [
      ...blueprint.architecture.components
          .where((object) => object.id != gmMaintenanceRequirementId)
          .map((object) => object.toJson()),
      gmMaintenanceComponent(schema).toJson(),
    ];
    json['architecture'] = architecture;
    json['requirements'] = RequirementGraph(
      rawDescription: blueprint.requirements.rawDescription,
      nodes: [
        ...blueprint.requirements.nodes
            .where((node) => node.id != gmMaintenanceRequirementId),
        _requirement(cases),
      ],
      edges: blueprint.requirements.edges,
      openQuestionRefs: blueprint.requirements.openQuestionRefs,
      acceptanceCases: [
        ...blueprint.requirements.acceptanceCases
            .where((item) => item.requirementRef != gmMaintenanceRequirementId),
        ...cases,
      ],
    ).toJson();
    return BlueprintDocument.fromJson(json);
  }

  static Never _conflict() =>
      throw const ProjectGenerationException('GM 同 ID 设计或既有契约冲突，不能覆盖。');
}
