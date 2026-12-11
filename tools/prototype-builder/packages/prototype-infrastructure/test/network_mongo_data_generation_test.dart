import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  const empty = BlueprintDocument(
      project:
          ProjectSpec(id: 'network-mongo-data', name: 'Network MongoDB data'));
  final combined = const NetworkMongoDataRequirementUseCase()
      .apply(empty, ['tcp', 'websocket']);
  final network = const NetworkProbeRequirementUseCase().apply(empty, ['tcp']);
  final source = Directory('../../../..').absolute.path;
  test('real source, switching, user preservation and managed conflict',
      () async {
    final output =
        await Directory.systemTemp.createTemp('zero-network-mongo-data-');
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
    for (final present in [
      'zero-net',
      'zero-data-json',
      'zero-data-mongo',
      'zero-runtime-bootstrap'
    ]) {
      expect(manifest, contains('"$present"'));
    }
    final pom = await File('${output.path}/pom.xml').readAsString();
    expect(pom, contains('<artifactId>mongodb-driver-sync</artifactId>'));
    expect(pom, isNot(contains('<artifactId>HikariCP</artifactId>')));
    expect(pom, contains('<artifactId>slf4j-simple</artifactId>'));
    expect(pom, contains('<version>2.0.17</version>'));
    final main = await File(
            '${output.path}/src/main/java/group/zn/zero/prototype/NetworkMongoDataMain.java')
        .readAsString();
    expect(main,
        contains('createBoundedClient(settings, Duration.ofSeconds(2), 8)'));
    expect(main.indexOf('store.findById'),
        lessThan(main.indexOf('factory.apply(api)')));
    expect(main, isNot(contains('new BoundedDocumentMemoryStore')));
    for (final absent in [
      'zero-net-probe',
      'zero-net-kcp',
      'zero-rpc',
      'zero-data-postgresql',
      'zero-game',
      'zero-player',
      'zero-wallet',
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
                  '${output.path}/src/main/java/group/zn/zero/prototype/NetworkMongoDataMain.java')
              .exists(),
          b == combined);
      expect(
          await File(
                  '${output.path}/vendor/zero-data-json/src/main/java/group/zn/zero/data/json/JsonDocumentApi.java')
              .exists(),
          b == combined);
      expect(
          await File(
                  '${output.path}/vendor/zero-data-mongo/src/main/java/group/zn/zero/data/mongo/MongoDataAdapter.java')
              .exists(),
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
