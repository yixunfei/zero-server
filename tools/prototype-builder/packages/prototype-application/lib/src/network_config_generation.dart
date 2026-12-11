import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart';
import 'config_csv_generation.dart';
import 'generation_contract_comparison.dart';
import 'project_generation.dart';

/// 显式组合；不把两个独立需求隐式提升为新契约。
const networkConfigProfileId = 'network.handler-config-v1';
const networkConfigRequirementId = 'network.handler-config';
const networkConfigOwner = BlueprintObject(
    id: 'role.network-handler-config',
    kind: 'role',
    name: '业务接入与启动配置',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'stateless'});
const networkConfigContract = {
  'inputs': ['GreetingRequest', 'CsvConfigPackage'],
  'outputs': ['GreetingResponse', 'ImmutableGameConfig'],
  'executionDomainRef': 'managed.network-config-root',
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
    'startupConfig': 1
  },
  'failurePolicy': {
    'normal': 'load-config-create-service-then-listen',
    'timeout': 'result-unknown-no-app-retry',
    'duplicate': 'independent-stateless-execution',
    'failure': 'rollback-and-report',
    'overload': 'reject',
    'restart': 'reload-config-and-new-listeners',
    'drain': 'stop-admission',
    'close': 'handler-owned-resources',
    'recovery': 'no-application-resend',
    'unknownResult': 'no-automatic-retry'
  },
  'config': configCsvContract,
  'startup': 'validate-options-load-all-config-create-service-then-listen',
  'snapshot': 'immutable-process-lifetime-no-reload'
};
const networkConfigBinding = ProviderBinding(
    contractRef: 'contract.network.handler-config',
    providerId: 'repository.zero-network-handler-config',
    moduleId: 'zero-net',
    artifactRef: 'repository.working-tree',
    templateRef: networkConfigProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/NetworkConfigMain.java'
    ]);

bool usesNetworkConfig(BlueprintDocument b) => b.requirements.nodes.any((n) =>
    n.id == networkConfigRequirementId ||
    n.attributes['runtimeProfile'] == networkConfigProfileId);

BlueprintDocument _canonical(
    BlueprintDocument b, List<String> transports, ConfigCsvSchema config) {
  final cases = [
    for (final kind in ['positive', 'invalid', 'restart', 'timeout', 'cleanup'])
      AcceptanceCase(
          id: '$networkConfigRequirementId.$kind',
          requirementRef: networkConfigRequirementId,
          title: '业务接入与配置 $kind',
          kind: kind,
          steps: ['完整加载配置后执行业务请求'],
          assertions: ['错误可观测且资源关闭'])
  ];
  final json = b.toJson();
  json['architecture'] = ArchitectureBlueprint(
      roles: [networkConfigOwner],
      configSets: config.tables.map((t) => t.toObject()).toList(),
      components: [
        BlueprintObject(
            id: networkConfigRequirementId,
            kind: 'network',
            name: '业务接入配置',
            scope: ScopeKind.project,
            refs: [
              networkConfigOwner.id
            ],
            attributes: {
              'profile': networkConfigProfileId,
              'snapshot': 'immutable-startup'
            })
      ]).toJson();
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: networkConfigRequirementId,
                description: 'TCP/WebSocket业务接入与CSV启动配置',
                decision: DecisionState.confirmed,
                ownerRef: networkConfigOwner.id,
                acceptanceRefs: cases.map((e) => e.id).toList(),
                attributes: {
                  'runtimeProfile': networkConfigProfileId,
                  'transports': transports,
                  'configSetRefs': config.tables.map((t) => t.id).toList()
                    ..sort(),
                  'contract': networkConfigContract,
                  'componentRefs': [networkConfigRequirementId]
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 检查整个蓝图，避免丢失未知设计和来源。
class NetworkConfigPlan {
  final List<String> transports;
  final ConfigCsvSchema? config;
  final List<String> blockers;
  const NetworkConfigPlan(this.transports, this.config, this.blockers);
  factory NetworkConfigPlan.resolve(BlueprintDocument b) {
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
          b.bindings.any((v) =>
              !configCsvSame(v.toJson(), networkConfigBinding.toJson())) ||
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
        issues.add('业务接入配置必须完整匹配固定契约，禁止额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('业务接入配置需要唯一组件。');
    } on FormatException {
      issues.add('业务接入配置字段无效。');
    }
    return NetworkConfigPlan(
        List.unmodifiable(transports), config, List.unmodifiable(issues));
  }
}

/// 仅对空白或本组合未绑定设计生效。
class NetworkConfigRequirementUseCase {
  const NetworkConfigRequirementUseCase();
  BlueprintDocument apply(
      BlueprintDocument b, List<String> transports, ConfigCsvSchema config) {
    if (b.bindings.isNotEmpty ||
        b.artifacts.isNotEmpty ||
        (usesNetworkConfig(b)
            ? NetworkConfigPlan.resolve(b).blockers.isNotEmpty
            : b.architecture.allObjects.isNotEmpty ||
                b.architecture.diagnostics.isNotEmpty ||
                b.requirements.nodes.isNotEmpty ||
                b.requirements.acceptanceCases.isNotEmpty ||
                b.requirements.edges.isNotEmpty ||
                b.requirements.openQuestionRefs.isNotEmpty)) {
      throw const ProjectGenerationException('业务接入配置需要空白工程或自身规范设计，不能覆盖其他设计。');
    }
    final next = _canonical(b, transports, config);
    final issues = NetworkConfigPlan.resolve(next).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    return next;
  }
}
