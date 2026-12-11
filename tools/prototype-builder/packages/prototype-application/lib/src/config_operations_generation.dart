import 'dart:convert';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart';
import 'operations_schema.dart';
import 'project_generation.dart';
import 'generation_contract_comparison.dart';

/// 固定组合，旧配方不隐式升级。
const configOperationsProfileId = 'ops.config-local-v1';
const configOperationsRequirementId = 'ops.config-local';
const configOperationsContract = {
  'inputs': ['CsvConfigPackage', 'AuthenticatedGmOperation', 'FixedJvmBeans'],
  'outputs': [
    'ImmutableConfigView',
    'ConfigurationTasks',
    'MaintenanceStatus',
    'AuthenticatedPrometheus'
  ],
  'executionDomainRef': 'managed.config-ops-root',
  'resourceBudget': {
    'prepareTasks': 1,
    'candidates': 1,
    'taskRecords': 256,
    'candidateTtlSeconds': 600,
    'closeAwaitMillis': 14000
  },
  'failurePolicy': {
    'normal': 'approve-then-publish-prepared-collection',
    'failure': 'retain-current-view',
    'publication': 'maintenance-on-shared-commit-barrier',
    'restart': 'reload-disk-revision-one',
    'unknownResult': 'authenticated-query-before-retry',
    'close': 'seal-gm-config-monitor-gm-config-resources',
    'timeout': 'bounded-await-not-hard-io-deadline',
    'duplicate': 'exact-intent-idempotency',
    'overload': 'reject-no-queue',
    'drain': 'discard-late-completion',
    'recovery': 'explicit-prepare-approve-publish'
  }
};

bool usesConfigOperations(BlueprintDocument b) =>
    b.requirements.nodes.any((n) =>
        n.id == configOperationsRequirementId ||
        n.attributes['runtimeProfile'] == configOperationsProfileId);

/// 规范蓝图生成与校验共用，避免宽松反向解析漏掉额外设计。
class ConfigOperationsRequirementUseCase {
  const ConfigOperationsRequirementUseCase();
  BlueprintDocument apply(BlueprintDocument b, ConfigCsvSchema config,
      LocalOperationsSchema operations) {
    if (b.requirements.edges.isNotEmpty ||
        b.requirements.openQuestionRefs.isNotEmpty ||
        (!usesConfigOperations(b) &&
            b.requirements.acceptanceCases.isNotEmpty)) {
      throw const ProjectGenerationException('配置运维不能覆盖已有需求关系、开放问题或验收。');
    }
    if (usesConfigOperations(b)) {
      if (ConfigOperationsPlan.resolve(b).blockers.isNotEmpty ||
          b.bindings.isNotEmpty) {
        throw const ProjectGenerationException('配置运维既有契约或绑定冲突，不能覆盖。');
      }
    } else if (b.architecture.allObjects.isNotEmpty ||
        b.requirements.nodes.isNotEmpty ||
        b.bindings.isNotEmpty ||
        b.artifacts.isNotEmpty) {
      throw const ProjectGenerationException('配置运维需要独立空白工程，不能静默合并其他设计。');
    }
    final result = _canonical(b, config, operations);
    final issues = ConfigOperationsPlan.resolve(result).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    return result;
  }
}

BlueprintDocument _canonical(
    BlueprintDocument b, ConfigCsvSchema config, LocalOperationsSchema ops) {
  final cases = [
    for (final kind in [
      'positive',
      'invalid',
      'duplicate',
      'recovery',
      'unknownResult',
      'restart',
      'cleanup'
    ])
      AcceptanceCase(
          id: '$configOperationsRequirementId.$kind',
          requirementRef: configOperationsRequirementId,
          title: '配置运维 $kind',
          kind: kind,
          steps: ['配置完整准备、双人审批及维护中发布'],
          assertions: ['整套快照原子替换，失败保留旧视图'])
  ];
  final json = b.toJson();
  final architecture = b.architecture.toJson();
  architecture['roles'] = [
    const BlueprintObject(
        id: 'role.config-ops',
        kind: 'role',
        name: '配置运维组合',
        scope: ScopeKind.role,
        attributes: {'stateModel': 'single-owner-cas'}).toJson(),
    const BlueprintObject(
        id: 'role.config-live',
        kind: 'role',
        name: '配置集合',
        scope: ScopeKind.role,
        attributes: {'stateModel': 'immutable-view-cas'}).toJson()
  ];
  architecture['components'] = [
    BlueprintObject(
        id: 'ops.config-local.control',
        kind: 'gm-operation',
        name: '本机运维',
        scope: ScopeKind.project,
        refs: const [
          'role.config-ops',
          'role.config-live'
        ],
        attributes: {
          'profile': configOperationsProfileId,
          'schema': ops.toJson()
        }).toJson()
  ];
  architecture['configSets'] =
      config.tables.map((t) => t.toObject(live: true).toJson()).toList();
  json['architecture'] = architecture;
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: configOperationsRequirementId,
                description: '配置在线重载与本机运维组合',
                decision: DecisionState.confirmed,
                ownerRef: 'role.config-ops',
                acceptanceRefs: cases.map((c) => c.id).toList(),
                attributes: {
                  'runtimeProfile': configOperationsProfileId,
                  'contract': configOperationsContract,
                  'configSetRefs': config.tables.map((t) => t.id).toList()
                    ..sort(),
                  'componentRefs': ['ops.config-local.control']
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 严格校验完整规范对象、来源和绑定，不丢弃未知规则。
class ConfigOperationsPlan {
  final ConfigCsvSchema? config;
  final LocalOperationsSchema? operations;
  final List<String> blockers;
  const ConfigOperationsPlan(this.config, this.operations, this.blockers);
  factory ConfigOperationsPlan.resolve(BlueprintDocument b) {
    ConfigCsvSchema? config;
    LocalOperationsSchema? ops;
    final issues = <String>[];
    try {
      config =
          ConfigCsvSchema.fromObjects(b.architecture.configSets, live: true);
      ops = LocalOperationsSchema.parse(
          jsonEncode(b.architecture.components.single.attributes['schema']));
      final expected = _canonical(b, config, ops);
      if (b.schema != 'zero.prototype.blueprint' ||
          b.schemaVersion != '1.2.0' ||
          !_matchesCanonicalDesign(b, expected, config) ||
          b.architecture.allObjects.length != config.tables.length + 3 ||
          b.architecture.diagnostics.isNotEmpty ||
          b.selections.isNotEmpty ||
          b.configuration.isNotEmpty ||
          b.contracts.isNotEmpty ||
          b.repositories.isNotEmpty ||
          !GenerationDefaultScheme.hasOnlyDefaultExtension(b) ||
          b.openQuestions.isNotEmpty ||
          b.bindings.length > 1 ||
          b.artifacts.length != b.bindings.length ||
          b.bindings.any((p) =>
              !configCsvSame(p.toJson(), configOperationsBinding.toJson())) ||
          b.artifacts.any((a) =>
              a.id != 'repository.working-tree' ||
              a.kind != SourceKind.local ||
              a.relativeRoot != 'vendor' ||
              a.repositoryId != null ||
              a.url != null ||
              a.ref != null ||
              a.credentialRef != null ||
              a.license != 'MIT' ||
              a.version.isEmpty ||
              !RegExp(r'^[0-9a-f]{64}$').hasMatch(a.digest) ||
              !configCsvSame(a.metadata,
                  {'manifest': 'reports/repository-source.json'}))) {
        issues.add('配置运维蓝图必须完整匹配固定契约，不允许额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('配置运维需要唯一固定控制组件。');
    } on FormatException {
      issues.add('配置运维蓝图字段无效。');
    }
    return ConfigOperationsPlan(config, ops, List.unmodifiable(issues));
  }
}

/// 复用 codec 的对象集合规范，只对配置表引用另按唯一 ID 集合比较。
/// 不修改输入；操作步骤、断言、契约字段及其他列表继续严格匹配。
bool _matchesCanonicalDesign(BlueprintDocument blueprint,
    BlueprintDocument expected, ConfigCsvSchema config) {
  if (blueprint.requirements.nodes.length != 1 ||
      !sameContractReferences(
          blueprint.requirements.nodes.single.attributes['configSetRefs'],
          config.tables.map((table) => table.id))) {
    return false;
  }
  const codec = BlueprintCodec();
  final actual = codec.normalize(blueprint);
  final canonical = codec.normalize(expected);
  final requirements = actual['requirements'] as Map<String, dynamic>;
  final node = (requirements['nodes'] as List).single as Map<String, dynamic>;
  (node['attributes'] as Map<String, dynamic>)['configSetRefs'] =
      config.tables.map((table) => table.id).toList()..sort();
  return configCsvSame(actual['architecture'], canonical['architecture']) &&
      configCsvSame(requirements, canonical['requirements']);
}

const configOperationsBinding = ProviderBinding(
    contractRef: 'contract.ops.config-local',
    providerId: 'repository.zero-ops.config-local',
    moduleId: 'zero-gm-rest',
    artifactRef: 'repository.working-tree',
    templateRef: configOperationsProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/ops/ConfigOperationsMain.java',
      'src/test/java/group/zn/zero/prototype/config/ConfigLiveContractTest.java'
    ]);
