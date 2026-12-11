import 'network_postgresql_data_generation.dart';
import 'dart:convert';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart' show configCsvSame;
import 'monitor_generation.dart';
import 'monitor_schema.dart';
import 'project_generation.dart';

/// 显式组合；不把两个独立需求隐式提升为新契约。
const networkPostgresqlMonitorProfileId =
    'network.handler-postgresql-monitor-v1';
const networkPostgresqlMonitorRequirementId =
    'network.handler-postgresql-monitor';
const networkPostgresqlMonitorOwner = BlueprintObject(
    id: 'role.network-handler-postgresql-monitor',
    kind: 'role',
    name: '持久文档业务与监控',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'persistent-postgresql'});
final networkPostgresqlMonitorContract = Map<String, Object>.unmodifiable({
  ...networkPostgresqlDataContract,
  'inputs': const ['JsonDocumentRequest', 'FixedJvmBeans'],
  'outputs': const ['JsonDocumentResult', 'AuthenticatedPrometheus'],
  'executionDomainRef': 'managed.network-postgresql-monitor-root',
  'monitor': monitorContract,
  'configuration': const [
    'ZERO_POSTGRESQL_URL',
    'ZERO_POSTGRES_USER',
    'ZERO_POSTGRES_PASSWORD',
    'ZERO_POSTGRESQL_TABLE',
    'ZERO_MONITOR_BEARER_TOKEN'
  ],
  'monitorBudget': const {'sampler': 1, 'httpThreads': 2, 'httpQueue': 16},
  'ready': 'fresh-jvm-sample-only-not-database-health',
  'startup': 'validate-all-monitor-then-data-probe-service-and-business-listen',
  'failurePolicy': Map<String, String>.unmodifiable({
    ...networkPostgresqlDataFailurePolicy,
    'close': 'data-business-drain-pool-then-monitor-executors',
    'failure': 'reverse-resource-rollback-not-committed-data'
  })
});
const networkPostgresqlMonitorBinding = ProviderBinding(
    contractRef: 'contract.network.handler-postgresql-monitor',
    providerId: 'repository.zero-network-handler-postgresql-monitor',
    moduleId: 'zero-data-postgresql',
    artifactRef: 'repository.working-tree',
    templateRef: networkPostgresqlMonitorProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/NetworkPostgresqlMonitorMain.java'
    ]);

bool usesNetworkPostgresqlMonitor(BlueprintDocument b) =>
    b.requirements.nodes.any((n) =>
        n.id == networkPostgresqlMonitorRequirementId ||
        n.attributes['runtimeProfile'] == networkPostgresqlMonitorProfileId);

BlueprintDocument _canonical(
    BlueprintDocument b, List<String> transports, MonitorSchema monitor) {
  final cases = [
    for (final kind in [
      'positive',
      'invalid',
      'authorization',
      'timeout',
      'duplicate',
      'recovery',
      'unknownResult',
      'cleanup'
    ])
      AcceptanceCase(
          id: '$networkPostgresqlMonitorRequirementId.$kind',
          requirementRef: networkPostgresqlMonitorRequirementId,
          title: '业务接入与监控 $kind',
          kind: kind,
          steps: ['执行持久文档请求并采集JVM指标'],
          assertions: ['错误可观测且资源关闭'])
  ];
  final json = b.toJson();
  json['architecture'] = ArchitectureBlueprint(roles: [
    networkPostgresqlMonitorOwner
  ], components: [
    BlueprintObject(
        id: networkPostgresqlMonitorRequirementId,
        kind: 'composition',
        name: '持久文档业务监控',
        scope: ScopeKind.project,
        refs: [
          networkPostgresqlMonitorOwner.id
        ],
        attributes: {
          'profile': networkPostgresqlMonitorProfileId,
          'schema': monitor.toJson()
        })
  ]).toJson();
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: networkPostgresqlMonitorRequirementId,
                description: 'TCP/WebSocket持久文档业务与JVM监控',
                decision: DecisionState.confirmed,
                ownerRef: networkPostgresqlMonitorOwner.id,
                acceptanceRefs: cases.map((e) => e.id).toList(),
                attributes: {
                  'runtimeProfile': networkPostgresqlMonitorProfileId,
                  'transports': transports,
                  'contract': networkPostgresqlMonitorContract,
                  'componentRefs': [networkPostgresqlMonitorRequirementId]
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 检查整个蓝图，避免丢失未知设计和来源。
class NetworkPostgresqlMonitorPlan {
  final List<String> transports;
  final MonitorSchema? monitor;
  final List<String> blockers;
  const NetworkPostgresqlMonitorPlan(
      this.transports, this.monitor, this.blockers);
  factory NetworkPostgresqlMonitorPlan.resolve(BlueprintDocument b) {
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
            '业务监控仅支持非空且不重复的TCP/WebSocket选择。');
      }
      transports = raw.cast<String>();
      monitor = MonitorSchema.parse(
          jsonEncode(b.architecture.components.single.attributes['schema']));
      final expected =
          const BlueprintCodec().normalize(_canonical(b, transports, monitor));
      final actual = const BlueprintCodec().normalize(b);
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
              v.toJson(), networkPostgresqlMonitorBinding.toJson())) ||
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
        issues.add('持久文档业务监控必须完整匹配固定契约，禁止额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('持久文档业务监控需要唯一组件。');
    } on FormatException {
      issues.add('持久文档业务监控字段无效。');
    }
    return NetworkPostgresqlMonitorPlan(
        List.unmodifiable(transports), monitor, List.unmodifiable(issues));
  }
}

/// 仅对空白或本组合未绑定设计生效。
class NetworkPostgresqlMonitorRequirementUseCase {
  const NetworkPostgresqlMonitorRequirementUseCase();
  BlueprintDocument apply(
      BlueprintDocument b, List<String> transports, MonitorSchema monitor) {
    if (b.bindings.isNotEmpty ||
        b.artifacts.isNotEmpty ||
        (usesNetworkPostgresqlMonitor(b)
            ? NetworkPostgresqlMonitorPlan.resolve(b).blockers.isNotEmpty
            : b.architecture.allObjects.isNotEmpty ||
                b.architecture.diagnostics.isNotEmpty ||
                b.requirements.nodes.isNotEmpty ||
                b.requirements.acceptanceCases.isNotEmpty ||
                b.requirements.edges.isNotEmpty ||
                b.requirements.openQuestionRefs.isNotEmpty)) {
      throw const ProjectGenerationException('持久文档业务监控需要空白工程或自身规范设计，不能覆盖其他设计。');
    }
    final next = _canonical(b, transports, monitor);
    final issues = NetworkPostgresqlMonitorPlan.resolve(next).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    return next;
  }
}
