import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 配置编辑器从规范蓝图回填schema后，无修改提交应保持设计字节稳定。
void main() {
  const codec = BlueprintCodec();
  const empty = BlueprintDocument(
      project: ProjectSpec(id: 'roundtrip', name: 'Roundtrip'));
  final raw = jsonDecode(configCsvExample) as Map<String, dynamic>;
  (raw['tables'] as List)
      .sort((a, b) => (b['name'] as String).compareTo(a['name'] as String));
  final config = ConfigCsvSchema.parse(jsonEncode(raw));
  final builders =
      <String, BlueprintDocument Function(BlueprintDocument, ConfigCsvSchema)>{
    configCsvProfileId: (b, c) =>
        const ConfigCsvRequirementUseCase().apply(b, c),
    configMonitorProfileId: (b, c) => const ConfigMonitorRequirementUseCase()
        .apply(b, c, MonitorSchema.parse('{}')),
    configOperationsProfileId: (b, c) =>
        const ConfigOperationsRequirementUseCase()
            .apply(b, c, LocalOperationsSchema.parse('{}')),
  };
  for (final entry in builders.entries) {
    List<String> blockers(BlueprintDocument b) => switch (entry.key) {
          configCsvProfileId => ConfigCsvPlan.resolve(b).blockers,
          configMonitorProfileId => ConfigMonitorPlan.resolve(b).blockers,
          _ => ConfigOperationsPlan.resolve(b).blockers,
        };
    test('${entry.key}: legacy reference order accepted; invalid sets rejected',
        () {
      final original = entry.value(empty, config);
      BlueprintDocument withReferences(List<String> refs) {
        final json =
            jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>;
        json['requirements']['nodes'][0]['attributes']['configSetRefs'] = refs;
        return BlueprintDocument.fromJson(json);
      }

      final refs = config.tables.map((t) => t.id).toList()..sort();
      final legacy = withReferences(refs.reversed.toList());
      expect(blockers(legacy), isEmpty);
      expect(codec.encode(entry.value(legacy, config)), codec.encode(original));
      for (final invalid in [
        [...refs, refs.first],
        [...refs.take(1), 'config.unknown'],
        refs.take(1).toList(),
      ]) {
        expect(blockers(withReferences(invalid)), isNotEmpty);
      }
    });
    test('${entry.key}: unchanged schema edit preserves canonical blueprint',
        () {
      final original = entry.value(empty, config);
      final imported = BlueprintDocument.fromJson(codec.normalize(original));
      final exported = ConfigCsvSchema.fromObjects(
          imported.architecture.configSets,
          live: entry.key == configOperationsProfileId);
      final reapplied =
          entry.value(imported, ConfigCsvSchema.parse(exported.toText()));
      expect(codec.encode(reapplied), codec.encode(original));
      // 字段决定CSV列与Java record参数位置，不能被此次规范化排序。
      for (final table in config.tables) {
        expect(
            exported.tables
                .singleWhere((t) => t.id == table.id)
                .fields
                .map((f) => f.name),
            table.fields.map((f) => f.name));
      }
    });
  }
}
