import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart' show configCsvSame;
import 'project_generation.dart';

/// 显式组合；不把两个独立需求隐式提升为新契约。
const networkMemoryDataProfileId = 'network.handler-memory-data-v1';
const networkMemoryDataRequirementId = 'network.handler-memory-data';
const networkMemoryDataOwner = BlueprintObject(
    id: 'role.network-handler-memory-data',
    kind: 'role',
    name: '业务接入与内存文档',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'bounded-process-memory'});
const networkMemoryDataContract = {
  'inputs': ['JsonDocumentRequest'],
  'outputs': ['JsonDocumentResult'],
  'executionDomainRef': 'managed.network-memory-data-root',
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
    'memoryRecordsIncludingTombstones': 1000,
    'envelopeBytes': 2048
  },
  'failurePolicy': {
    'normal': 'loopback-json-crud',
    'timeout': 'result-unknown-no-app-retry',
    'duplicate': 'last-operation-id-replay',
    'failure': 'startup-rollback-data-errors-preserve-state',
    'overload': 'reject',
    'restart': 'empty-data-new-listeners',
    'drain': 'stop-admission',
    'close': 'handler-owned-resources-memory-gc',
    'recovery': 'no-application-resend',
    'unknownResult': 'no-automatic-retry'
  },
  'data': {
    'domain': 'documents',
    'provider': 'bounded-memory',
    'versioning': 'single-document-cas',
    'idempotency': 'last-operation-only',
    'delete': 'tombstone-no-id-reuse',
    'overflow': 'write-unknown-query-before-retry',
    'persistence': 'none'
  },
  'startup': 'create-data-create-service-then-listen'
};
const networkMemoryDataBinding = ProviderBinding(
    contractRef: 'contract.network.handler-memory-data',
    providerId: 'repository.zero-network-handler-memory-data',
    moduleId: 'zero-net',
    artifactRef: 'repository.working-tree',
    templateRef: networkMemoryDataProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/NetworkMemoryDataMain.java'
    ]);

bool usesNetworkMemoryData(BlueprintDocument b) =>
    b.requirements.nodes.any((n) =>
        n.id == networkMemoryDataRequirementId ||
        n.attributes['runtimeProfile'] == networkMemoryDataProfileId);

BlueprintDocument _canonical(BlueprintDocument b, List<String> transports) {
  final cases = [
    for (final kind in [
      'positive',
      'invalid',
      'duplicate',
      'recovery',
      'unknownResult',
      'cleanup'
    ])
      AcceptanceCase(
          id: '$networkMemoryDataRequirementId.$kind',
          requirementRef: networkMemoryDataRequirementId,
          title: '业务接入与内存文档 $kind',
          kind: kind,
          steps: ['通过业务入口执行JSON文档CRUD'],
          assertions: ['错误可观测且资源关闭'])
  ];
  final json = b.toJson();
  json['architecture'] = ArchitectureBlueprint(roles: [
    networkMemoryDataOwner
  ], components: [
    BlueprintObject(
        id: networkMemoryDataRequirementId,
        kind: 'data',
        name: '业务接入内存文档',
        scope: ScopeKind.project,
        refs: [
          networkMemoryDataOwner.id
        ],
        attributes: {
          'profile': networkMemoryDataProfileId,
          'domain': 'documents',
          'provider': 'bounded-memory'
        })
  ]).toJson();
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: networkMemoryDataRequirementId,
                description: 'TCP/WebSocket业务接入与有界内存文档',
                decision: DecisionState.confirmed,
                ownerRef: networkMemoryDataOwner.id,
                acceptanceRefs: cases.map((e) => e.id).toList(),
                attributes: {
                  'runtimeProfile': networkMemoryDataProfileId,
                  'transports': transports,
                  'contract': networkMemoryDataContract,
                  'componentRefs': [networkMemoryDataRequirementId]
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 检查整个蓝图，避免丢失未知设计和来源。
class NetworkMemoryDataPlan {
  final List<String> transports;
  final List<String> blockers;
  const NetworkMemoryDataPlan(this.transports, this.blockers);
  factory NetworkMemoryDataPlan.resolve(BlueprintDocument b) {
    var transports = <String>[];
    final issues = <String>[];
    try {
      final raw = b.requirements.nodes.single.attributes['transports'];
      if (raw is! List ||
          raw.isEmpty ||
          raw.any((v) => v != 'tcp' && v != 'websocket') ||
          raw.toSet().length != raw.length) {
        throw const ProjectGenerationException(
            '业务内存文档仅支持非空且不重复的TCP/WebSocket选择。');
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
          b.configuration.isNotEmpty ||
          b.contracts.isNotEmpty ||
          b.repositories.isNotEmpty ||
          !GenerationDefaultScheme.hasOnlyDefaultExtension(b) ||
          b.openQuestions.isNotEmpty ||
          b.bindings.length > 1 ||
          b.artifacts.length != b.bindings.length ||
          b.bindings.any((v) =>
              !configCsvSame(v.toJson(), networkMemoryDataBinding.toJson())) ||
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
        issues.add('业务接入内存文档必须完整匹配固定契约，禁止额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('业务接入内存文档需要唯一组件。');
    } on FormatException {
      issues.add('业务接入内存文档字段无效。');
    }
    return NetworkMemoryDataPlan(
        List.unmodifiable(transports), List.unmodifiable(issues));
  }
}

/// 仅对空白或本组合未绑定设计生效。
class NetworkMemoryDataRequirementUseCase {
  const NetworkMemoryDataRequirementUseCase();
  BlueprintDocument apply(BlueprintDocument b, List<String> transports) {
    if (b.bindings.isNotEmpty ||
        b.artifacts.isNotEmpty ||
        (usesNetworkMemoryData(b)
            ? NetworkMemoryDataPlan.resolve(b).blockers.isNotEmpty
            : b.architecture.allObjects.isNotEmpty ||
                b.architecture.diagnostics.isNotEmpty ||
                b.requirements.nodes.isNotEmpty ||
                b.requirements.acceptanceCases.isNotEmpty ||
                b.requirements.edges.isNotEmpty ||
                b.requirements.openQuestionRefs.isNotEmpty)) {
      throw const ProjectGenerationException('业务接入内存文档需要空白工程或自身规范设计，不能覆盖其他设计。');
    }
    final next = _canonical(b, transports);
    final issues = NetworkMemoryDataPlan.resolve(next).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    return next;
  }
}
