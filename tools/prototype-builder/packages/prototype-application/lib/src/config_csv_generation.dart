import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart';
import 'project_generation.dart';
import 'generation_contract_comparison.dart';

/// 首个配置 profile：启动构建并完整校验后开放只读集合。
const configCsvProfileId = 'config.csv-startup-v1';

/// 蓝图中的稳定需求 ID。
const configCsvRequirementId = 'config.csv-startup';

/// 独立工程的无状态配置读取职责。
const configCsvOwner = BlueprintObject(
    id: 'role.config-reader',
    kind: 'role',
    name: '游戏配置读取',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'stateless'});

/// 已确认的固定预算、发布与失败契约。
const configCsvContract = {
  'inputs': ['CsvConfigPackage'],
  'outputs': ['ImmutableGameConfig'],
  'executionDomainRef': 'managed.remote-io',
  'resourceBudget': {
    'tables': 16,
    'fields': 32,
    'rows': 10000,
    'bytes': 4194304,
    'cellBytes': 4096
  },
  'failurePolicy': {
    'normal': 'validate-all-before-exposure',
    'failure': 'exit-no-fallback',
    'publication': 'startup-snapshot',
    'change': 'restart-required',
    'retry': 'none',
    'references': 'same-package-scalar-pk',
    'cleanup': 'managed-io-close',
    'timeout': 'blocking-local-io-no-hard-timeout',
    'duplicate': 'reject-primary-key',
    'overload': 'reject-over-budget',
    'restart': 'reload-new-process',
    'drain': 'no-admission-after-startup',
    'close': 'managed-io-close',
    'recovery': 'fix-files-then-restart',
    'unknownResult': 'no-package-exposure'
  },
};

/// 是否显式选择 CSV profile；不改变蓝图。
bool usesConfigCsv(BlueprintDocument b) => b.requirements.nodes
    .any((n) => n.attributes['runtimeProfile'] == configCsvProfileId);

/// 唯一就绪规则：独立配置工程，不隐式接受其他架构/策略。
class ConfigCsvPlan {
  /// 解析成功的不可变 schema；失败时可为空。
  final ConfigCsvSchema? schema;

  /// 无序依赖的阻断原因，解析出口返回不可变列表。
  final List<String> blockers;
  const ConfigCsvPlan(this.schema, this.blockers);

  /// 检查已确认需求、配置、绑定和验收；无 IO 或蓝图修改。
  factory ConfigCsvPlan.resolve(BlueprintDocument b) {
    final issues = <String>[];
    ConfigCsvSchema? schema;
    try {
      schema = ConfigCsvSchema.fromObjects(b.architecture.configSets);
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    }
    if (b.requirements.nodes.length != 1 || !usesConfigCsv(b)) {
      return ConfigCsvPlan(schema, [...issues, '配置表需要唯一独立需求，不能静默合并其他业务。']);
    }
    final n = b.requirements.nodes.single;
    final tableRefs = b.architecture.configSets.map((t) => t.id).toList();
    if (n.id != configCsvRequirementId ||
        n.decision != DecisionState.confirmed ||
        n.ownerRef != configCsvOwner.id ||
        !sameContractReferences(n.attributes['configSetRefs'], tableRefs) ||
        !configCsvSame({
          ...n.attributes,
          'configSetRefs': tableRefs
        }, {
          'runtimeProfile': configCsvProfileId,
          'contract': configCsvContract,
          'configSetRefs': tableRefs
        }) ||
        n.stateRefs.isNotEmpty ||
        n.constraintRefs.isNotEmpty) {
      issues.add('配置需求必须确认启动快照、完整引用校验和固定预算；未知规则须先实现。');
    }
    if (_hasUnsupportedDesign(b, n.id, tableRefs.length)) {
      issues.add('配置 profile 不能忽略其他架构、配置或绑定；请使用独立空白工程。');
    }
    for (final kind in [
      'positive',
      'invalid',
      'duplicate',
      'reference',
      'restart',
      'cleanup'
    ]) {
      if (!b.requirements.acceptanceCases.any((c) =>
          c.kind == kind &&
          c.requirementRef == n.id &&
          n.acceptanceRefs.contains(c.id) &&
          c.steps.isNotEmpty &&
          c.assertions.isNotEmpty)) {
        issues.add('配置缺少 $kind 验收。');
      }
    }
    return ConfigCsvPlan(schema, List.unmodifiable(issues));
  }
}

/// 完整匹配独立 profile 的架构和绑定，未知内容不能被静默忽略。
bool _hasUnsupportedDesign(
        BlueprintDocument b, String requirementId, int tableCount) =>
    b.architecture.allObjects.length != tableCount + 1 ||
    !configCsvSame(
        b.architecture.roles.firstOrNull?.toJson(), configCsvOwner.toJson()) ||
    b.architecture.diagnostics.isNotEmpty ||
    b.selections.isNotEmpty ||
    b.configuration.isNotEmpty ||
    b.contracts.isNotEmpty ||
    b.requirements.edges.isNotEmpty ||
    b.openQuestions.isNotEmpty ||
    b.requirements.openQuestionRefs.isNotEmpty ||
    !GenerationDefaultScheme.hasOnlyDefaultExtension(b) ||
    b.repositories.isNotEmpty ||
    b.bindings.length > 1 ||
    b.artifacts.length != b.bindings.length ||
    b.artifacts.any((a) =>
        a.id != 'repository.working-tree' ||
        a.kind != SourceKind.local ||
        a.relativeRoot != 'vendor' ||
        !configCsvSame(
            a.metadata, {'manifest': 'reports/repository-source.json'})) ||
    b.bindings.any((p) =>
        p.contractRef != 'contract.$requirementId' ||
        p.providerId != 'repository.zero-hot-update.csv-startup' ||
        p.moduleId != 'zero-hot-update' ||
        p.artifactRef != 'repository.working-tree' ||
        p.templateRef != configCsvProfileId);

/// 写入显式 schema 与需求；仅更新本 profile 已拥有的表，不覆盖其他设计。
class ConfigCsvRequirementUseCase {
  const ConfigCsvRequirementUseCase();

  /// 返回新增需求后的蓝图；不变更原对象，冲突时抛出生成异常。
  BlueprintDocument apply(BlueprintDocument b, ConfigCsvSchema schema) {
    const id = configCsvRequirementId;
    final current = b.requirements.nodes.where((n) => n.id == id);
    if (current
            .any((n) => n.attributes['runtimeProfile'] != configCsvProfileId) ||
        b.architecture.diagnostics.isNotEmpty) {
      throw const ProjectGenerationException('已有同名需求或架构冲突，不能覆盖。');
    }
    final owners =
        b.architecture.allObjects.where((o) => o.id == configCsvOwner.id);
    if (owners.isNotEmpty &&
        (owners.length != 1 ||
            !configCsvSame(owners.single.toJson(), configCsvOwner.toJson()))) {
      throw const ProjectGenerationException('已有同名配置 owner，不能覆盖。');
    }
    final owned = current.isEmpty
        ? <String>{}
        : ((current.single.attributes['configSetRefs'] as List?) ?? [])
            .whereType<String>()
            .toSet();
    if (schema.tables.any((t) => b.architecture.configSets
        .any((o) => o.id == t.id && !owned.contains(o.id)))) {
      throw const ProjectGenerationException('配置表 ID 已被其他设计占用，不能覆盖。');
    }
    final cases = _configAcceptanceCases();
    final json = b.toJson();
    final architecture = b.architecture.toJson();
    architecture['roles'] = [
      ...b.architecture.roles.map((o) => o.toJson()),
      if (owners.isEmpty) configCsvOwner.toJson()
    ];
    architecture['configSets'] = [
      ...b.architecture.configSets
          .where((o) => !owned.contains(o.id))
          .map((o) => o.toJson()),
      ...schema.tables.map((t) => t.toObject().toJson())
    ];
    json['architecture'] = architecture;
    json['requirements'] = RequirementGraph(
        rawDescription: b.requirements.rawDescription,
        nodes: [
          ...b.requirements.nodes.where((n) => n.id != id),
          RequirementNode(
              id: id,
              description: 'CSV 游戏配置启动校验与强类型不可变读取',
              decision: DecisionState.confirmed,
              ownerRef: configCsvOwner.id,
              acceptanceRefs: cases.map((c) => c.id).toList(),
              attributes: {
                'runtimeProfile': configCsvProfileId,
                'contract': configCsvContract,
                // 表引用是集合；字段与步骤列表保留声明顺序。
                'configSetRefs': schema.tables.map((t) => t.id).toList()..sort()
              })
        ],
        edges: b.requirements.edges,
        openQuestionRefs: b.requirements.openQuestionRefs,
        acceptanceCases: [
          ...b.requirements.acceptanceCases
              .where((c) => c.requirementRef != id),
          ...cases
        ]).toJson();
    return BlueprintDocument.fromJson(json);
  }
}

/// 显式验收清单与需求一同持久化；返回新列表，不改变蓝图。
List<AcceptanceCase> _configAcceptanceCases() {
  const id = configCsvRequirementId;
  return [
    for (final item in const [
      ('positive', '全部表校验成功后按主键读取不可变配置'),
      ('invalid', '严格 CSV、类型和预算失败退出'),
      ('duplicate', '重复主键拒绝'),
      ('reference', '同包引用完整性及环引用校验'),
      ('restart', '修改文件后重启生效、当前快照不变'),
      ('cleanup', '启动失败和正常停止关闭受管 IO'),
    ])
      AcceptanceCase(
          id: '$id.${item.$1}',
          requirementRef: id,
          title: item.$2,
          kind: item.$1,
          steps: [item.$2],
          assertions: [item.$2])
  ];
}
