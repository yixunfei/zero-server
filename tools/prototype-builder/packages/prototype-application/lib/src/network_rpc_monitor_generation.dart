import 'rpc_runtime_configuration.dart';
import 'network_rpc_query_generation.dart';
import 'dart:convert';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart' show configCsvSame;
import 'monitor_generation.dart';
import 'monitor_schema.dart';
import 'project_generation.dart';

/// 显式组合；不把两个独立需求隐式提升为新契约。
const networkRpcMonitorProfileId = 'network.handler-rpc-query-monitor-v1';
const networkRpcMonitorRequirementId = 'network.handler-rpc-query-monitor';
const networkRpcMonitorOwner = BlueprintObject(
    id: 'role.network-handler-rpc-query-monitor',
    kind: 'role',
    name: '异步网络RPC与JVM监控',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'stateless'});
final networkRpcMonitorContract = Map<String, Object>.unmodifiable({
  ...networkRpcQueryContract,
  'inputs': const ['NetworkQueryText', 'ExternalRpcSettings', 'FixedJvmBeans'],
  'outputs': const ['StatusPrefixedText', 'AuthenticatedPrometheus'],
  'executionDomainRef': 'managed.network-rpc-monitor-root',
  'monitor': monitorContract,
  'monitorBudget': const {'sampler': 1, 'httpThreads': 2, 'httpQueue': 16},
  'failurePolicy': Map<String, String>.unmodifiable({
    ...networkRpcQueryContract['failurePolicy'] as Map<String, String>,
    'close': 'network-drain-rpc-then-monitor-executors',
    'failure': 'reverse-rollback-no-fallback'
  }),
  'ready': 'fresh-jvm-sample-only-not-broker-or-business-health',
  'startup': 'validate-role-all-options-monitor-then-single-role-session',
  'provider': 'one-query-runtime-monitor-no-business-listener',
  'configurationEnvironment': const [
    'ZERO_RPC_CONFIG_FILE',
    'ZERO_MONITOR_BEARER_TOKEN'
  ]
});
const networkRpcMonitorBinding = ProviderBinding(
    contractRef: 'contract.network.handler-rpc-query-monitor',
    providerId: 'repository.zero-network-handler-rpc-query-monitor',
    moduleId: 'zero-net',
    artifactRef: 'repository.working-tree',
    templateRef: networkRpcMonitorProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/NetworkRpcMonitorMain.java'
    ]);

bool usesNetworkRpcMonitor(BlueprintDocument b) =>
    b.requirements.nodes.any((n) =>
        n.id == networkRpcMonitorRequirementId ||
        n.attributes['runtimeProfile'] == networkRpcMonitorProfileId);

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
          id: '$networkRpcMonitorRequirementId.$kind',
          requirementRef: networkRpcMonitorRequirementId,
          title: '异步RPC接入与监控 $kind',
          kind: kind,
          steps: ['执行业务请求并采集JVM指标'],
          assertions: ['错误可观测且资源关闭'])
  ];
  final json = b.toJson();
  json['architecture'] = ArchitectureBlueprint(roles: [
    networkRpcMonitorOwner
  ], components: [
    BlueprintObject(
        id: networkRpcMonitorRequirementId,
        kind: 'observability',
        name: '异步RPC接入监控',
        scope: ScopeKind.project,
        refs: [
          networkRpcMonitorOwner.id
        ],
        attributes: {
          'profile': networkRpcMonitorProfileId,
          'schema': monitor.toJson()
        })
  ]).toJson();
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: networkRpcMonitorRequirementId,
                description: 'TCP/WebSocket异步RPC查询与JVM监控',
                decision: DecisionState.confirmed,
                ownerRef: networkRpcMonitorOwner.id,
                acceptanceRefs: cases.map((e) => e.id).toList(),
                attributes: {
                  'runtimeProfile': networkRpcMonitorProfileId,
                  'transports': transports,
                  'contract': networkRpcMonitorContract,
                  'componentRefs': [networkRpcMonitorRequirementId]
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 检查整个蓝图，避免丢失未知设计和来源。
class NetworkRpcMonitorPlan {
  final List<String> transports;
  final MonitorSchema? monitor;

  /// 契约缺口与结构化配置诊断分开保存；完整消息投影用于现有生成调用方。
  final List<String> contractBlockers;
  final List<Diagnostic> configurationDiagnostics;
  List<String> get blockers => List.unmodifiable([
        ...configurationDiagnostics
            .where((d) => d.blocking)
            .map((d) => d.explanation),
        ...contractBlockers,
      ]);
  const NetworkRpcMonitorPlan(
      this.transports, this.monitor, this.contractBlockers,
      {this.configurationDiagnostics = const []});
  factory NetworkRpcMonitorPlan.resolve(BlueprintDocument b) {
    MonitorSchema? monitor;
    var transports = <String>[];
    final configurationDiagnostics =
        rpcOnlyConfigurationDiagnostics(b, networkRpcMonitorOwner.id);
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
          b.contracts.isNotEmpty ||
          b.repositories.isNotEmpty ||
          !GenerationDefaultScheme.hasOnlyDefaultExtension(b) ||
          b.openQuestions.isNotEmpty ||
          b.bindings.length > 1 ||
          b.artifacts.length != b.bindings.length ||
          b.bindings.any((v) =>
              !configCsvSame(v.toJson(), networkRpcMonitorBinding.toJson())) ||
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
        issues.add('异步RPC接入监控必须完整匹配固定契约，禁止额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('异步RPC接入监控需要唯一组件。');
    } on FormatException {
      issues.add('异步RPC接入监控字段无效。');
    }
    return NetworkRpcMonitorPlan(
        List.unmodifiable(transports), monitor, List.unmodifiable(issues),
        configurationDiagnostics: configurationDiagnostics);
  }
}

/// 仅对空白或本组合未绑定设计生效。
class NetworkRpcMonitorRequirementUseCase {
  const NetworkRpcMonitorRequirementUseCase();
  BlueprintDocument apply(
      BlueprintDocument b, List<String> transports, MonitorSchema monitor) {
    if (b.bindings.isNotEmpty ||
        b.artifacts.isNotEmpty ||
        (usesNetworkRpcMonitor(b)
            ? NetworkRpcMonitorPlan.resolve(b).blockers.isNotEmpty
            : b.architecture.allObjects.isNotEmpty ||
                b.architecture.diagnostics.isNotEmpty ||
                b.requirements.nodes.isNotEmpty ||
                b.requirements.acceptanceCases.isNotEmpty ||
                b.requirements.edges.isNotEmpty ||
                b.requirements.openQuestionRefs.isNotEmpty)) {
      throw const ProjectGenerationException(
          '异步RPC接入监控需要空白工程或自身规范设计，不能覆盖其他设计。');
    }
    final next = _canonical(b, transports, monitor);
    final issues = NetworkRpcMonitorPlan.resolve(next).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    return next;
  }
}
