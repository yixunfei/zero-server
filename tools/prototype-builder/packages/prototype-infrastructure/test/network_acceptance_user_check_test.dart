import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';
import '../tool/network_acceptance_config.dart';
import '../tool/network_acceptance_runner.dart';

void main() {
  test(
      'Windows aliases cannot inherit parent credentials or implicit Java flags',
      () {
    final environment = networkChildEnvironment({
      'zErO_MONGO_URI': 'parent-secret-canary',
      'ZeRo_OtHeR_SeCrEt': 'other-canary',
      'JaVa_ToOl_OpTiOnS': 'agent-canary',
      '_java_options': 'agent-canary',
      'jdk_java_options': 'agent-canary',
      'Java_Opts': 'agent-canary',
      'java_options': 'agent-canary',
      'JaVa_FlAgS': 'agent-canary',
      'ClassPath': 'class-canary',
      'JAVA_HOME': 'jdk-location',
      'Path': 'tool-locations',
      'SystemRoot': 'windows-location',
    }, {
      'ZERO_MONGO_URI': 'explicit-selected-provider'
    });
    expect(
        environment.keys.where((key) => const {
              'JAVA_TOOL_OPTIONS',
              '_JAVA_OPTIONS',
              'JDK_JAVA_OPTIONS',
              'JAVA_OPTS',
              'JAVA_OPTIONS',
              'JAVA_FLAGS',
              'CLASSPATH'
            }.contains(key.toUpperCase())),
        isEmpty);
    expect(
        environment.keys
            .where((key) => key.toUpperCase().startsWith('ZERO_'))
            .toList(),
        ['ZERO_MONGO_URI']);
    expect(environment['ZERO_MONGO_URI'], 'explicit-selected-provider');
    expect(environment['JAVA_HOME'], 'jdk-location');
    expect(environment['Path'], 'tool-locations');
    expect(environment.values, isNot(contains('parent-secret-canary')));
  });

  test(
      'unselected parent credential values are never read before filtering keys',
      () {
    final parent = _GuardParentEnvironment();
    expect(
        networkChildEnvironment(
            parent, {'ZERO_MONGO_URI': 'explicit-selection'}),
        {
          'Path': 'tool-location',
          'JAVA_HOME': 'jdk-location',
          'ZERO_MONGO_URI': 'explicit-selection'
        });
    expect(parent.readKeys.toSet(), {'Path', 'JAVA_HOME'});
  });

  test('strict userCheck accepts business text and exact UTF8 byte boundaries',
      () {
    final check = NetworkUserBusinessCheck.fromJson({
      'request': 'user-create:用户业务规则',
      'expectedResponse': 'OK\n用户业务规则',
    });
    expect(check.request, 'user-create:用户业务规则');
    for (final value in [
      'x' * 4096,
      '😀' * 1024,
      '',
      'secretary secret 用户业务规则'
    ]) {
      expect(() => NetworkUserBusinessCheck(value, value).validate(),
          returnsNormally);
    }
    for (final value in [
      'x' * 4097,
      '${'😀' * 1024}a',
      '\ud800',
      '\udc00',
      '\ud800x'
    ]) {
      expect(() => NetworkUserBusinessCheck(value, 'OK').validate(),
          throwsA(isA<NetworkAcceptanceFailure>()));
    }
  });

  test('userCheck rejects unknown/missing/typed fields without echoing input',
      () {
    for (final value in [
      null,
      [],
      'canary-do-not-print',
      {'request': 'x'},
      {'request': 'x', 'expectedResponse': true},
      {
        'request': 'x',
        'expectedResponse': 'OK',
        'command': 'canary-do-not-print'
      }
    ]) {
      expect(
          () => NetworkUserBusinessCheck.fromJson(value),
          throwsA(isA<NetworkAcceptanceFailure>().having(
              (failure) => failure.toString(),
              'safe reason',
              isNot(contains('canary')))));
    }
  });

  test('credential syntax and actual secret values are refused before use', () {
    for (final value in [
      'password=do-not-print',
      'TOKEN: do-not-print',
      'api-key=do-not-print',
      'Authorization: Bearer do-not-print',
      'Bearer do-not-print',
      'mongodb://user:do-not-print@localhost/test',
      'https://host/path?access_token=do-not-print',
      r'{"nested":{"pass\u0077ord":"do-not-print"}}',
      '-----BEGIN PRIVATE KEY-----\ndo-not-print'
    ]) {
      expect(
          () => NetworkUserBusinessCheck(value, 'OK').validate(),
          throwsA(isA<NetworkAcceptanceFailure>().having(
              (failure) => failure.message,
              'safe reason',
              isNot(contains('do-not-print')))));
      expect(() => NetworkUserBusinessCheck('business', value).validate(),
          throwsA(isA<NetworkAcceptanceFailure>()));
    }
    expect(
        () => const NetworkUserBusinessCheck('rule:actual-canary', 'OK')
            .validate(secrets: ['actual-canary']),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(
        () => const NetworkUserBusinessCheck('用户业务规则', 'OK')
            .validate(secrets: ['']),
        returnsNormally);
  });

  test('settings keep userCheck only for explicitly selected userMainClass',
      () async {
    final directory = await _temp();
    final file = File(path.join(directory.path, 'settings.json'));
    final input = <String, Object?>{
      'generatedDirectory': path.join(directory.path, 'project'),
      'userCheck': {'request': 'user-create:用户业务规则', 'expectedResponse': 'OK'},
    };
    await file.writeAsString(jsonEncode(input));
    await expectLater(NetworkAcceptanceSettings.load(file.path),
        throwsA(isA<NetworkAcceptanceFailure>()));
    input['userMainClass'] = 'example.UserApplication';
    await file.writeAsString(jsonEncode(input));
    final parsed = await NetworkAcceptanceSettings.load(file.path);
    expect(parsed.userCheck!.request, 'user-create:用户业务规则');
    expect(parsed.userCheck!.expectedResponse, 'OK');
  });

  test('public runner cannot bypass user-check entry and validation boundaries',
      () async {
    final directory = await _temp();
    final root = await _generateProbe(directory);
    final environment = _LoopbackAdapter('unused');
    for (final (name, main, check) in [
      ('no-user-main', null, const NetworkUserBusinessCheck('rule', 'OK')),
      (
        'bad-unicode',
        'example.UserApplication',
        const NetworkUserBusinessCheck('\ud800', 'OK')
      ),
      (
        'bad-secret',
        'example.UserApplication',
        const NetworkUserBusinessCheck('password=canary', 'OK')
      )
    ]) {
      final output = await Directory(path.join(directory.path, name)).create();
      final runner = NetworkAcceptanceRunner(
          NetworkAcceptanceSettings(root,
              userMainClass: main, userCheck: check),
          output,
          processes: environment);
      expect(await runner.execute(), 1);
      final report = jsonDecode(
          await File(path.join(output.path, 'report.json')).readAsString());
      expect(report['checks']['user-check-preconditions']['status'], 'failed');
      expect(report['checks']['startup']['status'], 'not-executed');
      expect(report['source'].containsKey('userCheck'), isFalse);
      expect(report['commands'], isEmpty);
    }
    expect(environment.starts, 0);
  });

  test('actual selected provider secret is rejected before any child starts',
      () async {
    final directory = await _temp();
    final root = await _generateFixtureProject(
        directory,
        const NetworkMongoDataRequirementUseCase().apply(
            const BlueprintDocument(
                project: ProjectSpec(id: 'secret-check', name: 'Secret check')),
            ['tcp']),
        'group.zn.zero.prototype.NetworkMongoDataMain');
    final file = File(path.join(directory.path, 'external.properties'));
    // 人造哨兵，不接触真实provider或账户；单纯文本没有credential键语法。
    await file.writeAsString(
        'ZERO_MONGO_URI=mongodb://fixture:runtime-canary@localhost:1/test\nZERO_MONGO_DATABASE=test\n');
    final output =
        await Directory(path.join(directory.path, 'evidence')).create();
    final adapter = _LoopbackAdapter('unused');
    final runner = NetworkAcceptanceRunner(
        NetworkAcceptanceSettings(root,
            environmentFile: file.path,
            userMainClass: 'example.UserApplication',
            userCheck: const NetworkUserBusinessCheck(
                'business:runtime-canary', 'OK')),
        output,
        processes: adapter);
    expect(await runner.execute(), 1);
    final text =
        await File(path.join(output.path, 'report.json')).readAsString();
    final result = jsonDecode(text);
    expect(result['checks']['environment']['status'], 'passed');
    expect(result['checks']['user-check-preconditions']['status'], 'failed');
    expect(result['checks']['startup']['status'], 'not-executed');
    expect(result['source'].containsKey('userCheck'), isFalse);
    expect(result['commands'], isEmpty);
    expect(text, isNot(contains('runtime-canary')));
    expect(adapter.starts, 0);
  });

  for (final matches in [true, false]) {
    test(
        'loopback orchestration ${matches ? 'passes' : 'fails'} explicit rule once across two transports',
        () async {
      final directory = await _temp();
      final root = await _generateProbe(directory);
      final child = path.join(directory.path, 'loopback.dill');
      final compiled = await Process.run(Platform.resolvedExecutable, [
        'compile',
        'kernel',
        '--output',
        child,
        path.absolute('test/fixtures/network_acceptance_loopback_child.dart'),
      ]);
      expect(compiled.exitCode, 0, reason: compiled.stderr.toString());
      final adapter = _LoopbackAdapter(child);
      final output =
          await Directory(path.join(directory.path, 'evidence')).create();
      final runner = NetworkAcceptanceRunner(
          NetworkAcceptanceSettings(root,
              userMainClass: 'example.UserApplication',
              userCheck: NetworkUserBusinessCheck('user-create:用户业务规则',
                  matches ? 'OK\n用户业务规则' : 'mismatched response'),
              timeout: const Duration(seconds: 5)),
          output,
          processes: adapter);
      final exitCode = await runner.execute();
      final reportText =
          await File(path.join(output.path, 'report.json')).readAsString();
      final report = jsonDecode(reportText);
      final checks = report['checks'] as Map<String, dynamic>;
      final failed = checks.entries
          .where((entry) => entry.value['status'] == 'failed')
          .map((entry) => entry.key)
          .join(', ');
      expect(exitCode, matches ? 0 : 1,
          reason: '${report['error']} (failed checks: $failed)');
      expect(report['checks']['greeting-roundtrip']['status'], 'passed');
      expect(report['checks']['user-business-check']['status'],
          matches ? 'passed' : 'failed');
      expect(report['checks']['user-business-check']['requestAttempts'], 1);
      expect(report['checks']['user-business-check']['transport'], 'tcp');
      expect(
          report['checks']['user-business-check']['automaticResend'], isFalse);
      expect(report['source']['userCheck']['requestSha256'], hasLength(64));
      expect(reportText, isNot(contains('user-create:用户业务规则')));
      expect(reportText, isNot(contains('OK\\n用户业务规则')));
      expect(reportText, isNot(contains('mismatched response')));
      final processLog =
          await File(path.join(output.path, 'normal.log')).readAsString();
      expect(
          RegExp(r'^FIXTURE_CUSTOM_REQUEST tcp$', multiLine: true)
              .allMatches(processLog),
          hasLength(1));
      expect(processLog, isNot(contains('FIXTURE_CUSTOM_REQUEST websocket')));
      expect(report['commands'].every((command) => command['exitCode'] != null),
          isTrue);
    });
  }

  test('raw credential failure wins over an observed public cancellation',
      () async {
    final directory = await _temp();
    final root = path.join(directory.path, 'generated');
    await RepositoryGenerationService().generate(
        repositoryRoot: Directory('../../../..').absolute.path,
        outputDirectory: root,
        blueprint: const NetworkMonitorRequirementUseCase().apply(
            const BlueprintDocument(
                project:
                    ProjectSpec(id: 'cancel-secret', name: 'Cancel secret')),
            ['tcp'],
            MonitorSchema.parse('{}')),
        catalog: builtInCatalog());
    final main = File(path.join(root,
        'target/classes/group/zn/zero/prototype/NetworkMonitorMain.class'));
    await main.parent.create(recursive: true);
    await main.writeAsBytes([0]);
    await Directory(path.join(root, 'target/dependency'))
        .create(recursive: true);
    final script = File(path.join(directory.path, 'leak-then-wait.dart'));
    await script.writeAsString(
        "import 'dart:io'; Future<void> main() async { stdout.writeln(Platform.environment['ZERO_MONITOR_BEARER_TOKEN']); await stdin.drain<void>(); }");
    final adapter = _LoopbackAdapter(script.path);
    final output =
        await Directory(path.join(directory.path, 'evidence')).create();
    final runner = NetworkAcceptanceRunner(
        NetworkAcceptanceSettings(root), output,
        processes: adapter);
    final running = runner.execute();
    await adapter.started.future.timeout(const Duration(seconds: 10));
    await adapter.child!.waitForOutput((line) => line.text.length >= 32,
        timeout: const Duration(seconds: 5));
    await runner.cancel();
    expect(await running, 1);
    final reportText =
        await File(path.join(output.path, 'report.json')).readAsString();
    final result = jsonDecode(reportText);
    expect(result['status'], 'failed');
    expect(result['checks']['no-secret-output']['status'], 'failed');
    expect(await File(path.join(output.path, 'normal.log')).readAsString(),
        '[REDACTED]');
    final token = adapter.childEnvironment!['ZERO_MONITOR_BEARER_TOKEN']!;
    expect(reportText, isNot(contains(token)));
    expect(result['commands'].single['exitCode'], isNotNull);
  });
}

class _GuardParentEnvironment extends MapBase<String, String> {
  final readKeys = <String>[];
  @override
  Iterable<String> get keys =>
      ['zErO_MONGO_URI', 'JAVA_OPTIONS', 'ClassPath', 'Path', 'JAVA_HOME'];
  @override
  String? operator [](Object? key) {
    readKeys.add(key as String);
    if (!const {'Path', 'JAVA_HOME'}.contains(key)) {
      throw StateError('unselected parent value was read');
    }
    return key == 'Path' ? 'tool-location' : 'jdk-location';
  }

  @override
  void operator []=(String key, String value) =>
      throw UnsupportedError('read only');
  @override
  void clear() => throw UnsupportedError('read only');
  @override
  String? remove(Object? key) => throw UnsupportedError('read only');
}

Future<Directory> _temp() async {
  final result =
      await Directory.systemTemp.createTemp('zero-network-user-check-');
  addTearDown(() async {
    expect(
        path.isWithin(Directory.systemTemp.absolute.path, result.absolute.path),
        isTrue);
    await result.delete(recursive: true);
  });
  return result;
}

Future<String> _generateProbe(Directory directory) async {
  return _generateFixtureProject(
      directory,
      const NetworkProbeRequirementUseCase().apply(
          const BlueprintDocument(
              project:
                  ProjectSpec(id: 'business-check', name: 'Business check')),
          ['tcp', 'websocket']),
      'group.zn.zero.prototype.handler.HandlerServer');
}

Future<String> _generateFixtureProject(
    Directory directory, BlueprintDocument blueprint, String mainClass) async {
  final root = path.join(directory.path, 'generated');
  await RepositoryGenerationService().generate(
      repositoryRoot: Directory('../../../..').absolute.path,
      outputDirectory: root,
      blueprint: blueprint,
      catalog: builtInCatalog());
  for (final relative in [
    'target/classes/${mainClass.replaceAll('.', '/')}.class',
    'target/classes/example/UserApplication.class'
  ]) {
    final file = File(path.join(root, relative));
    await file.parent.create(recursive: true);
    await file.writeAsBytes([0]);
  }
  await Directory(path.join(root, 'target/dependency')).create(recursive: true);
  final source =
      File(path.join(root, 'src/main/java/example/UserApplication.java'));
  await source.parent.create(recursive: true);
  await source
      .writeAsString('package example; public class UserApplication {}');
  return root;
}

/// 仅测Dart编排与一次调用，不冒充Java构建/实际生成服务验收。
class _LoopbackAdapter extends IoProcessAdapter {
  final String script;
  int starts = 0;
  final started = Completer<void>();
  ManagedProcess? child;
  Map<String, String>? childEnvironment;
  _LoopbackAdapter(this.script);
  @override
  Future<ManagedProcess> start(String executable, List<String> arguments,
      {required String workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true}) async {
    final mode = starts++ == 0 ? '--serve' : '--reject';
    childEnvironment = environment;
    child = await super.start(Platform.resolvedExecutable, [script, mode],
        workingDirectory: workingDirectory,
        environment: environment,
        includeParentEnvironment: includeParentEnvironment);
    if (!started.isCompleted) started.complete();
    return child!;
  }
}
