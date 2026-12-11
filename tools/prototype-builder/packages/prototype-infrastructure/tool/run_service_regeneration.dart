import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'service_regeneration_business.dart';

/// 正式生成、用户业务和安全再生成验收；只写全新指定目录和指定证据目录。
///
/// 非桌面验收。在线样本仅生成；离线样本真实构建、测试、运行并移除推送后再验收。
/// --resume 仅续接本脚本拥有的目录和未完成阶段，保留此前失败及所有命令记录。
Future<void> main(List<String> args) async {
  if (args.length < 3 ||
      args.length > 4 ||
      (args.length == 4 && args.last != '--resume')) {
    throw ArgumentError('usage: dart run tool/run_service_regeneration.dart '
        '<repository> <new-output-root> <evidence-directory> [--resume]');
  }
  final run = _AcceptanceRun(
      path.normalize(path.absolute(args[0])),
      path.normalize(path.absolute(args[1])),
      path.normalize(path.absolute(args[2])));
  await run.initialize(resume: args.length == 4);
  await run.execute();
}

class _AcceptanceRun {
  final String repository;
  final String output;
  final String evidence;
  final Map<String, dynamic> result = {};
  final generator = RepositoryGenerationService();
  static const editing = ServiceDesignEditing();
  static const codec = BlueprintCodec();
  static const sourceId = 'repository.working-tree';

  _AcceptanceRun(this.repository, this.output, this.evidence);

  String get offline => path.join(output, 'offline');
  File get checkpoint => File(path.join(evidence, 'result.json'));

  Future<void> initialize({required bool resume}) async {
    if (!await Directory(repository).exists() ||
        path.equals(repository, output) ||
        path.isWithin(output, repository) ||
        path.isWithin(repository, output) ||
        path.isWithin(output, evidence)) {
      throw ArgumentError('source/output/evidence boundaries are invalid');
    }
    final marker = File(path.join(output, '.service-regeneration-owner.json'));
    if (resume) {
      final owner = jsonDecode(await marker.readAsString());
      if (owner['repository'] != repository ||
          owner['evidence'] != evidence ||
          owner['owner'] != 'goal027-service-regeneration') {
        throw StateError('resume only accepts this run exact owned directory');
      }
      result.addAll(
          jsonDecode(await checkpoint.readAsString()) as Map<String, dynamic>);
      if (result.containsKey('failure')) {
        (result.putIfAbsent('historicalFailures', () => <dynamic>[]) as List)
            .add(result.remove('failure'));
      }
    } else {
      for (final target in [output, evidence]) {
        if (await FileSystemEntity.type(target, followLinks: false) !=
            FileSystemEntityType.notFound) {
          throw StateError('new run directory already exists: $target');
        }
      }
      await Directory(output).create(recursive: true);
      await Directory(evidence).create(recursive: true);
      await marker.writeAsString(jsonEncode({
        'owner': 'goal027-service-regeneration',
        'repository': repository,
        'evidence': evidence,
      }));
      result.addAll({
        'schema': 'zero.prototype.service-regeneration-acceptance',
        'startedAt': DateTime.now().toUtc().toIso8601String(),
        'repository': repository,
        'output': output,
        'evidence': evidence,
        'productionReady': false,
        'scope':
            'real formal pipeline; offline local memory; online generation only; no Docker',
        'steps': <String, dynamic>{},
        'commands': <dynamic>[],
      });
    }
    result['status'] = 'running';
    (result.putIfAbsent('invocations', () => <dynamic>[]) as List).add({
      'at': DateTime.now().toUtc().toIso8601String(),
      'resume': resume,
      'scriptSha256':
          hash(await File(Platform.script.toFilePath()).readAsBytes()),
    });
    await save();
  }

  Future<void> execute() async {
    try {
      await step('environment', () async {
        await command('environment-java', 'java', ['-version'], repository);
        await command('environment-maven',
            Platform.isWindows ? 'mvn.cmd' : 'mvn', ['-version'], repository);
        await command(
            'environment-dart',
            Platform.isWindows ? 'dart.bat' : 'dart',
            ['--version'],
            repository);
      });
      await step('generate-online', () => generateInitial(true));
      await step('generate-offline', () => generateInitial(false));
      await step('add-user-business', addUserBusiness);
      await step(
          'offline-quality-initial', () => quality('offline-quality-initial'));
      await step('archive-initial-quality',
          () => archiveQuality('offline-quality-initial'));
      await step('offline-main-initial', () => runMain('offline-main-initial'));
      await step('regenerate-preserves-users', regenerateUnchanged);
      await step('managed-readme-refusal', managedReadmeRefusal);
      await step('switch-source-refusal', switchSourceRefusal);
      await step('explicit-source-review', reviewChangedClosure);
      await step('switch-removes-push', removePush);
      await step('offline-quality-data-only',
          () => quality('offline-quality-data-only'));
      await step('archive-data-only-quality',
          () => archiveQuality('offline-quality-data-only'));
      await step(
          'offline-main-data-only', () => runMain('offline-main-data-only'));
      await step('final-audit', finalAudit);
      result['status'] = 'passed';
      result['completedAt'] = DateTime.now().toUtc().toIso8601String();
      await save();
      stdout.writeln(jsonEncode(
          {'status': 'passed', 'output': output, 'evidence': evidence}));
    } catch (failure, stack) {
      result['status'] = 'failed';
      result['failure'] = failure.toString();
      await jsonFile('failure-${DateTime.now().microsecondsSinceEpoch}.json', {
        'failure': failure.toString(),
        'stack': stack.toString(),
      });
      await save();
      rethrow;
    }
  }

  Future<void> step(String id, Future<void> Function() action) async {
    final steps = result['steps'] as Map<String, dynamic>;
    if (steps[id]?['status'] == 'passed') return;
    stdout.writeln('START $id');
    final attempts = ((steps[id]?['attempts'] as num?)?.toInt() ?? 0) + 1;
    steps[id] = {
      'status': 'running',
      'attempts': attempts,
      'startedAt': DateTime.now().toUtc().toIso8601String()
    };
    await save();
    try {
      await action();
      steps[id]['status'] = 'passed';
      steps[id]['finishedAt'] = DateTime.now().toUtc().toIso8601String();
      await save();
      stdout.writeln('PASS $id');
    } catch (failure) {
      steps[id]['status'] = 'failed';
      steps[id]['failure'] = failure.toString();
      await save();
      rethrow;
    }
  }

  Future<void> command(
      String id, String executable, List<String> arguments, String cwd) async {
    final commands = result['commands'] as List<dynamic>;
    final logId = '${commands.length + 1}-$id';
    final record = <String, Object?>{
      'id': id,
      'executable': executable,
      'arguments': arguments,
      'workingDirectory': cwd,
      'startedAt': DateTime.now().toUtc().toIso8601String(),
      'preconditions':
          'JDK21 and Maven on PATH; selected sources vendored; existing local dependency cache; no external service',
      'network': id.contains('quality')
          ? 'Maven online resolution permitted; not empty-cache verification'
          : 'no application network selected',
      'log': '$logId.log',
      'status': 'running',
    };
    commands.add(record);
    await save();
    final execution = await const IoProcessAdapter().run(executable, arguments,
        workingDirectory: cwd, timeout: const Duration(minutes: 10));
    await File(path.join(evidence, '$logId.log'))
        .writeAsString('${execution.stdout}\n[stderr]\n${execution.stderr}\n');
    record.addAll({
      'exitCode': execution.exitCode,
      'timedOut': execution.timedOut,
      'elapsedMs': execution.elapsed.inMilliseconds,
      'status': execution.succeeded ? 'passed' : 'failed'
    });
    await jsonFile('$logId.json', record);
    await save();
    if (!execution.succeeded) throw StateError('$id failed; see $logId.log');
    if (id.contains('main') &&
        !execution.stdout.contains('DISPLAY_NAME_RULES_OK')) {
      throw StateError('user business output was not observed');
    }
  }

  BlueprintDocument design(bool online) {
    var blueprint = BlueprintDocument(
        project: ProjectSpec(
            id: online ? 'online-regeneration' : 'offline-regeneration',
            name: online ? '无房间在线数据与推送' : '本地用户数据与快照'),
        extensions: {
          RuntimeBoundary.extensionKey: (online
                  ? RuntimeBoundary.localOnline().copyWith(onlineCapabilities: [
                      OnlineCapability.userData,
                      OnlineCapability.statePush
                    ])
                  : RuntimeBoundary.offline())
              .toJson()
        });
    blueprint = editing.save(
        blueprint,
        ServiceDesign(
            role: const BlueprintObject(
                id: 'service.players',
                kind: 'role',
                name: '玩家私有资料',
                scope: ScopeKind.role),
            location: online
                ? ServiceRuntimeLocation.server
                : ServiceRuntimeLocation.local,
            features: [OnlineCapability.userData, OnlineCapability.statePush]));
    blueprint = editing.addDefaultDataDomain(blueprint, 'service.players');
    if (online) {
      blueprint = editing.placeInProcess(blueprint,
          roleId: 'service.players', processId: 'process.main');
      for (final transport in ['tcp', 'websocket']) {
        blueprint = editing.configureEndpoint(blueprint,
            roleId: 'service.players', transport: transport, enabled: true);
      }
    }
    return blueprint;
  }

  Future<void> generateInitial(bool online) async {
    final label = online ? 'online' : 'offline';
    final blueprint = design(online);
    final plan = ServiceAssemblyPlan.resolve(blueprint);
    require(plan.valid, 'typed service assembly invalid: ${plan.diagnostics}');
    final destination = path.join(output, label);
    final report = await generate(blueprint, destination);
    await jsonFile('$label-initial-generation.json', writeReport(report));
    await File(path.join(evidence, '$label-initial-blueprint.json'))
        .writeAsString(await File(path.join(destination, 'blueprint.json'))
            .readAsString());
    await File(path.join(evidence, '$label-initial-source.json')).writeAsString(
        await File(path.join(destination, 'reports/repository-source.json'))
            .readAsString());
    await recordInventory('$label-initial', destination);
    if (!online) {
      require(
          !await Directory(path.join(destination, 'vendor/zero-net')).exists(),
          'offline obtained network sources');
      require(
          !await File(path.join(destination,
                  'src/main/java/group/zn/zero/prototype/ServiceNetwork.java'))
              .exists(),
          'offline generated a listener');
    }
  }

  Future<ProjectWriteReport> generate(
          BlueprintDocument blueprint, String destination) =>
      generator.generate(
          repositoryRoot: repository,
          outputDirectory: destination,
          blueprint: blueprint,
          catalog: builtInCatalog());

  Future<BlueprintDocument> savedBlueprint() async => codec
      .decode(await File(path.join(offline, 'blueprint.json')).readAsString());

  Future<void> addUserBusiness() async {
    for (final entry in serviceRegenerationUserFiles.entries) {
      final file = File(path.join(offline, entry.key));
      require(!await file.exists(), 'refuse overwriting an existing user file');
      await file.parent.create(recursive: true);
      await file.writeAsString(entry.value);
    }
    await jsonFile('user-source-before.json', await userHashes());
  }

  Future<void> quality(String id) => command(
      id,
      Platform.isWindows ? 'mvn.cmd' : 'mvn',
      ['-B', '-Pquality', 'clean', 'verify', 'dependency:copy-dependencies'],
      offline);

  Future<void> runMain(String id) => command(
      id,
      'java',
      [
        '-cp',
        'target/classes${Platform.isWindows ? ';' : ':'}target/dependency/*',
        'game.profile.DisplayNameDemo'
      ],
      offline);

  Future<void> archiveQuality(String id) async {
    final destination = Directory(path.join(evidence, id));
    await destination.create();
    final files = <String>[
      'checkstyle-result.xml',
      'pmd.xml',
      'spotbugsXml.xml',
      'site/jacoco/jacoco.xml',
    ];
    await for (final report
        in Directory(path.join(offline, 'target/surefire-reports'))
            .list(followLinks: false)) {
      if (report is File)
        files.add('surefire-reports/${path.basename(report.path)}');
    }
    for (final relative in files) {
      final file = File(path.join(offline, 'target', relative));
      require(await file.exists(), 'quality evidence absent: $relative');
      final copy = File(path.join(destination.path, relative));
      await copy.parent.create(recursive: true);
      await file.copy(copy.path);
    }
    await jsonFile('$id-report-sha256.json', await inventory(destination.path));
  }

  Future<void> regenerateUnchanged() async {
    final users = await userHashes();
    final before = await inventory(offline);
    final report = await generate(await savedBlueprint(), offline);
    require(
        same(users, await userHashes()), 'regeneration changed user source');
    require(same(before, await inventory(offline)),
        'unchanged generation changed managed bytes');
    await jsonFile('unchanged-regeneration.json', {
      ...writeReport(report),
      'userSourcePreserved': true,
      'allManagedBytesUnchanged': true,
      'userHashes': users
    });
  }

  Future<void> managedReadmeRefusal() async {
    final readme = File(path.join(offline, 'README.md'));
    final original = await readme.readAsBytes();
    await File(path.join(evidence, 'managed-readme-original.bin'))
        .writeAsBytes(original);
    final edited = [
      ...original,
      ...utf8.encode('\n<!-- exact owned acceptance conflict probe -->\n')
    ];
    await readme.writeAsBytes(edited);
    final before = await inventory(offline);
    try {
      final rejection = await expectGenerationRejection(await savedBlueprint());
      require(rejection.failureKind == ProjectGenerationFailureKind.managedFileModified &&
          rejection.relatedFile == 'README.md', 'unexpected README rejection: $rejection');
      require(same(before, await inventory(offline)),
          'refusal changed project contents');
      require(hash(await readme.readAsBytes()) == hash(edited),
          'modified README was overwritten');
      await jsonFile('managed-readme-refusal.json', {
        'rejection': rejection.toString(),
        'originalSha256': hash(original),
        'editedSha256': hash(edited),
        'unchangedAfterRejection': true
      });
    } finally {
      require(hash(await readme.readAsBytes()) == hash(edited),
          'README differs from exact owned probe; manual restore required');
      await readme.writeAsBytes(original);
      require(hash(await readme.readAsBytes()) == hash(original),
          'README restoration failed');
    }
  }

  Future<BlueprintDocument> withoutPush() async {
    final blueprint = await savedBlueprint();
    final service = ServiceDesign.read(blueprint.architecture.roles.single)!;
    return editing.save(
        blueprint,
        ServiceDesign(
            role: service.role,
            location: service.location,
            features: [OnlineCapability.userData]));
  }

  Future<void> switchSourceRefusal() async {
    var changed = await withoutPush();
    final before = await inventory(offline);
    final bindingRejection = await expectGenerationRejection(changed);
    require(bindingRejection.readiness?.blockers.any((issue) =>
            issue.diagnostic?.code == 'SERVICE-ASSEMBLY-01' &&
            issue.diagnostic?.path == 'bindings') == true,
        'unexpected binding rejection: $bindingRejection');
    require(same(before, await inventory(offline)),
        'stale binding refusal changed project contents');
    final removed = changed.bindings
        .where((binding) =>
            binding.contractRef == 'contract.service.service.players.statePush')
        .toList();
    require(removed.length == 1 && removed.single.artifactRef == sourceId,
        'review only owns one explicitly removed push binding');
    await jsonFile('capability-binding-review.json', {
      'rejectionBeforeReview': bindingRejection.toString(),
      'decision':
          'explicitly remove binding for the deselected statePush contract; keep saved source unchanged',
      'removedBinding': removed.single.toJson(),
      'projectUnchangedAfterRejection': true,
    });
    final raw = changed.toJson();
    raw['bindings'] = changed.bindings
        .where((binding) => binding.contractRef != removed.single.contractRef)
        .map((binding) => binding.toJson())
        .toList();
    changed = BlueprintDocument.fromJson(raw);
    final rejection = await expectGenerationRejection(changed);
    require(rejection.failureKind == ProjectGenerationFailureKind.repositorySourceChanged,
        'unexpected source rejection: $rejection');
    require(same(before, await inventory(offline)),
        'source drift refusal changed project contents');
    await File(path.join(evidence, 'switch-unreviewed-blueprint.json'))
        .writeAsString(codec.encode(changed));
    await jsonFile('switch-source-refusal.json', {
      'rejection': rejection.toString(),
      'driftKind':
          'real selected source closure changed by removing statePush; retained source bytes are checked next',
      'projectUnchanged': true,
      'automaticRebinding': false
    });
  }

  Future<ProjectGenerationException> expectGenerationRejection(BlueprintDocument blueprint) async {
    try {
      await generate(blueprint, offline);
    } on ProjectGenerationException catch (failure) {
      return failure;
    }
    throw StateError('expected generation rejection was absent');
  }

  Future<void> reviewChangedClosure() async {
    final changed = codec.decode(
        await File(path.join(evidence, 'switch-unreviewed-blueprint.json'))
            .readAsString());
    final plan = ServiceAssemblyPlan.resolve(changed);
    require(plan.valid, 'changed design has unresolved diagnostics');
    final snapshot = await const RepositorySourceLoader(modules: [
      ...jsonDataRepositoryModules,
      ...networkRuntimeRepositoryModules,
      RepositoryModule('zero-state-sync', []),
    ]).load(repository, selected: plan.requiredModules.toList());
    final updated = jsonDecode(snapshot.manifest) as Map<String, dynamic>;
    final previous = jsonDecode(
        await File(path.join(evidence, 'offline-initial-source.json'))
            .readAsString()) as Map<String, dynamic>;
    final oldFiles = {
      for (final item in previous['files'] as List)
        item['sourcePath']: item['sha256']
    };
    final newFiles = {
      for (final item in updated['files'] as List)
        item['sourcePath']: item['sha256']
    };
    require(newFiles.entries.every((item) => oldFiles[item.key] == item.value),
        'retained source changed; this review only authorizes removing statePush');
    final removed = oldFiles.keys
        .where((key) => !newFiles.containsKey(key))
        .cast<String>()
        .toList();
    require(
        removed.isNotEmpty &&
            removed.every((file) => file.startsWith('zero-state-sync/')),
        'source closure changed beyond explicitly removed statePush');
    require(
        changed.artifacts.length == 1 &&
            changed.artifacts.single.id == sourceId &&
            changed.bindings
                .every((binding) => binding.artifactRef == sourceId),
        'review must not discard unrelated bindings or sources');
    final source = ArtifactSource(
        kind: SourceKind.local,
        id: sourceId,
        version: updated['version'] as String,
        digest: updated['snapshotSha256'] as String,
        license: 'MIT',
        relativeRoot: 'vendor',
        metadata: const {'manifest': 'reports/repository-source.json'});
    final review = {
      'decision':
          'explicitly approve selected closure removal after recorded refusal',
      'reason':
          'remove statePush; preserve service id, private data owner, provider and all retained source bytes',
      'oldArtifact': changed.artifacts.single.toJson(),
      'newArtifact': source.toJson(),
      'oldBindings':
          changed.bindings.map((binding) => binding.toJson()).toList(),
      'newBindings': plan.bindings.map((binding) => binding.toJson()).toList(),
      'removedSourceFiles': removed,
      'retainedSourceShaUnchanged': true
    };
    await jsonFile('explicit-source-review.json', review);
    await File(path.join(evidence, 'data-only-reviewed-source.json'))
        .writeAsString(snapshot.manifest);
    final raw = changed.toJson()
      ..['artifacts'] = <Object>[]
      ..['bindings'] = <Object>[];
    final reviewed = const RepositoryImplementationBinding()
        .bind(BlueprintDocument.fromJson(raw), source);
    await File(path.join(evidence, 'data-only-reviewed-blueprint.json'))
        .writeAsString(codec.encode(reviewed));
  }

  Future<void> removePush() async {
    final users = await userHashes();
    final reviewed = codec.decode(
        await File(path.join(evidence, 'data-only-reviewed-blueprint.json'))
            .readAsString());
    final report = await generate(reviewed, offline);
    require(same(users, await userHashes()),
        'capability removal changed user source');
    require(
        report.removed
            .any((file) => file.startsWith('vendor/zero-state-sync/')),
        'push source contribution was not removed');
    final resources = await File(path.join(offline,
            'src/main/java/group/zn/zero/prototype/ServiceResources.java'))
        .readAsString();
    final properties = await File(
            path.join(offline, 'src/main/resources/service-runtime.properties'))
        .readAsString();
    require(
        !resources.contains('BoundedTopicSnapshots') &&
            !resources.contains('topics()') &&
            !properties.contains('.runtime.topics.'),
        'push resource or config contribution remains');
    await jsonFile('switch-removes-push.json', {
      ...writeReport(report),
      'userSourcePreserved': true,
      'pushResourceAndConfigRemoved': true,
      'userHashes': users
    });
    await recordInventory('offline-data-only', offline);
  }

  Future<void> finalAudit() async {
    await jsonFile('user-source-final.json', await userHashes());
    await recordInventory('offline-final', offline);
    final source = jsonDecode(
        await File(path.join(offline, 'reports/repository-source.json'))
            .readAsString());
    result['finalOfflineSourceSha256'] = source['snapshotSha256'];
    result['onlineStatus'] =
        'formal pipeline generated and source manifest recorded; runtime not executed in this task';
    result['offlineStatus'] =
        'real user business; quality, process exit, unchanged regeneration, conflict refusal/restoration and explicit reviewed capability removal passed';
    result['limits'] = [
      'local bounded memory is volatile',
      'no external provider or network runtime in this task',
      'no desktop usability claim',
      'private snapshot publication uses generated contract tests; user extension is data-only',
      'source drift is selected source closure removal, not upstream content edits',
      'Maven uses existing dependency cache and normal online resolution'
    ];
    final ownFiles = [
      'tools/prototype-builder/packages/prototype-infrastructure/tool/run_service_regeneration.dart',
      'tools/prototype-builder/packages/prototype-infrastructure/tool/service_regeneration_business.dart'
    ];
    await jsonFile('acceptance-script-source.json', {
      for (final file in ownFiles)
        file: hash(await File(path.join(repository, file)).readAsBytes())
    });
  }

  Future<Map<String, String>> userHashes() async {
    final hashes = <String, String>{};
    for (final entry in serviceRegenerationUserFiles.entries) {
      final actual =
          hash(await File(path.join(offline, entry.key)).readAsBytes());
      require(actual == hash(utf8.encode(entry.value)),
          'user source differs: ${entry.key}');
      hashes[entry.key] = actual;
    }
    return hashes;
  }

  Future<Map<String, String>> inventory(String directory) async {
    final files = <String, String>{};
    await for (final entry
        in Directory(directory).list(recursive: true, followLinks: false)) {
      final relative =
          path.relative(entry.path, from: directory).replaceAll('\\', '/');
      if (relative == 'target' || relative.startsWith('target/')) continue;
      if (entry is Link) throw StateError('unexpected linked project file');
      if (entry is File) files[relative] = hash(await entry.readAsBytes());
    }
    return Map.fromEntries(
        files.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  }

  Future<void> recordInventory(String label, String directory) async {
    final owned = OwnershipManifest.fromJson(jsonDecode(
        await File(path.join(directory, '.prototype-builder/ownership.json'))
            .readAsString()) as Map<String, dynamic>);
    final files = await inventory(directory);
    for (final entry in owned.files) {
      require(files[entry.path] == entry.sha256,
          'managed source does not match ownership SHA: ${entry.path}');
    }
    await jsonFile('$label-file-sha256.json', {
      'files': files,
      'managedFiles': owned.files.map((file) => file.toJson()).toList(),
      'managedHashesMatch': true,
      'targetExcluded': true
    });
  }

  Map<String, Object> writeReport(ProjectWriteReport report) => {
        'entry': 'RepositoryGenerationService.generate',
        'workingDirectory': repository,
        'outputDirectory': report.outputDirectory,
        'created': report.created,
        'updated': report.updated,
        'removed': report.removed,
        'exit': 'returned-successfully',
      };

  String hash(List<int> bytes) => sha256.convert(bytes).toString();
  bool same(Object left, Object right) => jsonEncode(left) == jsonEncode(right);
  void require(bool condition, String message) {
    if (!condition) throw StateError(message);
  }

  Future<void> save() => checkpoint
      .writeAsString(const JsonEncoder.withIndent('  ').convert(result));
  Future<void> jsonFile(String name, Object value) =>
      File(path.join(evidence, name)).writeAsString(
          '${const JsonEncoder.withIndent('  ').convert(value)}\n');
}
