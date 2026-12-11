import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';
import '../tool/network_acceptance_config.dart';
import '../tool/network_acceptance_profile.dart';
import '../tool/network_acceptance_runner.dart';
import '../tool/network_acceptance_docker_fault.dart';

Future<Directory> temp() async {
  final directory =
      await Directory.systemTemp.createTemp('zero-network-acceptance-');
  addTearDown(() async {
    // 只删本测试创建且核实仍位于系统临时目录的绝对目标。
    expect(
        path.isWithin(
            Directory.systemTemp.absolute.path, directory.absolute.path),
        isTrue);
    await directory.delete(recursive: true);
  });
  return directory;
}

Future<String> settings(Directory directory, String root,
    {Map<String, Object?> extra = const {}}) async {
  final file = File(path.join(directory.path, 'settings.json'));
  await file.writeAsString(jsonEncode({'generatedDirectory': root, ...extra}));
  return file.path;
}

Future<Map> report(String output) async =>
    jsonDecode(await File(path.join(output, 'report.json')).readAsString())
        as Map;

void main() {
  late String kernel;
  setUpAll(() async {
    final directory = await Directory.systemTemp.createTemp('zero-network-cli-kernel-');
    addTearDown(() => directory.delete(recursive: true));
    kernel = path.join(directory.path, 'run_network_acceptance.dill');
    // 每个场景仍启动独立的真实 CLI 进程，共享一次编译以避免重复加载生成器源码。
    final compile = await Process.run(Platform.resolvedExecutable,
        ['compile', 'kernel', 'tool/run_network_acceptance.dart', '-o', kernel]);
    expect(compile.exitCode, 0, reason: '${compile.stdout}\n${compile.stderr}');
  });
  Future<ProcessResult> cli(String file, String output) =>
      Process.run(Platform.resolvedExecutable, [kernel, file, output]);

  test(
      'settings reject unknown process injection, relative paths and invalid budgets safely',
      () async {
    final directory = await temp();
    for (final extra in [
      {'command': 'canary-do-not-print'},
      {
        'fault': {'context': 'incomplete'}
      },
      {'timeoutSeconds': 0},
      {'timeoutSeconds': 301},
      {'timeoutSeconds': '40'},
      {'environmentFile': 'relative.properties'},
    ]) {
      final file = await settings(
          directory, path.join(directory.path, 'project'),
          extra: extra);
      final output = path.join(directory.path, 'new-evidence');
      final result = await cli(file, output);
      expect(result.exitCode, 2);
      expect(result.stdout.toString() + result.stderr.toString(),
          isNot(contains('canary-do-not-print')));
      expect(await Directory(output).exists(), isFalse);
    }
    final file = await settings(directory, 'relative-project');
    await expectLater(NetworkAcceptanceSettings.load(file),
        throwsA(isA<NetworkAcceptanceFailure>()));
  });

  test('settings retain explicit user entry and exact Docker identity',
      () async {
    final directory = await temp();
    final file = await settings(
        directory, path.join(directory.path, 'generated'),
        extra: {
          'userMainClass': 'example.UserApplication',
          'fault': faultIdentity,
        });
    final parsed = await NetworkAcceptanceSettings.load(file);
    expect(parsed.userMainClass, 'example.UserApplication');
    expect(parsed.fault!.toJson(), faultIdentity);
  });

  test('user main must be a class identifier, not a path/argument/keyword', () {
    expect(networkUserMainClass('example.UserApplication'),
        'example.UserApplication');
    expect(networkUserMainClass('UserApplication'), 'UserApplication');
    for (final value in [
      '../Main',
      'example.Main -javaagent:canary',
      'example.class',
      'example.Main\n',
      '',
      'java/lang/System'
    ]) {
      expect(() => networkUserMainClass(value),
          throwsA(isA<NetworkAcceptanceFailure>()));
    }
  });

  test(
      'provider file preserves equals and rejects duplicate/unselected/injection/whitespace',
      () async {
    final directory = await temp();
    final file = File(path.join(directory.path, 'external.properties'));
    const allowed = {'ZERO_MONGO_URI', 'ZERO_MONGO_DATABASE'};
    await file.writeAsString(
        'ZERO_MONGO_URI=mongodb://local/?a=b\nZERO_MONGO_DATABASE=test\n');
    final values = await loadNetworkEnvironment(file.path, allowed);
    expect(values['ZERO_MONGO_URI'], 'mongodb://local/?a=b');
    expect(() => values['PATH'] = 'changed', throwsUnsupportedError);
    for (final contents in [
      'JAVA_TOOL_OPTIONS=canary\n',
      'PATH=canary\n',
      'ZERO_POSTGRES_PASSWORD=canary\n',
      'ZERO_MONGO_URI=one\nZERO_MONGO_URI=two\n',
      'ZERO_MONGO_URI= value\n',
      'ZERO_MONGO_URI=value \n',
      'ZERO_MONGO_URI=\u0000\n'
    ]) {
      await file.writeAsString(contents);
      await expectLater(loadNetworkEnvironment(file.path, allowed),
          throwsA(isA<NetworkAcceptanceFailure>()));
    }
  });

  test('evidence cannot reuse, contain or be contained by generated project',
      () async {
    final directory = await temp();
    final root = await Directory(path.join(directory.path, 'project')).create();
    final previous = File(path.join(directory.path, 'previous.txt'));
    await previous.writeAsString('keep');
    final file = await settings(directory, root.path);
    expect((await cli(file, directory.path)).exitCode, 2);
    expect((await cli(file, path.join(root.path, 'inside'))).exitCode, 2);
    expect(await previous.readAsString(), 'keep');
    expect(await Directory(path.join(root.path, 'inside')).exists(), isFalse);
  });

  test('resolved directory alias cannot bypass evidence isolation', () async {
    final directory = await temp();
    final root = await Directory(path.join(directory.path, 'project')).create();
    final alias = path.join(directory.path, 'alias');
    if (Platform.isWindows) {
      final result =
          await Process.run('cmd', ['/c', 'mklink', '/J', alias, root.path]);
      expect(result.exitCode, 0,
          reason: 'task-owned NTFS junction is needed to test actual alias');
    } else {
      await Link(alias).create(root.path);
    }
    final file = await settings(directory, root.path);
    expect((await cli(file, path.join(alias, 'inside'))).exitCode, 2);
    expect(await Directory(path.join(root.path, 'inside')).exists(), isFalse);
  });

  test(
      'missing project and pre-cancelled run retain real failed/unexecuted state',
      () async {
    final directory = await temp();
    final root = path.join(directory.path, 'missing');
    final output = path.join(directory.path, 'missing-evidence');
    expect((await cli(await settings(directory, root), output)).exitCode, 1);
    final failed = await report(output);
    expect(failed['status'], 'failed');
    expect(failed['commands'], isEmpty);
    expect(failed['checks']['ownership']['status'], 'failed');
    expect(failed['checks']['startup']['status'], 'not-executed');
    final cancelled =
        await Directory(path.join(directory.path, 'cancelled')).create();
    final runner =
        NetworkAcceptanceRunner(NetworkAcceptanceSettings(root), cancelled);
    await runner.cancel();
    expect(await runner.execute(), 130);
    expect((await report(cancelled.path))['status'], 'cancelled');
  });

  test(
      'descriptors reuse exact shared readiness and reject RPC/UDP-only/extra design',
      () {
    const base =
        BlueprintDocument(project: ProjectSpec(id: 'network', name: 'Network'));
    final memory = const NetworkMemoryDataRequirementUseCase()
        .apply(base, ['tcp', 'websocket']);
    final profile =
        NetworkAcceptanceProfile.resolve(networkMemoryDataProfileId, memory);
    expect(profile.documents, isTrue);
    expect(profile.transports, ['tcp', 'websocket']);
    expect(profile.environmentKeys, isEmpty);
    final config = const NetworkConfigRequirementUseCase()
        .apply(base, ['tcp'], ConfigCsvSchema.parse(configCsvExample));
    expect(
        NetworkAcceptanceProfile.resolve(networkConfigProfileId, config).config,
        isTrue);
    final probe =
        const NetworkProbeRequirementUseCase().apply(base, ['tcp', 'udp']);
    expect(
        NetworkAcceptanceProfile.resolve(networkProbeProfileId, probe)
            .transports,
        ['tcp']);
    expect(
        () => NetworkAcceptanceProfile.resolve(networkProbeProfileId,
            const NetworkProbeRequirementUseCase().apply(base, ['udp'])),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(
        () => NetworkAcceptanceProfile.resolve(
            rpcQueryProfileId, const RpcQueryRequirementUseCase().apply(base)),
        throwsA(isA<NetworkAcceptanceFailure>()));
    final changed = jsonDecode(jsonEncode(memory.toJson()));
    changed['requirements']['nodes'][0]['attributes']['extra'] = true;
    expect(
        () => NetworkAcceptanceProfile.resolve(
            networkMemoryDataProfileId, BlueprintDocument.fromJson(changed)),
        throwsA(isA<NetworkAcceptanceFailure>()));
  });

  test(
      'generated project rejects absent build and managed edits before any process',
      () async {
    final directory = await temp();
    final root = await generateMemory(directory);
    final first =
        await Directory(path.join(directory.path, 'unbuilt')).create();
    expect(
        await NetworkAcceptanceRunner(NetworkAcceptanceSettings(root), first)
            .execute(),
        1);
    expect(
        (await report(first.path))['checks']['ownership']['status'], 'passed');
    expect(
        (await report(first.path))['checks']['build-preconditions']['status'],
        'failed');
    final readme = File(path.join(root, 'README.md'));
    await readme.writeAsString('user-modification');
    final second =
        await Directory(path.join(directory.path, 'modified')).create();
    expect(
        await NetworkAcceptanceRunner(NetworkAcceptanceSettings(root), second)
            .execute(),
        1);
    final result = await report(second.path);
    expect(result['checks']['ownership']['status'], 'failed');
    expect(result['commands'], isEmpty);
    expect(await readme.readAsString(), 'user-modification');
  });

  test(
      'user main requires actual unowned source and compiled class without changing profile',
      () async {
    final directory = await temp();
    final root = await generateMemory(directory);
    await fakeBuild(root);
    Future<Map> attempt(String label, String userClass,
        {IoProcessAdapter? processes}) async {
      final output = await Directory(path.join(directory.path, label)).create();
      final runner = NetworkAcceptanceRunner(
          NetworkAcceptanceSettings(root,
              userMainClass: userClass, timeout: const Duration(seconds: 2)),
          output,
          processes: processes ?? const IoProcessAdapter());
      expect(await runner.execute(), 1);
      return report(output.path);
    }

    final managed = await attempt(
        'managed-main', 'group.zn.zero.prototype.NetworkMemoryDataMain');
    expect(managed['checks']['build-preconditions']['status'], 'failed');
    expect(managed['commands'], isEmpty);
    final missing = await attempt('missing-source', 'example.UserApplication');
    expect(missing['checks']['build-preconditions']['status'], 'failed');
    expect(missing['commands'], isEmpty);
    final source =
        File(path.join(root, 'src/main/java/example/UserApplication.java'));
    await source.parent.create(recursive: true);
    await source
        .writeAsString('package example; public class UserApplication { }');
    final unbuilt = await attempt('unbuilt-user', 'example.UserApplication');
    expect(unbuilt['checks']['build-preconditions']['status'], 'failed');
    final compiled =
        File(path.join(root, 'target/classes/example/UserApplication.class'));
    await compiled.parent.create(recursive: true);
    await compiled.writeAsBytes([0]);
    final script = File(path.join(directory.path, 'hang.dart'));
    await script.writeAsString(
        "import 'dart:async'; Future<void> main() async { await Future<void>.delayed(const Duration(minutes: 5)); }");
    final adapter = HangAdapter(script.path);
    final selected = await attempt('user-selected', 'example.UserApplication',
        processes: adapter);
    expect(selected['profile'], networkMemoryDataProfileId);
    expect(selected['checks']['build-preconditions']['status'], 'passed');
    expect(selected['source']['entryPoint']['kind'], 'user');
    expect(selected['source']['entryPoint']['sourceSha256'], isNotEmpty);
    expect(selected['source']['entryPoint']['classSha256'], isNotEmpty);
    expect(selected['commands'].single['command'],
        contains('example.UserApplication'));
  });

  test(
      'nonpersistent profile refuses explicit fault before Docker or Java starts',
      () async {
    final directory = await temp();
    final root = await generateMemory(directory);
    await fakeBuild(root);
    final output =
        await Directory(path.join(directory.path, 'wrong-fault-profile'))
            .create();
    final docker = CountingDocker();
    final runner = NetworkAcceptanceRunner(
        NetworkAcceptanceSettings(root,
            fault: NetworkDockerFaultTarget.fromJson(faultIdentity)),
        output,
        dockerProcesses: docker);
    expect(await runner.execute(), 1);
    final result = await report(output.path);
    expect(result['checks']['fault-preconditions']['status'], 'failed');
    expect(result['checks']['startup']['status'], 'not-executed');
    expect(result['commands'], isEmpty);
    expect(docker.calls, 0);
    expect(result['fault'], isNull);
  });

  test(
      'Mongo commit fault refuses non-Mongo and mixed faults before any process',
      () async {
    final directory = await temp();
    final root = await generateMemory(directory);
    await fakeBuild(root);
    final target = NetworkDockerFaultTarget.fromJson(faultIdentity);
    final commit = NetworkMongoCommitFaultSettings(
        target, path.join(directory.path, 'nonexistent-admin.properties'));
    for (final both in [false, true]) {
      final output =
          await Directory(path.join(directory.path, 'commit-$both')).create();
      final docker = CountingDocker();
      final runner = NetworkAcceptanceRunner(
          NetworkAcceptanceSettings(root,
              fault: both ? target : null, mongoCommitFault: commit),
          output,
          dockerProcesses: docker);
      expect(await runner.execute(), 1);
      final result = await report(output.path);
      expect(result['commands'], isEmpty);
      expect(result['checks']['startup']['status'], 'not-executed');
      if (!both)
        expect(
            result['checks']['mongo-commit-preconditions']['status'], 'failed');
      expect(docker.calls, 0);
    }
  });

  test(
      'real child timeout reports failure, cleans only own PID, leaves other checks unexecuted',
      () async {
    final directory = await temp();
    final root = await generateMemory(directory);
    await fakeBuild(root);
    final script = File(path.join(directory.path, 'hang.dart'));
    await script.writeAsString(
        "import 'dart:async'; Future<void> main() async { await Future<void>.delayed(const Duration(minutes: 5)); }");
    final adapter = HangAdapter(script.path);
    final output =
        await Directory(path.join(directory.path, 'timeout')).create();
    final runner = NetworkAcceptanceRunner(
        NetworkAcceptanceSettings(root, timeout: const Duration(seconds: 2)),
        output,
        processes: adapter);
    expect(await runner.execute(), 1);
    final result = await report(output.path);
    expect(result['timedOut'], isTrue);
    expect(result['status'], 'failed');
    expect(result['checks']['startup']['status'], 'failed');
    expect(result['checks']['natural-exit']['status'], 'not-executed');
    expect(result['commands'].single['cleanup'], 'stopped');
    expect(await adapter.child!.exitCode.timeout(const Duration(seconds: 1)),
        isNot(0));
  });

  test(
      'raw child credential output fails evidence and is redacted before saving',
      () async {
    final directory = await temp();
    final root = path.join(directory.path, 'generated');
    await RepositoryGenerationService().generate(
        repositoryRoot: Directory('../../../..').absolute.path,
        outputDirectory: root,
        blueprint: const NetworkMonitorRequirementUseCase().apply(
            const BlueprintDocument(
                project: ProjectSpec(
                    id: 'secret-log-test', name: 'Secret log test')),
            ['tcp'],
            MonitorSchema.parse('{}')),
        catalog: builtInCatalog());
    final main = File(path.join(root,
        'target/classes/group/zn/zero/prototype/NetworkMonitorMain.class'));
    await main.parent.create(recursive: true);
    await main.writeAsBytes([0]);
    await Directory(path.join(root, 'target/dependency'))
        .create(recursive: true);
    final script = File(path.join(directory.path, 'leak.dart'));
    await script.writeAsString(
        "import 'dart:io'; Future<void> main() async { print(Platform.environment['ZERO_MONITOR_BEARER_TOKEN']); await Future<void>.delayed(const Duration(minutes: 5)); }");
    final adapter = HangAdapter(script.path);
    final output =
        await Directory(path.join(directory.path, 'leak-report')).create();
    final runner = NetworkAcceptanceRunner(
        NetworkAcceptanceSettings(root, timeout: const Duration(seconds: 2)),
        output,
        processes: adapter);
    expect(await runner.execute(), 1);
    final result = await report(output.path);
    expect(result['checks']['no-secret-output']['status'], 'failed');
    expect(result['error'], 'credential appeared in raw child output');
    final token = adapter.environment!['ZERO_MONITOR_BEARER_TOKEN']!;
    expect(token.length, greaterThanOrEqualTo(32));
    expect(await File(path.join(output.path, 'normal.log')).readAsString(),
        '[REDACTED]');
    expect(await File(path.join(output.path, 'report.json')).readAsString(),
        isNot(contains(token)));
  });

  test('cancelling an actual in-flight child produces130 and cleanup evidence',
      () async {
    final directory = await temp();
    final root = await generateMemory(directory);
    await fakeBuild(root);
    final script = File(path.join(directory.path, 'hang.dart'));
    await script.writeAsString(
        "import 'dart:async'; Future<void> main() async { await Future<void>.delayed(const Duration(minutes: 5)); }");
    final adapter = HangAdapter(script.path);
    final output =
        await Directory(path.join(directory.path, 'cancel')).create();
    final runner = NetworkAcceptanceRunner(
        NetworkAcceptanceSettings(root), output,
        processes: adapter);
    final running = runner.execute();
    await adapter.started.future.timeout(const Duration(seconds: 10));
    await runner.cancel();
    expect(await running, 130);
    final result = await report(output.path);
    expect(result['status'], 'cancelled');
    expect(result['checks']['startup']['status'], 'cancelled');
    expect(result['commands'].single['cleanup'], 'stopped');
  });
}

Future<String> generateMemory(Directory directory) async {
  final root = path.join(directory.path, 'generated');
  await RepositoryGenerationService().generate(
      repositoryRoot: Directory('../../../..').absolute.path,
      outputDirectory: root,
      blueprint: const NetworkMemoryDataRequirementUseCase().apply(
          const BlueprintDocument(
              project: ProjectSpec(id: 'acceptance-test', name: 'Acceptance')),
          ['tcp']),
      catalog: builtInCatalog());
  return root;
}

Future<void> fakeBuild(String root) async {
  // 只用于报告/进程取消测试；不声称Java编译或能力运行通过。
  final file = File(path.join(root,
      'target/classes/group/zn/zero/prototype/NetworkMemoryDataMain.class'));
  await file.parent.create(recursive: true);
  await file.writeAsBytes([0]);
  await Directory(path.join(root, 'target/dependency')).create(recursive: true);
}

class HangAdapter extends IoProcessAdapter {
  final String script;
  final started = Completer<void>();
  ManagedProcess? child;
  Map<String, String>? environment;
  HangAdapter(this.script);
  @override
  Future<ManagedProcess> start(String executable, List<String> arguments,
      {required String workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true}) async {
    this.environment = environment;
    child = await super.start(Platform.resolvedExecutable, [script],
        workingDirectory: workingDirectory,
        environment: environment,
        includeParentEnvironment: includeParentEnvironment);
    started.complete();
    return child!;
  }
}

const faultIdentity = {
  'context': 'test-local',
  'containerId':
      '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
  'composeProject': 'owned-test',
  'composeService': 'mongo',
};

class CountingDocker extends IoProcessAdapter {
  int calls = 0;
  @override
  Future<ProcessRunResult> run(String executable, List<String> arguments,
      {required String workingDirectory,
      Duration timeout = const Duration(minutes: 10),
      Map<String, String>? environment}) async {
    calls++;
    throw StateError('unselected Docker must never be invoked');
  }
}
