import 'rpc_runtime_configuration.dart';
import 'network_rpc_query_generation.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart';
import 'config_csv_generation.dart';
import 'generation_contract_comparison.dart';
import 'project_generation.dart';

/// 显式组合；不把两个独立需求隐式提升为新契约。
const networkRpcConfigProfileId = 'network.handler-rpc-query-config-v1';
const networkRpcConfigRequirementId = 'network.handler-rpc-query-config';
const networkRpcConfigOwner = BlueprintObject(
    id: 'role.network-handler-rpc-query-config',
    kind: 'role',
    name: '异步RPC业务与启动配置',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'stateless-remote-readonly'});
final networkRpcConfigContract = Map<String, Object>.unmodifiable({
  ...networkRpcQueryContract,
  'inputs': const [
    'NetworkQueryText',
    'ExternalRpcSettings',
    'CsvConfigPackage'
  ],
  'outputs': const ['StatusPrefixedText', 'ImmutableGameConfig'],
  'executionDomainRef': 'managed.network-rpc-config-root',
  'config': configCsvContract,
  'snapshot': 'immutable-process-lifetime-no-reload',
  'startup': 'validate-all-load-config-then-single-role-session-factory-listen',
  'failurePolicy': Map<String, String>.unmodifiable({
    ...networkRpcQueryContract['failurePolicy'] as Map<String, String>,
    'normal': 'config-snapshot-and-authenticated-readonly-rpc',
    'restart': 'reload-config-new-role-session',
    'failure': 'reverse-rollback-no-fallback'
  })
});
const networkRpcConfigBinding = ProviderBinding(
    contractRef: 'contract.network.handler-rpc-query-config',
    providerId: 'repository.zero-network-handler-rpc-query-config',
    moduleId: 'zero-net',
    artifactRef: 'repository.working-tree',
    templateRef: networkRpcConfigProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/NetworkRpcConfigMain.java'
    ]);

bool usesNetworkRpcConfig(BlueprintDocument b) =>
    b.requirements.nodes.any((n) =>
        n.id == networkRpcConfigRequirementId ||
        n.attributes['runtimeProfile'] == networkRpcConfigProfileId);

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
          id: '$networkRpcConfigRequirementId.$kind',
          requirementRef: networkRpcConfigRequirementId,
          title: '业务接入与配置 $kind',
          kind: kind,
          steps: ['完整加载配置后执行业务请求'],
          assertions: ['错误可观测且资源关闭'])
  ];
  final json = b.toJson();
  json['architecture'] = ArchitectureBlueprint(
      roles: [networkRpcConfigOwner],
      configSets: config.tables.map((t) => t.toObject()).toList(),
      components: [
        BlueprintObject(
            id: networkRpcConfigRequirementId,
            kind: 'composition',
            name: '异步RPC业务配置',
            scope: ScopeKind.project,
            refs: [
              networkRpcConfigOwner.id
            ],
            attributes: {
              'profile': networkRpcConfigProfileId,
              'snapshot': 'immutable-startup'
            })
      ]).toJson();
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: networkRpcConfigRequirementId,
                description: 'TCP/WebSocket异步RPC业务与CSV启动配置',
                decision: DecisionState.confirmed,
                ownerRef: networkRpcConfigOwner.id,
                acceptanceRefs: cases.map((e) => e.id).toList(),
                attributes: {
                  'runtimeProfile': networkRpcConfigProfileId,
                  'transports': transports,
                  'configSetRefs': config.tables.map((t) => t.id).toList()
                    ..sort(),
                  'contract': networkRpcConfigContract,
                  'componentRefs': [networkRpcConfigRequirementId]
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 检查整个蓝图，避免丢失未知设计和来源。
class NetworkRpcConfigPlan {
  final List<String> transports;
  final ConfigCsvSchema? config;

  /// 契约缺口与结构化配置诊断分开保存；完整消息投影用于现有生成调用方。
  final List<String> contractBlockers;
  final List<Diagnostic> configurationDiagnostics;
  List<String> get blockers => List.unmodifiable([
        ...configurationDiagnostics
            .where((d) => d.blocking)
            .map((d) => d.explanation),
        ...contractBlockers,
      ]);
  const NetworkRpcConfigPlan(
      this.transports, this.config, this.contractBlockers,
      {this.configurationDiagnostics = const []});
  factory NetworkRpcConfigPlan.resolve(BlueprintDocument b) {
    ConfigCsvSchema? config;
    var transports = <String>[];
    final configurationDiagnostics =
        rpcOnlyConfigurationDiagnostics(b, networkRpcConfigOwner.id);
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
          b.contracts.isNotEmpty ||
          b.repositories.isNotEmpty ||
          !GenerationDefaultScheme.hasOnlyDefaultExtension(b) ||
          b.openQuestions.isNotEmpty ||
          b.bindings.length > 1 ||
          b.artifacts.length != b.bindings.length ||
          b.bindings.any((v) =>
              !configCsvSame(v.toJson(), networkRpcConfigBinding.toJson())) ||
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
        issues.add('异步RPC业务配置必须完整匹配固定契约，禁止额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('异步RPC业务配置需要唯一组件。');
    } on FormatException {
      issues.add('异步RPC业务配置字段无效。');
    }
    return NetworkRpcConfigPlan(
        List.unmodifiable(transports), config, List.unmodifiable(issues),
        configurationDiagnostics: configurationDiagnostics);
  }
}

/// 仅对空白或本组合未绑定设计生效。
class NetworkRpcConfigRequirementUseCase {
  const NetworkRpcConfigRequirementUseCase();
  BlueprintDocument apply(
      BlueprintDocument b, List<String> transports, ConfigCsvSchema config) {
    if (b.bindings.isNotEmpty ||
        b.artifacts.isNotEmpty ||
        (usesNetworkRpcConfig(b)
            ? NetworkRpcConfigPlan.resolve(b).blockers.isNotEmpty
            : b.architecture.allObjects.isNotEmpty ||
                b.architecture.diagnostics.isNotEmpty ||
                b.requirements.nodes.isNotEmpty ||
                b.requirements.acceptanceCases.isNotEmpty ||
                b.requirements.edges.isNotEmpty ||
                b.requirements.openQuestionRefs.isNotEmpty)) {
      throw const ProjectGenerationException(
          '异步RPC业务配置需要空白工程或自身规范设计，不能覆盖其他设计。');
    }
    final next = _canonical(b, transports, config);
    final issues = NetworkRpcConfigPlan.resolve(next).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    return next;
  }
}
