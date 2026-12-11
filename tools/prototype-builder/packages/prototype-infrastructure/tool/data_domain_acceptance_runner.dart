import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'acceptance_managed_project.dart';
import 'data_domain_acceptance_config.dart';
import 'network_acceptance_config.dart';

/// One sequential, bounded JVM acceptance session. Never builds, controls
/// Docker, retries a business call or modifies generated/user files.
class DataDomainAcceptanceRunner {
  final DataDomainAcceptanceSettings settings;
  final String evidenceDirectory;
  final IoProcessAdapter processes;
  final Map<String, String>? parentEnvironment;
  final Map<String, Object?> checks = {};
  final List<Map<String, Object?>> commands = [];
  final List<String> _secrets = [];
  final Completer<void> _cancelled = Completer<void>();
  late Directory _evidence;
  late String _root;
  late DataDomainAcceptanceProfile _profile;
  Map<String, Object?> _project = {};
  Map<String, String> _environment = {};
  Map<String, String>? _negative;
  final Map<String, String> _inputHashes = {};
  final Map<String, String> _userHashes = {};
  ManagedProcess? _child;
  bool _used = false;

  DataDomainAcceptanceRunner(this.settings, this.evidenceDirectory,
      {this.processes = const IoProcessAdapter(), this.parentEnvironment});

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  Future<int> run() async {
    _require(!_used, 'runner is single-use');
    _used = true;
    settings.validate();
    _root = path.normalize(path.absolute(settings.generatedDirectory));
    final destination = absoluteNetworkPath(evidenceDirectory);
    _require(!networkPathsOverlap(_root, destination),
        'independent evidence required');
    _require(
        path.equals(destination, await networkProspectivePath(destination)),
        'evidence alias refused');
    _require(
        await FileSystemEntity.type(destination, followLinks: false) ==
            FileSystemEntityType.notFound,
        'new evidence directory required');
    _evidence = await Directory(destination).create(recursive: true);
    for (final label in [
      'preflight',
      'java21',
      'contract',
      'restart',
      'example',
      'example-restart',
      'http',
      'http-restart',
      'invalid-arguments',
      'missing-configuration',
      'negative-environment',
      'user-extension',
      'managed-unchanged'
    ]) {
      checks[label] = {'status': 'not-executed'};
    }
    var code = 1;
    Object? failure;
    try {
      await _check('preflight', _preflight);
      await _check('java21', () async {
        final result = await _command('java-version', ['-version']);
        _require(
            RegExp(r'version "21(?:\.|\")').hasMatch(result), 'JDK21 required');
      });
      await _exercise();
      code = 0;
    } catch (error) {
      failure = error;
      code = _cancelled.isCompleted ? 130 : 1;
    } finally {
      if (_child != null) {
        try {
          await _child!.stop();
        } catch (_) {
          code = 1;
        }
        try {
          await _child!.dispose();
        } catch (_) {
          code = 1;
        }
        _child = null;
      }
      await File(path.join(_evidence.path, 'report.json')).writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'schema': 'zero.prototype.data-domain-acceptance',
            'schemaVersion': '1.0.0',
            'status': code == 0
                ? 'passed'
                : code == 130
                    ? 'cancelled'
                    : 'failed',
            'exitCode': code,
            'project': _project,
            'checks': checks,
            'commands': commands,
            'processAdapter': processes.runtimeType.toString(),
            'evidenceType': processes.runtimeType == IoProcessAdapter
                ? 'native-subprocess'
                : 'injected-orchestration-fixture',
            'failure': failure == null
                ? null
                : failure is NetworkAcceptanceFailure
                    ? failure.message
                    : failure.runtimeType.toString(),
            'scope':
                'generated contract clients and real provider communication; builds/quality/Docker are external preconditions',
            'build': 'not-executed-by-this-runner',
            'quality': 'not-executed-by-this-runner',
            'userExtension': (checks['user-extension'] as Map)['status'],
            'regeneration': 'not-executed',
            'productionReady': false,
          }),
          flush: true);
    }
    return code;
  }

  Future<void> _preflight() async {
    _require(path.equals(_root, await Directory(_root).resolveSymbolicLinks()),
        'project alias refused');
    final (ownership, managed) = await verifyAcceptanceOwnership(_root);
    final blueprintFile = await acceptanceInsideFile(_root, 'blueprint.json');
    final blueprint = const BlueprintCodec()
        .decode(await readNetworkText(blueprintFile.path, 4 * 1024 * 1024));
    _require(blueprint.project.id == ownership.projectId,
        'project identity mismatch');
    _profile =
        DataDomainAcceptanceProfile.resolve(ownership.profileId, blueprint);
    final sourceFile =
        await acceptanceInsideFile(_root, 'reports/repository-source.json');
    final source =
        jsonDecode(await readNetworkText(sourceFile.path, 4 * 1024 * 1024));
    _require(
        source is Map &&
            source['snapshotSha256'] is String &&
            RegExp(r'^[a-f0-9]{64}$')
                .hasMatch(source['snapshotSha256'] as String),
        'source digest required');
    _require(
        _profile.http ==
            await File(path.join(_root, 'configuration/document-http.json'))
                .exists(),
        'HTTP selection mismatch');
    final classes = <String, String>{};
    for (final name in [
      _profile.mainClass,
      _profile.exampleClass,
      if (_profile.http) 'group.zn.zero.prototype.DocumentHttpExample',
      if (_profile.http) 'group.zn.zero.prototype.DocumentHttpServer',
      if (settings.userMainClass != null) settings.userMainClass!
    ]) {
      final file = await acceptanceInsideFile(
          _root, 'target/classes/${name.replaceAll('.', '/')}.class');
      classes[name] = sha256
          .convert(await readAcceptanceBytes(file.path, 16 * 1024 * 1024))
          .toString();
    }
    final dependency = Directory(path.join(_root, 'target/dependency'));
    _require(
        path.equals(dependency.path, await dependency.resolveSymbolicLinks()),
        'dependency alias refused');
    final jars = <String, String>{};
    var total = 0;
    await for (final entity in dependency.list(followLinks: false)) {
      _require(entity is File && entity.path.endsWith('.jar'),
          'unexpected runtime dependency entry');
      _require(
          path.equals(
              entity.path, await File(entity.path).resolveSymbolicLinks()),
          'dependency alias refused');
      final bytes = await readAcceptanceBytes(entity.path, 64 * 1024 * 1024);
      total += bytes.length;
      _require(jars.length < 512 && total <= 512 * 1024 * 1024,
          'runtime dependency budget exceeded');
      jars[path.basename(entity.path)] = sha256.convert(bytes).toString();
    }
    _require(jars.isNotEmpty, 'runtime dependencies required');
    _project = {
      'directory': _root,
      'profile': _profile.id,
      'provider': _profile.provider,
      'http': _profile.http,
      'domains': _profile.domains,
      'sourceSnapshotSha256': (source as Map)['snapshotSha256'],
      'blueprintSha256':
          sha256.convert(await blueprintFile.readAsBytes()).toString(),
      'sourceManifestSha256':
          sha256.convert(await sourceFile.readAsBytes()).toString(),
      'managedFiles': ownership.files.length,
      'mainClasses': classes,
      'runtimeDependencies': jars
    };
    if (settings.userMainClass != null) {
      final source = await acceptanceInsideFile(_root,
          'src/main/java/${settings.userMainClass!.replaceAll('.', '/')}.java');
      _require(!managed.contains(source.path), 'user main must be unowned');
      var total = 0;
      await for (final entity in Directory(path.join(_root, 'src/main/java'))
          .list(recursive: true, followLinks: false)) {
        _require(entity is! Link, 'user source alias refused');
        if (entity is! File || !entity.path.endsWith('.java')) continue;
        final file = await acceptanceInsideFile(
            _root, path.relative(entity.path, from: _root));
        _require(
            path.equals(file.path, entity.path), 'user source alias refused');
        if (managed.contains(file.path)) continue;
        final bytes = await readAcceptanceBytes(file.path, 256 * 1024);
        total += bytes.length;
        _require(_userHashes.length < 128 && total <= 2 * 1024 * 1024,
            'user source budget exceeded');
        _userHashes[file.path] = sha256.convert(bytes).toString();
      }
      _project['userSources'] = Map.of(_userHashes);
    }
    if (_profile.requiredEnvironment.isEmpty) {
      _require(
          settings.environmentFile == null &&
              settings.negativeEnvironmentFile == null,
          'unselected environment refused');
    } else {
      _require(settings.environmentFile != null,
          'external environment file required');
      _environment = await _loadEnvironment(settings.environmentFile!);
      if (settings.negativeEnvironmentFile != null) {
        _negative = await _loadEnvironment(settings.negativeEnvironmentFile!);
        _require(
            _environment.length != _negative!.length ||
                _environment.entries
                    .any((entry) => _negative![entry.key] != entry.value),
            'negative environment must differ');
      }
    }
  }

  Future<Map<String, String>> _loadEnvironment(String reference) async {
    final resolved = await File(reference).resolveSymbolicLinks();
    _require(
        !networkPathsOverlap(resolved, _root) &&
            !networkPathsOverlap(resolved, _evidence.path),
        'environment must remain outside project/evidence');
    final values =
        await loadNetworkEnvironment(resolved, _profile.allowedEnvironment);
    _require(_profile.requiredEnvironment.every(values.containsKey),
        'selected provider environment incomplete');
    for (final entry in values.entries) {
      if (RegExp(r'(?:_URI|_URL|_PASSWORD|_TOKEN)$').hasMatch(entry.key))
        _addSecret(entry.value);
    }
    _inputHashes[resolved] =
        sha256.convert(await readAcceptanceBytes(resolved, 65536)).toString();
    if (_profile.http) {
      final auth = await File(values['ZERO_DOCUMENT_HTTP_AUTH_FILE']!)
          .resolveSymbolicLinks();
      _require(
          !networkPathsOverlap(auth, _root) &&
              !networkPathsOverlap(auth, _evidence.path),
          'HTTP identity must remain outside project/evidence');
      _inputHashes[auth] =
          sha256.convert(await readAcceptanceBytes(auth, 65536)).toString();
    }
    _project['inputReferences'] = Map<String, String>.of(_inputHashes);
    return values;
  }

  void _addSecret(String value) {
    _secrets.add(value);
    try {
      final uri = Uri.parse(value);
      if (uri.userInfo.isNotEmpty) {
        final separator = uri.userInfo.indexOf(':');
        if (separator >= 0)
          _secrets
              .add(Uri.decodeComponent(uri.userInfo.substring(separator + 1)));
      }
      for (final entry in uri.queryParameters.entries) {
        if (RegExp('password|token|secret', caseSensitive: false)
            .hasMatch(entry.key)) _secrets.add(entry.value);
      }
    } on FormatException {
      /* A plain setting is still redacted by exact value. */
    }
  }

  Future<T> _check<T>(String name, Future<T> Function() action) async {
    checks[name] = {'status': 'running'};
    try {
      if (_cancelled.isCompleted)
        throw const NetworkAcceptanceFailure('acceptance cancelled');
      final result = await action();
      checks[name] = {'status': 'passed'};
      return result;
    } catch (_) {
      checks[name] = {
        'status': _cancelled.isCompleted ? 'cancelled' : 'failed'
      };
      rethrow;
    }
  }

  Future<String> _command(String label, List<String> arguments,
      {Map<String, String>? environment, int expected = 0}) async {
    final javaHome = Platform.environment['JAVA_HOME'];
    final executable = javaHome == null
        ? 'java'
        : path.join(javaHome, 'bin', Platform.isWindows ? 'java.exe' : 'java');
    final record = <String, Object?>{
      'label': label,
      'command': [executable, ...arguments],
      'workingDirectory': _root,
      'expectedExitCode': expected,
      'timedOut': false,
      'startedAtUtc': DateTime.now().toUtc().toIso8601String()
    };
    commands.add(record);
    final started = Stopwatch()..start();
    ManagedProcess? child;
    var completed = false;
    try {
      if (_cancelled.isCompleted)
        throw const NetworkAcceptanceFailure('acceptance cancelled');
      final selected = environment ?? _environment;
      final inherited = parentEnvironment ?? Platform.environment;
      child = await processes.start(executable, arguments,
          workingDirectory: _root,
          environment: networkChildEnvironment(inherited, selected),
          includeParentEnvironment: false);
      _child = child;
      record['pid'] = child.process.pid;
      await child.process.stdin.close();
      final code = await Future.any<int>([
        child.exitCode,
        _cancelled.future.then<int>((_) =>
            throw const NetworkAcceptanceFailure('acceptance cancelled')),
      ]).timeout(settings.timeout);
      completed = true;
      record['exitCode'] = code;
      _require(code == expected, 'generated client exit mismatch');
      return [...child.stdoutLines, ...child.stderrLines].join('\n');
    } on TimeoutException {
      record['timedOut'] = true;
      rethrow;
    } finally {
      if (child != null) {
        if (!completed) {
          record['cleanup'] = 'forced-owned-process';
          try {
            record['exitCode'] = await child.stop();
          } catch (_) {
            record['cleanup'] = 'failed';
          }
        } else {
          record['cleanup'] = 'natural-exit';
        }
        final raw = [...child.stdoutLines, ...child.stderrLines].join('\n');
        final secrets = _secrets.where((v) => v.isNotEmpty).toSet().toList()
          ..sort((a, b) => b.length.compareTo(a.length));
        var safe = raw;
        var leaked = false;
        for (final secret in secrets) {
          for (final form in {
            secret,
            Uri.encodeComponent(secret),
            jsonEncode(secret).substring(1, jsonEncode(secret).length - 1)
          }) {
            if (safe.contains(form)) {
              leaked = true;
              safe = safe.replaceAll(form, '[REDACTED]');
            }
          }
        }
        final log = '$label.log';
        await File(path.join(_evidence.path, log)).writeAsString(safe);
        record['log'] = log;
        record['secretOutput'] = leaked;
        try {
          await child.dispose();
        } catch (_) {
          record['cleanup'] = 'failed';
        } finally {
          _child = null;
        }
        record['elapsedMilliseconds'] = started.elapsedMilliseconds;
        record['finishedAtUtc'] = DateTime.now().toUtc().toIso8601String();
        if (leaked)
          throw const NetworkAcceptanceFailure(
              'child printed credential material');
        _require(record['cleanup'] != 'failed', 'child cleanup incomplete');
      }
    }
  }

  List<String> _main(String name, [List<String> arguments = const []]) => [
        '-cp',
        'target/classes${Platform.isWindows ? ';' : ':'}target/dependency/*',
        name,
        ...arguments
      ];

  Future<void> _exercise() async {
    await _contractAndRestart();
    await _examples();
    await _http();
    await _refusals();
    if (settings.userMainClass != null) {
      await _check('user-extension', () async {
        final output =
            await _command('user-extension', _main(settings.userMainClass!));
        _require(output.contains('USER_DOCUMENT_EXTENSION_PASSED'),
            'user extension marker missing');
      });
    } else {
      checks['user-extension'] = {
        'status': 'not-executed',
        'reason': 'not requested'
      };
    }
    await _check('managed-unchanged', _unchanged);
  }

  Future<void> _contractAndRestart() async {
    final probes = <List<String>>[];
    await _check('contract', () async {
      final output = await _command('contract', _main(_profile.mainClass));
      final prefix = _profile.persistent
          ? 'PERSISTENT_DOCUMENT_ACCEPTANCE_PASSED'
          : 'JSON_DOCUMENT_ACCEPTANCE_PASSED';
      _require(output.contains('$prefix domains=${_profile.domains.length}'),
          'contract marker missing');
      for (final domain in _profile.domains) {
        final literal = RegExp.escape(domain);
        final expression = _profile.persistent
            ? RegExp(
                '^PERSISTENT_DOCUMENT_RESTART_PROBE domain=$literal live=([A-Za-z0-9_.-]+) tombstone=([A-Za-z0-9_.-]+)\$',
                multiLine: true)
            : RegExp('^RESTART_PROBE domain=$literal id=([A-Za-z0-9_.-]+)\$',
                multiLine: true);
        final match = expression.firstMatch(output);
        _require(match != null, 'selected domain restart probe missing');
        probes.add([
          domain,
          for (var i = 1; i <= match!.groupCount; i++) match.group(i)!
        ]);
      }
      _require(
          probes.length == _profile.domains.length &&
              probes.map((p) => p.first).toSet().length ==
                  _profile.domains.length &&
              probes.every((p) => _profile.domains.contains(p.first)),
          'restart probe selection mismatch');
    });
    await _check('restart', () async {
      for (var i = 0; i < probes.length; i++) {
        final output = await _command(
            'restart-$i',
            _main(_profile.mainClass, [
              _profile.persistent ? 'verify' : 'verify-empty',
              ...probes[i]
            ]));
        _require(
            output.contains(_profile.persistent
                ? 'PERSISTENT_DOCUMENT_RESTART_PASSED'
                : 'JSON_DOCUMENT_RESTART_EMPTY'),
            'restart result missing');
      }
    });
  }

  Future<void> _examples() async {
    String example = '';
    await _check('example', () async {
      example = await _command('example', _main(_profile.exampleClass));
    });
    if (_profile.persistent) {
      await _check('example-restart', () async {
        final marker = _profile.provider == 'redis'
            ? 'RESTART_SUFFIX='
            : 'RESTART_DOCUMENT_ID=';
        final id = RegExp('^$marker([A-Za-z0-9_.-]+)\$', multiLine: true)
            .firstMatch(example)
            ?.group(1);
        _require(id != null, 'example restart marker missing');
        final output = await _command(
            'example-restart', _main(_profile.exampleClass, ['verify', id!]));
        _require(output.contains('RESTART_PERSISTENCE_PASSED'),
            'example persistence marker missing');
      });
    } else {
      checks['example-restart'] = {'status': 'not-selected'};
    }
  }

  Future<void> _http() async {
    if (_profile.http) {
      String id = '';
      await _check('http', () async {
        final output = await _command(
            'http', _main('group.zn.zero.prototype.DocumentHttpExample'));
        id = RegExp(r'^HTTP_SMOKE_PASSED ([A-Za-z0-9_.-]+)$', multiLine: true)
                .firstMatch(output)
                ?.group(1) ??
            '';
        _require(id.isNotEmpty, 'HTTP contract marker missing');
      });
      if (_profile.persistent)
        await _check('http-restart', () async {
          final output = await _command(
              'http-restart',
              _main('group.zn.zero.prototype.DocumentHttpExample',
                  ['verify', id]));
          _require(output.contains('HTTP_PERSISTENCE_PASSED'),
              'HTTP persistence marker missing');
        });
      else {
        checks['http-restart'] = {
          'status': 'not-selected',
          'reason': 'memory is not persistent'
        };
      }
    } else {
      for (final name in ['http', 'http-restart'])
        checks[name] = {'status': 'not-selected'};
    }
  }

  Future<void> _refusals() async {
    await _check('invalid-arguments', () async {
      final output = await _command(
          'invalid-contract', _main(_profile.mainClass, ['unknown']),
          environment: const {}, expected: 1);
      _require(
          output.contains('IllegalArgumentException') &&
              !output.contains('ACCEPTANCE_PASSED'),
          'invalid arguments not refused before config');
      if (_profile.persistent) {
        final output = await _command(
            'invalid-example', _main(_profile.exampleClass, ['unknown']),
            environment: const {}, expected: 1);
        _require(output.contains('no arguments'),
            'example arguments not refused first');
      }
      if (_profile.http) {
        final output = await _command('invalid-http',
            _main('group.zn.zero.prototype.DocumentHttpExample', ['unknown']),
            environment: const {}, expected: 1);
        _require(output.contains('smoke [id], verify id or unavailable id'),
            'HTTP arguments not refused first');
      }
    });
    if (_profile.requiredEnvironment.isNotEmpty)
      await _check('missing-configuration', () async {
        await _command(
            'missing-configuration',
            _main(_profile.http
                ? 'group.zn.zero.prototype.DocumentHttpExample'
                : _profile.mainClass),
            environment: const {},
            expected: 1);
      });
    else {
      checks['missing-configuration'] = {'status': 'not-selected'};
    }
    if (_negative != null)
      await _check('negative-environment', () async {
        await _command(
            'negative-environment',
            _main(_profile.http
                ? 'group.zn.zero.prototype.DocumentHttpExample'
                : _profile.mainClass),
            environment: _negative,
            expected: 1);
      });
    else {
      checks['negative-environment'] = {
        'status': 'not-executed',
        'reason': 'not requested'
      };
    }
  }

  Future<void> _unchanged() async {
    await verifyAcceptanceOwnership(_root);
    for (final entry in _userHashes.entries) {
      _require(
          sha256
                  .convert(await readAcceptanceBytes(entry.key, 256 * 1024))
                  .toString() ==
              entry.value,
          'user source changed during acceptance');
    }
    for (final entry in _inputHashes.entries) {
      _require(
          sha256
                  .convert(await readAcceptanceBytes(entry.key, 65536))
                  .toString() ==
              entry.value,
          'external input changed during acceptance');
    }
  }
}

void _require(bool condition, String message) {
  if (!condition) throw NetworkAcceptanceFailure(message);
}
