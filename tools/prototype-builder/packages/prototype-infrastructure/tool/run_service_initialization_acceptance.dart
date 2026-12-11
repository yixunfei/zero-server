import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'acceptance_managed_project.dart';
import 'service_acceptance_existing_material.dart';
import 'service_capability_acceptance_client_java.dart';
import 'service_capability_acceptance_project.dart';
import 'service_initialization_acceptance_java.dart';
import 'service_online_acceptance_process.dart';
import 'service_online_acceptance_project.dart' show onlineRequire;

/// 单次正式工程期限验收；工程和保护材料只读，源码/class 只写新证据目录。
Future<void> main(List<String> args) async {
  try {
    if (args.length == 1 && args.single == '--help') {
      stdout.writeln('dart run tool/run_service_initialization_acceptance.dart '
          '<formal-project> <existing-protected-material> <new-evidence>\n'
          'Requires an already quality-verified mixed TCP/WS six-capability build. '
          'Does not run Maven, regenerate, or change project/material files.');
      return;
    }
    onlineRequire(args.length == 3, 'three-explicit-paths-required');
    onlineRequire(Platform.isWindows, 'windows-owned-job-required');
    final root = await acceptanceExactPath(args[0], directory: true);
    final material = await acceptanceExactPath(args[1], directory: true);
    final evidence = path.normalize(path.absolute(args[2]));
    final repository = await Directory(path.join(
            File.fromUri(Platform.script).parent.path, '../../../../..'))
        .resolveSymbolicLinks();
    await acceptanceParentsWithoutLinks(evidence);
    onlineRequire(
        await FileSystemEntity.type(evidence, followLinks: false) ==
            FileSystemEntityType.notFound,
        'new-evidence-required');
    onlineRequire(
        !_overlap(root, repository) &&
            !_overlap(material, repository) &&
            !_overlap(root, material) &&
            !_overlap(root, evidence) &&
            !_overlap(material, evidence),
        'separate-external-project-material-and-evidence-required');
    for (final component in [root, evidence]) {
      onlineRequire(!RegExp(r'[;\r\n]').hasMatch(component),
          'unambiguous-classpath-component-required');
    }
    final project =
        await CapabilityAcceptanceProject.inspect(root, 'formal', mixed: true);
    final parameters = project.admission['parameters'] as Map;
    onlineRequire(
        parameters.containsKey('runtime.network.initializationTimeoutMillis') &&
            (parameters['runtime.network.maxConnections'] as int) >= 4 &&
            parameters['runtime.network.idleTimeoutMillis'] == 60000,
        'initialization-parameter-and-independent-idle-budget-required');
    onlineRequire(RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(project.service),
        'safe-explicit-property-prefix-required');
    await Directory(evidence).create(recursive: true);
    await acceptanceExactPath(evidence, directory: true);
    await _InitializationRun(project, material, evidence).execute();
  } catch (failure) {
    // Parser/IO/credential exceptions may contain input; do not print their text.
    stderr.writeln(jsonEncode({
      'status': 'failed',
      'failureType': failure.runtimeType.toString(),
      'productionReady': false
    }));
    exitCode = 1;
  }
}

bool _overlap(String a, String b) =>
    path.equals(a, b) || path.isWithin(a, b) || path.isWithin(b, a);

class _InitializationRun {
  final CapabilityAcceptanceProject project;
  final String materialRoot, evidence;
  late final ServiceOnlineCommands commands = ServiceOnlineCommands(evidence);
  late final ServiceAcceptanceExistingMaterial material =
      ServiceAcceptanceExistingMaterial(
          materialRoot, project.service, evidence, project.root, commands);
  final Map<String, String> _builtHashes = {};
  final Map<String, Object?> report = {};
  String _stage = 'preflight';
  _InitializationRun(this.project, this.materialRoot, this.evidence);
  String get _classes => path.join(evidence, 'classes');
  String get _runtimeClasspath =>
      '${path.join(project.root, 'target/classes')};${path.join(project.root, 'target/dependency/*')}';

  Future<void> execute() async {
    report.addAll({
      'schema': 'zero.initialization-acceptance.v1',
      'status': 'running',
      'startedUtc': DateTime.now().toUtc().toIso8601String(),
      'project': project.root,
      'evidence': evidence,
      'protectedMaterialRoot': materialRoot,
      'admission': project.admission,
      'inputHashesBefore': project.inputHashes,
      'commands': commands.records,
      'productionReady': false,
      'projectBuildPrecondition':
          'root has quality-verified this built formal project; this driver does not rerun Maven',
      'notCovered': [
        'partial-message read, actual-write, or whole-request deadlines',
        'TLS in this generated sample',
        'performance, production SLO, or all failure combinations'
      ]
    });
    final failures = <Map<String, String>>[];
    try {
      await _save();
      _stage = 'existing-material-verification';
      await material.verify();
      report['materialVerifiedWithoutModification'] = true;
      _stage = 'built-project-and-wire-verification';
      final wire = await _verifyBuiltProject();
      report['builtFilesBefore'] = Map<String, String>.of(_builtHashes);
      report['driverSourceHashes'] = await _driverHashes();
      _stage = 'client-compilation';
      await _prepareClient(wire);
      final observations = <int, Map<String, int>>{};
      for (final millis in [100, 400]) {
        _stage = 'initialization-$millis';
        observations[millis] = await _scenario(millis);
      }
      _stage = 'effective-timeout-comparison';
      final short = observations[100]!['tcp-no-first-packet']!;
      final long = observations[400]!['tcp-no-first-packet']!;
      onlineRequire(long > short + 100000000,
          'configured-initialization-change-not-observed');
      report['comparison'] = {
        'shortMillis': 100,
        'longMillis': 400,
        'shortObservedNanos': short,
        'longObservedNanos': long,
        'longerSettingActuallyLater': true,
        'productionSloClaim': false
      };
    } catch (failure) {
      failures.add(_failure(_stage, failure));
    } finally {
      try {
        await project.assertUnchanged();
        await _assertBuiltUnchanged();
        report['projectInputsAndBuildUnchanged'] = true;
      } catch (failure) {
        failures.add(_failure('project-preservation', failure));
      }
      try {
        await material.assertUnchanged();
        report['protectedMaterialUnchanged'] = material.verified;
      } catch (failure) {
        failures.add(_failure('material-preservation', failure));
      }
      report['status'] = failures.isEmpty ? 'passed' : 'failed';
      report['failures'] = failures;
      report['endedUtc'] = DateTime.now().toUtc().toIso8601String();
      await _save();
    }
    onlineRequire(
        failures.isEmpty, 'initialization-acceptance-failed-see-evidence');
    stdout.writeln(jsonEncode(
        {'status': 'passed', 'evidence': evidence, 'productionReady': false}));
  }

  Future<String> _verifyBuiltProject() async {
    const relative = 'src/main/java/game/capabilities/CapabilityWire.java';
    final wire = await acceptanceInsideFile(project.root, relative);
    final bytes = await readAcceptanceBytes(wire.path, 64 * 1024);
    final digest = sha256.convert(bytes).toString();
    onlineRequire(
        digest ==
            sha256
                .convert(utf8.encode(serviceCapabilityClientFiles[relative]!))
                .toString(),
        'existing-capability-wire-source-mismatch');
    _builtHashes[relative] = digest;
    _builtHashes.addAll(await _runtimeFiles());
    for (final type in [
      'ServiceApplication',
      'ServiceSettings',
      'ServiceProtocol'
    ]) {
      onlineRequire(
          _builtHashes.containsKey(
              'target/classes/group/zn/zero/prototype/$type.class'),
          'generated-runtime-class-required');
    }
    return wire.path;
  }

  Future<Map<String, String>> _runtimeFiles() async {
    final files = <String, String>{};
    for (final directory in ['target/classes', 'target/dependency']) {
      final folder = await acceptanceExactPath(
          path.join(project.root, directory),
          directory: true);
      int count = 0;
      await for (final entry
          in Directory(folder).list(recursive: true, followLinks: false)) {
        onlineRequire(++count <= 10000, 'bounded-built-file-inventory');
        if (entry is Directory) {
          await acceptanceExactPath(entry.path, directory: true);
          continue;
        }
        onlineRequire(entry is File, 'built-project-links-rejected');
        await acceptanceExactPath(entry.path, directory: false);
        final relative =
            path.relative(entry.path, from: project.root).replaceAll('\\', '/');
        // Only runtime classpath inputs; unrelated user files are not read or hashed.
        if (!(entry.path.endsWith('.class') ||
            entry.path.endsWith('.jar') ||
            relative == 'target/classes/service-runtime.properties')) continue;
        files[relative] = sha256
            .convert(await readAcceptanceBytes(entry.path, 64 * 1024 * 1024))
            .toString();
      }
      onlineRequire(count > 0, 'already-built-project-required');
    }
    onlineRequire(
        files.keys.any((file) =>
            file.startsWith('target/dependency/') && file.endsWith('.jar')),
        'built-runtime-dependencies-required');
    return files;
  }

  Future<void> _prepareClient(String wire) async {
    final source = File(path.join(
        evidence, 'src/game/capabilities/InitializationDeadlineClient.java'));
    await source.parent.create(recursive: true);
    await source.create(exclusive: true);
    await source.writeAsString(serviceInitializationAcceptanceJava,
        flush: true);
    await Directory(_classes).create();
    report['clientSourceSha256'] =
        sha256.convert(await source.readAsBytes()).toString();
    // Compile the SHA-checked existing wire source into evidence too: never trust
    // an unrecorded stale CapabilityWire.class or write into project target.
    await commands.run(
        'client-javac',
        'javac',
        [
          '--release',
          '21',
          '-encoding',
          'UTF-8',
          '-proc:none',
          '-cp',
          _runtimeClasspath,
          '-d',
          _classes,
          source.path,
          wire
        ],
        project.root,
        timeout: const Duration(seconds: 60));
    final classes = <String, String>{};
    await for (final entry in Directory(_classes).list(recursive: true)) {
      if (entry is File) {
        classes[path.relative(entry.path, from: evidence).replaceAll(
            '\\', '/')] = sha256.convert(await entry.readAsBytes()).toString();
      }
    }
    report['clientClassHashes'] = classes;
    await _save();
  }

  Future<Map<String, int>> _scenario(int millis) async {
    final config =
        File(path.join(evidence, 'initialization-$millis.properties'));
    await config.create(exclusive: true);
    await config.writeAsString(
        '${project.service}.credentialsFile=${material.identitiesFile.replaceAll('\\', '/')}\n'
        '${project.service}.runtime.network.initializationTimeoutMillis=$millis\n',
        flush: true);
    ServiceOnlineProcess? server, client;
    ({int tcp, int websocket})? ports;
    final failures = <Map<String, String>>[];
    final measurements = <String, int>{};
    final checks = <String>[];
    final rebound = <int>[];
    try {
      server = await commands.start(
          'initialization-$millis-server',
          'java',
          [
            '-cp',
            _runtimeClasspath,
            'group.zn.zero.prototype.ServiceApplication',
            config.path
          ],
          project.root);
      ports = await server.readyEndpoints(project.service);
      onlineRequire(
          ports.tcp > 0 && ports.websocket > 0 && ports.tcp != ports.websocket,
          'distinct-live-mixed-endpoints-required');
      client = await commands.start(
          'initialization-$millis-client',
          'java',
          [
            '-cp',
            '$_classes;$_runtimeClasspath',
            'game.capabilities.InitializationDeadlineClient',
            '${ports.tcp}',
            '${ports.websocket}',
            material.tokensFile,
            config.path,
            project.service,
            '$millis'
          ],
          project.root);
      final code = await client.finish(const Duration(seconds: 60));
      _clientEvidence(client, code, millis, measurements, checks);
    } catch (failure) {
      failures.add(_failure('scenario', failure));
    } finally {
      try {
        if (client != null && client.exitCode == null) {
          await client.terminate();
          await client.finish(const Duration(seconds: 10));
        }
      } catch (failure) {
        failures.add(_failure('client-cleanup', failure));
      }
      try {
        if (server != null) await server.stopNormally();
      } catch (failure) {
        failures.add(_failure('server-normal-close', failure));
      }
      if (ports != null) {
        for (final port in [ports.tcp, ports.websocket]) {
          try {
            final probe =
                await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
            await probe.close().timeout(const Duration(seconds: 3));
            rebound.add(port);
          } catch (failure) {
            failures.add(_failure('port-release-check', failure));
          }
        }
      }
    }
    final normal = server != null &&
        server.exitCode == 0 &&
        !server.forced &&
        server.failures.isEmpty;
    final clientNormal = client != null &&
        client.exitCode == 0 &&
        !client.forced &&
        client.failures.isEmpty;
    final distinct = server != null &&
        client != null &&
        server.process.pid != client.process.pid &&
        server.childPids.isNotEmpty &&
        client.childPids.isNotEmpty &&
        !server.childPids.any(client.childPids.contains);
    final passed = failures.isEmpty &&
        normal &&
        clientNormal &&
        distinct &&
        rebound.length == 2;
    report['initialization-$millis'] = {
      'passed': passed,
      'effectiveInitializationMillis': millis,
      'checks': checks,
      'elapsedNanos': measurements,
      'serverChildPids': server?.childPids,
      'clientChildPids': client?.childPids,
      'distinctClientAndServerProcesses': distinct,
      'serverNormalExit': normal,
      'clientNormalExit': clientNormal,
      'reboundPorts': rebound,
      'failures': failures
    };
    await _save();
    onlineRequire(passed, 'initialization-scenario-or-cleanup-failed');
    return measurements;
  }

  void _clientEvidence(ServiceOnlineProcess client, int code, int millis,
      Map<String, int> measurements, List<String> checks) {
    onlineRequire(
        code == 0 &&
            client.lines
                    .where((line) =>
                        line == 'INITIALIZATION_ACCEPTANCE_OK $millis')
                    .length ==
                1,
        'independent-deadline-client-not-successful');
    final measure = RegExp(r'^MEASURE ([a-z-]+) ([0-9]+)$');
    for (final line in client.lines) {
      final match = measure.firstMatch(line);
      if (match != null) {
        onlineRequire(
            !measurements.containsKey(match[1]), 'duplicate-measurement');
        measurements[match[1]!] = int.parse(match[2]!);
      }
      if (line.startsWith('CHECK_OK ')) checks.add(line.substring(9));
    }
    final expected = [
      'tcp-no-first-packet',
      'ws-incomplete-http-head',
      'ws-upgrade-without-authentication',
      if (millis == 400) ...[
        'authenticated-tcp-ws-survive-initialization-deadline',
        'invalid-token-does-not-confirm-initialization'
      ]
    ];
    onlineRequire(
        checks.length == expected.length &&
            checks.toSet().containsAll(expected),
        'exact-deadline-checks-required');
    onlineRequire(
        measurements.keys.toSet().containsAll(
                expected.where((e) => !e.startsWith('authenticated-'))) &&
            measurements.length == (millis == 400 ? 4 : 3),
        'exact-deadline-measurements-required');
  }

  Future<void> _assertBuiltUnchanged() async {
    if (_builtHashes.isEmpty) return;
    final current = await _runtimeFiles();
    const wire = 'src/main/java/game/capabilities/CapabilityWire.java';
    current[wire] = sha256
        .convert(await readAcceptanceBytes(
            (await acceptanceInsideFile(project.root, wire)).path, 64 * 1024))
        .toString();
    onlineRequire(
        current.length == _builtHashes.length &&
            current.keys.toSet().containsAll(_builtHashes.keys),
        'formal-build-inventory-changed');
    for (final entry in _builtHashes.entries) {
      onlineRequire(
          current[entry.key] == entry.value, 'formal-build-or-wire-changed');
    }
  }

  Future<Map<String, String>> _driverHashes() async {
    final result = <String, String>{};
    for (final name in [
      'run_service_initialization_acceptance.dart',
      'service_initialization_acceptance_java.dart',
      'service_acceptance_existing_material.dart',
      'service_capability_acceptance_project.dart',
      'service_capability_acceptance_client_java.dart',
      'acceptance_managed_project.dart',
      'service_online_acceptance_process.dart',
      'service_online_acceptance_windows.dart'
    ]) {
      result[name] = sha256
          .convert(await File(
                  path.join(File.fromUri(Platform.script).parent.path, name))
              .readAsBytes())
          .toString();
    }
    return result;
  }

  Map<String, String> _failure(String stage, Object failure) =>
      {'stage': stage, 'type': failure.runtimeType.toString()};
  Future<void> _save() => File(path.join(evidence, 'result.json'))
      .writeAsString(const JsonEncoder.withIndent('  ').convert(report),
          flush: true);
}
