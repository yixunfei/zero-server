import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'service_capability_acceptance_client_java.dart';
import 'service_capability_acceptance_java.dart';
import 'service_capability_acceptance_project.dart';
import 'service_online_acceptance_process.dart';
import 'service_online_acceptance_project.dart' show onlineRequire;
import 'service_mixed_admission_java.dart';

/// 有限单次独立JVM验收。必须显式指定formal或development-fixture；不调用生成器。
Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--help') {
    stdout.writeln('dart run tool/run_service_capability_acceptance.dart '
        '<formal|development-fixture> <generated-project> <new-evidence> <new-protected-material> [mixed]');
    return;
  }
  if (args.length != 4 && !(args.length == 5 && args[4] == 'mixed'))
    throw ArgumentError('explicit scope and three paths required; use --help');
  final project = await CapabilityAcceptanceProject.inspect(
      path.absolute(args[1]), args[0],
      mixed: args.length == 5);
  final evidence = await capabilityNewCanonicalPath(args[2]);
  final materials = await capabilityNewCanonicalPath(args[3]);
  final repository = await Directory(path.join(
          File.fromUri(Platform.script).parent.path, '../../../../..'))
      .resolveSymbolicLinks();
  onlineRequire(Platform.isWindows, 'driver-requires-windows-owned-job');
  onlineRequire(
      !path.equals(project.root, repository) &&
          !path.isWithin(repository, project.root),
      'project-must-be-outside-checkout');
  for (final target in [evidence, materials]) {
    onlineRequire(!overlap(target, project.root),
        'separate-project-evidence-material-roots-required');
    onlineRequire(
        await FileSystemEntity.type(target, followLinks: false) ==
            FileSystemEntityType.notFound,
        'target-must-be-new');
  }
  onlineRequire(
      !overlap(evidence, materials) && !overlap(repository, materials),
      'materials-must-be-outside-checkout-and-evidence');
  await Directory(evidence).create(recursive: true);
  await _Run(project, evidence, materials, args.length == 5).execute();
}

bool overlap(String a, String b) =>
    path.equals(a, b) || path.isWithin(a, b) || path.isWithin(b, a);

class _Run {
  final CapabilityAcceptanceProject project;
  final String evidence, protectedRoot;
  final bool mixed;
  late final ServiceOnlineCommands commands = ServiceOnlineCommands(evidence);
  late final CapabilityAcceptanceMaterial materials =
      CapabilityAcceptanceMaterial(
          protectedRoot, project.root, project.service, commands);
  final Map<String, Object?> report = {};
  _Run(this.project, this.evidence, this.protectedRoot, this.mixed);

  Future<void> execute() async {
    report.addAll({
      'schema': 'zero.capability-online-acceptance.v1',
      'status': 'running',
      'started': DateTime.now().toUtc().toIso8601String(),
      'project': project.root,
      'protectedMaterials': protectedRoot,
      'admission': project.admission,
      'inputHashesBefore': project.inputHashes,
      'commands': commands.records,
      'productionReady': false,
      'network': mixed
          ? 'real TCP and WebSocket, distinct server/client JVMs; no room'
          : 'real TCP, distinct server/client JVMs; no room',
      'notCovered': [
        'formal admission/writer when scope=development-fixture',
        'external providers',
        mixed
            ? 'TLS; all-business WebSocket parity (only authenticated snapshot/admission here)'
            : 'WebSocket/TLS',
        'all timeout/cancellation/UNKNOWN and blocked ACL intersections',
        'performance or production capacity',
        'regeneration protection (root separately owns)',
        'durable process restart recovery',
        'complete anti-cheat or full gameplay',
        'reliable notification delivery or cross-capability transactions',
      ],
    });
    final failures = <Map<String, Object?>>[];
    try {
      report['driverSourceHashes'] = await _driverHashes();
      await save();
      await materials.prepare();
      report['identityMaterial'] = {
        'randomBitsPerToken': 256,
        'authorizedSubjects': 3,
        'invalidAuthenticationTokens': 1,
        'tokenAndCredentialHashExcludedFromEvidence': true,
        'retention':
            'task-local protected files retained; no expiry/automatic rotation; cease reuse after acceptance',
      };
      report['userFiles'] = await project.addUserFiles({
        ...serviceCapabilityBusinessFiles,
        ...serviceCapabilityClientFiles,
        if (mixed) ...serviceMixedAdmissionFiles
      });
      await save();
      await commands.run(
          'environment-java', 'java', ['-version'], project.root);
      await commands.run(
          'environment-maven', 'mvn.cmd', ['-version'], project.root);
      await commands.run(
          'quality',
          'mvn.cmd',
          [
            '-B',
            '-Pquality',
            'clean',
            'verify',
            'dependency:copy-dependencies'
          ],
          project.root,
          timeout: const Duration(minutes: 10));
      await _preflight(
          'invalid-config',
          '${project.service}.runtime.boss.minSubmitMillis=0\n',
          'runtime parameter out of range');
      await _preflight(
          'invalid-credentials', '', 'invalid external credentials',
          badCredentials: true);
      final config = await materials.config('valid.properties', '');
      await _scenario(
          'default', 'group.zn.zero.prototype.ServiceApplication', config);
      await _scenario(
          'custom', 'game.capabilities.CapabilityApplication', config);
      final partial = await materials.config('reward-failure.properties',
          '${project.service}.runtime.ranking.maxReceiptsPerBoard=1\n${project.service}.runtime.ranking.maxReceiptsTotal=1\n');
      await _scenario(
          'reward-failure', 'game.capabilities.CapabilityApplication', partial);
      if (mixed) {
        for (final capacity in [4, 6]) {
          final bounded = await materials.config('mixed-$capacity.properties',
              '${project.service}.runtime.network.maxConnections=$capacity\n');
          await _scenario('mixed-$capacity',
              'game.capabilities.CapabilityApplication', bounded,
              capacity: capacity);
        }
      }
    } catch (failure) {
      failures.add(_failure('primary', failure));
    } finally {
      try {
        await project.assertUnchanged();
        report['inputFilesUnchanged'] = true;
      } catch (failure) {
        failures.add(_failure('input-preservation', failure));
        report['inputFilesUnchanged'] = false;
      }
      report['failures'] = failures;
      report['status'] = failures.isEmpty ? 'passed' : 'failed';
      report['ended'] = DateTime.now().toUtc().toIso8601String();
      await save();
    }
    onlineRequire(
        failures.isEmpty, 'capability-acceptance-failed-see-evidence');
    stdout.writeln(jsonEncode({
      'status': report['status'],
      'scope': project.scope,
      'evidence': evidence
    }));
  }

  Future<void> _preflight(String label, String overrides, String expected,
      {bool badCredentials = false}) async {
    final guard = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    ServiceOnlineProcess? process;
    final failures = <Map<String, Object?>>[];
    try {
      final config = await materials.config('$label.properties',
          '$overrides${project.service}.tcp.port=${guard.port}\n',
          invalid: badCredentials);
      process = await commands.start(
          label,
          'java',
          javaArguments('group.zn.zero.prototype.ServiceApplication', [config]),
          project.root);
      final code = await process.finish(const Duration(seconds: 15));
      onlineRequire(
          code != 0 &&
              !process.lines.any((s) => s.startsWith('SERVICE_READY ')) &&
              process.lines.any((s) => s.contains(expected)),
          'expected-preflight-error-before-bind-$label');
    } catch (failure) {
      failures.add(_failure('primary', failure));
    } finally {
      try {
        if (process != null && process.exitCode == null) {
          await process.terminate();
          await process.finish(const Duration(seconds: 10));
        }
      } catch (failure) {
        failures.add(_failure('owned-process-cleanup', failure));
      }
      try {
        await guard.close().timeout(const Duration(seconds: 3));
      } catch (failure) {
        failures.add(_failure('port-guard-cleanup', failure));
      }
    }
    report[label] = {
      'passed': failures.isEmpty,
      'guardPort': guard.port,
      'failures': failures,
      'evidence':
          'source preflight order + expected independent-process failure before occupied-port bind; not OS allocation tracing'
    };
    await save();
    onlineRequire(failures.isEmpty, 'preflight-or-cleanup-failed-$label');
  }

  Future<void> _scenario(String mode, String main, String config,
      {int? capacity}) async {
    final server = await commands.start(
        '$mode-server', 'java', javaArguments(main, [config]), project.root);
    final failures = <Map<String, Object?>>[];
    int? port;
    int? websocket;
    final releasedPorts = <int>[];
    try {
      if (mixed) {
        final ports = await server.readyEndpoints(project.service);
        onlineRequire(
            ports.tcp > 0 &&
                ports.websocket > 0 &&
                ports.tcp != ports.websocket,
            'distinct-mixed-ready-ports-required');
        port = ports.tcp;
        websocket = ports.websocket;
      } else {
        port = await server.ready(project.service);
      }
      final client = await commands.start(
          '$mode-client',
          'java',
          javaArguments(
              capacity == null
                  ? 'game.capabilities.CapabilityAcceptanceClient'
                  : 'game.capabilities.MixedAdmissionClient',
              capacity == null
                  ? [mode, '$port', materials.tokensFile]
                  : [
                      '$port',
                      '$websocket',
                      materials.tokensFile,
                      config,
                      project.service,
                      '$capacity'
                    ]),
          project.root);
      final code = await client.finish(const Duration(seconds: 60));
      onlineRequire(
          code == 0 &&
              client.lines
                      .where((s) =>
                          s ==
                          (capacity == null
                              ? 'CAPABILITY_ACCEPTANCE_OK $mode'
                              : 'MIXED_ADMISSION_OK $capacity'))
                      .length ==
                  1,
          'independent-client-did-not-complete-$mode');
      report['$mode-client-checks'] =
          client.lines.where((s) => s.startsWith('CHECK_OK ')).toList();
    } catch (failure) {
      failures.add(_failure('primary', failure));
    } finally {
      try {
        await server.stopNormally();
      } catch (failure) {
        failures.add(_failure('server-normal-close', failure));
      }
      for (final endpoint in [
        if (port != null) port,
        if (websocket != null) websocket
      ]) {
        try {
          final probe =
              await ServerSocket.bind(InternetAddress.loopbackIPv4, endpoint);
          await probe.close().timeout(const Duration(seconds: 3));
          releasedPorts.add(endpoint);
        } catch (failure) {
          failures.add(_failure('port-release-check', failure));
        }
      }
    }
    final normal =
        server.exitCode == 0 && !server.forced && server.failures.isEmpty;
    report[mode] = {
      'passed': failures.isEmpty,
      'serverLauncherPid': server.process.pid,
      'serverChildPids': server.childPids,
      'clientCommandEvidence': '$mode-client.json',
      'distinctClientProcess': true,
      'freshMemoryState': true,
      'port': port,
      if (mixed) 'websocketPort': websocket,
      if (capacity != null) 'effectiveCapacity': capacity,
      'reboundPorts': releasedPorts,
      'portRebindAfterClose': releasedPorts.length == (mixed ? 2 : 1),
      'normalExit': normal,
      'failures': failures,
      'threadEvidence': normal
          ? 'independent JVM exited normally; owned non-daemon threads did not retain process'
          : 'normal JVM/thread shutdown not confirmed; inspect precise owned process evidence'
    };
    await save();
    onlineRequire(
        failures.isEmpty && normal && releasedPorts.length == (mixed ? 2 : 1),
        'scenario-or-cleanup-failed-$mode');
  }

  Map<String, Object?> _failure(String stage, Object failure) => {
        'stage': stage,
        'type': failure.runtimeType.toString(),
        if (failure is StateError) 'reason': _redact(failure.message),
      };
  String _redact(String text) {
    for (final secret in commands.secrets) {
      text = text.replaceAll(secret, '[REDACTED]');
    }
    return text;
  }

  Future<Map<String, String>> _driverHashes() async {
    final result = <String, String>{};
    for (final name in [
      'run_service_capability_acceptance.dart',
      'service_capability_acceptance_project.dart',
      'service_capability_acceptance_java.dart',
      'service_capability_acceptance_client_java.dart',
      'service_online_acceptance_process.dart',
      'service_online_acceptance_windows.dart',
      'service_online_acceptance_project.dart',
      'acceptance_managed_project.dart',
      'service_mixed_admission_java.dart'
    ]) {
      result[name] = sha256
          .convert(await File(
                  path.join(File.fromUri(Platform.script).parent.path, name))
              .readAsBytes())
          .toString();
    }
    return result;
  }

  List<String> javaArguments(String main, List<String> arguments) =>
      ['-cp', 'target/classes;target/dependency/*', main, ...arguments];
  Future<void> save() => File(path.join(evidence, 'result.json')).writeAsString(
      const JsonEncoder.withIndent('  ').convert(report),
      flush: true);
}
