import 'rpc_runtime_configuration.dart';
import 'rpc_query_generation.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart' show configCsvSame;
import 'project_generation.dart';

/// 显式组合；不把两个独立需求隐式提升为新契约。
const networkRpcQueryProfileId = 'network.handler-rpc-query-v1';
const networkRpcQueryRequirementId = 'network.handler-rpc-query';
const networkRpcQueryOwner = BlueprintObject(
    id: 'role.network-handler-rpc-query',
    kind: 'role',
    name: '业务网络与认证RPC查询',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'stateless-remote-readonly'});
final networkRpcQueryContract = Map<String, Object>.unmodifiable({
  ...rpcQueryContract,
  'inputs': ['NetworkQueryText', 'ExternalRpcSettings'],
  'outputs': ['StatusPrefixedText'],
  'executionDomainRef': 'managed.network-rpc-query-root',
  'business': {
    'host': '127.0.0.1',
    'protocolId': 910001,
    'protocolVersion': 1,
    'payload': 'big-endian-int64-and-strict-utf8',
    'textBytes': 4096,
    'successTextBytes': 4093,
    'frameBytes': 8192,
    'websocketPath': '/business',
    'closeDrainSeconds': 3,
    'authentication': 'none-loopback-deployment-caller-identity'
  },
  'resourceBudget': {
    'ioAcceptors': 1,
    'ioWorkers': 2,
    'handlerInflight': 64,
    'rpcPending': 64,
    'deadlineMs': 3000
  },
  'failurePolicy': {
    ...rpcQueryContract['failurePolicy'] as Map<String, String>,
    'normal': 'network-to-authenticated-readonly-rpc',
    'close': 'network-drain-then-rpc',
    'failure': 'stable-error-no-fallback',
    'unknownResult': 'remote-may-have-executed-no-retry'
  },
  'startup': 'validate-role-options-rpc-factory-then-business-listen',
  'response': 'OK-newline-text-or-ERROR-newline-known-rpc-code',
  'provider': 'query-runtime-only-no-business-network'
});
const networkRpcQueryBinding = ProviderBinding(
    contractRef: 'contract.network.handler-rpc-query',
    providerId: 'repository.zero-network-handler-rpc-query',
    moduleId: 'zero-net',
    artifactRef: 'repository.working-tree',
    templateRef: networkRpcQueryProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/NetworkRpcQueryMain.java'
    ]);

bool usesNetworkRpcQuery(BlueprintDocument b) => b.requirements.nodes.any((n) =>
    n.id == networkRpcQueryRequirementId ||
    n.attributes['runtimeProfile'] == networkRpcQueryProfileId);

BlueprintDocument _canonical(BlueprintDocument b, List<String> transports) {
  final cases = [
    for (final kind in [
      'positive',
      'invalid',
      'duplicate',
      'authorization',
      'timeout',
      'recovery',
      'unknownResult',
      'cleanup'
    ])
      AcceptanceCase(
          id: '$networkRpcQueryRequirementId.$kind',
          requirementRef: networkRpcQueryRequirementId,
          title: '业务网络与认证RPC查询 $kind',
          kind: kind,
          steps: ['通过业务入口执行认证异步只读查询'],
          assertions: ['错误可观测且资源关闭'])
  ];
  final json = b.toJson();
  json['architecture'] = ArchitectureBlueprint(roles: [
    networkRpcQueryOwner
  ], components: [
    BlueprintObject(
        id: networkRpcQueryRequirementId,
        kind: 'composition',
        name: '业务网络RPC查询',
        scope: ScopeKind.project,
        refs: [
          networkRpcQueryOwner.id
        ],
        attributes: {
          'profile': networkRpcQueryProfileId,
          'callerRole': 'caller'
        })
  ]).toJson();
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: networkRpcQueryRequirementId,
                description: 'TCP/WebSocket业务接入认证Kafka只读查询',
                decision: DecisionState.confirmed,
                ownerRef: networkRpcQueryOwner.id,
                acceptanceRefs: cases.map((e) => e.id).toList(),
                attributes: {
                  'runtimeProfile': networkRpcQueryProfileId,
                  'transports': transports,
                  'contract': networkRpcQueryContract,
                  'componentRefs': [networkRpcQueryRequirementId]
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 检查整个蓝图，避免丢失未知设计和来源。
class NetworkRpcQueryPlan {
  final List<String> transports;

  /// 契约缺口与结构化配置诊断分开保存；完整消息投影用于现有生成调用方。
  final List<String> contractBlockers;
  final List<Diagnostic> configurationDiagnostics;
  List<String> get blockers => List.unmodifiable([
        ...configurationDiagnostics
            .where((d) => d.blocking)
            .map((d) => d.explanation),
        ...contractBlockers,
      ]);
  const NetworkRpcQueryPlan(this.transports, this.contractBlockers,
      {this.configurationDiagnostics = const []});
  factory NetworkRpcQueryPlan.resolve(BlueprintDocument b) {
    var transports = <String>[];
    final configurationDiagnostics =
        rpcOnlyConfigurationDiagnostics(b, networkRpcQueryOwner.id);
    final issues = <String>[];
    try {
      final raw = b.requirements.nodes.single.attributes['transports'];
      if (raw is! List ||
          raw.isEmpty ||
          raw.any((v) => v != 'tcp' && v != 'websocket') ||
          raw.toSet().length != raw.length) {
        throw const ProjectGenerationException(
            '业务网络RPC查询仅支持非空且不重复的TCP/WebSocket选择。');
      }
      transports = raw.cast<String>();
      final expected =
          const BlueprintCodec().normalize(_canonical(b, transports));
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
              !configCsvSame(v.toJson(), networkRpcQueryBinding.toJson())) ||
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
        issues.add('业务网络RPC查询必须完整匹配固定契约，禁止额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('业务网络RPC查询需要唯一组件。');
    } on FormatException {
      issues.add('业务网络RPC查询字段无效。');
    }
    return NetworkRpcQueryPlan(
        List.unmodifiable(transports), List.unmodifiable(issues),
        configurationDiagnostics: configurationDiagnostics);
  }
}

/// 仅对空白或本组合未绑定设计生效。
class NetworkRpcQueryRequirementUseCase {
  const NetworkRpcQueryRequirementUseCase();
  BlueprintDocument apply(BlueprintDocument b, List<String> transports) {
    if (b.bindings.isNotEmpty ||
        b.artifacts.isNotEmpty ||
        (usesNetworkRpcQuery(b)
            ? NetworkRpcQueryPlan.resolve(b).blockers.isNotEmpty
            : b.architecture.allObjects.isNotEmpty ||
                b.architecture.diagnostics.isNotEmpty ||
                b.requirements.nodes.isNotEmpty ||
                b.requirements.acceptanceCases.isNotEmpty ||
                b.requirements.edges.isNotEmpty ||
                b.requirements.openQuestionRefs.isNotEmpty)) {
      throw const ProjectGenerationException(
          '业务网络RPC查询需要空白工程或自身规范设计，不能覆盖其他设计。');
    }
    final next = _canonical(b, transports);
    final issues = NetworkRpcQueryPlan.resolve(next).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    return next;
  }
}
