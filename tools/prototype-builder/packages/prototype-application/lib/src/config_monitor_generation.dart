import 'dart:convert';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_generation.dart';
import 'config_csv_schema.dart';
import 'monitor_generation.dart';
import 'monitor_schema.dart';
import 'project_generation.dart';
import 'generation_contract_comparison.dart';

/// 显式的启动配置与本机监控组合；不升级旧混合设计。
const configMonitorProfileId = 'config.csv-monitor-local-v1';
const configMonitorRequirementId = 'config.csv-monitor-local';
const configMonitorOwner = BlueprintObject(
    id: 'role.config-monitor',
    kind: 'role',
    name: '启动配置与本机监控',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'immutable-startup-single-owner'});
const configMonitorContract = {
  'inputs': ['CsvConfigPackage', 'FixedJvmBeans'],
  'outputs': ['ImmutableGameConfig', 'AuthenticatedPrometheus'],
  'executionDomainRef': 'managed.config-monitor-root',
  'resourceBudget': {
    'config': 1,
    'sampler': 1,
    'httpThreads': 2,
    'httpQueue': 16
  },
  'failurePolicy': {
    'normal': 'load-csv-before-monitor',
    'timeout': 'bounded-close-not-hard-io-deadline',
    'duplicate': 'reject-primary-key',
    'failure': 'rollback-no-listener',
    'overload': 'reject-over-budget',
    'restart': 'reload-config-reset-samples',
    'drain': 'permanent-not-ready',
    'close': 'monitor-then-executors',
    'recovery': 'fix-config-restart-or-next-sample',
    'unknownResult': 'fail-closed',
  },
  'config': configCsvContract,
  'monitor': monitorContract,
  'startup': 'validate-options-load-csv-then-monitor',
  'ready': 'loaded-config-and-fresh-jvm-sample',
  'close': 'monitor-then-executors',
  'failure': 'rollback-no-listener',
};
const configMonitorBinding = ProviderBinding(
    contractRef: 'contract.config.csv-monitor-local',
    providerId: 'repository.zero-config-monitor.local',
    moduleId: 'zero-hot-update',
    artifactRef: 'repository.working-tree',
    templateRef: configMonitorProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/config/ConfigMonitorMain.java'
    ]);

bool usesConfigMonitor(BlueprintDocument b) => b.requirements.nodes.any((n) =>
    n.id == configMonitorRequirementId ||
    n.attributes['runtimeProfile'] == configMonitorProfileId);

BlueprintDocument _canonical(
    BlueprintDocument b, ConfigCsvSchema config, MonitorSchema monitor) {
  final cases = [
    for (final kind in [
      'positive',
      'invalid',
      'authorization',
      'restart',
      'cleanup'
    ])
      AcceptanceCase(
          id: '$configMonitorRequirementId.$kind',
          requirementRef: configMonitorRequirementId,
          title: '启动配置与监控 $kind',
          kind: kind,
          steps: ['完整加载CSV后启动认证监控'],
          assertions: ['失败回滚，配置不可变，关闭资源'])
  ];
  final json = b.toJson();
  json['architecture'] = ArchitectureBlueprint(
      roles: [configMonitorOwner],
      configSets: config.tables.map((t) => t.toObject()).toList(),
      components: [
        BlueprintObject(
            id: configMonitorRequirementId,
            kind: 'observability',
            name: '启动配置与监控',
            scope: ScopeKind.project,
            refs: [
              configMonitorOwner.id
            ],
            attributes: {
              'profile': configMonitorProfileId,
              'schema': monitor.toJson()
            })
      ]).toJson();
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: configMonitorRequirementId,
                description: 'CSV启动配置与JVM监控，无GM',
                decision: DecisionState.confirmed,
                ownerRef: configMonitorOwner.id,
                acceptanceRefs: cases.map((c) => c.id).toList(),
                attributes: {
                  'runtimeProfile': configMonitorProfileId,
                  'contract': configMonitorContract,
                  'configSetRefs': config.tables.map((t) => t.id).toList()
                    ..sort(),
                  'componentRefs': [configMonitorRequirementId]
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 只接受完整规范设计；未知字段、额外能力及旧绑定均在写盘前拒绝。
class ConfigMonitorPlan {
  final ConfigCsvSchema? config;
  final MonitorSchema? monitor;
  final List<String> blockers;
  const ConfigMonitorPlan(this.config, this.monitor, this.blockers);
  factory ConfigMonitorPlan.resolve(BlueprintDocument b) {
    ConfigCsvSchema? config;
    MonitorSchema? monitor;
    final issues = <String>[];
    try {
      config = ConfigCsvSchema.fromObjects(b.architecture.configSets);
      monitor = MonitorSchema.parse(
          jsonEncode(b.architecture.components.single.attributes['schema']));
      final expected =
          const BlueprintCodec().normalize(_canonical(b, config, monitor));
      final actual = const BlueprintCodec().normalize(b);
      if (b.requirements.nodes.length == 1 &&
          sameContractReferences(
              b.requirements.nodes.single.attributes['configSetRefs'],
              config.tables.map((t) => t.id))) {
        (((actual['requirements'] as Map)['nodes'] as List).single['attributes']
            as Map)['configSetRefs'] = config.tables.map((t) => t.id).toList()
          ..sort();
      }
      // 仅来源与绑定允许采用规范的已生成快照；其余设计完整比较。
      for (final key in ['bindings', 'artifacts']) {
        actual.remove(key);
        expected.remove(key);
      }
      if (!configCsvSame(actual, expected) ||
          b.schemaVersion != '1.2.0' ||
          b.schema != 'zero.prototype.blueprint' ||
          b.selections.isNotEmpty ||
          b.configuration.isNotEmpty ||
          b.contracts.isNotEmpty ||
          b.repositories.isNotEmpty ||
          !GenerationDefaultScheme.hasOnlyDefaultExtension(b) ||
          b.openQuestions.isNotEmpty ||
          b.bindings.length > 1 ||
          b.artifacts.length != b.bindings.length ||
          b.bindings.any((v) =>
              !configCsvSame(v.toJson(), configMonitorBinding.toJson())) ||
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
        issues.add('启动配置监控必须完整匹配固定契约，禁止额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('启动配置监控需要唯一组件。');
    } on FormatException {
      issues.add('启动配置监控字段无效。');
    }
    return ConfigMonitorPlan(config, monitor, List.unmodifiable(issues));
  }
}

/// 仅新空白工程或同一未绑定规范设计可应用；旧独立混合蓝图不会隐式转换。
class ConfigMonitorRequirementUseCase {
  const ConfigMonitorRequirementUseCase();
  BlueprintDocument apply(
      BlueprintDocument b, ConfigCsvSchema config, MonitorSchema monitor) {
    if (b.bindings.isNotEmpty ||
        b.artifacts.isNotEmpty ||
        (usesConfigMonitor(b)
            ? ConfigMonitorPlan.resolve(b).blockers.isNotEmpty
            : b.architecture.allObjects.isNotEmpty ||
                b.architecture.diagnostics.isNotEmpty ||
                b.requirements.nodes.isNotEmpty ||
                b.requirements.acceptanceCases.isNotEmpty ||
                b.requirements.edges.isNotEmpty ||
                b.requirements.openQuestionRefs.isNotEmpty)) {
      throw const ProjectGenerationException(
          '启动配置监控需要空白工程或自身规范设计；请显式切换，不能覆盖旧设计或绑定。');
    }
    final next = _canonical(b, config, monitor);
    final issues = ConfigMonitorPlan.resolve(next).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    return next;
  }
}

/// 用户显式切换三个受支持形状；先验证旧设计，拒绝丢失未知设计或冲突绑定。
BlueprintDocument switchConfigMonitor(BlueprintDocument b, String profile,
    ConfigCsvSchema config, MonitorSchema monitor) {
  final valid = usesConfigMonitor(b)
      ? ConfigMonitorPlan.resolve(b).blockers.isEmpty
      : usesMonitor(b)
          ? MonitorPlan.resolve(b).blockers.isEmpty
          : usesConfigCsv(b)
              ? ConfigCsvPlan.resolve(b).blockers.isEmpty
              : b.architecture.diagnostics.isEmpty &&
                  b.requirements.edges.isEmpty &&
                  b.requirements.openQuestionRefs.isEmpty &&
                  b.architecture.allObjects.isEmpty &&
                  b.requirements.nodes.isEmpty &&
                  b.requirements.acceptanceCases.isEmpty &&
                  b.bindings.isEmpty &&
                  b.artifacts.isEmpty;
  if (!valid)
    throw const ProjectGenerationException('切换前设计有冲突或其他能力，请先处理；不会转换旧混合蓝图。');
  final json = b.toJson();
  for (final key in ['architecture', 'requirements', 'bindings', 'artifacts']) {
    json.remove(key);
  }
  final empty = BlueprintDocument.fromJson(json);
  return switch (profile) {
    configMonitorProfileId =>
      const ConfigMonitorRequirementUseCase().apply(empty, config, monitor),
    configCsvProfileId =>
      const ConfigCsvRequirementUseCase().apply(empty, config),
    monitorProfileId => const MonitorRequirementUseCase().apply(empty, monitor),
    _ => throw const ProjectGenerationException('未知配置监控切换目标。'),
  };
}
