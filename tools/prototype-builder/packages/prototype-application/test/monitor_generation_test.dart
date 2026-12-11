import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

const _empty =
    BlueprintDocument(project: ProjectSpec(id: 'monitor', name: 'Monitor'));
BlueprintDocument _create([String schema = '{}']) =>
    const MonitorRequirementUseCase()
        .apply(_empty, MonitorSchema.parse(schema));
GenerationReadiness _check(BlueprintDocument b) =>
    const GenerationReadinessUseCase().check(
        blueprint: b,
        plan: const PrototypeComposer().compose(
            CompositionInput(blueprint: b, catalog: builtInCatalog())));

/// 共享 schema、严格准入、保存重开与编辑所有权。
void main() {
  test('defaults, roundtrip, exact contract and dependency closure', () {
    final b =
        BlueprintDocument.fromJson(jsonDecode(jsonEncode(_create().toJson())));
    expect(_check(b).blockers.map((e) => e.message), isEmpty);
    expect(_check(b).profileId, monitorProfileId);
    expect(MonitorPlan.resolve(b).schema!.toJson(), {
      'sampleIntervalMillis': 1000,
      'heapWarningRatio': 0.8,
      'alertHoldSeconds': 30
    });
    final next = const MonitorRequirementUseCase().apply(
        b,
        MonitorSchema.parse(
            '{"sampleIntervalMillis":10000,"heapWarningRatio":0.95,"alertHoldSeconds":300}'));
    expect(_check(next).ready, isTrue);
    expect(next.architecture.allObjects.length, 2);
    expect(MonitorPlan.resolve(next).schema!.sampleIntervalMillis, 10000);
    expect(next.toJson().containsKey('observability'), isFalse);
  });
  test('unknown, types, null, range, nonfinite and byte budget rejected', () {
    for (final text in [
      '[]',
      'null',
      '{"token":"canary"}',
      '{"sampleIntervalMillis":1000.0}',
      '{"sampleIntervalMillis":999}',
      '{"sampleIntervalMillis":10001}',
      '{"heapWarningRatio":1e309}',
      '{"heapWarningRatio":null}',
      '{"heapWarningRatio":true}',
      '{"heapWarningRatio":0.49}',
      '{"alertHoldSeconds":4}',
      '{"alertHoldSeconds":301}',
      '{"alertHoldSeconds":"30"}',
      ' ' * 16385
    ]) {
      expect(() => MonitorSchema.parse(text),
          throwsA(isA<ProjectGenerationException>()),
          reason: text.substring(0, text.length.clamp(0, 70)));
    }
  });
  test(
      'unknown/mixed design, rewritten contract and duplicate references blocked',
      () {
    void invalid(void Function(Map<String, dynamic>) change) {
      final j =
          jsonDecode(jsonEncode(_create().toJson())) as Map<String, dynamic>;
      change(j);
      expect(_check(BlueprintDocument.fromJson(j)).ready, isFalse);
    }

    invalid((j) =>
        j['architecture']['components'][0]['attributes']['extra'] = true);
    invalid((j) => j['architecture']['components'][0]['refs'].add('unknown'));
    invalid((j) => j['requirements']['nodes'][0]['attributes']['contract']
        ['resourceBudget']['httpThreads'] = 10);
    invalid(
        (j) => j['requirements']['nodes'][0]['acceptanceRefs'].add('unknown'));
    invalid((j) => j['requirements']['acceptanceCases']
        .add(j['requirements']['acceptanceCases'][0]));
    invalid((j) => j['requirements']['nodes'][0]['decision'] = 'pending');
    invalid((j) => j['extensions']['extra'] = true);
    final mixed = const RpcQueryRequirementUseCase().apply(_create());
    expect(mixed.requirements.nodes.length, 2);
    expect(_check(mixed).ready, isFalse);
    final reedit = const MonitorRequirementUseCase()
        .apply(mixed, MonitorSchema.parse('{}'));
    expect(reedit.requirements.nodes.length, 2);
    expect(_check(reedit).ready, isFalse);
  });
  test('raw unknown fields are rejected before normalization', () {
    for (final path in [
      'root',
      'project',
      'requirements',
      'node',
      'case',
      'architecture',
      'component',
      'status'
    ]) {
      final j =
          jsonDecode(jsonEncode(_create().toJson())) as Map<String, dynamic>;
      final target = switch (path) {
        'root' => j,
        'node' => j['requirements']['nodes'][0],
        'case' => j['requirements']['acceptanceCases'][0],
        'component' => j['architecture']['components'][0],
        'status' => j['architecture']['roles'][0]['status'],
        _ => j[path],
      };
      target['unknown-canary'] = 'private-canary';
      expect(() => BlueprintDocument.fromJson(j), throwsFormatException);
    }
  });
  test('same ID conflict does not overwrite unrelated or corrupted object', () {
    final j =
        jsonDecode(jsonEncode(_create().toJson())) as Map<String, dynamic>;
    j['architecture']['components'][0]['attributes']['extra'] = 'canary';
    final conflict = BlueprintDocument.fromJson(j);
    expect(
        () => const MonitorRequirementUseCase()
            .apply(conflict, MonitorSchema.parse('{}')),
        throwsA(isA<ProjectGenerationException>()));
    expect(
        conflict.architecture.components.single.attributes['extra'], 'canary');
    expect(
        () => const MonitorRequirementUseCase().apply(
            BlueprintDocument(
                project: _empty.project,
                architecture: ArchitectureBlueprint(roles: [monitorOwner])),
            MonitorSchema.parse('{}')),
        throwsA(isA<ProjectGenerationException>()));
  });
}
