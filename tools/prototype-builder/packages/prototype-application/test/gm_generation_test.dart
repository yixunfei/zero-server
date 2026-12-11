import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

const empty = BlueprintDocument(project: ProjectSpec(id: 'gm', name: 'GM'));
BlueprintDocument create() => const GmMaintenanceRequirementUseCase()
    .apply(empty, GmMaintenanceSchema.parse('{}'));
GenerationReadiness check(BlueprintDocument b) =>
    const GenerationReadinessUseCase().check(
        blueprint: b,
        plan: const PrototypeComposer().compose(
            CompositionInput(blueprint: b, catalog: builtInCatalog())));

/// 固定契约准入与原始字段拒绝。
void main() {
  test('roundtrip, exact contract and editable schema', () {
    final b =
        BlueprintDocument.fromJson(jsonDecode(jsonEncode(create().toJson())));
    expect(check(b).profileId, gmMaintenanceProfileId);
    final updated = const GmMaintenanceRequirementUseCase()
        .apply(b, GmMaintenanceSchema.parse('{"httpPort":65535}'));
    expect(check(updated).ready, isTrue);
    expect(GmMaintenancePlan.resolve(updated).schema!.httpPort, 65535);
  });
  test('invalid and secret-bearing schema rejected', () {
    expect(() => GmMaintenanceSchema.parse('{"httpPort":1,"httpPort":2}'),
        throwsA(isA<ProjectGenerationException>()));
    for (final text in [
      '[]',
      'null',
      '{"token":"secret"}',
      '{"httpPort":null}',
      '{"httpPort":true}',
      '{"httpPort":1.0}',
      '{"httpPort":-1}',
      '{"httpPort":65536}',
      ' ' * 16385
    ]) {
      expect(() => GmMaintenanceSchema.parse(text),
          throwsA(isA<ProjectGenerationException>()));
    }
  });
  test('mixed or mutated contracts fail closed', () {
    final mixed = const MonitorRequirementUseCase()
        .apply(create(), MonitorSchema.parse('{}'));
    expect(check(mixed).ready, isFalse);
    for (final change in <void Function(Map<String, dynamic>)>[
      (j) => j['architecture']['components'][0]['attributes']['extra'] = true,
      (j) => j['requirements']['nodes'][0]['attributes']['contract']
          ['resourceBudget']['connections'] = 1000,
      (j) => j['requirements']['nodes'][0]['decision'] = 'pending',
      (j) => j['requirements']['acceptanceCases'].removeLast(),
      (j) => j['architecture']['roles'][0]['refs'] = ['unknown'],
    ]) {
      final j =
          jsonDecode(jsonEncode(create().toJson())) as Map<String, dynamic>;
      change(j);
      expect(check(BlueprintDocument.fromJson(j)).ready, isFalse);
    }
  });
  test('raw unknown fields are never silently discarded', () {
    for (final target in ['root', 'project', 'status', 'component']) {
      final j =
          jsonDecode(jsonEncode(create().toJson())) as Map<String, dynamic>;
      final Map object = switch (target) {
        'root' => j,
        'project' => j['project'],
        'status' => j['project']['status'],
        _ => j['architecture']['components'][0]
      };
      object['unknown'] = true;
      expect(() => BlueprintDocument.fromJson(j), throwsFormatException);
    }
  });
}
