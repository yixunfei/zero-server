import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/network_acceptance_config.dart';
import '../tool/network_probe_acceptance_config.dart';
import '../tool/network_probe_acceptance_project.dart';
import '../tool/network_probe_acceptance_runner.dart';
import '../tool/prepare_network_probe_acceptance.dart';

void main() {
  late Directory temp;
  late String project;
  late File script;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('goal026-probe-entry-');
    project = path.join(temp.path, 'project');
    script = File(path.join(temp.path, 'child.dart'));
    await script.writeAsString(_child);
  });
  tearDown(() async {
    final actual = await temp.resolveSymbolicLinks();
    expect(
        path.isWithin(
            await Directory.systemTemp.resolveSymbolicLinks(), actual),
        isTrue);
    expect(path.basename(actual), startsWith('goal026-probe-entry-'));
    await temp.delete(recursive: true);
  });
  Future<void> fixture([List<String> selected = const ['udp']]) async {
    final design = const NetworkProbeRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'fixture', name: 'Fixture')),
        selected);
    final files = {
      'blueprint.json': const BlueprintCodec().encode(design),
      'reports/repository-source.json':
          jsonEncode({'snapshotSha256': 'a' * 64}),
      'src/main/java/generated/Managed.java':
          'package generated; final class Managed {}'
    };
    for (final item in files.entries) {
      final file = File(path.join(project, item.key));
      await file.parent.create(recursive: true);
      await file.writeAsString(item.value);
    }
    final metadata =
        File(path.join(project, '.prototype-builder/ownership.json'));
    await metadata.parent.create(recursive: true);
    await metadata.writeAsString(jsonEncode({
      'schema': 'zero.prototype.project-ownership',
      'schemaVersion': '1.0.0',
      'projectId': 'fixture',
      'profileId': networkProbeProfileId,
      'files': [
        for (final entry in files.entries)
          {
            'path': entry.key,
            'owner': 'generated',
            'sha256': sha256.convert(utf8.encode(entry.value)).toString(),
            'sourceRef': 'fixture',
            'requirementRefs': <String>[]
          }
      ]
    }));
    await prepareNetworkProbeAcceptance(project);
    for (final name in [probeMainClass, probeFixtureClass]) {
      final file = File(path.join(
          project, 'target/classes/${name.replaceAll('.', '/')}.class'));
      await file.parent.create(recursive: true);
      await file.writeAsBytes([1, 2, 3]);
    }
    final jar = File(path.join(project, 'target/dependency/fixture.jar'));
    await jar.parent.create(recursive: true);
    await jar.writeAsBytes([4, 5]);
  }

  Future<Map<String, dynamic>> report(String label) async => jsonDecode(
          await File(path.join(temp.path, label, 'report.json')).readAsString())
      as Map<String, dynamic>;

  test('strict settings reject unknown values and invalid budgets without echo',
      () async {
    final file = File(path.join(temp.path, 'settings.json'));
    await file.writeAsString(jsonEncode(
        {'generatedDirectory': project, 'password': 'do-not-echo-private'}));
    await expectLater(
        NetworkProbeAcceptanceSettings.load(file.path),
        throwsA(isA<NetworkAcceptanceFailure>().having(
            (e) => e.message, 'message', isNot(contains('do-not-echo')))));
    expect(
        () => NetworkProbeAcceptanceSettings(project, timeout: Duration.zero)
            .validate(),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(
        () => NetworkProbeAcceptanceSettings(project,
                timeout: const Duration(seconds: 301))
            .validate(),
        throwsA(isA<NetworkAcceptanceFailure>()));
  });
  test(
      'UDP-only shared admission succeeds without a business handler or credentials',
      () async {
    await fixture();
    final selected = await NetworkProbeAcceptanceProject.inspect(project);
    expect(selected.transports, ['udp']);
    expect(selected.kcp, isFalse);
  });
  test('preparer never overwrites a real user fixture', () async {
    await fixture();
    final user = File(path.join(
        project, 'src/main/java/example/ProbeBoundaryAcceptance.java'));
    await user.writeAsString('user changed');
    await expectLater(prepareNetworkProbeAcceptance(project),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(await user.readAsString(), 'user changed');
  });
  test('managed tampering rejects before any process starts', () async {
    await fixture();
    await File(path.join(project, 'blueprint.json')).writeAsString('{}');
    final adapter = _Adapter(script.path);
    expect(
        await NetworkProbeAcceptanceRunner(
                NetworkProbeAcceptanceSettings(project),
                path.join(temp.path, 'changed'),
                processes: adapter)
            .run(),
        1);
    expect(adapter.started, isEmpty);
    expect((await report('changed'))['commands'], isEmpty);
  });
  test('unselected security path is not opened', () async {
    await fixture();
    final adapter = _Adapter(script.path);
    expect(
        await NetworkProbeAcceptanceRunner(
                NetworkProbeAcceptanceSettings(project,
                    environmentFile:
                        path.join(temp.path, 'must-not-be-opened')),
                path.join(temp.path, 'unselected'),
                processes: adapter)
            .run(),
        1);
    expect(adapter.started, isEmpty);
    expect((await report('unselected'))['failure'],
        'unselected security references refused');
  });
  test('existing or contained evidence is preserved', () async {
    await fixture();
    final marker = File(path.join(temp.path, 'existing', 'keep'));
    await marker.parent.create();
    await marker.writeAsString('keep');
    await expectLater(
        NetworkProbeAcceptanceRunner(
                NetworkProbeAcceptanceSettings(project), marker.parent.path)
            .run(),
        throwsA(isA<NetworkAcceptanceFailure>()));
    await expectLater(
        NetworkProbeAcceptanceRunner(NetworkProbeAcceptanceSettings(project),
                path.join(project, 'evidence'))
            .run(),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(await marker.readAsString(), 'keep');
  });
  test(
      'injected orchestration proves EOF, deadline single-send and no inherited secrets',
      () async {
    await fixture();
    final adapter = _Adapter(script.path);
    expect(
        await NetworkProbeAcceptanceRunner(
            NetworkProbeAcceptanceSettings(project),
            path.join(temp.path, 'normal'),
            processes: adapter,
            parentEnvironment: _GuardMap({
              'PATH': Platform.environment['PATH']!,
              if (Platform.isWindows)
                'SystemRoot': Platform.environment['SystemRoot']!,
              'ZERO_UNSELECTED': 'never-read',
              'JAVA_TOOL_OPTIONS': 'never-read'
            })).run(),
        0,
        reason: jsonEncode(await report('normal')));
    final actual = await report('normal');
    expect(actual['status'], 'passed');
    expect(actual['evidenceType'], 'injected-orchestration-fixture');
    expect(actual['checks']['native-deadline']['observed']['udpDatagrams'], 1);
    expect(actual['checks']['natural-exit']['status'], 'passed');
    expect(actual['checks']['port-release']['status'], 'passed');
    expect(adapter.parentFlags.every((flag) => !flag), isTrue);
    expect(
        adapter.environments.every((environment) => environment.keys.every(
            (key) => !key.startsWith('ZERO_') && key != 'JAVA_TOOL_OPTIONS')),
        isTrue);
    expect(actual['quality'], 'not-executed-by-runner');
    expect(
        (actual['commands'] as List)
            .where((entry) => entry['label'] == 'udp-echo')
            .single['command'],
        containsAll(['-Dstdout.encoding=UTF-8', '-Dstderr.encoding=UTF-8']));
    expect(actual['regeneration'], 'not-executed-by-runner');
  });
  test('a second fake UDP send is rejected instead of hidden as retry',
      () async {
    await fixture();
    final adapter = _Adapter(script.path, sends: 2);
    expect(
        await NetworkProbeAcceptanceRunner(
                NetworkProbeAcceptanceSettings(project),
                path.join(temp.path, 'retry'),
                processes: adapter)
            .run(),
        1);
    expect((await report('retry'))['checks']['native-deadline']['status'],
        'failed');
    expect(await adapter.started.last.process.exitCode, anyOf(0, 1));
  });
  test(
      'cancel after actual fixture process start drains and stops its exact PID',
      () async {
    await fixture();
    final adapter = _Adapter(script.path, hang: true);
    final runner = NetworkProbeAcceptanceRunner(
        NetworkProbeAcceptanceSettings(project), path.join(temp.path, 'cancel'),
        processes: adapter);
    final running = runner.run();
    await Future.any<void>([
      adapter.hanging.future,
      running.then<void>(
          (code) => throw StateError('ended before child started: $code'))
    ]).timeout(const Duration(seconds: 5));
    runner.cancel();
    expect(await running, 130);
    expect((await report('cancel'))['status'], 'cancelled');
    expect(await adapter.started.last.process.exitCode, isNot(0));
  });
  test('selected secret output is redacted and fails with a complete report',
      () async {
    await fixture(['kcp']);
    final values = <String, String>{};
    for (final key in probeEnvironmentKeys) {
      final file = File(path.join(temp.path, key));
      if (key == 'ZERO_PROBE_TOKEN_FILE')
        await file.writeAsString('T' * 43);
      else if (key == 'ZERO_PROBE_KEYSTORE_PASSWORD_FILE')
        await file.writeAsString('synthetic-only-password');
      else
        await file.writeAsBytes([1, 2, 3]);
      values[key] = file.path;
    }
    final reference = File(path.join(temp.path, 'security.properties'));
    await reference.writeAsString(values.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('\n'));
    final bad = File(path.join(temp.path, 'bad-token'));
    await bad.writeAsString('B' * 43);
    final trust = File(path.join(temp.path, 'other-cert'));
    await trust.writeAsBytes([8, 9]);
    final adapter = _Adapter(script.path, leak: true);
    expect(
        await NetworkProbeAcceptanceRunner(
                NetworkProbeAcceptanceSettings(project,
                    environmentFile: reference.path,
                    badTokenFile: bad.path,
                    untrustedCertificateFile: trust.path),
                path.join(temp.path, 'leak'),
                processes: adapter)
            .run(),
        1);
    final actual = await report('leak');
    expect(actual['secretOutput'], isTrue);
    expect(actual['status'], 'failed');
    final log =
        await File(path.join(temp.path, 'leak/self-test.log')).readAsString();
    expect(log, isNot(contains('T' * 43)));
    expect(log, contains('[REDACTED]'));
  });

  test('caller timeout is failed evidence and cleans the owned process',
      () async {
    await fixture();
    final adapter = _Adapter(script.path, hang: true);
    expect(
        await NetworkProbeAcceptanceRunner(
                NetworkProbeAcceptanceSettings(project,
                    timeout: const Duration(seconds: 1)),
                path.join(temp.path, 'timeout'),
                processes: adapter)
            .run(),
        1);
    expect((await report('timeout'))['timedOut'], isTrue);
    expect(await adapter.started.last.process.exitCode, isNot(0));
  });
}

class _GuardMap extends MapBase<String, String> {
  final Map<String, String> source;
  _GuardMap(this.source);
  @override
  Iterable<String> get keys => source.keys;
  @override
  String? operator [](Object? key) {
    if (key == 'ZERO_UNSELECTED' || key == 'JAVA_TOOL_OPTIONS')
      throw StateError('unselected read');
    return source[key];
  }

  @override
  void operator []=(String key, String value) =>
      throw UnsupportedError('readonly');
  @override
  void clear() => throw UnsupportedError('readonly');
  @override
  String? remove(Object? key) => throw UnsupportedError('readonly');
}

class _Adapter extends IoProcessAdapter {
  final String script;
  final bool hang;
  final bool leak;
  final int sends;
  final started = <ManagedProcess>[];
  final environments = <Map<String, String>>[];
  final parentFlags = <bool>[];
  final hanging = Completer<void>();
  _Adapter(this.script, {this.hang = false, this.sends = 1, this.leak = false});
  @override
  Future<ManagedProcess> start(String executable, List<String> arguments,
      {required String workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true}) async {
    final mode = arguments.contains('-version')
        ? 'version'
        : arguments.contains('self-test')
            ? (hang
                ? 'hang'
                : leak
                    ? 'leak'
                    : 'self')
            : arguments.contains('serve')
                ? 'serve'
                : arguments.contains('rollback')
                    ? 'rollback'
                    : arguments.contains('udp') &&
                            arguments.contains(probeFixtureClass)
                        ? 'udp-boundaries'
                        : arguments.contains('timeout-udp')
                            ? 'udp-timeout'
                            : arguments.contains('malformed-utf8')
                                ? 'malformed'
                                : arguments.any((value) =>
                                        value.endsWith('malformed-utf8.txt'))
                                    ? 'malformed'
                                    : arguments.any((value) =>
                                            value.endsWith('oversize-text.txt'))
                                        ? 'oversize'
                                        : arguments.contains('unselected')
                                            ? 'unselected'
                                            : arguments.contains('unknown') ||
                                                    arguments.contains('bad id')
                                                ? 'invalid'
                                                : arguments.contains('ping')
                                                    ? 'ping'
                                                    : 'echo';
    environments.add(Map.of(environment ?? {}));
    parentFlags.add(includeParentEnvironment);
    final port = arguments.contains('client')
        ? arguments[arguments.indexOf('client') + 2]
        : '0';
    final child = await super.start(
        Platform.resolvedExecutable, [script, mode, port, '$sends'],
        workingDirectory: workingDirectory,
        environment: environment,
        includeParentEnvironment: includeParentEnvironment);
    started.add(child);
    if (mode == 'hang') hanging.complete();
    return child;
  }
}

const _child = r'''
import 'dart:async';import 'dart:io';
Future<void> main(List<String> args) async {
 switch(args[0]) {
  case 'version':stdout.writeln('openjdk version "21.0.13"');
  case 'self':stdout.writeln('PASS selected transports, ping, echo, cleanup');
  case 'leak':stdout.writeln(await File(Platform.environment['ZERO_PROBE_TOKEN_FILE']!).readAsString());stdout.writeln('PASS selected transports, ping, echo, cleanup');
  case 'hang':await Future<void>.delayed(const Duration(days:1));
  case 'serve':
   final socket=await RawDatagramSocket.bind(InternetAddress.loopbackIPv4,0);
   stdout.writeln('READY tcp=-1 websocket=-1 udp=${socket.port} kcp=-1 kcp_data=-1');
   await stdout.flush();await stdin.drain<void>();socket.close();
  case 'udp-boundaries':stdout.writeln('PROBE_UDP_BOUNDARIES_PASSED');
  case 'rollback':stdout.writeln('PROBE_STARTUP_ROLLBACK_PASSED');
  case 'udp-timeout':
   final socket=await RawDatagramSocket.bind(InternetAddress.loopbackIPv4,0);
   for(var i=0;i<int.parse(args[2]);i++) {
    final sent=socket.send([1],InternetAddress.loopbackIPv4,int.parse(args[1]));
    if(sent!=1)throw StateError('fixture datagram was not sent');
    await Future<void>.delayed(const Duration(milliseconds:50));
   }
   await Future<void>.delayed(const Duration(milliseconds:80));socket.close();stderr.writeln('SocketTimeoutException delivery unknown');exit(1);
  case 'ping':stdout.writeln('Message[requestId=probe-udp-ping, text=null, pong=pong, errorCode=null]');
  case 'echo':stdout.writeln('Message[requestId=probe-udp-echo, text=probe-中文-😀\nsecond line, pong=null, errorCode=null]');
  case 'unselected':stderr.writeln('IllegalArgumentException transport not selected');exit(1);
  case 'malformed':stderr.writeln('MalformedInputException');exit(1);
  case 'oversize':stderr.writeln('IllegalArgumentException exceeds 4096');exit(1);
  default:stderr.writeln('IllegalArgumentException');exit(1);
 }
}
''';
