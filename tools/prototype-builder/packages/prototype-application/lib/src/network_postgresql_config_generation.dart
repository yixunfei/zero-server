import 'network_postgresql_data_generation.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart';
import 'config_csv_generation.dart';
import 'generation_contract_comparison.dart';
import 'project_generation.dart';

/// 显式组合；不把两个独立需求隐式提升为新契约。
const networkPostgresqlConfigProfileId = 'network.handler-postgresql-config-v1';
const networkPostgresqlConfigRequirementId =
    'network.handler-postgresql-config';
const networkPostgresqlConfigOwner = BlueprintObject(
    id: 'role.network-handler-postgresql-config',
    kind: 'role',
    name: '持久数据业务与启动配置',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'persistent-postgresql'});
final networkPostgresqlConfigContract = Map<String, Object>.unmodifiable({
  ...networkPostgresqlDataContract,
  'inputs': const ['JsonDocumentRequest', 'CsvConfigPackage'],
  'outputs': const ['JsonDocumentResult', 'ImmutableGameConfig'],
  'executionDomainRef': 'managed.network-postgresql-config-root',
  'config': configCsvContract,
  'snapshot': 'immutable-process-lifetime-no-reload',
  'startup': 'validate-all-load-config-then-data-probe-factory-listen',
  'failurePolicy': Map<String, String>.unmodifiable({
    ...networkPostgresqlDataFailurePolicy,
    'normal': 'config-snapshot-and-persistent-crud',
    'restart': 'reload-config-preserve-data-new-listeners',
    'failure': 'rollback-resources-not-committed-data'
  })
});
const networkPostgresqlConfigBinding = ProviderBinding(
    contractRef: 'contract.network.handler-postgresql-config',
    providerId: 'repository.zero-network-handler-postgresql-config',
    moduleId: 'zero-data-postgresql',
    artifactRef: 'repository.working-tree',
    templateRef: networkPostgresqlConfigProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/NetworkPostgresqlConfigMain.java'
    ]);

bool usesNetworkPostgresqlConfig(BlueprintDocument b) =>
    b.requirements.nodes.any((n) =>
        n.id == networkPostgresqlConfigRequirementId ||
        n.attributes['runtimeProfile'] == networkPostgresqlConfigProfileId);

BlueprintDocument _canonical(
    BlueprintDocument b, List<String> transports, ConfigCsvSchema config) {
  final cases = [
    for (final kind in [
      'positive',
      'invalid',
      'restart',
      'timeout',
      'duplicate',
      'recovery',
      'unknownResult',
      'cleanup'
    ])
      AcceptanceCase(
          id: '$networkPostgresqlConfigRequirementId.$kind',
          requirementRef: networkPostgresqlConfigRequirementId,
          title: '业务接入与配置 $kind',
          kind: kind,
          steps: ['完整加载配置后执行业务请求'],
          assertions: ['错误可观测且资源关闭'])
  ];
  final json = b.toJson();
  json['architecture'] = ArchitectureBlueprint(
      roles: [networkPostgresqlConfigOwner],
      configSets: config.tables.map((t) => t.toObject()).toList(),
      components: [
        BlueprintObject(
            id: networkPostgresqlConfigRequirementId,
            kind: 'composition',
            name: '持久数据业务配置',
            scope: ScopeKind.project,
            refs: [
              networkPostgresqlConfigOwner.id
            ],
            attributes: {
              'profile': networkPostgresqlConfigProfileId,
              'snapshot': 'immutable-startup'
            })
      ]).toJson();
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: networkPostgresqlConfigRequirementId,
                description: 'TCP/WebSocket持久数据业务与CSV启动配置',
                decision: DecisionState.confirmed,
                ownerRef: networkPostgresqlConfigOwner.id,
                acceptanceRefs: cases.map((e) => e.id).toList(),
                attributes: {
                  'runtimeProfile': networkPostgresqlConfigProfileId,
                  'transports': transports,
                  'configSetRefs': config.tables.map((t) => t.id).toList()
                    ..sort(),
                  'contract': networkPostgresqlConfigContract,
                  'componentRefs': [networkPostgresqlConfigRequirementId]
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 检查整个蓝图，避免丢失未知设计和来源。
class NetworkPostgresqlConfigPlan {
  final List<String> transports;
  final ConfigCsvSchema? config;
  final List<String> blockers;
  const NetworkPostgresqlConfigPlan(
      this.transports, this.config, this.blockers);
  factory NetworkPostgresqlConfigPlan.resolve(BlueprintDocument b) {
    ConfigCsvSchema? config;
    var transports = <String>[];
    final issues = <String>[];
    try {
      final raw = b.requirements.nodes.single.attributes['transports'];
      if (raw is! List ||
          raw.isEmpty ||
          raw.any((v) => v != 'tcp' && v != 'websocket') ||
          raw.toSet().length != raw.length) {
        throw const ProjectGenerationException(
            '业务配置仅支持非空且不重复的TCP/WebSocket选择。');
      }
      transports = raw.cast<String>();
      config = ConfigCsvSchema.fromObjects(b.architecture.configSets);
      final expected =
          const BlueprintCodec().normalize(_canonical(b, transports, config));
      final actual = const BlueprintCodec().normalize(b);
      if (b.requirements.nodes.length == 1 &&
          sameContractReferences(
              b.requirements.nodes.single.attributes['configSetRefs'],
              config.tables.map((t) => t.id))) {
        (((actual['requirements'] as Map)['nodes'] as List).single['attributes']
            as Map)['configSetRefs'] = config.tables.map((t) => t.id).toList()
          ..sort();
      }
      for (final key in ['bindings', 'artifacts']) {
        actual.remove(key);
        expected.remove(key);
      }
      if (!configCsvSame(actual, expected) ||
          b.schema != 'zero.prototype.blueprint' ||
          b.schemaVersion != '1.2.0' ||
          b.selections.isNotEmpty ||
          b.configuration.isNotEmpty ||
          b.contracts.isNotEmpty ||
          b.repositories.isNotEmpty ||
          !GenerationDefaultScheme.hasOnlyDefaultExtension(b) ||
          b.openQuestions.isNotEmpty ||
          b.bindings.length > 1 ||
          b.artifacts.length != b.bindings.length ||
          b.bindings.any((v) => !configCsvSame(
              v.toJson(), networkPostgresqlConfigBinding.toJson())) ||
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
        issues.add('持久数据业务配置必须完整匹配固定契约，禁止额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('持久数据业务配置需要唯一组件。');
    } on FormatException {
      issues.add('持久数据业务配置字段无效。');
    }
    return NetworkPostgresqlConfigPlan(
        List.unmodifiable(transports), config, List.unmodifiable(issues));
  }
}

/// 仅对空白或本组合未绑定设计生效。
class NetworkPostgresqlConfigRequirementUseCase {
  const NetworkPostgresqlConfigRequirementUseCase();
  BlueprintDocument apply(
      BlueprintDocument b, List<String> transports, ConfigCsvSchema config) {
    if (b.bindings.isNotEmpty ||
        b.artifacts.isNotEmpty ||
        (usesNetworkPostgresqlConfig(b)
            ? NetworkPostgresqlConfigPlan.resolve(b).blockers.isNotEmpty
            : b.architecture.allObjects.isNotEmpty ||
                b.architecture.diagnostics.isNotEmpty ||
                b.requirements.nodes.isNotEmpty ||
                b.requirements.acceptanceCases.isNotEmpty ||
                b.requirements.edges.isNotEmpty ||
                b.requirements.openQuestionRefs.isNotEmpty)) {
      throw const ProjectGenerationException('持久数据业务配置需要空白工程或自身规范设计，不能覆盖其他设计。');
    }
    final next = _canonical(b, transports, config);
    final issues = NetworkPostgresqlConfigPlan.resolve(next).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    return next;
  }
}
