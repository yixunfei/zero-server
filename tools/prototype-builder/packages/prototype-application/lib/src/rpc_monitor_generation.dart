import 'rpc_runtime_configuration.dart';
import 'dart:convert';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart' show configCsvSame;
import 'monitor_generation.dart';
import 'monitor_schema.dart';
import 'project_generation.dart';
import 'rpc_query_generation.dart';

/// 显式组合；不把两个独立需求隐式提升为新契约。
const rpcMonitorProfileId = 'rpc.kafka-query-monitor-v1';
const rpcMonitorRequirementId = 'rpc.kafka-query-monitor';
const rpcMonitorOwner = BlueprintObject(
    id: 'role.rpc-query-monitor',
    kind: 'role',
    name: '认证查询与本机监控',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'stateless'});
const rpcMonitorContract = {
  'inputs': ['EchoRequest', 'FixedJvmBeans'],
  'outputs': ['EchoResponse', 'AuthenticatedPrometheus'],
  'executionDomainRef': 'managed.rpc-monitor-root',
  'resourceBudget': {
    'pending': 64,
    'handlerInflight': 64,
    'sampler': 1,
    'httpThreads': 2,
    'httpQueue': 16
  },
  'failurePolicy': {
    'normal': 'authenticated-readonly-query-and-jvm-sampling',
    'timeout': 'result-unknown-no-app-retry',
    'duplicate': 'independent-readonly-execution',
    'failure': 'rollback-and-report',
    'overload': 'reject',
    'restart': 'unique-reply-topic',
    'drain': 'stop-admission',
    'close': 'rpc-monitor-executors',
    'recovery': 'no-application-resend',
    'unknownResult': 'no-business-side-effects'
  },
  'rpc': rpcQueryContract,
  'monitor': monitorContract,
  'ready': 'fresh-jvm-sample-only'
};
const rpcMonitorBinding = ProviderBinding(
    contractRef: 'contract.rpc.kafka-query-monitor',
    providerId: 'repository.zero-rpc-query-monitor',
    moduleId: 'zero-rpc-query',
    artifactRef: 'repository.working-tree',
    templateRef: rpcMonitorProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/RpcMonitorMain.java'
    ]);

bool usesRpcMonitor(BlueprintDocument b) => b.requirements.nodes.any((n) =>
    n.id == rpcMonitorRequirementId ||
    n.attributes['runtimeProfile'] == rpcMonitorProfileId);

BlueprintDocument _canonical(BlueprintDocument b, MonitorSchema monitor) {
  final cases = [
    for (final kind in [
      'positive',
      'invalid',
      'authorization',
      'timeout',
      'cleanup'
    ])
      AcceptanceCase(
          id: '$rpcMonitorRequirementId.$kind',
          requirementRef: rpcMonitorRequirementId,
          title: '认证查询与监控 $kind',
          kind: kind,
          steps: ['执行认证查询并采集JVM指标'],
          assertions: ['错误可观测且资源关闭'])
  ];
  final json = b.toJson();
  json['architecture'] = ArchitectureBlueprint(roles: [
    rpcMonitorOwner
  ], components: [
    BlueprintObject(
        id: rpcMonitorRequirementId,
        kind: 'observability',
        name: '认证查询监控',
        scope: ScopeKind.project,
        refs: [
          rpcMonitorOwner.id
        ],
        attributes: {
          'profile': rpcMonitorProfileId,
          'schema': monitor.toJson()
        })
  ]).toJson();
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: rpcMonitorRequirementId,
                description: '认证Kafka只读查询与JVM监控',
                decision: DecisionState.confirmed,
                ownerRef: rpcMonitorOwner.id,
                acceptanceRefs: cases.map((e) => e.id).toList(),
                attributes: {
                  'runtimeProfile': rpcMonitorProfileId,
                  'contract': rpcMonitorContract,
                  'componentRefs': [rpcMonitorRequirementId]
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 检查整个蓝图，避免丢失未知设计和来源。
class RpcMonitorPlan {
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
  const RpcMonitorPlan(this.monitor, this.contractBlockers,
      {this.configurationDiagnostics = const []});
  factory RpcMonitorPlan.resolve(BlueprintDocument b) {
    MonitorSchema? monitor;
    final configurationDiagnostics =
        rpcOnlyConfigurationDiagnostics(b, rpcMonitorOwner.id);
    final issues = <String>[];
    try {
      monitor = MonitorSchema.parse(
          jsonEncode(b.architecture.components.single.attributes['schema']));
      final expected = const BlueprintCodec().normalize(_canonical(b, monitor));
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
          b.bindings.any(
              (v) => !configCsvSame(v.toJson(), rpcMonitorBinding.toJson())) ||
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
        issues.add('认证查询监控必须完整匹配固定契约，禁止额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('认证查询监控需要唯一组件。');
    } on FormatException {
      issues.add('认证查询监控字段无效。');
    }
    return RpcMonitorPlan(monitor, List.unmodifiable(issues),
        configurationDiagnostics: configurationDiagnostics);
  }
}

/// 仅对空白或本组合未绑定设计生效。
class RpcMonitorRequirementUseCase {
  const RpcMonitorRequirementUseCase();
  BlueprintDocument apply(BlueprintDocument b, MonitorSchema monitor) {
    if (b.bindings.isNotEmpty ||
        b.artifacts.isNotEmpty ||
        (usesRpcMonitor(b)
            ? RpcMonitorPlan.resolve(b).blockers.isNotEmpty
            : b.architecture.allObjects.isNotEmpty ||
                b.architecture.diagnostics.isNotEmpty ||
                b.requirements.nodes.isNotEmpty ||
                b.requirements.acceptanceCases.isNotEmpty ||
                b.requirements.edges.isNotEmpty ||
                b.requirements.openQuestionRefs.isNotEmpty)) {
      throw const ProjectGenerationException('认证查询监控需要空白工程或自身规范设计，不能覆盖其他设计。');
    }
    final next = _canonical(b, monitor);
    final issues = RpcMonitorPlan.resolve(next).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    return next;
  }
}
