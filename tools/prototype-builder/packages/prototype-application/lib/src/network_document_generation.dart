import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';
import 'config_csv_schema.dart' show configCsvSame;
import 'project_generation.dart';

/// 两个已实现持久文档provider的真实差异；不扩展任意能力组合。
class NetworkDocumentDefinition {
  final String profileId;
  final String requirementId;
  final BlueprintObject owner;
  final String provider;
  final String providerLabel;
  final Map<String, Object> contract;
  final ProviderBinding binding;
  const NetworkDocumentDefinition(
      {required this.profileId,
      required this.requirementId,
      required this.owner,
      required this.provider,
      required this.providerLabel,
      required this.contract,
      required this.binding});
}

bool usesNetworkDocument(
        BlueprintDocument b, NetworkDocumentDefinition definition) =>
    b.requirements.nodes.any((n) =>
        n.id == definition.requirementId ||
        n.attributes['runtimeProfile'] == definition.profileId);

BlueprintDocument _canonical(BlueprintDocument b, List<String> transports,
    NetworkDocumentDefinition definition) {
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
          id: '${definition.requirementId}.$kind',
          requirementRef: definition.requirementId,
          title: '业务接入与${definition.providerLabel}文档 $kind',
          kind: kind,
          steps: ['通过业务入口执行JSON文档CRUD'],
          assertions: ['错误可观测且资源关闭'])
  ];
  final json = b.toJson();
  json['architecture'] = ArchitectureBlueprint(roles: [
    definition.owner
  ], components: [
    BlueprintObject(
        id: definition.requirementId,
        kind: 'data',
        name: '业务接入${definition.providerLabel}文档',
        scope: ScopeKind.project,
        refs: [
          definition.owner.id
        ],
        attributes: {
          'profile': definition.profileId,
          'domain': 'documents',
          'provider': definition.provider
        })
  ]).toJson();
  json['requirements'] = RequirementGraph(
          rawDescription: b.requirements.rawDescription,
          nodes: [
            RequirementNode(
                id: definition.requirementId,
                description: 'TCP/WebSocket业务接入与${definition.providerLabel}文档',
                decision: DecisionState.confirmed,
                ownerRef: definition.owner.id,
                acceptanceRefs: cases.map((e) => e.id).toList(),
                attributes: {
                  'runtimeProfile': definition.profileId,
                  'transports': transports,
                  'contract': definition.contract,
                  'componentRefs': [definition.requirementId]
                })
          ],
          acceptanceCases: cases)
      .toJson();
  return BlueprintDocument.fromJson(json);
}

/// 检查整个蓝图，避免丢失未知设计和来源。
class NetworkDocumentPlan {
  final List<String> transports;
  final List<String> blockers;
  const NetworkDocumentPlan(this.transports, this.blockers);
  factory NetworkDocumentPlan.resolve(
      BlueprintDocument b, NetworkDocumentDefinition definition) {
    var transports = <String>[];
    final issues = <String>[];
    try {
      final raw = b.requirements.nodes.single.attributes['transports'];
      if (raw is! List ||
          raw.isEmpty ||
          raw.any((v) => v != 'tcp' && v != 'websocket') ||
          raw.toSet().length != raw.length) {
        throw ProjectGenerationException(
            '业务${definition.providerLabel}文档仅支持非空且不重复的TCP/WebSocket选择。');
      }
      transports = raw.cast<String>();
      final expected = const BlueprintCodec()
          .normalize(_canonical(b, transports, definition));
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
          b.bindings.any(
              (v) => !configCsvSame(v.toJson(), definition.binding.toJson())) ||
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
        issues.add('业务接入${definition.providerLabel}文档必须完整匹配固定契约，禁止额外设计、来源或绑定。');
      }
    } on ProjectGenerationException catch (e) {
      issues.add(e.message);
    } on StateError {
      issues.add('业务接入${definition.providerLabel}文档需要唯一组件。');
    } on FormatException {
      issues.add('业务接入${definition.providerLabel}文档字段无效。');
    }
    return NetworkDocumentPlan(
        List.unmodifiable(transports), List.unmodifiable(issues));
  }
}

/// 仅对空白或本组合未绑定设计生效。
BlueprintDocument applyNetworkDocumentRequirement(BlueprintDocument b,
    List<String> transports, NetworkDocumentDefinition definition) {
  if (b.bindings.isNotEmpty ||
      b.artifacts.isNotEmpty ||
      (usesNetworkDocument(b, definition)
          ? NetworkDocumentPlan.resolve(b, definition).blockers.isNotEmpty
          : b.architecture.allObjects.isNotEmpty ||
              b.architecture.diagnostics.isNotEmpty ||
              b.requirements.nodes.isNotEmpty ||
              b.requirements.acceptanceCases.isNotEmpty ||
              b.requirements.edges.isNotEmpty ||
              b.requirements.openQuestionRefs.isNotEmpty)) {
    throw ProjectGenerationException(
        '业务接入${definition.providerLabel}文档需要空白工程或自身规范设计，不能覆盖其他设计。');
  }
  final next = _canonical(b, transports, definition);
  final issues = NetworkDocumentPlan.resolve(next, definition).blockers;
  if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
  return next;
}
