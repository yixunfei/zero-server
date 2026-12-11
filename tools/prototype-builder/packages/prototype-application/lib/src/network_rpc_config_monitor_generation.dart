import 'rpc_runtime_configuration.dart';
import 'dart:convert';
import 'monitor_schema.dart';
import 'network_rpc_monitor_generation.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart';
import 'config_csv_generation.dart';
import 'generation_contract_comparison.dart';
import 'project_generation.dart';

/// 显式组合；不把两个独立需求隐式提升为新契约。
const networkRpcConfigMonitorProfileId =
    'network.handler-rpc-query-config-monitor-v1';
const networkRpcConfigMonitorRequirementId =
    'network.handler-rpc-query-config-monitor';
const networkRpcConfigMonitorOwner = BlueprintObject(
    id: 'role.network-handler-rpc-query-config-monitor',
    kind: 'role',
    name: '配置异步RPC与监控',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'stateless-remote-readonly'});
final networkRpcConfigMonitorContract = Map<String, Object>.unmodifiable({
  ...networkRpcMonitorContract,
  'inputs': const [
    'NetworkQueryText',
    'ExternalRpcSettings',
    'CsvConfigPackage',
    'FixedJvmBeans'
  ],
  'outputs': const [
    'StatusPrefixedText',
    'ImmutableGameConfig',
    'AuthenticatedPrometheus'
  ],
  'executionDomainRef': 'managed.network-rpc-config-monitor-root',
  'config': configCsvContract,
  'snapshot': 'immutable-process-lifetime-no-reload-no-cross-process-sync',
  'startup':
      'validate-all-load-config-before-monitor-rpc-or-business-listeners',
  'factoryOrder':
      'caller-after-rpc-before-business-provider-before-monitor-rpc',
  'failurePolicy': Map<String, String>.unmodifiable({
    ...networkRpcMonitorContract['failurePolicy'] as Map<String, String>,
    'normal': 'config-snapshot-authenticated-readonly-rpc-and-jvm-monitor',
    'restart': 'reload-config-new-role-and-monitor-session'
  })
});
const networkRpcConfigMonitorBinding = ProviderBinding(
    contractRef: 'contract.network.handler-rpc-query-config-monitor',
    providerId: 'repository.zero-network-handler-rpc-query-config-monitor',
    moduleId: 'zero-net',
    artifactRef: 'repository.working-tree',
    templateRef: networkRpcConfigMonitorProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/NetworkRpcConfigMonitorMain.java'
    ]);

bool usesNetworkRpcConfigMonitor(BlueprintDocument b) =>
    b.requirements.nodes.any((n) =>
        n.id == networkRpcConfigMonitorRequirementId ||
        n.attributes['runtimeProfile'] == networkRpcConfigMonitorProfileId);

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
          id: '$networkRpcConfigMonitorRequirementId.$kind',
          requirementRef: networkRpcConfigMonitorRequirementId,
          title: '业务接入与配置 $kind',
          kind: kind,
          steps: ['完整加载配置后执行业务请求'],
          assertions: ['错误可观测且资源关闭'])
  ];
  final json = b.toJson();
  json['architecture'] = ArchitectureBlueprint(
      roles: [networkRpcConfigMonitorOwner],
      configSets: config.tables.map((t) => t.toObject()).toList(),
      components: [
        BlueprintObject(
            id: networkRpcConfigMonitorRequirementId,
            kind: 'composition',
            name: '配置异步RPC监控',
            scope: ScopeKind.project,
            refs: [
              networkRpcConfigMonitorOwner.id
            ],
            attributes: {
              'profile': networkRpcConfigMonitorProfileId,
              'snapshot': 'immutable-startup',
              'schema': monitor.toJson()
            })
      ]).toJson();
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: networkRpcConfigMonitorRequirementId,
                description: 'TCP/WebSocket异步RPC业务与CSV启动配置及认证JVM监控',
                decision: DecisionState.confirmed,
                ownerRef: networkRpcConfigMonitorOwner.id,
                acceptanceRefs: cases.map((e) => e.id).toList(),
                attributes: {
                  'runtimeProfile': networkRpcConfigMonitorProfileId,
                  'transports': transports,
                  'configSetRefs': config.tables.map((t) => t.id).toList()
                    ..sort(),
                  'contract': networkRpcConfigMonitorContract,
                  'componentRefs': [networkRpcConfigMonitorRequirementId]
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 检查整个蓝图，避免丢失未知设计和来源。
class NetworkRpcConfigMonitorPlan {
  final List<String> transports;
  final ConfigCsvSchema? config;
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
  const NetworkRpcConfigMonitorPlan(
      this.transports, this.config, this.monitor, this.contractBlockers,
      {this.configurationDiagnostics = const []});
  factory NetworkRpcConfigMonitorPlan.resolve(BlueprintDocument b) {
    ConfigCsvSchema? config;
    MonitorSchema? monitor;
    var transports = <String>[];
    final configurationDiagnostics =
        rpcOnlyConfigurationDiagnostics(b, networkRpcConfigMonitorOwner.id);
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
          b.contracts.isNotEmpty ||
          b.repositories.isNotEmpty ||
          !GenerationDefaultScheme.hasOnlyDefaultExtension(b) ||
          b.openQuestions.isNotEmpty ||
          b.bindings.length > 1 ||
          b.artifacts.length != b.bindings.length ||
          b.bindings.any((v) => !configCsvSame(
              v.toJson(), networkRpcConfigMonitorBinding.toJson())) ||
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
        issues.add('配置异步RPC监控必须完整匹配固定契约，禁止额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('配置异步RPC监控需要唯一组件。');
    } on FormatException {
      issues.add('配置异步RPC监控字段无效。');
    }
    return NetworkRpcConfigMonitorPlan(List.unmodifiable(transports), config,
        monitor, List.unmodifiable(issues),
        configurationDiagnostics: configurationDiagnostics);
  }
}

/// 仅对空白或本组合未绑定设计生效。
class NetworkRpcConfigMonitorRequirementUseCase {
  const NetworkRpcConfigMonitorRequirementUseCase();
  BlueprintDocument apply(BlueprintDocument b, List<String> transports,
      ConfigCsvSchema config, MonitorSchema monitor) {
    if (b.bindings.isNotEmpty ||
        b.artifacts.isNotEmpty ||
        (usesNetworkRpcConfigMonitor(b)
            ? NetworkRpcConfigMonitorPlan.resolve(b).blockers.isNotEmpty
            : b.architecture.allObjects.isNotEmpty ||
                b.architecture.diagnostics.isNotEmpty ||
                b.requirements.nodes.isNotEmpty ||
                b.requirements.acceptanceCases.isNotEmpty ||
                b.requirements.edges.isNotEmpty ||
                b.requirements.openQuestionRefs.isNotEmpty)) {
      throw const ProjectGenerationException(
          '配置异步RPC监控需要空白工程或自身规范设计，不能覆盖其他设计。');
    }
    final next = _canonical(b, transports, config, monitor);
    final issues = NetworkRpcConfigMonitorPlan.resolve(next).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    return next;
  }
}
