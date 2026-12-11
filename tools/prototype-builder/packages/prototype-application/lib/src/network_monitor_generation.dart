import 'dart:convert';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart' show configCsvSame;
import 'monitor_generation.dart';
import 'monitor_schema.dart';
import 'project_generation.dart';

/// 显式组合；不把两个独立需求隐式提升为新契约。
const networkMonitorProfileId = 'network.handler-monitor-v1';
const networkMonitorRequirementId = 'network.handler-monitor';
const networkMonitorOwner = BlueprintObject(
    id: 'role.network-handler-monitor',
    kind: 'role',
    name: '业务接入与本机监控',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'stateless'});
const networkMonitorContract = {
  'inputs': ['GreetingRequest', 'FixedJvmBeans'],
  'outputs': ['GreetingResponse', 'AuthenticatedPrometheus'],
  'executionDomainRef': 'managed.network-monitor-root',
  'business': {
    'host': '127.0.0.1',
    'protocolId': 910001,
    'protocolVersion': 1,
    'frameCodec': 'zero-binary-v1',
    'payload': 'big-endian-int64-and-strict-utf8',
    'textBytes': 4096,
    'frameBytes': 8192,
    'websocketPath': '/business',
    'closeDrainSeconds': 3,
    'authentication': 'none-loopback-example',
  },
  'resourceBudget': {
    'ioAcceptors': 1,
    'ioWorkers': 2,
    'handlerInflight': 64,
    'sampler': 1,
    'httpThreads': 2,
    'httpQueue': 16
  },
  'failurePolicy': {
    'normal': 'loopback-handler-and-jvm-sampling',
    'timeout': 'result-unknown-no-app-retry',
    'duplicate': 'independent-stateless-execution',
    'failure': 'rollback-and-report',
    'overload': 'reject',
    'restart': 'new-listeners-and-samples',
    'drain': 'stop-admission',
    'close': 'handler-monitor-executors',
    'recovery': 'no-application-resend',
    'unknownResult': 'no-automatic-retry'
  },
  'monitor': monitorContract,
  'ready': 'fresh-jvm-sample-only'
};
const networkMonitorBinding = ProviderBinding(
    contractRef: 'contract.network.handler-monitor',
    providerId: 'repository.zero-network-handler-monitor',
    moduleId: 'zero-net',
    artifactRef: 'repository.working-tree',
    templateRef: networkMonitorProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/NetworkMonitorMain.java'
    ]);

bool usesNetworkMonitor(BlueprintDocument b) => b.requirements.nodes.any((n) =>
    n.id == networkMonitorRequirementId ||
    n.attributes['runtimeProfile'] == networkMonitorProfileId);

BlueprintDocument _canonical(
    BlueprintDocument b, List<String> transports, MonitorSchema monitor) {
  final cases = [
    for (final kind in [
      'positive',
      'invalid',
      'authorization',
      'timeout',
      'cleanup'
    ])
      AcceptanceCase(
          id: '$networkMonitorRequirementId.$kind',
          requirementRef: networkMonitorRequirementId,
          title: '业务接入与监控 $kind',
          kind: kind,
          steps: ['执行业务请求并采集JVM指标'],
          assertions: ['错误可观测且资源关闭'])
  ];
  final json = b.toJson();
  json['architecture'] = ArchitectureBlueprint(roles: [
    networkMonitorOwner
  ], components: [
    BlueprintObject(
        id: networkMonitorRequirementId,
        kind: 'observability',
        name: '业务接入监控',
        scope: ScopeKind.project,
        refs: [
          networkMonitorOwner.id
        ],
        attributes: {
          'profile': networkMonitorProfileId,
          'schema': monitor.toJson()
        })
  ]).toJson();
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: networkMonitorRequirementId,
                description: 'TCP/WebSocket业务接入与JVM监控',
                decision: DecisionState.confirmed,
                ownerRef: networkMonitorOwner.id,
                acceptanceRefs: cases.map((e) => e.id).toList(),
                attributes: {
                  'runtimeProfile': networkMonitorProfileId,
                  'transports': transports,
                  'contract': networkMonitorContract,
                  'componentRefs': [networkMonitorRequirementId]
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 检查整个蓝图，避免丢失未知设计和来源。
class NetworkMonitorPlan {
  final List<String> transports;
  final MonitorSchema? monitor;
  final List<String> blockers;
  const NetworkMonitorPlan(this.transports, this.monitor, this.blockers);
  factory NetworkMonitorPlan.resolve(BlueprintDocument b) {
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
          b.bindings.any((v) =>
              !configCsvSame(v.toJson(), networkMonitorBinding.toJson())) ||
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
        issues.add('业务接入监控必须完整匹配固定契约，禁止额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('业务接入监控需要唯一组件。');
    } on FormatException {
      issues.add('业务接入监控字段无效。');
    }
    return NetworkMonitorPlan(
        List.unmodifiable(transports), monitor, List.unmodifiable(issues));
  }
}

/// 仅对空白或本组合未绑定设计生效。
class NetworkMonitorRequirementUseCase {
  const NetworkMonitorRequirementUseCase();
  BlueprintDocument apply(
      BlueprintDocument b, List<String> transports, MonitorSchema monitor) {
    if (b.bindings.isNotEmpty ||
        b.artifacts.isNotEmpty ||
        (usesNetworkMonitor(b)
            ? NetworkMonitorPlan.resolve(b).blockers.isNotEmpty
            : b.architecture.allObjects.isNotEmpty ||
                b.architecture.diagnostics.isNotEmpty ||
                b.requirements.nodes.isNotEmpty ||
                b.requirements.acceptanceCases.isNotEmpty ||
                b.requirements.edges.isNotEmpty ||
                b.requirements.openQuestionRefs.isNotEmpty)) {
      throw const ProjectGenerationException('业务接入监控需要空白工程或自身规范设计，不能覆盖其他设计。');
    }
    final next = _canonical(b, transports, monitor);
    final issues = NetworkMonitorPlan.resolve(next).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    return next;
  }
}
