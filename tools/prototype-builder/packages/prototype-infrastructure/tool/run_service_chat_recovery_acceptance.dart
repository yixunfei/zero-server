import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'acceptance_managed_project.dart';
import 'service_acceptance_existing_material.dart';
import 'service_capability_acceptance_client_java.dart';
import 'service_capability_acceptance_project.dart';
import 'service_chat_recovery_acceptance_java.dart';
import 'service_online_acceptance_process.dart';
import 'service_online_acceptance_project.dart' show onlineRequire;

const _requirementId = 'requirement.1';
const _caseId = 'requirement.1.acceptance.positive';
const _title = '重新订阅聊天频道后查询历史水位，并明确识别历史缺口。';
const _step = '使用两个已授权账号连接并订阅公共频道；记录水位后断开一个账号；'
    '另一个账号发送超过历史窗口的消息；重新连接并携带旧水位查询历史。';
const _assertion = '返回当前频道水位和明确的历史缺口标志；重新订阅得到当前快照；'
    '不会把缺失历史伪装成完整成功，也不会生成游戏房间。';

/// Frozen formal project + explicit native export. No generator, Maven, or material creation.
Future<void> main(List<String> args) async {
  try {
    if (args.length == 1 && args.single == '--help') {
      stdout.writeln('dart run tool/run_service_chat_recovery_acceptance.dart '
          '<formal-project> <native-export.json> <new-evidence> <existing-material>\n'
          'Read-only: --inspect <formal-project> <native-export.json>');
      return;
    }
    if (args.length == 3 && args[0] == '--inspect') {
      final input = await _inspect(args[1], args[2]);
      stdout.writeln(jsonEncode({
        'status': 'inputs-verified',
        'runtimeExecuted': false,
        'case': input.caseEvidence,
        'productionReady': false
      }));
      return;
    }
    onlineRequire(args.length == 4, 'four-explicit-paths-required');
    onlineRequire(Platform.isWindows, 'windows-owned-job-required');
    final input = await _inspect(args[0], args[1]);
    final evidence = path.normalize(path.absolute(args[2]));
    final material = await acceptanceExactPath(args[3], directory: true);
    await acceptanceParentsWithoutLinks(evidence);
    onlineRequire(
        await FileSystemEntity.type(evidence, followLinks: false) ==
            FileSystemEntityType.notFound,
        'new-evidence-required');
    final repository = await _repository();
    onlineRequire(
        !_overlap(repository, material), 'external-material-required');
    onlineRequire(
        !_overlap(input.project.root, evidence) &&
            !_overlap(input.project.root, material) &&
            !_overlap(evidence, material) &&
            !path.equals(evidence, input.nativePath) &&
            !path.isWithin(evidence, input.nativePath),
        'distinct-project-evidence-native-material-roots-required');
    await Directory(evidence).create(recursive: true);
    await _RecoveryRun(input, evidence, material).execute();
  } catch (failure) {
    // This also covers preflight; never print exception text from a file/parser.
    stderr.writeln(jsonEncode({
      'status': 'failed',
      'failureType': failure.runtimeType.toString(),
      if (failure is StateError) 'reason': failure.message,
      'productionReady': false
    }));
    exitCode = 1;
  }
}

bool _overlap(String a, String b) =>
    path.equals(a, b) || path.isWithin(a, b) || path.isWithin(b, a);
Future<String> _repository() => Directory(
        path.join(File.fromUri(Platform.script).parent.path, '../../../../..'))
    .resolveSymbolicLinks();
Object? _canonical(Object? value) => switch (value) {
      Map map => {
          for (final key in map.keys.cast<String>().toList()..sort())
            key: _canonical(map[key])
        },
      List list => list.map(_canonical).toList(),
      _ => value
    };
bool _same(Object? a, Object? b) =>
    jsonEncode(_canonical(a)) == jsonEncode(_canonical(b));
Future<String> _digest(String file, [int limit = 4 * 1024 * 1024]) async =>
    sha256.convert(await readAcceptanceBytes(file, limit)).toString();
Future<Map<String, dynamic>> _jsonInput(String file) async =>
    jsonDecode(utf8.decode(await readAcceptanceBytes(file, 4 * 1024 * 1024)))
        as Map<String, dynamic>;

class _Inputs {
  final CapabilityAcceptanceProject project;
  final String nativePath, nativeHash;
  final Map<String, Object?> caseEvidence;
  _Inputs(this.project, this.nativePath, this.nativeHash, this.caseEvidence);
}

Future<_Inputs> _inspect(String suppliedProject, String suppliedNative) async {
  final root = await acceptanceExactPath(suppliedProject, directory: true);
  final native = await acceptanceExactPath(suppliedNative, directory: false);
  onlineRequire(
      !_overlap(root, await _repository()), 'external-project-required');
  onlineRequire(
      !path.isWithin(root, native), 'separate-native-export-required');
  final original = const BlueprintCodec()
      .decode(utf8.decode(await readAcceptanceBytes(native, 4 * 1024 * 1024)));
  final document = const BlueprintCodec().decode(utf8.decode(
      await readAcceptanceBytes(
          path.join(root, 'blueprint.json'), 4 * 1024 * 1024)));
  onlineRequire(
      original.project.id == document.project.id &&
          _same(original.requirements.toJson(), document.requirements.toJson()),
      'native-project-and-entire-requirement-graph-must-match-bound-output');
  // Reject the wrong original project before current-catalog admission. An old
  // output may also lack newly required parameters; neither is this native case.
  final project = await CapabilityAcceptanceProject.inspect(root, 'formal');
  final assembly = ServiceAssemblyPlan.resolve(document);
  final entry = assembly.requirementResolution.byRequirementId[_requirementId];
  onlineRequire(
      assembly.valid &&
          entry != null &&
          entry.valid &&
          entry.requirement.ownerRef == project.service &&
          entry.intent?.mode == ServiceRequirementMode.capabilityAcceptance &&
          entry.intent?.capability == OnlineCapability.chat &&
          entry.declaration?.feature == OnlineCapability.chat &&
          entry.declaration?.service.id == project.service,
      'actual-chat-requirement-association-required');
  final selected = entry!;
  onlineRequire(
      selected.requirement.description == _title &&
          selected.acceptanceCases.length == 1 &&
          selected.acceptanceCases.single.id == _caseId &&
          selected.acceptanceCases.single.kind == 'recovery' &&
          selected.acceptanceCases.single.title == _title &&
          _same(selected.acceptanceCases.single.steps, [_step]) &&
          _same(selected.acceptanceCases.single.assertions, [_assertion]),
      'exact-reviewed-recovery-case-required-not-just-id');
  final catalog = builtInCatalog();
  final composed = const PrototypeComposer()
      .compose(CompositionInput(blueprint: document, catalog: catalog));
  onlineRequire(
      const GenerationReadinessUseCase()
          .check(blueprint: document, plan: composed)
          .ready,
      'formal-readiness-required');
  await _boundSources(project, document, selected);
  await _caseReport(project, selected);
  final defaults = project.admission['parameters'] as Map;
  for (final expected in {
    'runtime.chat.maxMessagesPerChannel': 100,
    'runtime.chat.maxQueryMessages': 100,
    'runtime.chat.maxMessagesTotal': 1600,
    'runtime.chat.maxMessageBytes': 1024,
    'runtime.chat.maxWindowBytesPerChannel': 102400,
    'runtime.chat.maxSendsPerWindow': 20,
    'runtime.chat.rateWindowMillis': 1000,
  }.entries) {
    onlineRequire(defaults[expected.key] == expected.value,
        'reviewed-chat-default-precondition-required');
  }
  final nativeHash = await _digest(native);
  return _Inputs(project, native, nativeHash, {
    'nativeExport': native,
    'nativeExportSha256': nativeHash,
    'projectId': document.project.id,
    'requirementId': _requirementId,
    'acceptanceCaseId': _caseId,
    'kind': 'recovery',
    'resolvedBinding': selected.toJson(),
    'fixtureOverrides': {
      'runtime.chat.maxMessagesPerChannel': 3,
      'runtime.chat.maxQueryMessages': 3
    },
    'generationPlanStatusUnchanged': true,
    'doesNotCertifyOtherFreeTextOrRequirements': true
  });
}

Future<void> _boundSources(CapabilityAcceptanceProject project,
    BlueprintDocument document, ServiceRequirementEntry entry) async {
  final bindings = document.bindings
      .where((b) => b.contractRef == entry.declaration!.contract.id)
      .toList();
  onlineRequire(
      bindings.length == 1 &&
          bindings.single.moduleId == 'zero-social' &&
          bindings.single.providerId == 'repository.service.chat' &&
          bindings.single.templateRef == serviceAssemblyProfileId,
      'one-actual-chat-provider-binding-required');
  final artifacts = document.artifacts
      .where((a) => a.id == bindings.single.artifactRef)
      .toList();
  final source = await _jsonInput(
      path.join(project.root, 'reports/repository-source.json'));
  onlineRequire(
      artifacts.length == 1 &&
          artifacts.single.kind == SourceKind.local &&
          artifacts.single.digest == source['snapshotSha256'] &&
          artifacts.single.metadata['manifest'] ==
              'reports/repository-source.json',
      'bound-repository-source-required');
  final records = (source['files'] as List).cast<Map>();
  onlineRequire(
      records.isNotEmpty &&
          records.length <= 2000 &&
          sha256.convert(utf8.encode(jsonEncode(records))).toString() ==
              source['snapshotSha256'],
      'repository-manifest-snapshot-digest-mismatch');
  for (final record in records) {
    onlineRequire(project.inputHashes[record['outputPath']] == record['sha256'],
        'repository-snapshot-output-not-owned-or-different');
  }
  final modules =
      (source['modules'] as List).cast<Map>().map((m) => m['id']).toSet();
  onlineRequire(
      modules.contains('zero-social') &&
          !modules.contains('zero-room') &&
          !(project.admission['modules'] as List).contains('zero-room') &&
          project.inputHashes.keys.every((p) =>
              !p.startsWith('vendor/zero-room/') &&
              !p.endsWith('/RoomService.java') &&
              !p.endsWith('/RoomStateMachine.java')),
      'no-generated-room-contribution-required');
}

Future<void> _caseReport(
    CapabilityAcceptanceProject project, ServiceRequirementEntry entry) async {
  final report = await _jsonInput(
      path.join(project.root, 'reports/service-assembly.json'));
  final matches = (report['requirementBindings'] as List)
      .cast<Map>()
      .where((e) => e['requirementId'] == _requirementId)
      .toList();
  onlineRequire(matches.length == 1 && _same(matches.single, entry.toJson()),
      'assembly-report-must-match-actual-requirement-resolution');
  final acceptance = report['acceptancePlan'] as Map;
  final cases = (acceptance['cases'] as List)
      .cast<Map>()
      .where((e) => e['id'] == _caseId)
      .toList();
  onlineRequire(
      acceptance['execution'] == 'notRun' &&
          acceptance['source'] == 'user-declared-plan' &&
          cases.length == 1 &&
          _same(cases.single, entry.acceptanceCases.single.toJson()),
      'declared-unexecuted-case-must-match');
}

class _RecoveryRun {
  final _Inputs input;
  final String evidence, materialRoot;
  late final commands = ServiceOnlineCommands(evidence);
  late final materials = ServiceAcceptanceExistingMaterial(materialRoot,
      input.project.service, evidence, input.project.root, commands);
  final Map<String, Object?> report = {};
  Map<String, String>? before;
  _RecoveryRun(this.input, this.evidence, this.materialRoot);
  String get _config => path.join(evidence, 'chat-recovery.properties');
  String get _classes => path.join(evidence, 'client-classes');
  String get _projectClassPath =>
      '${path.join(input.project.root, 'target/classes')};'
      '${path.join(input.project.root, 'target/dependency/*')}';

  Future<void> execute() async {
    report.addAll({
      'schema': 'zero.chat-recovery-acceptance.v1',
      'status': 'running',
      'started': DateTime.now().toUtc().toIso8601String(),
      'project': input.project.root,
      'case': input.caseEvidence,
      'commands': commands.records,
      'productionReady': false,
      'scope':
          'fresh server JVM, two authenticated subjects, TCP; exact retained window gap',
      'buildPolicy':
          'use separately quality-built project; compile only client fixture in evidence',
      'notCovered': [
        'durable restart recovery',
        'reliable complete chat delivery',
        'TLS/WebSocket',
        'performance/capacity',
        'all timeout/cancellation/drain races'
      ],
      'budgets': {
        'connects': 3,
        'maxClientConnections': 2,
        'subscriptions': 3,
        'writes': 5,
        'historyQueries': 2,
        'automaticRetries': 0,
        'connectAndReadMillis': 3000,
        'clientFinishMillis': 60000,
        'serverCloseMillis': 30000
      },
    });
    final failures = <Map<String, Object?>>[];
    try {
      before = await _tree(input.project.root);
      await _saveJson('project-before.json', before);
      report['driverHashes'] = await _driverHashes();
      await _buildPreflight();
      await _save();
      await materials.verify();
      report['materialPolicy'] = {
        'reusedExistingProtectedMaterial': true,
        'tokenOrHashInEvidence': false,
        'randomness':
            'existing task provenance and 32-byte format; no new randomness claim'
      };
      await _writeFixture();
      await commands.run(
          'environment-java', 'java', ['-version'], input.project.root);
      await commands.run(
          'compile-chat-recovery-client',
          'javac',
          [
            '--release',
            '21',
            '-encoding',
            'UTF-8',
            '-proc:none',
            '-implicit:none',
            '-cp',
            _projectClassPath,
            '-d',
            _classes,
            path.join(evidence,
                'client-source/game/capabilities/CapabilityWire.java'),
            path.join(evidence,
                'client-source/game/capabilities/ChatHistoryRecoveryClient.java')
          ],
          input.project.root,
          timeout: const Duration(seconds: 30));
      report['compiledClientHashes'] = await _tree(_classes);
      await _scenario();
    } catch (failure) {
      failures.add(_failure('primary', failure));
    } finally {
      await _finalChecks(failures);
      report['status'] = failures.isEmpty ? 'passed' : 'failed';
      report['caseExecution'] = failures.isEmpty ? 'passed' : 'failed';
      report['failures'] = failures;
      report['ended'] = DateTime.now().toUtc().toIso8601String();
      await _save();
    }
    onlineRequire(failures.isEmpty, 'chat-recovery-failed-see-evidence');
    stdout.writeln(jsonEncode({'status': 'passed', 'evidence': evidence}));
  }

  Future<void> _buildPreflight() async {
    for (final name in [
      'ServiceApplication',
      'ServiceSettings',
      'ServiceJson',
      'ServiceProtocol'
    ]) {
      await acceptanceExactPath(
          path.join(input.project.root,
              'target/classes/group/zn/zero/prototype/$name.class'),
          directory: false);
    }
    await acceptanceExactPath(
        path.join(input.project.root, 'target/dependency'),
        directory: true);
    final source = path.join(
        input.project.root, 'src/main/resources/service-runtime.properties');
    final built = path.join(
        input.project.root, 'target/classes/service-runtime.properties');
    onlineRequire(await _digest(source) == await _digest(built),
        'built-properties-must-match-source');
    report['builtPropertiesMatchSource'] = true;
  }

  Future<void> _writeFixture() async {
    final wire = serviceCapabilityClientFiles[
        'src/main/java/game/capabilities/CapabilityWire.java']!;
    const expectedWire =
        '9758e420365a801a74416519ec9e8613baa0df1bb4b38ceba36cdeefe96d824a';
    onlineRequire(sha256.convert(utf8.encode(wire)).toString() == expectedWire,
        'reviewed-capability-wire-must-be-verbatim');
    final root = path.join(evidence, 'client-source/game/capabilities');
    await Directory(root).create(recursive: true);
    await Directory(_classes).create();
    final sources = {
      'CapabilityWire.java': wire,
      'ChatHistoryRecoveryClient.java': serviceChatRecoveryClientJava
    };
    for (final entry in sources.entries) {
      final file = File(path.join(root, entry.key));
      await file.create(exclusive: true);
      await file.writeAsString(entry.value, flush: true);
    }
    final config = File(_config);
    await config.create(exclusive: true);
    await config.writeAsString(
        '${input.project.service}.credentialsFile=${materials.identitiesFile.replaceAll('\\', '/')}\n'
        '${input.project.service}.runtime.chat.maxMessagesPerChannel=3\n'
        '${input.project.service}.runtime.chat.maxQueryMessages=3\n',
        flush: true);
    report['fixtureSourceHashes'] =
        await _tree(path.join(evidence, 'client-source'));
    report['publicOverrideSha256'] = await _digest(_config);
    report['overrideMeaning'] =
        'explicit runtime window/query override 3; native defaults 100 unchanged';
    await _save();
  }

  Future<void> _scenario() async {
    final server = await commands.start(
        'chat-recovery-server',
        'java',
        [
          '-cp',
          _projectClassPath,
          'group.zn.zero.prototype.ServiceApplication',
          _config
        ],
        input.project.root);
    ServiceOnlineProcess? client;
    final failures = <Map<String, Object?>>[];
    int? port;
    var rebound = false;
    try {
      port = await server.ready(input.project.service);
      client = await commands.start(
          'chat-recovery-client',
          'java',
          [
            '-cp',
            '$_classes;$_projectClassPath',
            'game.capabilities.ChatHistoryRecoveryClient',
            '$port',
            materials.tokensFile,
            _config,
            input.project.service
          ],
          input.project.root);
      final code = await client.finish(const Duration(seconds: 60));
      onlineRequire(code == 0, 'independent-chat-recovery-client-failed');
      _checkClient(client);
    } catch (failure) {
      failures.add(_failure('scenario', failure));
    } finally {
      if (client != null && client.exitCode == null) {
        try {
          await client.terminate();
          await client.finish(const Duration(seconds: 10));
        } catch (failure) {
          failures.add(_failure('client-cleanup', failure));
        }
      }
      try {
        await server.stopNormally();
      } catch (failure) {
        failures.add(_failure('server-normal-close', failure));
      }
      if (port != null) {
        try {
          final probe =
              await ServerSocket.bind(InternetAddress.loopbackIPv4, port)
                  .timeout(const Duration(seconds: 3));
          await probe.close().timeout(const Duration(seconds: 3));
          rebound = true;
        } catch (failure) {
          failures.add(_failure('port-release', failure));
        }
      }
    }
    final normal =
        server.exitCode == 0 && !server.forced && server.failures.isEmpty;
    report['scenario'] = {
      'port': port,
      'portRebound': rebound,
      'normalServerExit': normal,
      'serverLauncherPid': server.process.pid,
      'serverChildPids': server.childPids,
      'clientLauncherPid': client?.process.pid,
      'clientChildPids': client?.childPids,
      'failures': failures,
      'threadEvidence': normal
          ? 'independent JVM exited normally'
          : 'normal shutdown not confirmed; inspect exact owned process evidence'
    };
    await _save();
    onlineRequire(
        failures.isEmpty && normal && rebound, 'scenario-or-cleanup-failed');
  }

  void _checkClient(ServiceOnlineProcess client) {
    const names = [
      'effective-window-three-with-unchanged-rate-and-byte-budgets',
      'both-authenticated-subjects-subscribed',
      'offline-period-committed-window-plus-one-without-retry',
      'reconnected-subscription-current-epoch-first-three-last-five',
      'old-watermark-one-gap-true-exact-retained-three-four-five',
      'watermark-two-gap-false-same-retained-window',
      'all-owned-client-sockets-closed'
    ];
    final expected = [for (final name in names) 'CHECK_OK $name'];
    final actual =
        client.lines.where((s) => s.startsWith('CHECK_OK ')).toList();
    onlineRequire(
        _same(actual, expected), 'exact-recovery-check-sequence-required');
    for (final marker in [
      'CHAT_RECOVERY_OBSERVED saved=1 first=3 last=5 missing=2 gap=true historyComplete=false',
      'CHAT_RECOVERY_COUNTS connects=3 subscriptions=3 writes=5 histories=2 maxClientConnections=2',
      'CHAT_RECOVERY_OK $_caseId recovery'
    ]) {
      onlineRequire(client.lines.where((s) => s == marker).length == 1,
          'exact-recovery-observation-required');
    }
    report['clientChecks'] = actual;
    report['observed'] = {
      'savedWatermark': 1,
      'firstSequence': 3,
      'lastSequence': 5,
      'missingSequence': 2,
      'historyGap': true,
      'historyComplete': false,
      'adjacentCursor2HasGap': false,
      'ownerEpochUnchanged': true
    };
  }

  Future<void> _finalChecks(List<Map<String, Object?>> failures) async {
    try {
      await input.project.assertUnchanged();
      final after = await _tree(input.project.root);
      await _saveJson('project-after.json', after);
      onlineRequire(
          before != null && _same(before, after), 'project-tree-changed');
      onlineRequire(await _digest(input.nativePath) == input.nativeHash,
          'native-export-changed');
      report['allProjectFilesIncludingTargetUnchanged'] = true;
      report['nativeExportUnchanged'] = true;
    } catch (failure) {
      failures.add(_failure('input-preservation', failure));
    }
    try {
      await materials.assertUnchanged();
      report['materialReadAndValidated'] = materials.verified;
      report['materialUnchanged'] = materials.verified ? true : null;
    } catch (failure) {
      failures.add(_failure('material-preservation', failure));
    }
    try {
      await _observeOwnedPids();
    } catch (failure) {
      failures.add(_failure('owned-process-observation', failure));
    }
  }

  Future<void> _observeOwnedPids() async {
    final pids = <int>{};
    for (final record in commands.records) {
      if (record['launcherPid'] case final int pid) pids.add(pid);
      pids.addAll((record['childPids'] as List?)?.cast<int>() ?? []);
    }
    if (pids.isEmpty) return;
    onlineRequire(pids.length <= 32, 'owned-pid-budget');
    final script = File(path.join(evidence, 'observe-owned-pids.ps1'));
    await script.create(exclusive: true);
    await script.writeAsString(_pidScript, flush: true);
    final observer = await commands.start(
        'owned-pid-observation',
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-File',
          script.path,
          (pids.toList()..sort()).join(',')
        ],
        input.project.root);
    final code = await observer.finish(const Duration(seconds: 15));
    final expected = pids.map((p) => 'OWNED_ABSENT $p').toSet();
    final actual =
        observer.lines.where((s) => s.startsWith('OWNED_ABSENT ')).toList();
    onlineRequire(
        code == 0 &&
            actual.length == expected.length &&
            actual.toSet().containsAll(expected),
        'owned-process-still-present');
    report['ownedProcessObservation'] = actual;
  }

  Future<Map<String, String>> _driverHashes() async {
    final root = File.fromUri(Platform.script).parent.path;
    final result = <String, String>{};
    for (final file in [
      'run_service_chat_recovery_acceptance.dart',
      'service_chat_recovery_acceptance_java.dart',
      'service_acceptance_existing_material.dart',
      'service_capability_acceptance_client_java.dart',
      'service_capability_acceptance_project.dart',
      'service_online_acceptance_process.dart',
      'service_online_acceptance_windows.dart',
      'service_online_acceptance_project.dart',
      'acceptance_managed_project.dart'
    ]) {
      result[file] = await _digest(path.join(root, file), 256 * 1024);
    }
    final packages = path.dirname(path.dirname(root));
    for (final name in [
      'prototype-domain',
      'prototype-catalog',
      'prototype-application',
      'prototype-infrastructure'
    ]) {
      for (final entry
          in (await _tree(path.join(packages, name, 'lib'))).entries) {
        result['$name/lib/${entry.key}'] = entry.value;
      }
      for (final file in ['pubspec.yaml', 'pubspec.lock']) {
        result['$name/$file'] = await _digest(path.join(packages, name, file));
      }
    }
    return result;
  }

  Map<String, Object?> _failure(String stage, Object failure) {
    var reason = failure is StateError ? failure.message.toString() : null;
    for (final secret in commands.secrets) {
      reason = reason?.replaceAll(secret, '[REDACTED]');
    }
    return {
      'stage': stage,
      'type': failure.runtimeType.toString(),
      if (reason != null) 'reason': reason
    };
  }

  Future<void> _saveJson(String name, Object? value) =>
      File(path.join(evidence, name)).writeAsString(
          const JsonEncoder.withIndent('  ').convert(value),
          flush: true);
  Future<void> _save() => _saveJson('result.json', report);
}

Future<Map<String, String>> _tree(String root) async {
  final result = <String, String>{};
  var total = 0;
  var nodes = 0;
  await for (final entry
      in Directory(root).list(recursive: true, followLinks: false)) {
    onlineRequire(++nodes <= 20000 && entry is! Link, 'tree-budget-or-link');
    if (entry is Directory) {
      await acceptanceExactPath(entry.path, directory: true);
    } else if (entry is File) {
      onlineRequire(result.length < 10000, 'tree-file-budget');
      final file = await acceptanceExactPath(entry.path, directory: false);
      final bytes = await readAcceptanceBytes(file, 64 * 1024 * 1024);
      total += bytes.length;
      onlineRequire(total <= 512 * 1024 * 1024, 'tree-total-budget');
      result[path.relative(file, from: root).replaceAll('\\', '/')] =
          sha256.convert(bytes).toString();
    } else {
      throw StateError('unsupported-tree-entry');
    }
  }
  return Map.fromEntries(
      result.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
}

const _pidScript = r'''param([string]$OwnedIds)
$ErrorActionPreference = 'Stop'
try {
    $ids = $OwnedIds.Split(',')
    if ($ids.Count -gt 32) { throw 'pid-budget' }
    foreach ($text in $ids) {
        if ($text -notmatch '^[0-9]+$') { throw 'invalid-pid' }
        if ($null -ne (Get-Process -Id ([int]$text) -ErrorAction SilentlyContinue)) { throw 'still-present' }
        [Console]::WriteLine('OWNED_ABSENT ' + $text)
    }
    exit 0
} catch { [Console]::Error.WriteLine('OWNED_PID_OBSERVATION_FAILED'); exit 2 }
''';
