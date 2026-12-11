import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/data_domain_acceptance_config.dart';
import '../tool/data_domain_acceptance_runner.dart';
import '../tool/network_acceptance_config.dart';
import '../tool/prepare_data_domain_extension.dart';
import '../tool/regenerate_data_domain.dart';

void main() {
  late Directory temp;
  late String project;
  late File childScript;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('data-acceptance-entry-');
    project = path.join(temp.path, 'project');
    childScript = File(path.join(temp.path, 'child.dart'));
    await childScript.writeAsString(_child);
  });
  tearDown(() async {
    await temp.delete(recursive: true);
  });

  Future<void> fixture(
      {bool http = false,
      String provider = 'json',
      String domain = 'data.players'}) async {
    final blueprint = BlueprintDocument(
        project: const ProjectSpec(id: 'fixture', name: 'Fixture'),
        architecture: ArchitectureBlueprint(components: const [
          BlueprintObject(
              id: 'component.store',
              kind: 'component',
              name: 'Store',
              scope: ScopeKind.component)
        ], dataDomains: [
          BlueprintObject(
              id: domain,
              kind: 'dataDomain',
              name: 'Players',
              scope: ScopeKind.dataDomain,
              attributes: {
                'store': provider,
                'implementationRef': 'zero-data-$provider',
                'generationMode': 'runtime',
                'componentRef': 'component.store',
                if (http) ...{
                  'httpApiRef': 'zero-data-json-http',
                  'httpAuthentication': 'service-bearer'
                }
              })
        ]));
    final files = <String, String>{
      'blueprint.json': const BlueprintCodec().encode(blueprint),
      'reports/repository-source.json':
          jsonEncode({'snapshotSha256': 'a' * 64}),
      'src/main/java/generated/Managed.java':
          'package generated; final class Managed {}',
      if (http) 'configuration/document-http.json': '{}',
    };
    for (final entry in files.entries) {
      final file = File(path.join(project, entry.key));
      await file.parent.create(recursive: true);
      await file.writeAsString(entry.value);
    }
    final metadata =
        File(path.join(project, '.prototype-builder/ownership.json'));
    await metadata.parent.create(recursive: true);
    await metadata.writeAsString(jsonEncode({
      'schema': 'zero.prototype.project-ownership',
      'schemaVersion': '1.0.0',
      'projectId': 'fixture',
      'profileId': provider == 'json'
          ? 'data-domain.json-crud'
          : 'data-domain.$provider-json-crud',
      'files': [
        for (final entry in files.entries)
          {
            'path': entry.key,
            'owner': 'generated',
            'sha256': sha256.convert(utf8.encode(entry.value)).toString(),
            'sourceRef': 'fixture',
            'requirementRefs': <String>[]
          },
      ]
    }));
    final prefix = {
      'json': '',
      'postgresql': 'Postgresql',
      'mongo': 'Mongo',
      'redis': 'Redis'
    }[provider]!;
    for (final name in [
      provider == 'json' ? 'JsonDocumentAcceptance' : 'DataDocumentAcceptance',
      '${prefix}JsonDocumentExample',
      if (http) 'DocumentHttpExample',
      if (http) 'DocumentHttpServer'
    ]) {
      final file = File(path.join(
          project, 'target/classes/group/zn/zero/prototype/$name.class'));
      await file.parent.create(recursive: true);
      await file.writeAsBytes([1, 2, 3]);
    }
    final jar = File(path.join(project, 'target/dependency/fixture.jar'));
    await jar.parent.create(recursive: true);
    await jar.writeAsBytes([4, 5, 6]);
  }

  Future<Map<String, dynamic>> report(String label) async => jsonDecode(
          await File(path.join(temp.path, label, 'report.json')).readAsString())
      as Map<String, dynamic>;

  test(
      'settings reject unknown fields and invalid deadlines without echoing values',
      () async {
    final file = File(path.join(temp.path, 'settings.json'));
    await file.writeAsString(jsonEncode({
      'generatedDirectory': project,
      'password': 'sentinel-must-stay-private'
    }));
    await expectLater(
        DataDomainAcceptanceSettings.load(file.path),
        throwsA(isA<NetworkAcceptanceFailure>()
            .having((v) => v.message, 'message', isNot(contains('sentinel')))));
    expect(
        () => DataDomainAcceptanceSettings(project, timeout: Duration.zero)
            .validate(),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(
        () => DataDomainAcceptanceSettings(project,
                timeout: const Duration(seconds: 301))
            .validate(),
        throwsA(isA<NetworkAcceptanceFailure>()));
  });

  test(
      'memory scenario runs all contract and restart checks with no provider environment',
      () async {
    await fixture();
    final adapter = _FixtureAdapter(childScript.path);
    final runner = DataDomainAcceptanceRunner(
        DataDomainAcceptanceSettings(project), path.join(temp.path, 'memory'),
        processes: adapter,
        parentEnvironment: _GuardEnvironment({
          'PATH': Platform.environment['PATH']!,
          'ZERO_UNSELECTED': 'not-selected',
          'JAVA_TOOL_OPTIONS': 'not-selected'
        }));
    final code = await runner.run();
    expect(code, 0, reason: jsonEncode(await report('memory')));
    final result = await report('memory');
    expect(result['status'], 'passed');
    expect((result['checks'] as Map)['contract']['status'], 'passed');
    expect((result['checks'] as Map)['restart']['status'], 'passed');
    expect((result['checks'] as Map)['http']['status'], 'not-selected');
    expect(
        adapter.environments.every((v) => !v.keys
            .any((k) => k.startsWith('ZERO_') || k == 'JAVA_TOOL_OPTIONS')),
        isTrue);
    expect(adapter.parentFlags.every((v) => !v), isTrue);
    expect(
        (result['commands'] as List)
            .every((v) => v['cleanup'] == 'natural-exit'),
        isTrue);
    expect(result['quality'], 'not-executed-by-this-runner');
    expect(result['evidenceType'], 'injected-orchestration-fixture');
    expect(result['userExtension'], 'not-executed');
  });

  test('managed edits fail before a JVM or provider can start', () async {
    await fixture();
    await File(path.join(project, 'blueprint.json')).writeAsString('{}');
    final adapter = _FixtureAdapter(childScript.path);
    expect(
        await DataDomainAcceptanceRunner(DataDomainAcceptanceSettings(project),
                path.join(temp.path, 'modified'),
                processes: adapter)
            .run(),
        1);
    expect(adapter.environments, isEmpty);
    expect((await report('modified'))['commands'], isEmpty);
  });

  test('existing and contained evidence are preserved', () async {
    await fixture();
    final evidence = Directory(path.join(temp.path, 'existing'));
    await evidence.create();
    final previous = File(path.join(evidence.path, 'report.json'));
    await previous.writeAsString('previous');
    await expectLater(
        DataDomainAcceptanceRunner(
                DataDomainAcceptanceSettings(project), evidence.path)
            .run(),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(await previous.readAsString(), 'previous');
    await expectLater(
        DataDomainAcceptanceRunner(DataDomainAcceptanceSettings(project),
                path.join(project, 'evidence'))
            .run(),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(await Directory(path.join(project, 'evidence')).exists(), isFalse);
  });

  test('a missing build is refused instead of reported as runtime success',
      () async {
    await fixture();
    await File(path.join(project,
            'target/classes/group/zn/zero/prototype/JsonDocumentAcceptance.class'))
        .delete();
    final adapter = _FixtureAdapter(childScript.path);
    expect(
        await DataDomainAcceptanceRunner(DataDomainAcceptanceSettings(project),
                path.join(temp.path, 'missing-build'),
                processes: adapter)
            .run(),
        1);
    expect(adapter.environments, isEmpty);
    expect((await report('missing-build'))['checks']['contract']['status'],
        'not-executed');
  });

  test('memory refuses an unselected environment file without reading it',
      () async {
    await fixture();
    final adapter = _FixtureAdapter(childScript.path);
    expect(
        await DataDomainAcceptanceRunner(
                DataDomainAcceptanceSettings(project,
                    environmentFile: path.join(
                        temp.path, 'missing-must-not-be-read.properties')),
                path.join(temp.path, 'unselected'),
                processes: adapter)
            .run(),
        1);
    expect(adapter.environments, isEmpty);
  });

  test('HTTP settings allow selected keys only and never permit JVM injection',
      () async {
    await fixture(http: true);
    final environment = File(path.join(temp.path, 'bad.properties'));
    await environment.writeAsString('JAVA_TOOL_OPTIONS=-Dunsafe=true\n');
    final adapter = _FixtureAdapter(childScript.path);
    expect(
        await DataDomainAcceptanceRunner(
                DataDomainAcceptanceSettings(project,
                    environmentFile: environment.path),
                path.join(temp.path, 'environment'),
                processes: adapter)
            .run(),
        1);
    expect(adapter.environments, isEmpty);
  });

  test('child credential output fails and is redacted before the log is saved',
      () async {
    await fixture(http: true);
    const token = 'mock_token_that_is_never_a_real_credential_123456';
    final auth = File(path.join(temp.path, 'auth.json'));
    await auth.writeAsString('{}');
    final environment = File(path.join(temp.path, 'http.properties'));
    await environment.writeAsString(
        'ZERO_DOCUMENT_HTTP_AUTH_FILE=${auth.path}\nZERO_DOCUMENT_HTTP_TOKEN=$token\nZERO_DOCUMENT_HTTP_READ_TOKEN=another-mock-token\n');
    final adapter = _FixtureAdapter(childScript.path, leak: true);
    expect(
        await DataDomainAcceptanceRunner(
                DataDomainAcceptanceSettings(project,
                    environmentFile: environment.path),
                path.join(temp.path, 'leak'),
                processes: adapter)
            .run(),
        1);
    final result = await report('leak');
    expect(result['commands'].last['secretOutput'], isTrue);
    expect(await File(path.join(temp.path, 'leak/contract.log')).readAsString(),
        isNot(contains(token)));
    expect(result.toString(), isNot(contains(token)));
  });

  test(
      'persistent document-id restart and missing configuration use the declared clients',
      () async {
    await fixture(provider: 'postgresql');
    final environment = File(path.join(temp.path, 'pg.properties'));
    await environment.writeAsString(
        'ZERO_POSTGRESQL_URL=jdbc:postgresql://fixture.invalid/probe\nZERO_POSTGRES_USER=fixture\nZERO_POSTGRES_PASSWORD=mock-unit-only-password\n');
    final adapter = _FixtureAdapter(childScript.path);
    expect(
        await DataDomainAcceptanceRunner(
                DataDomainAcceptanceSettings(project,
                    environmentFile: environment.path),
                path.join(temp.path, 'persistent'),
                processes: adapter)
            .run(),
        0);
    final result = await report('persistent');
    expect(result['checks']['example-restart']['status'], 'passed');
    expect(result['checks']['missing-configuration']['status'], 'passed');
    expect(result['checks']['http']['status'], 'not-selected');
  });

  test(
      'Redis HTTP reuses contract, suffix, authorization and persistent HTTP clients',
      () async {
    await fixture(provider: 'redis', http: true);
    final auth = File(path.join(temp.path, 'auth.json'));
    await auth.writeAsString('{}');
    final environment = File(path.join(temp.path, 'redis.properties'));
    await environment.writeAsString(
        'ZERO_REDIS_URI=redis://:mock-unit-only-password@fixture.invalid/1\n'
        'ZERO_DOCUMENT_HTTP_AUTH_FILE=${auth.path}\nZERO_DOCUMENT_HTTP_TOKEN=unit-writer-token\nZERO_DOCUMENT_HTTP_READ_TOKEN=unit-reader-token\n');
    final adapter = _FixtureAdapter(childScript.path);
    expect(
        await DataDomainAcceptanceRunner(
                DataDomainAcceptanceSettings(project,
                    environmentFile: environment.path),
                path.join(temp.path, 'redis-http'),
                processes: adapter)
            .run(),
        0);
    final result = await report('redis-http');
    for (final name in [
      'contract',
      'restart',
      'example-restart',
      'http',
      'http-restart',
      'invalid-arguments',
      'missing-configuration'
    ]) {
      expect(result['checks'][name]['status'], 'passed');
    }
  });

  test('actual in-flight child timeout is failure with owned cleanup',
      () async {
    await fixture();
    final adapter = _FixtureAdapter(childScript.path, hang: true);
    expect(
        await DataDomainAcceptanceRunner(
                DataDomainAcceptanceSettings(project,
                    timeout: const Duration(seconds: 1)),
                path.join(temp.path, 'timeout'),
                processes: adapter)
            .run(),
        1);
    final result = await report('timeout');
    expect(result['commands'].last['timedOut'], isTrue);
    expect(result['commands'].last['cleanup'], 'forced-owned-process');
    expect(await adapter.lastChild!.process.exitCode, isNot(0));
  });

  test('cancellation awaits exact owned cleanup before returning130', () async {
    await fixture();
    final adapter = _FixtureAdapter(childScript.path, hang: true);
    final runner = DataDomainAcceptanceRunner(
        DataDomainAcceptanceSettings(project), path.join(temp.path, 'cancel'),
        processes: adapter);
    final running = runner.run();
    await Future.any<void>([
      adapter.contractStarted.future,
      running.then<void>((code) => throw StateError(
          'runner ended before the fixture child started: $code'))
    ]).timeout(const Duration(seconds: 5));
    runner.cancel();
    expect(await running, 130);
    expect(await adapter.lastChild!.process.exitCode, isNot(0));
    expect((await report('cancel'))['commands'].last['cleanup'],
        'forced-owned-process');
  });
  test(
      'selected domain labels are parsed literally without adding admission rules',
      () async {
    await fixture(domain: 'data players');
    final adapter = _FixtureAdapter(childScript.path, domain: 'data players');
    expect(
        await DataDomainAcceptanceRunner(DataDomainAcceptanceSettings(project),
                path.join(temp.path, 'domain-label'),
                processes: adapter)
            .run(),
        0);
  });

  test('a negative HTTP identity is exercised at the selected HTTP boundary',
      () async {
    await fixture(http: true);
    final auth = File(path.join(temp.path, 'auth.json'));
    await auth.writeAsString('{}');
    final environment = File(path.join(temp.path, 'positive.properties'));
    final negative = File(path.join(temp.path, 'negative.properties'));
    await environment.writeAsString(
        'ZERO_DOCUMENT_HTTP_AUTH_FILE=${auth.path}\nZERO_DOCUMENT_HTTP_TOKEN=unit-writer-token\nZERO_DOCUMENT_HTTP_READ_TOKEN=unit-reader-token\n');
    await negative.writeAsString(
        'ZERO_DOCUMENT_HTTP_AUTH_FILE=${auth.path}\nZERO_DOCUMENT_HTTP_TOKEN=unit-negative-token\nZERO_DOCUMENT_HTTP_READ_TOKEN=unit-reader-token\n');
    final adapter = _FixtureAdapter(childScript.path);
    expect(
        await DataDomainAcceptanceRunner(
                DataDomainAcceptanceSettings(project,
                    environmentFile: environment.path,
                    negativeEnvironmentFile: negative.path),
                path.join(temp.path, 'negative-http'),
                processes: adapter)
            .run(),
        0);
    expect(
        (await report('negative-http'))['checks']['negative-environment']
            ['status'],
        'passed');
  });

  test('user preparation preserves managed files and refuses every overwrite',
      () async {
    await fixture();
    final before =
        await File(path.join(project, '.prototype-builder/ownership.json'))
            .readAsString();
    final result = await prepareDataDomainExtension(project);
    expect(result['files'], hasLength(2));
    expect(result['runtime'], 'not-executed');
    expect(
        await File(path.join(project, '.prototype-builder/ownership.json'))
            .readAsString(),
        before);
    final user =
        File(path.join(project, 'src/main/java/example/DocumentRules.java'));
    await user.writeAsString('user edited');
    await expectLater(prepareDataDomainExtension(project),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(await user.readAsString(), 'user edited');
  });

  test(
      'one colliding user target refuses preparation before writing other files',
      () async {
    await fixture();
    final collision = File(
        path.join(project, 'src/main/java/example/DocumentExtension.java'));
    await collision.parent.create(recursive: true);
    await collision.writeAsString('existing user');
    await expectLater(prepareDataDomainExtension(project),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(
        await File(
                path.join(project, 'src/main/java/example/DocumentRules.java'))
            .exists(),
        isFalse);
    expect(await collision.readAsString(), 'existing user');
  });

  test(
      'regeneration rejects managed changes before touching source or user data',
      () async {
    await fixture();
    final user = File(path.join(project, 'user-kept.txt'));
    await user.writeAsString('keep');
    await File(path.join(project, 'blueprint.json')).writeAsString('{}');
    await expectLater(
        regenerateDataDomain(path.join(temp.path, 'not-a-repository'), project),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(await user.readAsString(), 'keep');
    expect(
        await File(path.join(project, 'blueprint.json')).readAsString(), '{}');
  });

  test('a managed Java main cannot masquerade as a user extension', () async {
    await fixture();
    final compiled =
        File(path.join(project, 'target/classes/generated/Managed.class'));
    await compiled.parent.create(recursive: true);
    await compiled.writeAsBytes([1, 2]);
    final adapter = _FixtureAdapter(childScript.path);
    expect(
        await DataDomainAcceptanceRunner(
                DataDomainAcceptanceSettings(project,
                    userMainClass: 'generated.Managed'),
                path.join(temp.path, 'managed-main'),
                processes: adapter)
            .run(),
        1);
    expect(adapter.environments, isEmpty);
    expect(
        (await report('managed-main'))['failure'], 'user main must be unowned');
  });

  test(
      'explicit user main records unowned source hashes and requires its pass marker',
      () async {
    await fixture();
    await prepareDataDomainExtension(project);
    final compiled = File(
        path.join(project, 'target/classes/example/DocumentExtension.class'));
    await compiled.parent.create(recursive: true);
    await compiled.writeAsBytes([7, 8]);
    expect(
        await DataDomainAcceptanceRunner(
                DataDomainAcceptanceSettings(project,
                    userMainClass: 'example.DocumentExtension'),
                path.join(temp.path, 'user-main'),
                processes: _FixtureAdapter(childScript.path))
            .run(),
        0);
    final result = await report('user-main');
    expect(result['userExtension'], 'passed');
    expect(result['project']['userSources'], hasLength(2));
    expect(result['regeneration'], 'not-executed');
    expect(
        () => DataDomainAcceptanceSettings(project,
                userMainClass: '-Dpassword=hidden')
            .validate(),
        throwsA(isA<NetworkAcceptanceFailure>()));
  });
}

class _GuardEnvironment extends MapBase<String, String> {
  final Map<String, String> sourceValues;
  _GuardEnvironment(this.sourceValues);
  @override
  Iterable<String> get keys => sourceValues.keys;
  @override
  String? operator [](Object? key) {
    if (key == 'ZERO_UNSELECTED' || key == 'JAVA_TOOL_OPTIONS')
      throw StateError('unselected value was read');
    return sourceValues[key];
  }

  @override
  void operator []=(String key, String value) =>
      throw UnsupportedError('read only');
  @override
  void clear() => throw UnsupportedError('read only');
  @override
  String? remove(Object? key) => throw UnsupportedError('read only');
}

class _FixtureAdapter extends IoProcessAdapter {
  final String script;
  final bool leak;
  final bool hang;
  final String domain;
  final environments = <Map<String, String>>[];
  final parentFlags = <bool>[];
  final contractStarted = Completer<void>();
  ManagedProcess? lastChild;
  _FixtureAdapter(this.script,
      {this.leak = false, this.hang = false, this.domain = 'data.players'});
  @override
  Future<ManagedProcess> start(String executable, List<String> arguments,
      {required String workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true}) async {
    environments.add(Map.of(environment ?? {}));
    parentFlags.add(includeParentEnvironment);
    String mode;
    if (arguments.contains('-version'))
      mode = 'version';
    else if (arguments.contains('example.DocumentExtension'))
      mode = 'user-main';
    else if (arguments.contains('unknown'))
      mode = 'invalid';
    else if (arguments.contains('verify-empty'))
      mode = 'restart';
    else if (arguments
        .contains('group.zn.zero.prototype.JsonDocumentAcceptance'))
      mode = hang
          ? 'hang'
          : leak
              ? 'leak'
              : 'contract';
    else if (arguments
        .contains('group.zn.zero.prototype.DataDocumentAcceptance')) {
      mode = environment!.keys.any((k) => k.startsWith('ZERO_'))
          ? (arguments.contains('verify')
              ? 'persistent-restart'
              : 'persistent-contract')
          : 'missing-config';
    } else if (arguments
        .contains('group.zn.zero.prototype.DocumentHttpExample')) {
      mode = environment!.containsKey('ZERO_DOCUMENT_HTTP_TOKEN') &&
              environment['ZERO_DOCUMENT_HTTP_TOKEN'] != 'unit-negative-token'
          ? (arguments.contains('verify') ? 'http-restart' : 'http')
          : 'missing-config';
    } else if (arguments.contains('verify'))
      mode = 'example-restart';
    else if (arguments
        .contains('group.zn.zero.prototype.RedisJsonDocumentExample'))
      mode = 'redis-example';
    else if (arguments
        .contains('group.zn.zero.prototype.PostgresqlJsonDocumentExample'))
      mode = 'pg-example';
    else
      mode = 'example';
    final process = await super.start(
        Platform.resolvedExecutable, [script, mode],
        workingDirectory: workingDirectory,
        environment: {...?environment, 'FIXTURE_DOMAIN': domain},
        includeParentEnvironment: includeParentEnvironment);
    lastChild = process;
    if (mode == 'hang' && !contractStarted.isCompleted)
      contractStarted.complete();
    return process;
  }
}

const _child = r'''
import 'dart:async';
import 'dart:io';
Future<void> main(List<String> args) async {
  final domain=Platform.environment['FIXTURE_DOMAIN']??'data.players';
  switch(args.single) {
    case 'version':stdout.writeln('openjdk version "21.0.1"');
    case 'invalid':stderr.writeln('IllegalArgumentException no arguments; smoke [id], verify id or unavailable id');exit(1);
    case 'missing-config':stderr.writeln('IllegalArgumentException configuration required');exit(1);
    case 'restart':stdout.writeln('JSON_DOCUMENT_RESTART_EMPTY');
    case 'contract':stdout.writeln('RESTART_PROBE domain='+domain+' id=restart_fixture');stdout.writeln('JSON_DOCUMENT_ACCEPTANCE_PASSED domains=1');
    case 'leak':stdout.writeln(Platform.environment['ZERO_DOCUMENT_HTTP_TOKEN']);stdout.writeln('JSON_DOCUMENT_ACCEPTANCE_PASSED domains=1');
    case 'hang':await Future<void>.delayed(const Duration(days:1));
    case 'persistent-contract':stdout.writeln('PERSISTENT_DOCUMENT_RESTART_PROBE domain=data.players live=live_fixture tombstone=dead_fixture');stdout.writeln('PERSISTENT_DOCUMENT_ACCEPTANCE_PASSED domains=1');
    case 'persistent-restart':stdout.writeln('PERSISTENT_DOCUMENT_RESTART_PASSED');
    case 'redis-example':stdout.writeln('RESTART_SUFFIX=01234567890123456789012345678901');
    case 'pg-example':stdout.writeln('RESTART_DOCUMENT_ID=restart_fixture');
    case 'example-restart':stdout.writeln('RESTART_PERSISTENCE_PASSED');
    case 'http':stdout.writeln('HTTP_SMOKE_PASSED http_fixture');
    case 'http-restart':stdout.writeln('HTTP_PERSISTENCE_PASSED');
    case 'user-main':stdout.writeln('USER_DOCUMENT_EXTENSION_PASSED');
    default:stdout.writeln('{"ok":true}');
  }
}
''';
