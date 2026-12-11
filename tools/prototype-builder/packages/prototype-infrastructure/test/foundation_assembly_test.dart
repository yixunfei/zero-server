import 'dart:io';
import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';
import 'package:prototype_infrastructure/src/config_csv_sources.dart';
import 'package:prototype_infrastructure/src/monitor_sources.dart';
import 'package:prototype_infrastructure/src/monitor_renderer.dart';

/// 检查真实来源、受管文件切换和失败不写入，而非仅验证模板子串。
void main() {
  const empty =
      BlueprintDocument(project: ProjectSpec(id: 'assembly', name: 'Assembly'));
  final csv = ConfigCsvSchema.parse(configCsvExample);
  final config = const ConfigCsvRequirementUseCase().apply(empty, csv);
  final monitor =
      const MonitorRequirementUseCase().apply(empty, MonitorSchema.parse('{}'));
  final combined = const ConfigOperationsRequirementUseCase()
      .apply(empty, csv, LocalOperationsSchema.parse('{}'));
  final source = Directory('../../../..').absolute.path;
  final catalog = builtInCatalog();

  test(
      'switch config, monitor and contracted combination preserves user files and removes disabled contributions',
      () async {
    final output =
        await Directory.systemTemp.createTemp('zero-foundation-switch-');
    addTearDown(() => output.delete(recursive: true));
    final generator = RepositoryGenerationService();
    Future<void> generate(BlueprintDocument b) => generator.generate(
        repositoryRoot: source,
        outputDirectory: output.path,
        blueprint: b,
        catalog: catalog);
    await generate(combined);
    final user =
        File('${output.path}/src/main/java/example/UserExtension.java');
    await user.parent.create(recursive: true);
    await user
        .writeAsString('package example; public final class UserExtension {}');
    final original = await user.readAsBytes();
    for (final b in [monitor, config, combined, config, monitor]) {
      await generate(b);
      expect(await user.readAsBytes(), original);
      final hasConfig = b != monitor;
      final hasMonitor = b != config;
      expect(
          await File('${output.path}/config-schema.json').exists(), hasConfig);
      expect(await File('${output.path}/observability/rules.yml').exists(),
          hasMonitor);
      expect(
          await File(
                  '${output.path}/src/main/java/group/zn/zero/prototype/ops/ConfigOperationsMain.java')
              .exists(),
          b == combined);
      final ownership = jsonDecode(
          await File('${output.path}/reports/file-ownership.json')
              .readAsString());
      final paths = (ownership['files'] as List).map((f) => f['path']).toList();
      expect(paths.toSet().length, paths.length);
      for (final path in paths) {
        expect(await File('${output.path}/$path').exists(), isTrue,
            reason: path);
      }
      final pom = await File('${output.path}/pom.xml').readAsString();
      expect(pom.contains('<artifactId>commons-csv</artifactId>'), hasConfig);
      if (b == monitor) {
        final directory = Directory('${output.path}/vendor/zero-hot-update');
        if (await directory.exists()) {
          expect(
              await directory
                  .list(recursive: true)
                  .where((e) => e is File)
                  .toList(),
              isEmpty);
        }
      }
    }
    final readme = File('${output.path}/README.md');
    await readme.writeAsString('user-modified');
    await expectLater(
        generate(combined), throwsA(isA<ProjectGenerationException>()));
    expect(await readme.readAsString(), 'user-modified');
    expect(await user.readAsBytes(), original);
    expect(await File('${output.path}/config-schema.json').exists(), isFalse);
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('unsupported independent-profile mix fails before touching output',
      () async {
    final output =
        await Directory.systemTemp.createTemp('zero-foundation-invalid-');
    addTearDown(() => output.delete(recursive: true));
    final mixed = const MonitorRequirementUseCase()
        .apply(config, MonitorSchema.parse('{}'));
    await expectLater(
        RepositoryGenerationService().generate(
            repositoryRoot: source,
            outputDirectory: output.path,
            blueprint: mixed,
            catalog: catalog),
        throwsA(isA<ProjectGenerationException>()));
    expect(await output.list().toList(), isEmpty);
  });

  test('standalone renderers reject duplicate snapshot modules and files',
      () async {
    for (final b in [config, monitor]) {
      final isConfig = b == config;
      final snapshot = await RepositorySourceLoader(
              modules: isConfig
                  ? configCsvRepositoryModules
                  : monitorRepositoryModules)
          .load(source, selected: [
        isConfig ? 'zero-hot-update' : 'zero-monitor',
        'zero-runtime-bootstrap'
      ]);
      final plan = const PrototypeComposer()
          .compose(CompositionInput(blueprint: b, catalog: catalog));
      for (final bad in [
        RepositorySourceSnapshot([...snapshot.modules, snapshot.modules.first],
            snapshot.files, snapshot.manifest),
        RepositorySourceSnapshot(snapshot.modules,
            [...snapshot.files, snapshot.files.first], snapshot.manifest),
      ]) {
        final ProjectRendererPort renderer = isConfig
            ? ConfigCsvProjectRenderer(bad)
            : MonitorProjectRenderer(bad);
        expect(() => renderer.render(b, plan, catalog),
            throwsA(isA<ProjectGenerationException>()));
      }
    }
  });
}
