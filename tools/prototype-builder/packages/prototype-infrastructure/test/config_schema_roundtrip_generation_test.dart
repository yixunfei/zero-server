import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

/// 无修改重导入必须保持实际工程全部字节，并保留用户文件和冲突保护。
void main() {
  const codec = BlueprintCodec();
  const empty = BlueprintDocument(
      project: ProjectSpec(id: 'roundtrip', name: 'Roundtrip'));
  final raw = jsonDecode(configCsvExample) as Map<String, dynamic>;
  (raw['tables'] as List)
      .sort((a, b) => (b['name'] as String).compareTo(a['name'] as String));
  final config = ConfigCsvSchema.parse(jsonEncode(raw));
  final builders = <String, BlueprintDocument Function(ConfigCsvSchema)>{
    configCsvProfileId: (c) =>
        const ConfigCsvRequirementUseCase().apply(empty, c),
    configMonitorProfileId: (c) => const ConfigMonitorRequirementUseCase()
        .apply(empty, c, MonitorSchema.parse('{}')),
    configOperationsProfileId: (c) => const ConfigOperationsRequirementUseCase()
        .apply(empty, c, LocalOperationsSchema.parse('{}')),
  };
  for (final entry in builders.entries) {
    test('${entry.key}: exported schema regenerates all bytes identically',
        () async {
      final root =
          await Directory.systemTemp.createTemp('zero-schema-roundtrip-');
      addTearDown(() => root.delete(recursive: true));
      final service = RepositoryGenerationService();
      Future<void> generate(BlueprintDocument b) => service.generate(
          repositoryRoot: Directory('../../../..').absolute.path,
          outputDirectory: root.path,
          blueprint: b,
          catalog: builtInCatalog());
      final original = entry.value(config);
      await generate(original);
      final before = <String, List<int>>{};
      await for (final file in root.list(recursive: true)) {
        if (file is File)
          before[path.relative(file.path, from: root.path)] =
              await file.readAsBytes();
      }
      final exported = ConfigCsvSchema.parse(
          await File('${root.path}/config-schema.json').readAsString());
      final next = entry.value(exported);
      expect(codec.encode(original), codec.encode(next));
      final user =
          File('${root.path}/src/main/java/example/UserExtension.java');
      await user.parent.create(recursive: true);
      await user.writeAsString(
          'package example; public final class UserExtension {}');
      final userBytes = await user.readAsBytes();
      await generate(next);
      for (final file in before.entries) {
        expect(await File(path.join(root.path, file.key)).readAsBytes(),
            file.value,
            reason: file.key);
      }
      expect(await user.readAsBytes(), userBytes);
      final readme = File('${root.path}/README.md');
      await readme.writeAsString('user edit');
      await expectLater(
          generate(next), throwsA(isA<ProjectGenerationException>()));
      expect(await readme.readAsString(), 'user edit');
      expect(await user.readAsBytes(), userBytes);
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
