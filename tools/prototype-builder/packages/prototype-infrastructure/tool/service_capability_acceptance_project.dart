import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'acceptance_managed_project.dart';
import 'service_online_acceptance_process.dart';
import 'service_online_acceptance_project.dart' show onlineRequire;

/// formal不降级到fixture；后者只证明精确源码的下层运行，不证明正式准入或writer。
class CapabilityAcceptanceProject {
  final String root, service, scope;
  final Map<String, String> inputHashes;
  final Map<String, Object?> admission;
  CapabilityAcceptanceProject._(
      this.root, this.service, this.scope, this.inputHashes, this.admission);

  static Future<CapabilityAcceptanceProject> inspect(
      String supplied, String scope,
      {bool mixed = false}) async {
    onlineRequire({'formal', 'development-fixture'}.contains(scope),
        'explicit-valid-scope-required');
    final root = await Directory(supplied).resolveSymbolicLinks();
    final hashes = <String, String>{};
    Map<String, dynamic>? fixture;
    String? projectId;
    final blueprintPath =
        scope == 'formal' ? 'blueprint.json' : 'reports/input-blueprint.json';
    if (scope == 'formal') {
      final (ownership, files) = await verifyAcceptanceOwnership(root);
      projectId = ownership.projectId;
      for (final file in files) {
        hashes[path.relative(file, from: root).replaceAll('\\', '/')] = sha256
            .convert(await readAcceptanceBytes(file, 16 * 1024 * 1024))
            .toString();
      }
      hashes['.prototype-builder/ownership.json'] =
          await _digest(root, '.prototype-builder/ownership.json');
    } else {
      onlineRequire(
          !await File(path.join(root, '.prototype-builder/ownership.json'))
              .exists(),
          'fixture-must-not-be-formal-output');
      fixture = await _fixture(root, hashes);
    }
    onlineRequire(
        hashes.containsKey(blueprintPath), 'input-blueprint-not-hash-bound');
    final blueprint =
        const BlueprintCodec().decode(await _text(root, blueprintPath));
    if (projectId != null)
      onlineRequire(
          projectId == blueprint.project.id, 'project-identity-mismatch');
    final plan = ServiceAssemblyPlan.resolve(blueprint);
    onlineRequire(plan.services.length == 1, 'single-service-required');
    final service = plan.services.single;
    onlineRequire(
        service.remote &&
            service.features.length == 6 &&
            service.features.toSet().containsAll(OnlineCapability.values),
        'six-online-capabilities-required');
    final blockers = [
      for (final d in plan.diagnostics.where((d) => d.blocking))
        {'code': d.code, 'path': d.path, 'explanation': d.explanation}
    ];
    if (scope == 'formal') {
      onlineRequire(plan.valid, 'formal-admission-must-be-valid');
      await _assembly(root, hashes, plan);
    } else {
      final recorded =
          (fixture!['stillBlockingRuntimeGaps'] as List).cast<Map>();
      onlineRequire(
          blockers.every((b) => recorded.any((d) =>
              d['code'] == b['code'] &&
              d['path'] == b['path'] &&
              d['explanation'] == b['explanation'])),
          'unrecorded-fixture-blocker');
    }
    await _validateSettings(root, plan, mixed);
    final values = plan.configurations[service.id]!.values;
    return CapabilityAcceptanceProject._(
        root, service.id, scope, Map.unmodifiable(hashes), {
      'scope': scope,
      'transports': mixed ? ['tcp', 'websocket'] : ['tcp'],
      'projectId': blueprint.project.id,
      'serviceId': service.id,
      'formalOwnershipAndCurrentAdmissionVerified': scope == 'formal',
      'generationExecutedByThisDriver': false,
      'currentBlockingDiagnostics': blockers,
      if (fixture != null)
        'fixtureRecordedGaps': fixture['stillBlockingRuntimeGaps'],
      'modules': plan.requiredModules.toList()..sort(),
      'parameters': {for (final e in values.entries) e.key: e.value.value},
      'inputFiles': hashes.length,
      'productionReady': false,
    });
  }

  /// 只验证这个有限样本需要的前置预算，不偷偷覆盖用户有效配置。
  static Future<void> _validateSettings(
      String root, ServiceAssemblyPlan plan, bool mixed) async {
    final service = plan.services.single;
    final endpoints = plan.endpoints[service.id]!;
    onlineRequire(
        endpoints.length == (mixed ? 2 : 1) &&
            endpoints
                .map((e) => e.attributes['transport'])
                .toSet()
                .containsAll(mixed ? ['tcp', 'websocket'] : ['tcp']),
        'exact-selected-transports-required');
    for (final endpoint in endpoints) {
      final bind = endpoint.attributes['bind'] as Map;
      onlineRequire(bind['address'] == '127.0.0.1' && bind['port'] == 0,
          'explicit-loopback-port-zero-required');
    }
    final properties = await _properties(root);
    final values = plan.configurations[service.id]!.values;
    for (final entry in values.entries) {
      onlineRequire(
          properties['${service.id}.${entry.key}'] == '${entry.value.value}',
          'effective-properties-mismatch');
    }
    final expectedKeys = {
      for (final key in values.keys) '${service.id}.$key',
      '${service.id}.credentialsFile',
      '${service.id}.tcp.host',
      '${service.id}.tcp.port',
      if (mixed) ...[
        '${service.id}.websocket.host',
        '${service.id}.websocket.port'
      ]
    };
    onlineRequire(
        properties.length == expectedKeys.length &&
            properties.keys.toSet().containsAll(expectedKeys) &&
            properties['${service.id}.tcp.host'] == '127.0.0.1' &&
            properties['${service.id}.tcp.port'] == '0' &&
            (!mixed ||
                (properties['${service.id}.websocket.host'] == '127.0.0.1' &&
                    properties['${service.id}.websocket.port'] == '0')) &&
            properties['${service.id}.credentialsFile'] == '',
        'selected-effective-settings-required');
    final config = plan.configurations[service.id]!;
    onlineRequire(
        config['runtime.ranking.maxIdentifierLength'] >= 64 &&
            config['runtime.chat.maxQueryMessages'] >= 10 &&
            config['runtime.friends.maxPageSize'] >= 10 &&
            config['runtime.ranking.maxQueryEntries'] >= 10 &&
            config['runtime.boss.minIssueIntervalMillis'] <= 100 &&
            config['runtime.boss.minSubmitMillis'] <= 125 &&
            config['runtime.boss.attemptTtlMillis'] >= 5000,
        'sample-requires-its-documented-finite-budgets');
  }

  static Future<Map<String, dynamic>> _fixture(
      String root, Map<String, String> hashes) async {
    const name = 'reports/assembly-verification-input.json';
    final report = jsonDecode(await _text(root, name)) as Map<String, dynamic>;
    onlineRequire(
        report['kind'] == 'lower-level-development-contract-fixture' &&
            report['formalGenerationVerified'] == false &&
            report['runtimeVerified'] == false &&
            report['productionReady'] == false &&
            report['scope'] == 'combined',
        'explicit-development-fixture-required');
    final files = report['files'] as List;
    onlineRequire(
        files.isNotEmpty && files.length <= 10000, 'fixture-file-count-budget');
    var total = 0;
    for (final value in files.cast<Map>()) {
      final relative = value['path'] as String;
      onlineRequire(
          !hashes.containsKey(relative) &&
              !path.isAbsolute(relative) &&
              !relative.split('/').contains('..'),
          'invalid-or-duplicate-fixture-path');
      final file = await acceptanceInsideFile(root, relative);
      final bytes = await readAcceptanceBytes(file.path, 16 * 1024 * 1024);
      total += bytes.length;
      onlineRequire(
          total <= 128 * 1024 * 1024 && bytes.length == value['bytes'],
          'fixture-byte-budget-or-size');
      final digest = sha256.convert(bytes).toString();
      onlineRequire(digest == value['sha256'], 'fixture-source-hash-mismatch');
      hashes[relative] = digest;
    }
    for (final required in [
      'pom.xml',
      'reports/input-blueprint.json',
      'reports/repository-source.json',
      'src/main/resources/service-runtime.properties',
      'src/main/java/group/zn/zero/prototype/ServiceApplication.java'
    ]) {
      onlineRequire(
          hashes.containsKey(required), 'required-fixture-source-missing');
    }
    hashes[name] = await _digest(root, name);
    return report;
  }

  static Future<void> _assembly(
      String root, Map<String, String> hashes, ServiceAssemblyPlan plan) async {
    onlineRequire(hashes.containsKey('reports/service-assembly.json'),
        'assembly-report-must-be-managed');
    final report =
        jsonDecode(await _text(root, 'reports/service-assembly.json')) as Map;
    final services = report['services'] as List;
    onlineRequire(report['productionReady'] == false && services.length == 1,
        'invalid-assembly-scope');
    final assembled = services.single as Map;
    final service = plan.services.single;
    final names = service.features.map((f) => f.name).toSet();
    onlineRequire(
        assembled['id'] == service.id &&
            assembled['location'] == 'server' &&
            assembled['stateOwner'] == service.id &&
            (assembled['features'] as List).length == names.length &&
            (assembled['features'] as List).toSet().containsAll(names),
        'assembly-service-mismatch');
    final config = assembled['configuration'] as Map;
    for (final e in plan.configurations[service.id]!.values.entries) {
      final recorded = config[e.key];
      onlineRequire(recorded is Map, 'assembly-config-missing-or-invalid');
      onlineRequire((recorded as Map)['value'] == e.value.value,
          'assembly-config-mismatch');
    }
  }

  static Future<Map<String, String>> _properties(String root) async {
    final result = <String, String>{};
    for (final line
        in (await _text(root, 'src/main/resources/service-runtime.properties'))
            .split('\n')) {
      final clean = line.trim();
      if (clean.isEmpty || clean.startsWith('#')) continue;
      final separator = clean.indexOf('=');
      onlineRequire(
          separator > 0 && !result.containsKey(clean.substring(0, separator)),
          'invalid-generated-properties');
      result[clean.substring(0, separator)] = clean.substring(separator + 1);
    }
    return result;
  }

  static Future<String> _text(String root, String relative) async =>
      utf8.decode(await readAcceptanceBytes(
          (await acceptanceInsideFile(root, relative)).path, 4 * 1024 * 1024));
  static Future<String> _digest(String root, String relative) async => sha256
      .convert(await readAcceptanceBytes(
          (await acceptanceInsideFile(root, relative)).path, 4 * 1024 * 1024))
      .toString();

  /// formal受管文件或fixture的精确source输入均不能被验收工具改写。
  Future<void> assertUnchanged() async {
    for (final e in inputHashes.entries) {
      final bytes = await readAcceptanceBytes(
          (await acceptanceInsideFile(root, e.key)).path, 16 * 1024 * 1024);
      onlineRequire(sha256.convert(bytes).toString() == e.value,
          'input-source-changed-during-acceptance');
    }
  }

  /// 一次性新增用户文件；遇已有文件拒绝，不覆盖、不重生成、不改所有权清单。
  Future<Map<String, String>> addUserFiles(Map<String, String> files) async {
    for (final relative in files.keys) {
      final target = path.normalize(path.join(root, relative));
      onlineRequire(
          !inputHashes.containsKey(relative) &&
              path.isWithin(root, target) &&
              await FileSystemEntity.type(target, followLinks: false) ==
                  FileSystemEntityType.notFound,
          'user-file-must-be-new-unmanaged');
      var ancestor = Directory(path.dirname(target));
      while (!await ancestor.exists()) {
        ancestor = ancestor.parent;
      }
      final resolved = await ancestor.resolveSymbolicLinks();
      onlineRequire(
          path.equals(root, resolved) || path.isWithin(root, resolved),
          'user-parent-escapes-project');
    }
    final result = <String, String>{};
    for (final e in files.entries) {
      final file = File(path.join(root, e.key));
      await file.parent.create(recursive: true);
      await file.create(exclusive: true);
      await file.writeAsString(e.value, flush: true);
      result[e.key] = sha256.convert(await file.readAsBytes()).toString();
    }
    return result;
  }
}

/// 每次验收独有材料；目录精确新建，ACL成功之后才生成强随机凭据。
class CapabilityAcceptanceMaterial {
  final String root, project, service;
  final ServiceOnlineCommands commands;
  CapabilityAcceptanceMaterial(
      this.root, this.project, this.service, this.commands);
  String get tokensFile => path.join(root, 'client-tokens.tsv');

  Future<void> prepare() async {
    onlineRequire(Platform.isWindows, 'owned-job-driver-requires-windows');
    onlineRequire(
        await FileSystemEntity.type(root, followLinks: false) ==
            FileSystemEntityType.notFound,
        'new-material-root-required');
    await Directory(root).create(recursive: true);
    final identity = await commands.start(
        'current-user-identity',
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          '[System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value'
        ],
        project);
    final code = await identity.finish(const Duration(seconds: 15));
    final found = identity.lines
        .where((s) => RegExp(r'^S-1-[0-9-]+$').hasMatch(s))
        .toList();
    final sid = found.length == 1 ? found.single : '';
    onlineRequire(
        code == 0 &&
            found.length == 1 &&
            identity.childPids.length == 1 &&
            identity.lines.length == 2 &&
            identity.lines.every((s) =>
                s == sid ||
                s == 'OWNED_CHILD_PID ${identity.childPids.single}'),
        'cannot-determine-exact-user-sid');
    await commands.run('protect-material-directory', 'icacls.exe',
        [root, '/inheritance:r', '/grant:r', '*$sid:(OI)(CI)F'], project);
    final random = Random.secure();
    final tokens = {
      for (final subject in ['alice', 'bob', 'operator', 'invalid'])
        subject:
            base64UrlEncode(List<int>.generate(32, (_) => random.nextInt(256)))
                .replaceAll('=', '')
    };
    final hashes = {
      for (final e in tokens.entries.where((e) => e.key != 'invalid'))
        e.key: sha256.convert(utf8.encode(e.value)).toString()
    };
    commands.secrets.addAll([...tokens.values, ...hashes.values]);
    await _write('client-tokens.tsv',
        tokens.entries.map((e) => '${e.key}\t${e.value}\n').join());
    await _write('server-identities.tsv',
        hashes.entries.map((e) => '${e.key}\t${e.value}\n').join());
    await _write('invalid-identities.tsv', 'alice\tinvalid\n');
  }

  Future<String> config(String name, String additional,
          {bool invalid = false}) =>
      _write(name,
          '$service.credentialsFile=${path.join(root, invalid ? 'invalid-identities.tsv' : 'server-identities.tsv').replaceAll('\\', '/')}\n$additional');
  Future<String> _write(String name, String text) async {
    final file = File(path.join(root, name));
    await file.create(exclusive: true);
    await file.writeAsString(text, flush: true);
    return file.path;
  }
}

/// 未存在目标也解析已有祖先，防止junction绕过工程/秘密边界。
Future<String> capabilityNewCanonicalPath(String supplied) async {
  final absolute = path.normalize(path.absolute(supplied));
  var ancestor = Directory(path.dirname(absolute));
  while (!await ancestor.exists()) {
    onlineRequire(!path.equals(ancestor.path, ancestor.parent.path),
        'path-root-does-not-exist');
    ancestor = ancestor.parent;
  }
  return path.normalize(path.join(await ancestor.resolveSymbolicLinks(),
      path.relative(absolute, from: ancestor.path)));
}
