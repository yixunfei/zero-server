import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'acceptance_managed_project.dart';
import 'service_capability_acceptance_project.dart';
import 'service_connection_capacity_java.dart';
import 'service_online_acceptance_process.dart';
import 'service_online_acceptance_project.dart' show onlineRequire;

/// One finite check of the frozen desktop project's selected TCP connection bound.
/// Does not generate a project, alter settings, create credentials, or run Maven.
Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--help') {
    stdout.writeln('dart run tool/run_service_connection_capacity.dart '
        '<formal-generated-project> <new-evidence> <existing-protected-material>');
    return;
  }
  onlineRequire(args.length == 3, 'three-explicit-paths-required');
  onlineRequire(Platform.isWindows, 'windows-owned-job-required');
  final projectRoot = await _existingPath(args[0], directory: true);
  final materialRoot = await _existingPath(args[2], directory: true);
  final evidence = path.normalize(path.absolute(args[1]));
  onlineRequire(
      await FileSystemEntity.type(evidence, followLinks: false) ==
          FileSystemEntityType.notFound,
      'new-evidence-required');
  await _parentsWithoutLinks(evidence);
  final repository = await Directory(path.join(
          File.fromUri(Platform.script).parent.path, '../../../../..'))
      .resolveSymbolicLinks();
  onlineRequire(
      !_overlap(repository, projectRoot), 'external-project-required');
  onlineRequire(
      !_overlap(repository, materialRoot), 'external-material-required');
  onlineRequire(
      !_overlap(projectRoot, materialRoot) &&
          !_overlap(projectRoot, evidence) &&
          !_overlap(materialRoot, evidence),
      'separate-roots-required');
  final project =
      await CapabilityAcceptanceProject.inspect(projectRoot, 'formal');
  await Directory(evidence).create(recursive: true);
  await _CapacityRun(project, evidence, materialRoot).execute();
}

bool _overlap(String a, String b) =>
    path.equals(a, b) || path.isWithin(a, b) || path.isWithin(b, a);

Future<void> _parentsWithoutLinks(String supplied) async {
  var item = path.normalize(path.absolute(supplied));
  while (true) {
    final kind = await FileSystemEntity.type(item, followLinks: false);
    onlineRequire(kind != FileSystemEntityType.link, 'linked-path-rejected');
    if (kind == FileSystemEntityType.directory) {
      onlineRequire(
          path.equals(await Directory(item).resolveSymbolicLinks(), item),
          'redirected-directory-rejected');
    }
    final parent = path.dirname(item);
    if (path.equals(item, parent)) break;
    item = parent;
  }
}

Future<String> _existingPath(String supplied, {required bool directory}) async {
  final absolute = path.normalize(path.absolute(supplied));
  await _parentsWithoutLinks(absolute);
  final kind = await FileSystemEntity.type(absolute, followLinks: false);
  onlineRequire(
      kind ==
          (directory
              ? FileSystemEntityType.directory
              : FileSystemEntityType.file),
      'exact-regular-input-required');
  final resolved = directory
      ? await Directory(absolute).resolveSymbolicLinks()
      : await File(absolute).resolveSymbolicLinks();
  onlineRequire(path.equals(absolute, resolved), 'redirected-input-rejected');
  return absolute;
}

class _CapacityRun {
  final CapabilityAcceptanceProject project;
  final String evidence, materialRoot;
  late final commands = ServiceOnlineCommands(evidence);
  final Map<String, Object?> report = {};
  final Map<String, String> materialHashes = {};
  Map<String, String>? before;
  _CapacityRun(this.project, this.evidence, this.materialRoot);
  String get config => path.join(materialRoot, 'valid.properties');
  String get tokens => path.join(materialRoot, 'client-tokens.tsv');
  String get identities => path.join(materialRoot, 'server-identities.tsv');

  Future<void> execute() async {
    report.addAll({
      'schema': 'zero.connection-capacity-acceptance.v1',
      'status': 'running',
      'started': DateTime.now().toUtc().toIso8601String(),
      'project': project.root,
      'protectedMaterials': materialRoot,
      'admission': project.admission,
      'commands': commands.records,
      'productionReady': false,
      'limit': 128,
      'scope':
          'one frozen generated service, one loopback plaintext TCP listener; 128 sockets, not 128 users',
      'inputPolicy':
          'reuse existing tested classes/dependencies; hash all project files before/after; no source rebuild claim',
      'notCovered': [
        'production capacity or performance/SLO',
        'WS/TLS/cross-listener sum',
        'stalled rejected closeFuture/flood tracking',
        'all cancellation/timeout intersections',
        'provider closeFuture callback completion merely from peer EOF'
      ],
    });
    final failures = <Map<String, Object?>>[];
    try {
      before = await _projectManifest();
      await _json('project-before.json', before);
      report['driverHashes'] = await _driverHashes();
      await _configuration();
      await _save();
      await _materialPreflight();
      await _clientSources();
      await commands.run(
          'environment-java', 'java', ['-version'], project.root);
      await commands.run(
          'compile-capacity-client',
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
            path.join(evidence, 'client-classes'),
            path.join(evidence,
                'client-source/game/capabilities/CapabilityWire.java'),
            path.join(evidence,
                'client-source/game/capabilities/ConnectionCapacityClient.java'),
          ],
          project.root,
          timeout: const Duration(seconds: 30));
      report['compiledClientHashes'] =
          await _treeManifest(path.join(evidence, 'client-classes'));
      await _scenario();
    } catch (failure) {
      failures.add(_failure('primary', failure));
    } finally {
      try {
        await project.assertUnchanged();
        final after = await _projectManifest();
        await _json('project-after.json', after);
        onlineRequire(
            before != null && _same(before!, after), 'project-tree-changed');
        report['allProjectFilesUnchanged'] = true;
      } catch (failure) {
        failures.add(_failure('project-preservation', failure));
        report['allProjectFilesUnchanged'] = false;
      }
      try {
        for (final entry in materialHashes.entries) {
          final file = await _existingPath(entry.key, directory: false);
          onlineRequire(await _hashFile(file, 4096) == entry.value,
              'protected-material-changed');
        }
        report['protectedMaterialReadForValidation'] =
            materialHashes.isNotEmpty;
        report['protectedMaterialUnchanged'] =
            materialHashes.length == 3 ? true : null;
      } catch (failure) {
        failures.add(_failure('material-preservation', failure));
      }
      try {
        await _ownedProcessObservation();
      } catch (failure) {
        failures.add(_failure('owned-process-observation', failure));
      }
      report['status'] = failures.isEmpty ? 'passed' : 'failed';
      report['failures'] = failures;
      report['ended'] = DateTime.now().toUtc().toIso8601String();
      await _save();
    }
    onlineRequire(failures.isEmpty, 'connection-capacity-failed-see-evidence');
    stdout.writeln(
        jsonEncode({'status': report['status'], 'evidence': evidence}));
  }

  Future<void> _configuration() async {
    final assembly = jsonDecode(utf8.decode(await readAcceptanceBytes(
        path.join(project.root, 'reports/service-assembly.json'),
        4 * 1024 * 1024))) as Map;
    final service = (assembly['services'] as List).single as Map;
    final effective = (service['configuration']
        as Map)['runtime.network.maxConnections'] as Map;
    final source = 'role:${project.service}:workbench.service-configuration';
    onlineRequire(
        effective['value'] == 128 &&
            effective['source'] == source &&
            jsonEncode(effective['sourceChain']) ==
                jsonEncode(['catalog.default', source]),
        'expected-ui-service-override-128-required');
    final parameters = project.admission['parameters'] as Map;
    onlineRequire(
        parameters['runtime.network.maxConnections'] == 128 &&
            parameters['runtime.network.idleTimeoutMillis'] == 60000,
        'frozen-capacity-and-idle-preconditions-required');
    final original = await _hashFile(
        path.join(
            project.root, 'src/main/resources/service-runtime.properties'),
        65536);
    onlineRequire(
        original ==
            await _hashFile(
                path.join(
                    project.root, 'target/classes/service-runtime.properties'),
                65536),
        'built-properties-differ-from-source');
    for (final name in [
      'group/zn/zero/prototype/ServiceApplication.class',
      'group/zn/zero/prototype/ServiceSettings.class',
      'game/capabilities/CapabilityWire.class'
    ]) {
      await _existingPath(path.join(project.root, 'target/classes', name),
          directory: false);
    }
    await _existingPath(path.join(project.root, 'target/dependency'),
        directory: true);
    report['effectiveConfiguration'] = effective;
    report['builtPropertiesMatchManagedSource'] = true;
    report['budgets'] = {
      'simultaneousSockets': 129,
      'connectAttempts': 131,
      'authenticatedReadOnlyRequests': 512,
      'successElapsedMillis': 30000,
      'connectAndReadMillis': 3000,
      'clientOwnedProcessMillis': 60000,
      'serverStopMillis': 30000,
      'replacementAttempts': 1
    };
  }

  Future<void> _materialPreflight() async {
    for (final file in [config, tokens, identities]) {
      await _existingPath(file, directory: false);
    }
    final script = File(path.join(evidence, 'verify-material-acl.ps1'));
    await script.create(exclusive: true);
    await script.writeAsString(_aclScript, flush: true);
    final acl = await commands.start(
        'material-acl',
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-File',
          script.path,
          materialRoot,
          config,
          tokens,
          identities,
        ],
        project.root);
    final code = await acl.finish(const Duration(seconds: 15));
    onlineRequire(
        code == 0 &&
            acl.lines.where((s) => s == 'MATERIAL_ACL_OK').length == 1 &&
            acl.lines.every((s) =>
                s == 'MATERIAL_ACL_OK' ||
                RegExp(r'^OWNED_CHILD_PID [0-9]+$').hasMatch(s)),
        'existing-protected-material-acl-required');
    final contents = <String, String>{};
    for (final file in [config, tokens, identities]) {
      final bytes = await readAcceptanceBytes(file, 4096);
      materialHashes[file] =
          sha256.convert(bytes).toString(); // memory only, never evidence
      contents[file] = utf8.decode(bytes);
    }
    final expected =
        '${project.service}.credentialsFile=${identities.replaceAll('\\', '/')}';
    onlineRequire(contents[config]!.trim() == expected,
        'credential-only-override-required');
    final values = _rows(contents[tokens]!);
    final hashes = _rows(contents[identities]!);
    onlineRequire(
        values.keys
                .toSet()
                .containsAll(['alice', 'bob', 'operator', 'invalid']) &&
            values.length == 4 &&
            hashes.keys.toSet().containsAll(['alice', 'bob', 'operator']) &&
            hashes.length == 3 &&
            values.values.toSet().length == 4,
        'exact-task-material-shape-required');
    for (final entry in values.entries) {
      onlineRequire(
          RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(entry.value) &&
              base64Url.decode(base64Url.normalize(entry.value)).length == 32,
          '256bit-material-required');
      if (entry.key != 'invalid') {
        onlineRequire(
            sha256.convert(utf8.encode(entry.value)).toString() ==
                hashes[entry.key],
            'identity-binding-mismatch');
      }
    }
    commands.secrets.addAll([...values.values, ...hashes.values]);
    report['materialPolicy'] = {
      'existingProtectedFilesReused': true,
      'credentialsOnlyOverride': true,
      'tokenAndHashExcludedFromEvidence': true,
      'randomness':
          '32-byte format and original task provenance; no new randomness claim'
    };
  }

  Map<String, String> _rows(String text) {
    final rows = <String, String>{};
    for (final line in const LineSplitter().convert(text)) {
      final parts = line.split('\t');
      onlineRequire(parts.length == 2 && !rows.containsKey(parts[0]),
          'invalid-material-rows');
      rows[parts[0]] = parts[1];
    }
    return rows;
  }

  Future<void> _clientSources() async {
    const originalName = 'src/main/java/game/capabilities/CapabilityWire.java';
    const originalSha =
        '9758e420365a801a74416519ec9e8613baa0df1bb4b38ceba36cdeefe96d824a';
    final bytes =
        await readAcceptanceBytes(path.join(project.root, originalName), 65536);
    onlineRequire(sha256.convert(bytes).toString() == originalSha,
        'frozen-wire-source-sha-required');
    final original = utf8.decode(bytes);
    const marker = '    /** 关闭客户端精确自有socket。 */';
    onlineRequire(
        marker.allMatches(original).length == 1 &&
            !original.contains('releaseAndAwaitPeerClose'),
        'wire-single-insertion-required');
    final newline = original.contains('\r\n') ? '\r\n' : '\n';
    final insertion = connectionCapacityReleaseMethod.replaceAll('\n', newline);
    final modified = original.replaceFirst(marker, '$insertion$marker');
    onlineRequire(modified.replaceFirst(insertion, '') == original,
        'wire-diff-must-be-only-method');
    final sourceRoot = path.join(evidence, 'client-source/game/capabilities');
    await Directory(sourceRoot).create(recursive: true);
    await Directory(path.join(evidence, 'client-classes')).create();
    final sources = {
      'CapabilityWire.java': modified,
      'ConnectionCapacityClient.java': connectionCapacityClientJava
    };
    for (final entry in sources.entries) {
      final file = File(path.join(sourceRoot, entry.key));
      await file.create(exclusive: true);
      await file.writeAsString(entry.value, flush: true);
    }
    await File(path.join(evidence, 'CapabilityWire.original.java'))
        .writeAsBytes(bytes, flush: true);
    await File(path.join(evidence, 'CapabilityWire.method-insertion.txt'))
        .writeAsString(insertion, flush: true);
    report['clientSources'] = {
      'originalWirePath': originalName,
      'originalWireSha256': originalSha,
      'modifiedWireSha256': sha256.convert(utf8.encode(modified)).toString(),
      'clientSha256':
          sha256.convert(utf8.encode(connectionCapacityClientJava)).toString(),
      'difference':
          'one method inserted before the exact unique close Javadoc; original remainder unchanged',
      'classpath':
          'evidence classes first only for independent client; server uses original project classes',
      'releaseObservation':
          'normal peer EOF after shutdownOutput, then 127 authenticated liveness reads; '
              'not proof of closeFuture callback completion; one replacement, no retry',
    };
    await _save();
  }

  String get _projectClassPath =>
      '${path.join(project.root, 'target/classes')};'
      '${path.join(project.root, 'target/dependency/*')}';

  Future<void> _scenario() async {
    final server = await commands.start(
        'capacity-server',
        'java',
        [
          '-cp',
          _projectClassPath,
          'group.zn.zero.prototype.ServiceApplication',
          config,
        ],
        project.root);
    final failures = <Map<String, Object?>>[];
    ServiceOnlineProcess? client;
    int? port;
    var released = false;
    try {
      port = await server.ready(project.service);
      client = await commands.start(
          'capacity-client',
          'java',
          [
            '-cp',
            '${path.join(evidence, 'client-classes')};$_projectClassPath',
            'game.capabilities.ConnectionCapacityClient',
            '$port',
            tokens,
            config,
            project.service,
          ],
          project.root);
      final code = await client.finish(const Duration(seconds: 60));
      onlineRequire(
          code == 0 &&
              client.lines
                      .where((s) => s == 'CONNECTION_CAPACITY_OK 128')
                      .length ==
                  1,
          'capacity-client-did-not-pass');
      _clientChecks(client);
    } catch (failure) {
      failures.add(_failure('capacity-scenario', failure));
    } finally {
      // finish owns the client Job, including failure cleanup; never replace it with a new process manager.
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
          released = true;
        } catch (failure) {
          failures.add(_failure('port-release-check', failure));
        }
      }
    }
    final normal =
        server.exitCode == 0 && !server.forced && server.failures.isEmpty;
    report['scenario'] = {
      'port': port,
      'portRebindAfterClose': released,
      'serverLauncherPid': server.process.pid,
      'serverChildPids': server.childPids,
      'clientLauncherPid': client?.process.pid,
      'clientChildPids': client?.childPids,
      'normalServerExit': normal,
      'failures': failures,
      'threadEvidence': normal
          ? 'independent JVM exited normally; no process-retaining threads'
          : 'normal JVM shutdown not confirmed'
    };
    await _save();
    onlineRequire(
        failures.isEmpty && normal && released, 'capacity-or-cleanup-failed');
  }

  void _clientChecks(ServiceOnlineProcess client) {
    const expected = [
      'effective-settings-128',
      'authenticated-connections-128',
      'excess-peer-closed-without-payload-1',
      'original-connections-remain-128',
      'released-one-peer-eof',
      'remaining-connections-live-127',
      'single-replacement-authenticated',
      'excess-peer-closed-without-payload-2',
      'restored-connections-live-128'
    ];
    final checks =
        client.lines.where((s) => s.startsWith('CHECK_OK ')).toList();
    onlineRequire(
        jsonEncode(checks) ==
                jsonEncode(expected.map((s) => 'CHECK_OK $s').toList()) &&
            client.lines
                    .where((s) =>
                        s ==
                        'CAPACITY_COUNTS connects=131 snapshots=512 maxSimultaneous=129')
                    .length ==
                1 &&
            client.lines
                    .where((s) => s == 'CAPACITY_CLIENT_CLEANUP failures=0')
                    .length ==
                1,
        'exact-capacity-check-sequence-and-cleanup-required');
    report['clientChecks'] = checks;
  }

  Future<void> _ownedProcessObservation() async {
    final pids = <int>{};
    for (final record in commands.records) {
      if (record['launcherPid'] case final int pid) pids.add(pid);
      pids.addAll((record['childPids'] as List?)?.cast<int>() ?? []);
    }
    if (pids.isEmpty) return;
    onlineRequire(pids.length <= 32, 'owned-pid-observation-budget');
    final script = File(path.join(evidence, 'observe-owned-pids.ps1'));
    await script.create(exclusive: true);
    await script.writeAsString(_pidScript, flush: true);
    final check = await commands.start(
        'owned-pid-observation',
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-File',
          script.path,
          (pids.toList()..sort()).join(','),
        ],
        project.root);
    final code = await check.finish(const Duration(seconds: 15));
    onlineRequire(
        code == 0 &&
            check.lines.where((s) => s.startsWith('OWNED_ABSENT ')).length ==
                pids.length,
        'owned-process-still-present-or-unobservable');
    report['ownedProcessObservation'] =
        check.lines.where((s) => s.startsWith('OWNED_ABSENT ')).toList();
  }

  Future<Map<String, String>> _projectManifest() => _treeManifest(project.root);
  Future<Map<String, String>> _treeManifest(String root) async {
    final result = <String, String>{};
    var bytes = 0;
    var nodes = 0;
    await for (final entry
        in Directory(root).list(recursive: true, followLinks: false)) {
      onlineRequire(++nodes <= 20000, 'tree-node-count-budget');
      onlineRequire(entry is! Link, 'tree-link-rejected');
      if (entry is Directory) {
        onlineRequire(
            path.equals(await entry.resolveSymbolicLinks(), entry.path),
            'tree-redirect-rejected');
      } else if (entry is File) {
        onlineRequire(result.length < 10000, 'tree-file-count-budget');
        final file = await _existingPath(entry.path, directory: false);
        final content = await readAcceptanceBytes(file, 64 * 1024 * 1024);
        bytes += content.length;
        onlineRequire(bytes <= 512 * 1024 * 1024, 'tree-total-byte-budget');
        result[path.relative(file, from: root).replaceAll('\\', '/')] =
            sha256.convert(content).toString();
      } else {
        throw StateError('unsupported-tree-entry');
      }
    }
    return Map.fromEntries(
        result.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  }

  Future<String> _hashFile(String file, int limit) async => sha256
      .convert(await readAcceptanceBytes(
          await _existingPath(file, directory: false), limit))
      .toString();
  bool _same(Map<String, String> a, Map<String, String> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
  Future<Map<String, String>> _driverHashes() async {
    final hashes = <String, String>{};
    for (final name in [
      'run_service_connection_capacity.dart',
      'service_connection_capacity_java.dart',
      'service_capability_acceptance_project.dart',
      'service_online_acceptance_process.dart',
      'service_online_acceptance_windows.dart',
      'service_online_acceptance_project.dart',
      'acceptance_managed_project.dart'
    ]) {
      hashes[name] = await _hashFile(
          path.join(File.fromUri(Platform.script).parent.path, name),
          256 * 1024);
    }
    // The formal plan revalidation executes these local package sources too.
    final packageRoot = path.dirname(File.fromUri(Platform.script).parent.path);
    for (final name in [
      'prototype-domain',
      'prototype-catalog',
      'prototype-application',
      'prototype-infrastructure'
    ]) {
      final root = path.join(path.dirname(packageRoot), name);
      final sources = await _treeManifest(path.join(root, 'lib'));
      for (final entry in sources.entries) {
        hashes['$name/lib/${entry.key}'] = entry.value;
      }
      for (final manifest in ['pubspec.yaml', 'pubspec.lock']) {
        hashes['$name/$manifest'] =
            await _hashFile(path.join(root, manifest), 256 * 1024);
      }
    }
    return hashes;
  }

  Map<String, Object?> _failure(String stage, Object failure) => {
        'stage': stage,
        'type': failure.runtimeType.toString(),
        if (failure is StateError) 'reason': _redact(failure.message),
      };
  String _redact(String value) {
    for (final secret in commands.secrets) {
      value = value.replaceAll(secret, '[REDACTED]');
    }
    return value;
  }

  Future<void> _json(String name, Object? value) =>
      File(path.join(evidence, name)).writeAsString(
          const JsonEncoder.withIndent('  ').convert(value),
          flush: true);
  Future<void> _save() => _json('result.json', report);
}

const _aclScript =
    r'''param([string]$Root, [string]$Config, [string]$Tokens, [string]$Identities)
$ErrorActionPreference = 'Stop'
try {
    # Bind this process to its bundled module; inherited PSModulePath may name PowerShell Core modules.
    Import-Module (Join-Path $PSHOME 'Modules/Microsoft.PowerShell.Security/Microsoft.PowerShell.Security.psd1') -ErrorAction Stop
    $actorSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $permitted = @($actorSid, 'S-1-5-18', 'S-1-5-32-544')
    foreach ($item in @($Root, $Config, $Tokens, $Identities)) {
        $security = Get-Acl -LiteralPath $item
        if ($item -eq $Root -and !$security.AreAccessRulesProtected) { throw 'unprotected' }
        foreach ($rule in $security.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
            if ($rule.AccessControlType -eq 'Allow' -and $permitted -notcontains $rule.IdentityReference.Value) {
                throw 'unexpected-grant'
            }
        }
    }
    [Console]::WriteLine('MATERIAL_ACL_OK')
    exit 0
} catch { [Console]::Error.WriteLine('MATERIAL_ACL_REJECTED'); exit 2 }
''';

const _pidScript = r'''param([string]$OwnedIds)
$ErrorActionPreference = 'Stop'
try {
    $ids = $OwnedIds.Split(',')
    if ($ids.Count -gt 32) { throw 'pid-budget' }
    foreach ($text in $ids) {
        if ($text -notmatch '^[0-9]+$') { throw 'invalid-pid' }
        $found = Get-Process -Id ([int]$text) -ErrorAction SilentlyContinue
        if ($null -ne $found) { throw 'still-present' }
        [Console]::WriteLine('OWNED_ABSENT ' + $text)
    }
    exit 0
} catch { [Console]::Error.WriteLine('OWNED_PID_OBSERVATION_FAILED'); exit 2 }
''';
