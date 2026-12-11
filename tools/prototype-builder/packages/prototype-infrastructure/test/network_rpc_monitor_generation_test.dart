import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  const empty = BlueprintDocument(
      project: ProjectSpec(id: 'network-rpc-monitor', name: 'Network monitor'));
  final schema = MonitorSchema.parse('{}');
  final combined = const NetworkRpcMonitorRequirementUseCase()
      .apply(empty, ['tcp', 'websocket'], schema);
  final network = const NetworkProbeRequirementUseCase().apply(empty, ['tcp']);
  final monitor = const MonitorRequirementUseCase().apply(empty, schema);
  final rpc = const NetworkRpcQueryRequirementUseCase().apply(empty, ['tcp']);
  final source = Directory('../../../..').absolute.path;
  test('real source, switching, user preservation and managed conflict',
      () async {
    final output =
        await Directory.systemTemp.createTemp('zero-network-rpc-monitor-');
    addTearDown(() => output.delete(recursive: true));
    Future<void> generate(BlueprintDocument b) =>
        RepositoryGenerationService().generate(
            repositoryRoot: source,
            outputDirectory: output.path,
            blueprint: b,
            catalog: builtInCatalog());
    await generate(combined);
    final manifest = await File('${output.path}/reports/repository-source.json')
        .readAsString();
    for (final absent in [
      'zero-net-probe',
      'zero-net-kcp',
      'zero-data'
    ]) {
      expect(manifest, isNot(contains('"$absent"')));
    }
    expect(manifest, contains('"zero-rpc-query"'));
    expect(manifest, contains('"zero-log"'));
    final saved = const BlueprintCodec()
        .decode(await File('${output.path}/blueprint.json').readAsString());
    await generate(saved);
    final user = File('${output.path}/src/main/java/example/Extension.java');
    await user.parent.create(recursive: true);
    await user
        .writeAsString('package example; public final class Extension {}');
    for (final b in [network, monitor, rpc, combined]) {
      await generate(b);
      expect(await user.readAsString(), contains('Extension'));
      final logSources = Directory('${output.path}/vendor/zero-log');
      final hasLogFiles = await logSources.exists() &&
          !await logSources.list(recursive: true).where((e) => e is File).isEmpty;
      expect(hasLogFiles, b == rpc || b == combined);
      expect(
          await File(
                  '${output.path}/src/main/java/group/zn/zero/prototype/NetworkRpcMonitorMain.java')
              .exists(),
          b == combined);
      expect(await File('${output.path}/observability/rules.yml').exists(),
          b == monitor || b == combined);
    }
    final readme = File('${output.path}/README.md');
    await readme.writeAsString('user edit');
    await expectLater(
        generate(network), throwsA(isA<ProjectGenerationException>()));
    expect(await readme.readAsString(), 'user edit');
    expect(await user.exists(), isTrue);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
