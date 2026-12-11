import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_application/src/generation_contract_comparison.dart';
import 'package:test/test.dart';

/// 模拟工作台导出再导入的真实 codec，不手工恢复旧集合顺序。
BlueprintDocument _roundTrip(BlueprintDocument blueprint) =>
    const BlueprintCodec().decode(const BlueprintCodec().encode(blueprint));

/// 使用各 profile 的正式需求入口，保留两张配置表的非 ID 排序。
Map<String, BlueprintDocument> _profiles() {
  const base = BlueprintDocument(
      project: ProjectSpec(id: 'design-roundtrip', name: '设计资料往返'));
  final config = ConfigCsvSchema.parse(configCsvExample);
  final operations = LocalOperationsSchema.parse('{}');
  return {
    configCsvProfileId: const ConfigCsvRequirementUseCase().apply(base, config),
    monitorProfileId: const MonitorRequirementUseCase()
        .apply(base, MonitorSchema.parse('{}')),
    gmMaintenanceProfileId: const GmMaintenanceRequirementUseCase()
        .apply(base, GmMaintenanceSchema.parse('{}')),
    localOperationsProfileId:
        const LocalOperationsRequirementUseCase().apply(base, operations),
    configOperationsProfileId: const ConfigOperationsRequirementUseCase()
        .apply(base, config, operations),
  };
}

/// 走与 UI 相同的共享准入；失败时输出具体诊断。
GenerationReadiness _readiness(BlueprintDocument blueprint) {
  final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
  return const GenerationReadinessUseCase()
      .check(blueprint: blueprint, plan: plan);
}

void main() {
  final profiles = _profiles();
  for (final entry in profiles.entries) {
    test('${entry.key} accepts UI export and reimport', () {
      final result = _readiness(_roundTrip(entry.value));
      expect(result.blockers.map((issue) => issue.message), isEmpty);
      expect(result.profileId, entry.key);
    });
  }
  _fixedAcceptanceTests(profiles);
  _configurationReferenceTests(profiles);
  _orderedContractTests();
}

/// 固定验收只允许集合重排，不能删除、重复、增加或篡改具体案例。
void _fixedAcceptanceTests(Map<String, BlueprintDocument> profiles) {
  for (final entry
      in profiles.entries.where((e) => e.key != configCsvProfileId)) {
    for (final mutation in [
      'missing',
      'duplicate',
      'unknown',
      'steps',
      'owner'
    ]) {
      test('${entry.key} rejects $mutation acceptance after import', () {
        final json = jsonDecode(const BlueprintCodec().encode(entry.value))
            as Map<String, dynamic>;
        final cases = (json['requirements'] as Map)['acceptanceCases'] as List;
        switch (mutation) {
          case 'missing':
            cases.removeLast();
          case 'duplicate':
            cases[1] = Map<String, dynamic>.from(cases.first as Map);
          case 'unknown':
            cases.add({...cases.first as Map, 'id': 'unreviewed.case'});
          case 'steps':
            (cases.first as Map)['steps'] = ['changed behavior'];
          case 'owner':
            (cases.first as Map)['requirementRef'] = 'other.requirement';
        }
        expect(_readiness(BlueprintDocument.fromJson(json)).ready, isFalse);
      });
    }
  }
}

/// 配置引用顺序不能伪造缺失、重复、额外或非字符串引用。
void _configurationReferenceTests(Map<String, BlueprintDocument> profiles) {
  for (final profile in [configCsvProfileId, configOperationsProfileId]) {
    for (final mutation in [
      'reverse',
      'missing',
      'duplicate',
      'unknown',
      'type'
    ]) {
      test('$profile validates $mutation configSetRefs after import', () {
        final json =
            jsonDecode(const BlueprintCodec().encode(profiles[profile]!))
                as Map<String, dynamic>;
        final nodes = (json['requirements'] as Map)['nodes'] as List;
        final attributes = (nodes.single as Map)['attributes'] as Map;
        final refs = List<Object>.from(attributes['configSetRefs'] as List);
        attributes['configSetRefs'] = switch (mutation) {
          'reverse' => refs.reversed.toList(),
          'missing' => refs.take(1).toList(),
          'duplicate' => [refs.first, refs.first],
          'unknown' => [refs.first, 'config.unknown'],
          _ => [refs.first, 1],
        };
        expect(_readiness(BlueprintDocument.fromJson(json)).ready,
            mutation == 'reverse');
      });
    }
  }
}

/// 过程顺序属于业务契约，不随对象集合排序放宽。
void _orderedContractTests() {
  const expected = [
    {
      'id': 'scenario',
      'steps': ['approve', 'publish'],
      'assertions': ['same']
    }
  ];
  test('contract comparison preserves ordered steps and rejects duplicate IDs',
      () {
    expect(
        sameIdentifiedContractObjects([
          {
            'id': 'scenario',
            'steps': ['publish', 'approve'],
            'assertions': ['same']
          }
        ], expected),
        isFalse);
    expect(
        sameIdentifiedContractObjects([expected.single, expected.single],
            [expected.single, expected.single]),
        isFalse);
    expect(sameContractReferences(['a', 'a'], ['a', 'a']), isFalse);
  });
}
