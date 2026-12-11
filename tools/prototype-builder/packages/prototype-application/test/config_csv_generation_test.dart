import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  _schemaTests();
  _blueprintTests();
}

const _empty =
    BlueprintDocument(project: ProjectSpec(id: 'config', name: 'Config'));

BlueprintDocument _create() => const ConfigCsvRequirementUseCase()
    .apply(_empty, ConfigCsvSchema.parse(configCsvExample));

GenerationReadiness _check(BlueprintDocument b) =>
    const GenerationReadinessUseCase().check(
        blueprint: b,
        plan: const PrototypeComposer().compose(
            CompositionInput(blueprint: b, catalog: builtInCatalog())));

/// schema 格式、类型与引用规则。
void _schemaTests() {
  test('explicit schema roundtrip, readiness, contract and source closure', () {
    final b = _create();
    expect(ConfigCsvPlan.resolve(b).blockers, isEmpty);
    expect(_check(b).blockers.map((e) => e.message), isEmpty);
    expect(_check(BlueprintDocument.fromJson(b.toJson())).profileId,
        configCsvProfileId);
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: b, catalog: builtInCatalog()));
    expect(plan.dependencies.nodes.map((n) => n.id),
        contains('module.zero-hot-update'));
    expect(plan.contracts.single.resourceBudget['tables'], 16);
  });
  test(
      'schema rejects injection, reserved names, collisions, unknown fields and bad references',
      () {
    void invalid(void Function(Map<String, dynamic>) edit) {
      final j = jsonDecode(configCsvExample) as Map<String, dynamic>;
      edit(j);
      expect(() => ConfigCsvSchema.parse(jsonEncode(j)),
          throwsA(isA<ProjectGenerationException>()));
    }

    for (final name in [
      'class',
      'getClass',
      'notify',
      'con',
      'COM1',
      'x;evil',
      '汉字',
      'a' * 49
    ]) {
      invalid((j) => j['tables'][0]['name'] = name);
    }
    invalid((j) => j['tables'][1]['name'] = 'Kinds');
    invalid((j) => j['tables'][1]['file'] = 'Kinds.csv');
    invalid((j) => j['tables'][0]['file'] = '../kinds.csv');
    invalid((j) => j['tables'][0]['fields'][0]['type'] = 'float');
    invalid((j) => j['tables'][0]['fields'][0]['nullable'] = true);
    invalid((j) => j['tables'][0]['primary'] = 'missing');
    invalid((j) => j['tables'][1]['fields'][1]['target'] = 'config.nope');
    invalid((j) => j['tables'][1]['fields'][1]['type'] = 'int64');
    invalid(
        (j) => j['tables'][0]['fields'].add({'name': 'ID', 'type': 'int32'}));
    invalid((j) => j['unknown'] = true);
    invalid((j) => j['tables'] = []);
    invalid((j) => j['tables'] = List.filled(17, j['tables'][0]));
    invalid((j) => j['tables'][0]['fields'] =
        List.filled(33, {'name': 'id', 'type': 'int32'}));
    expect(() => ConfigCsvSchema.parse(' ' * 262145),
        throwsA(isA<ProjectGenerationException>()));
  });
  test('self and cyclic scalar references allowed; immutable schema', () {
    final s = ConfigCsvSchema.parse(
        '{"tables":[{"name":"nodes","file":"nodes.csv","primary":"id","fields":[{"name":"id","type":"string","target":"config.nodes"}]}]}');
    expect(s.tables.single.key.target, 'config.nodes');
    expect(() => s.tables.clear(), throwsUnsupportedError);
    expect(() => s.tables.single.fields.clear(), throwsUnsupportedError);
  });
}

/// 蓝图就绪门禁及重编辑所有权。
void _blueprintTests() {
  test(
      'unknown blueprint policy, unconfirmed requirement and mixed profiles blocked',
      () {
    void invalid(void Function(Map<String, dynamic>) edit) {
      final j =
          jsonDecode(jsonEncode(_create().toJson())) as Map<String, dynamic>;
      edit(j);
      expect(_check(BlueprintDocument.fromJson(j)).ready, isFalse);
    }

    invalid((j) => j['architecture']['configSets'][0]['attributes']
        ['publication'] = 'online');
    invalid((j) => j['architecture']['configSets'][0]['attributes']['schema']
        ['extra'] = true);
    invalid((j) => j['requirements']['nodes'][0]['decision'] = 'pending');
    invalid((j) => j['requirements']['nodes'][0]['attributes']['contract']
        ['resourceBudget']['rows'] = 10001);
    invalid((j) => j['requirements']['acceptanceCases'] = []);
    invalid((j) => j['extensions']['extra'] = true);
    final mixed = const ConfigCsvRequirementUseCase().apply(
        const RpcQueryRequirementUseCase().apply(_empty),
        ConfigCsvSchema.parse(configCsvExample));
    expect(mixed.requirements.nodes.length, 2);
    expect(_check(mixed).ready, isFalse);
  });
  test('re-edit only owns declared tables and preserves external design', () {
    final first = _create();
    final next = const ConfigCsvRequirementUseCase().apply(
        first,
        ConfigCsvSchema.parse(
            '{"tables":[{"name":"levels","file":"levels.csv","primary":"key","fields":[{"name":"key","type":"string"}]}]}'));
    expect(next.architecture.configSets.single.id, 'config.levels');
    expect(_check(next).ready, isTrue);
    expect(
        () => const ConfigCsvRequirementUseCase().apply(
            BlueprintDocument(
                project: _empty.project,
                architecture: ArchitectureBlueprint(configSets: [
                  ConfigCsvSchema.parse(configCsvExample)
                      .tables
                      .first
                      .toObject()
                ])),
            ConfigCsvSchema.parse(configCsvExample)),
        throwsA(isA<ProjectGenerationException>()));
  });
}
