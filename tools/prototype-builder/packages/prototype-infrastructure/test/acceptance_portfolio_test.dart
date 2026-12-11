import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/acceptance_portfolio_cases.dart';
import '../tool/generate_acceptance_portfolio.dart' as portfolio;

const _secret = 'injected-error-canary-secret';

/// 只替换生成端口；真实安全writer与磁盘摘要仍实际执行，不涉及Java/provider。
class _FakeService extends RepositoryGenerationService {
  final List<AcceptancePortfolioCase> cases;
  final bool failSecond;
  final bool alterManifest;
  final calls = <String>[];
  _FakeService(this.cases,
      {this.failSecond = false, this.alterManifest = false});

  @override
  Future<ProjectWriteReport> generate(
      {required String repositoryRoot,
      required String outputDirectory,
      required BlueprintDocument blueprint,
      required CatalogSnapshot catalog}) async {
    calls.add(outputDirectory);
    if (failSecond && calls.length == 2) {
      await Directory(outputDirectory).create(recursive: true);
      await File(path.join(outputDirectory, 'partial-marker.txt'))
          .writeAsString('keep failed scene');
      throw const ProjectGenerationException(_secret);
    }
    final sample = cases
        .singleWhere((v) => v.blueprint.project.id == blueprint.project.id);
    const vendorPath = 'vendor/sample/Fixture.java';
    const vendor = 'package fixture; class Fixture {}';
    final source = jsonEncode({
      'snapshotSha256': 'a' * 64,
      'files': [
        {
          'outputPath': vendorPath,
          'sha256': sha256.convert(utf8.encode(vendor)).toString()
        }
      ]
    });
    final result = await SafeProjectWriter().write(
        outputDirectory,
        GeneratedProject(
            projectId: blueprint.project.id,
            profileId: sample.profileId,
            files: [
              const GeneratedProjectFile(
                  path: vendorPath, contents: vendor, sourceRef: 'fixture'),
              GeneratedProjectFile(
                  path: 'blueprint.json',
                  contents: const BlueprintCodec().encode(blueprint),
                  sourceRef: 'fixture'),
              GeneratedProjectFile(
                  path: 'reports/repository-source.json',
                  contents: source,
                  sourceRef: 'fixture'),
              const GeneratedProjectFile(
                  path: 'reports/file-ownership.json',
                  contents: '{"fixture":"test-only"}',
                  sourceRef: 'fixture'),
            ]));
    if (alterManifest) {
      await File(path.join(path.dirname(outputDirectory), 'portfolio.json'))
          .writeAsString('external manifest edit');
    }
    return result;
  }
}

Future<Directory> _workspace() async {
  final temp = await Directory.systemTemp.createTemp('zero-portfolio-test-');
  addTearDown(() async {
    final realTemp = await temp.resolveSymbolicLinks();
    final allowed = await Directory.systemTemp.resolveSymbolicLinks();
    expect(path.isWithin(allowed, realTemp), isTrue);
    await temp.delete(recursive: true);
  });
  return temp;
}

void main() {
  test(
      'finite portfolio has 40 samples/36 admitted profiles and selected variants',
      () {
    final cases = acceptancePortfolioCases();
    final catalog = builtInCatalog();
    expect(cases, hasLength(40));
    expect(cases.map((v) => v.profileId).toSet(), hasLength(36));
    expect(cases.map((v) => v.directory).toSet(), hasLength(cases.length));
    for (final sample in cases) {
      final plan = const PrototypeComposer().compose(
          CompositionInput(blueprint: sample.blueprint, catalog: catalog));
      final readiness = const GenerationReadinessUseCase()
          .check(blueprint: sample.blueprint, plan: plan);
      expect(readiness.ready, isTrue,
          reason: '${sample.directory}: ${readiness.summary}');
      expect(readiness.profileId, sample.profileId);
      if (sample.profileId.startsWith('network.')) {
        expect(sample.variant, 'both');
        expect(
            sample.blueprint.requirements.nodes.single.attributes['transports'],
            ['tcp', 'websocket']);
      }
      if (usesAccountAccess(sample.blueprint)) {
        expect(const RuntimeProfileSupport().sessionTtlMillis(sample.blueprint),
            10000);
      }
    }
    for (final profile in [
      genericJsonDataProfileId,
      genericPostgresqlDataProfileId,
      genericMongoDataProfileId,
      genericRedisDataProfileId
    ]) {
      expect(
          cases
              .where((v) => v.profileId == profile)
              .map((v) => v.variant)
              .toSet(),
          {'http', 'in-process'});
    }
    expect(cases.where((v) => ownerStateProfileIds.contains(v.profileId)),
        hasLength(2));
  });

  test(
      'existing, overlapping and linked source/output are rejected before generation',
      () async {
    final temp = await _workspace();
    final source = await Directory(path.join(temp.path, 'source')).create();
    final cases = acceptancePortfolioCases().take(1).toList();
    final service = _FakeService(cases);
    final existing = await Directory(path.join(temp.path, 'existing')).create();
    final sentinel = File(path.join(existing.path, 'user.txt'));
    await sentinel.writeAsString('keep');
    for (final target in [
      source.path,
      temp.path,
      path.join(source.path, 'inside'),
      existing.path
    ]) {
      await expectLater(
          portfolio.AcceptancePortfolioGenerator(service: service, cases: cases)
              .generate(source.path, target),
          throwsFormatException);
    }
    expect(await sentinel.readAsString(), 'keep');
    expect(service.calls, isEmpty);
    final alias = path.join(temp.path, 'alias');
    if (Platform.isWindows) {
      final result =
          await Process.run('cmd', ['/c', 'mklink', '/J', alias, source.path]);
      expect(result.exitCode, 0,
          reason:
              'test-owned junction must be created to verify real rejection');
    } else {
      await Link(alias).create(source.path);
    }
    await expectLater(
        portfolio.AcceptancePortfolioGenerator(service: service, cases: cases)
            .generate(source.path, path.join(alias, 'portfolio')),
        throwsFormatException);
    await expectLater(
        portfolio.AcceptancePortfolioGenerator(service: service, cases: cases)
            .generate(alias, path.join(temp.path, 'fresh')),
        throwsFormatException);
    expect(service.calls, isEmpty);
    expect(
        await Directory(path.join(source.path, 'portfolio')).exists(), isFalse);
    await Link(alias).delete();
  });

  test(
      'per-sample failures preserve successful/partial scenes and continue independent entries',
      () async {
    final temp = await _workspace();
    final source = await Directory(path.join(temp.path, 'source')).create();
    final cases = acceptancePortfolioCases().take(3).toList();
    final service = _FakeService(cases, failSecond: true);
    final runner =
        portfolio.AcceptancePortfolioGenerator(service: service, cases: cases);
    final target = path.join(temp.path, 'portfolio');
    final report = await runner.generate(source.path, target);
    expect(report['generated'], 2);
    expect(report['failed'], 1);
    expect(report['exitCode'], 1);
    expect(report['status'], 'generation-completed-with-failures');
    final entries = report['entries'] as List;
    expect(entries.map((v) => v['generation']).toList(), [
      'generated-and-hash-verified',
      'failed',
      'generated-and-hash-verified'
    ]);
    expect(
        await File(path.join(target, cases[1].directory, 'partial-marker.txt'))
            .readAsString(),
        'keep failed scene');
    expect(service.calls, hasLength(3));
    for (final entry in [entries.first, entries.last]) {
      expect(entry['build'], 'not-executed');
      expect(entry['runtime'], 'not-executed');
      expect(entry['sourceSnapshotSha256'], 'a' * 64);
      expect(entry['blueprintSha256'], matches(RegExp(r'^[a-f0-9]{64}$')));
      expect(entry['ownershipSha256'], matches(RegExp(r'^[a-f0-9]{64}$')));
      expect(entry['actualProfileId'], entry['profileId']);
    }
    final saved = await File(runner.manifestPath!).readAsString();
    expect(saved, isNot(contains(_secret)));
    expect(jsonDecode(saved)['failed'], 1);
  });

  test('external manifest edit is preserved and stops further mutation',
      () async {
    final temp = await _workspace();
    final source = await Directory(path.join(temp.path, 'source')).create();
    final cases = acceptancePortfolioCases().take(2).toList();
    final service = _FakeService(cases, alterManifest: true);
    final target = path.join(temp.path, 'portfolio');
    final runner =
        portfolio.AcceptancePortfolioGenerator(service: service, cases: cases);
    await expectLater(runner.generate(source.path, target),
        throwsA(isA<FileSystemException>()));
    expect(await File(path.join(target, 'portfolio.json')).readAsString(),
        'external manifest edit');
    expect(service.calls, hasLength(1));
    expect(
        await File(path.join(target, cases.first.directory, 'blueprint.json'))
            .exists(),
        isTrue);
    expect(await Directory(path.join(target, cases.last.directory)).exists(),
        isFalse);
  });

  test(
      'real CLI refuses reused target and reports generation failure for incomplete source',
      () async {
    final temp = await _workspace();
    final source =
        await Directory(path.join(temp.path, 'empty-source')).create();
    final target = path.join(temp.path, 'portfolio');
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'tool/generate_acceptance_portfolio.dart',
      source.path,
      target
    ]);
    expect(result.exitCode, 1);
    final report = jsonDecode(
        await File(path.join(target, 'portfolio.json')).readAsString());
    expect(report['generated'], 0);
    expect(report['failed'], 40);
    expect(
        (report['entries'] as List).every((v) => v['generation'] == 'failed'),
        isTrue);
    final before =
        await File(path.join(target, 'portfolio.json')).readAsBytes();
    final reused = await Process.run(Platform.resolvedExecutable, [
      'run',
      'tool/generate_acceptance_portfolio.dart',
      source.path,
      target
    ]);
    expect(reused.exitCode, 2);
    expect(
        await File(path.join(target, 'portfolio.json')).readAsBytes(), before);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
