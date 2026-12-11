import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  const empty = BlueprintDocument(
      project:
          ProjectSpec(id: 'network-memory-data', name: 'Network memory data'));
  final combined = const NetworkMemoryDataRequirementUseCase()
      .apply(empty, ['tcp', 'websocket']);
  final network = const NetworkProbeRequirementUseCase().apply(empty, ['tcp']);
  final source = Directory('../../../..').absolute.path;
  test('real source, switching, user preservation and managed conflict',
      () async {
    final output =
        await Directory.systemTemp.createTemp('zero-network-memory-data-');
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
      'zero-rpc',
      'zero-data-mongo',
      'zero-monitor',
      'zero-hot-update',
      'zero-gm'
    ]) {
      expect(manifest, isNot(contains('"$absent"')));
    }
    final saved = const BlueprintCodec()
        .decode(await File('${output.path}/blueprint.json').readAsString());
    await generate(saved);
    final user = File('${output.path}/src/main/java/example/Extension.java');
    await user.parent.create(recursive: true);
    await user
        .writeAsString('package example; public final class Extension {}');
    for (final b in [network, combined]) {
      await generate(b);
      expect(await user.readAsString(), contains('Extension'));
      expect(
          await File(
                  '${output.path}/src/main/java/group/zn/zero/prototype/NetworkMemoryDataMain.java')
              .exists(),
          b == combined);
      expect(await File('${output.path}/vendor/zero-data-json/src/main/java/group/zn/zero/data/json/JsonDocumentApi.java').exists(),
          b == combined);
    }
    final readme = File('${output.path}/README.md');
    await readme.writeAsString('user edit');
    await expectLater(
        generate(network), throwsA(isA<ProjectGenerationException>()));
    expect(await readme.readAsString(), 'user edit');
    expect(await user.exists(), isTrue);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
