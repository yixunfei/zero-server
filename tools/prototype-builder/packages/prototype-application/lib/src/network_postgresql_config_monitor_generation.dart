import 'dart:convert';
import 'monitor_generation.dart';
import 'monitor_schema.dart';
import 'network_postgresql_data_generation.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart';
import 'config_csv_generation.dart';
import 'generation_contract_comparison.dart';
import 'project_generation.dart';

/// 显式组合；不把两个独立需求隐式提升为新契约。
const networkPostgresqlConfigMonitorProfileId =
    'network.handler-postgresql-config-monitor-v1';
const networkPostgresqlConfigMonitorRequirementId =
    'network.handler-postgresql-config-monitor';
const networkPostgresqlConfigMonitorOwner = BlueprintObject(
    id: 'role.network-handler-postgresql-config-monitor',
    kind: 'role',
    name: '配置持久数据与监控',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'persistent-postgresql'});
final networkPostgresqlConfigMonitorContract =
    Map<String, Object>.unmodifiable({
  ...networkPostgresqlDataContract,
  'inputs': const ['JsonDocumentRequest', 'CsvConfigPackage', 'FixedJvmBeans'],
  'outputs': const [
    'JsonDocumentResult',
    'ImmutableGameConfig',
    'AuthenticatedPrometheus'
  ],
  'executionDomainRef': 'managed.network-postgresql-config-monitor-root',
  'configuration': const [
    'ZERO_POSTGRESQL_URL',
    'ZERO_POSTGRES_USER',
    'ZERO_POSTGRES_PASSWORD',
    'ZERO_POSTGRESQL_TABLE',
    'ZERO_MONITOR_BEARER_TOKEN'
  ],
  'monitorBudget': const {'sampler': 1, 'httpThreads': 2, 'httpQueue': 16},
  'config': configCsvContract,
  'monitor': monitorContract,
  'ready': 'fresh-jvm-sample-not-database-availability',
  'close': 'drain-business-close-pool-then-monitor-executors',
  'snapshot': 'immutable-process-lifetime-no-reload',
  'startup': 'validate-all-load-config-then-monitor-data-probe-factory-listen',
  'failurePolicy': Map<String, String>.unmodifiable({
    ...networkPostgresqlDataFailurePolicy,
    'normal': 'config-snapshot-persistent-crud-and-authenticated-jvm-monitor',
    'close': 'drain-business-close-pool-then-monitor-executors',
    'restart': 'reload-config-preserve-data-new-listeners',
    'failure': 'rollback-resources-not-committed-data'
  })
});
const networkPostgresqlConfigMonitorBinding = ProviderBinding(
    contractRef: 'contract.network.handler-postgresql-config-monitor',
    providerId: 'repository.zero-network-handler-postgresql-config-monitor',
    moduleId: 'zero-data-postgresql',
    artifactRef: 'repository.working-tree',
    templateRef: networkPostgresqlConfigMonitorProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/NetworkPostgresqlConfigMonitorMain.java'
    ]);

bool usesNetworkPostgresqlConfigMonitor(BlueprintDocument b) =>
    b.requirements.nodes.any((n) =>
        n.id == networkPostgresqlConfigMonitorRequirementId ||
        n.attributes['runtimeProfile'] ==
            networkPostgresqlConfigMonitorProfileId);

BlueprintDocument _canonical(BlueprintDocument b, List<String> transports,
    ConfigCsvSchema config, MonitorSchema monitor) {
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
          id: '$networkPostgresqlConfigMonitorRequirementId.$kind',
          requirementRef: networkPostgresqlConfigMonitorRequirementId,
          title: '业务接入与配置 $kind',
          kind: kind,
          steps: ['完整加载配置后执行业务请求'],
          assertions: ['错误可观测且资源关闭'])
  ];
  final json = b.toJson();
  json['architecture'] = ArchitectureBlueprint(
      roles: [networkPostgresqlConfigMonitorOwner],
      configSets: config.tables.map((t) => t.toObject()).toList(),
      components: [
        BlueprintObject(
            id: networkPostgresqlConfigMonitorRequirementId,
            kind: 'composition',
            name: '配置持久数据监控',
            scope: ScopeKind.project,
            refs: [
              networkPostgresqlConfigMonitorOwner.id
            ],
            attributes: {
              'profile': networkPostgresqlConfigMonitorProfileId,
              'snapshot': 'immutable-startup',
              'schema': monitor.toJson()
            })
      ]).toJson();
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: networkPostgresqlConfigMonitorRequirementId,
                description: 'TCP/WebSocket持久数据业务与CSV启动配置及认证JVM监控',
                decision: DecisionState.confirmed,
                ownerRef: networkPostgresqlConfigMonitorOwner.id,
                acceptanceRefs: cases.map((e) => e.id).toList(),
                attributes: {
                  'runtimeProfile': networkPostgresqlConfigMonitorProfileId,
                  'transports': transports,
                  'configSetRefs': config.tables.map((t) => t.id).toList()
                    ..sort(),
                  'contract': networkPostgresqlConfigMonitorContract,
                  'componentRefs': [networkPostgresqlConfigMonitorRequirementId]
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 检查整个蓝图，避免丢失未知设计和来源。
class NetworkPostgresqlConfigMonitorPlan {
  final List<String> transports;
  final ConfigCsvSchema? config;
  final MonitorSchema? monitor;
  final List<String> blockers;
  const NetworkPostgresqlConfigMonitorPlan(
      this.transports, this.config, this.monitor, this.blockers);
  factory NetworkPostgresqlConfigMonitorPlan.resolve(BlueprintDocument b) {
    ConfigCsvSchema? config;
    MonitorSchema? monitor;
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
      monitor = MonitorSchema.parse(
          jsonEncode(b.architecture.components.single.attributes['schema']));
      final expected = const BlueprintCodec()
          .normalize(_canonical(b, transports, config, monitor));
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
              v.toJson(), networkPostgresqlConfigMonitorBinding.toJson())) ||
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
        issues.add('配置持久数据监控必须完整匹配固定契约，禁止额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('配置持久数据监控需要唯一组件。');
    } on FormatException {
      issues.add('配置持久数据监控字段无效。');
    }
    return NetworkPostgresqlConfigMonitorPlan(List.unmodifiable(transports),
        config, monitor, List.unmodifiable(issues));
  }
}

/// 仅对空白或本组合未绑定设计生效。
class NetworkPostgresqlConfigMonitorRequirementUseCase {
  const NetworkPostgresqlConfigMonitorRequirementUseCase();
  BlueprintDocument apply(BlueprintDocument b, List<String> transports,
      ConfigCsvSchema config, MonitorSchema monitor) {
    if (b.bindings.isNotEmpty ||
        b.artifacts.isNotEmpty ||
        (usesNetworkPostgresqlConfigMonitor(b)
            ? NetworkPostgresqlConfigMonitorPlan.resolve(b).blockers.isNotEmpty
            : b.architecture.allObjects.isNotEmpty ||
                b.architecture.diagnostics.isNotEmpty ||
                b.requirements.nodes.isNotEmpty ||
                b.requirements.acceptanceCases.isNotEmpty ||
                b.requirements.edges.isNotEmpty ||
                b.requirements.openQuestionRefs.isNotEmpty)) {
      throw const ProjectGenerationException('配置持久数据监控需要空白工程或自身规范设计，不能覆盖其他设计。');
    }
    final next = _canonical(b, transports, config, monitor);
    final issues = NetworkPostgresqlConfigMonitorPlan.resolve(next).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    return next;
  }
}
