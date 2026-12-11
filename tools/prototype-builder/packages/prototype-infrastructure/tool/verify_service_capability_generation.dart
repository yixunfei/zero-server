import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:xml/xml.dart';
import 'acceptance_managed_project.dart';

/// 有限正式生成链验收，不执行外部进程/构建/网络，不使用renderer快捷路径。
Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--help') {
    stdout.writeln('dart run tool/verify_service_capability_generation.dart '
        '<repository-root> <new-output-root> <new-evidence-root>');
    return;
  }
  if (args.length != 3)
    throw ArgumentError('repository and two fresh roots required');
  final repository = await checkedPath(args[0], fresh: false);
  final output = await checkedPath(args[1], fresh: true);
  final evidence = await checkedPath(args[2], fresh: true);
  require(!overlaps(repository, output) && !overlaps(output, evidence),
      'output-overlaps-repository-or-evidence');
  require(
      !path.equals(repository, evidence) &&
          !path.isWithin(evidence, repository),
      'evidence-must-not-be-source-or-its-ancestor');
  require(await File(path.join(repository, 'pom.xml')).exists(),
      'repository-rules-missing');
  await Directory(evidence).create(recursive: true);
  await Directory(output).create(recursive: true);
  await _Verification(repository, output, evidence).run();
}

const role = 'service.support';
const sourceId = 'repository.working-tree';
const javaRoot = 'src/main/java/group/zn/zero/prototype/';
const editing = ServiceDesignEditing();
const codec = BlueprintCodec();
const baseModules = {
  'zero-core',
  'zero-protocol',
  'zero-event',
  'zero-security',
  'zero-runtime',
  'zero-runtime-bootstrap',
  'zero-net'
};
const operations = <OnlineCapability, List<String>>{
  OnlineCapability.chat: ['chatSend', 'chatHistory', 'chatReceipt'],
  OnlineCapability.friends: [
    'friendsRequest',
    'friendsAccept',
    'friendsRemove',
    'friendsList',
    'friendsReceipt'
  ],
  OnlineCapability.ranking: ['rankingTop', 'rankingSelf', 'rankingReceipt'],
  OnlineCapability.worldBoss: [
    'bossSnapshot',
    'bossIssue',
    'bossSubmit',
    'bossReceipt'
  ],
  OnlineCapability.userData: ['userData'],
  OnlineCapability.statePush: ['snapshot'],
};
const adapters = <OnlineCapability, String>{
  OnlineCapability.chat: 'ChatOperations',
  OnlineCapability.friends: 'FriendsOperations',
  OnlineCapability.ranking: 'RankingOperations',
  OnlineCapability.worldBoss: 'BossOperations',
};
const userFile = 'src/main/java/game/extension/SelectionNote.java';
const userContents = '''package game.extension;

/** 用户拥有的最小扩展；能力切换不能覆盖或删除它。 @author zn */
public final class SelectionNote {
    private SelectionNote() { }
    /** 与选择无关的用户规则；不引用将被移除的框架能力。 */
    public static String title() { return "player-owned-extension"; }
}
''';

class _Verification {
  final String repository, output, evidence;
  final generator = RepositoryGenerationService();
  final catalog = builtInCatalog();
  final Map<String, Object?> report = {};
  final List<Map<String, Object?>> steps = [];
  late Map<String, String> pipelineBefore;
  _Verification(this.repository, this.output, this.evidence);

  Future<void> run() async {
    report.addAll({
      'schema': 'zero.formal-capability-generation.v1',
      'status': 'running',
      'started': now(),
      'repository': repository,
      'output': output,
      'evidence': evidence,
      'command': [
        'dart',
        'run',
        'tool/verify_service_capability_generation.dart',
        repository,
        output,
        evidence
      ],
      'cwd': Directory.current.path,
      'steps': steps,
      'productionReady': false,
      'scope':
          'real RepositoryGenerationService / source binding / SafeProjectWriter / disk output; no Java runtime or desktop',
      'notExecuted': [
        'Maven/Java quality or runtime',
        'ports/external providers/Docker',
        'desktop usability',
        'performance'
      ]
    });
    try {
      pipelineBefore = await pipelineHashes();
      await jsonFile('pipeline-source-before.json', pipelineBefore);
      for (final feature in adapters.keys) {
        await step(
            'generate-${feature.name}', () => initial(feature.name, {feature}));
      }
      await step('generate-combined',
          () => initial('combined', OnlineCapability.values.toSet()));
      await step('generate-switch-baseline',
          () => initial('switch', OnlineCapability.values.toSet()));
      await step('user-file-and-identical-regeneration', addUserAndRegenerate);
      await step(
          'managed-file-modification-refusal',
          () => mutationRefusal(
              'README.md',
              awaitSaved,
              ProjectGenerationFailureKind.managedFileModified,
              'managed-write'));
      late BlueprintDocument changed;
      await step('capability-edit-preserves-stale-bindings', () async {
        changed = await staleBindings();
      });
      late BlueprintDocument reviewed;
      await step('explicit-source-review-after-refusal', () async {
        reviewed = await reviewSource(changed);
      });
      await step(
          'obsolete-file-modification-refusal',
          () => mutationRefusal(
              '${javaRoot}BossOperations.java',
              () async => reviewed,
              ProjectGenerationFailureKind.managedFileRemovalConflict,
              'managed-removal'));
      await step('switch-removes-only-obsolete-contributions',
          () => removeContributions(reviewed));
      await step('friends-only-identical-regeneration',
          () => unchanged('switch', 'friends-final'));
      final after = await pipelineHashes();
      await jsonFile('pipeline-source-after.json', after);
      require(same(pipelineBefore, after),
          'pipeline-source-changed-during-verification');
      report['pipelineSourceUnchanged'] = true;
      report['status'] = 'passed';
    } catch (failure) {
      report['status'] = 'failed';
      report['failureType'] = failure.runtimeType.toString();
      if (failure is StateError) report['failureReason'] = failure.message;
      if (failure is ProjectGenerationException)
        report['generationFailure'] = failure.message;
      rethrow;
    } finally {
      report['ended'] = now();
      await save();
    }
    stdout.writeln(jsonEncode(
        {'status': report['status'], 'output': output, 'evidence': evidence}));
  }

  Future<void> step(String name, Future<void> Function() action) async {
    final watch = Stopwatch()..start();
    final record = <String, Object?>{
      'id': name,
      'started': now(),
      'status': 'running',
      'execution': 'in-process API; CLI command and exit recorded separately'
    };
    steps.add(record);
    await save();
    try {
      await action();
      record['status'] = 'passed';
    } catch (failure) {
      record['status'] = 'failed';
      record['failureType'] = failure.runtimeType.toString();
      rethrow;
    } finally {
      record['elapsedMillis'] = watch.elapsedMilliseconds;
      record['ended'] = now();
      await save();
    }
  }

  BlueprintDocument design(String label, Set<OnlineCapability> features) {
    var blueprint = BlueprintDocument(
        project: ProjectSpec(id: 'formal-$label', name: '无房间职责验收 $label'),
        extensions: {
          RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
              .copyWith(onlineCapabilities: features)
              .toJson()
        });
    blueprint = editing.save(
        blueprint,
        ServiceDesign(
            role: const BlueprintObject(
                id: role, kind: 'role', name: '在线辅助', scope: ScopeKind.role),
            location: ServiceRuntimeLocation.server,
            features: features));
    if (features.contains(OnlineCapability.userData))
      blueprint = editing.addDefaultDataDomain(blueprint, role);
    blueprint = editing.placeInProcess(blueprint,
        roleId: role, processId: 'process.main');
    blueprint = editing.configureEndpoint(blueprint,
        roleId: role, transport: 'tcp', enabled: true, port: 0);
    final overrides = <String, int>{
      'runtime.network.maxConnections': 73,
      if (features.contains(OnlineCapability.chat))
        'runtime.chat.maxMessageBytes': 768,
      if (features.contains(OnlineCapability.friends))
        'runtime.friends.maxPairs': 9000,
      if (features.contains(OnlineCapability.ranking))
        'runtime.ranking.maxReceiptsPerBoard': 1024,
      if (features.contains(OnlineCapability.worldBoss))
        'runtime.boss.maxEvidenceActions': 8,
      if (features.contains(OnlineCapability.userData))
        'runtime.memory.records': 100
    };
    ConfigValue value(String name, int number, {bool specific = false}) =>
        ConfigValue(
            path: name,
            type: 'int',
            value: number,
            unit: serviceRuntimeParameters
                .singleWhere((p) => p.path == name)
                .unit,
            source: 'formal-selection-acceptance',
            scope: specific ? ScopeKind.role : ScopeKind.project,
            scopeRef: specific ? role : null,
            allowOverride: !specific);
    return BlueprintDocument.fromJson({
      ...blueprint.toJson(),
      'configuration': [
        for (final e in overrides.entries) value(e.key, e.value).toJson(),
        value('runtime.network.maxConnections', 41, specific: true).toJson()
      ]
    });
  }

  Future<void> initial(String label, Set<OnlineCapability> features) async {
    final blueprint = design(label, features);
    final readiness = ready(blueprint);
    require(readiness.ready && readiness.profileId == serviceAssemblyProfileId,
        'formal-admission-not-ready-$label');
    await textFile('$label-input-blueprint.json', codec.encode(blueprint));
    final write = await generate(blueprint, label);
    require(
        write.created.isNotEmpty &&
            write.updated.isEmpty &&
            write.removed.isEmpty,
        'initial-generation-report-$label');
    await jsonFile('$label-write.json', writeJson(write));
    await inspect(label, features, '$label-initial');
  }

  GenerationReadiness ready(BlueprintDocument blueprint) =>
      const GenerationReadinessUseCase().check(
          blueprint: blueprint,
          plan: const PrototypeComposer().compose(CompositionInput(
              blueprint: blueprint, catalog: builtInCatalog())));

  Future<ProjectWriteReport> generate(
          BlueprintDocument blueprint, String label) =>
      generator.generate(
          repositoryRoot: repository,
          outputDirectory: path.join(output, label),
          blueprint: blueprint,
          catalog: catalog);

  Future<BlueprintDocument> saved(String label) async =>
      codec.decode(await projectText(label, 'blueprint.json'));
  Future<BlueprintDocument> awaitSaved() => saved('switch');

  Future<void> inspect(
      String label, Set<OnlineCapability> features, String record) async {
    final root = path.join(output, label);
    final (ownership, _) = await verifyAcceptanceOwnership(root);
    final inventory = await tree(root);
    final files = (inventory['files'] as Map).cast<String, String>();
    final blueprint = await saved(label);
    require(
        ownership.projectId == blueprint.project.id &&
            ownership.profileId == serviceAssemblyProfileId,
        'ownership-identity-$label');
    final plan = ServiceAssemblyPlan.resolve(blueprint);
    require(
        plan.valid &&
            ready(blueprint).ready &&
            plan.services.length == 1 &&
            equalSet(plan.services.single.features.map((f) => f.name),
                features.map((f) => f.name)),
        'saved-design-not-exact-$label');
    require(
        blueprint.architecture.roles.length == 1 &&
            blueprint.architecture.deployments.length == 1 &&
            blueprint.architecture.endpoints.length == 1 &&
            blueprint.architecture.instanceGroups.isEmpty &&
            !RuntimeBoundary.read(blueprint.extensions)!.roomRequired,
        'unexpected-room-or-deployment-$label');
    final manifest =
        jsonDecode(await projectText(label, 'reports/repository-source.json'))
            as Map<String, dynamic>;
    final expected = expectedModules(features);
    require(
        equalSet((manifest['modules'] as List).map((m) => m['id'] as String),
            expected),
        'source-module-closure-$label');
    final sourceRecords = (manifest['files'] as List).cast<Map>();
    require(
        manifest['snapshotSha256'] ==
            digest(utf8.encode(jsonEncode(sourceRecords))),
        'snapshot-digest-$label');
    for (final item in sourceRecords) {
      final outputPath = item['outputPath'] as String;
      require(files[outputPath] == item['sha256'],
          'vendor-output-sha-$label-$outputPath');
      final bytes = await readAcceptanceBytes(
          (await acceptanceInsideFile(repository, item['sourcePath'] as String))
              .path,
          16 * 1024 * 1024);
      require(
          digest(bytes) == item['sha256'], 'real-repository-source-sha-$label');
      require(
          ownership.files.any((f) =>
              f.path == outputPath &&
              f.sourceRef == 'repository:${item['sourcePath']}'),
          'source-ownership-$label');
    }
    require(
        blueprint.artifacts.length == 1 &&
            blueprint.artifacts.single.id == sourceId &&
            blueprint.artifacts.single.digest == manifest['snapshotSha256'] &&
            blueprint.artifacts.single.relativeRoot == 'vendor',
        'bound-source-digest-$label');
    require(same(bindings(blueprint.bindings), bindings(plan.bindings)),
        'exact-provider-bindings-$label');
    require(blueprint.bindings.every((b) => b.artifactRef == sourceId),
        'provider-source-ref-$label');
    await checkPom(label, expected, manifest);
    await checkContributions(label, features, files.keys.toSet());
    await checkConfiguration(label, plan, features);
    final ownershipReport =
        jsonDecode(await projectText(label, 'reports/file-ownership.json'))
            as Map;
    final listed = (ownershipReport['files'] as List).cast<Map>();
    require(
        equalSet(
            listed.map((f) => f['path'] as String),
            ownership.files
                .where((f) => f.path != 'reports/file-ownership.json')
                .map((f) => f.path)),
        'ownership-report-paths-$label');
    require(
        listed.every(
            (f) => f['owner'] == 'generated' && f['conflictPolicy'] == 'fail'),
        'ownership-policy-$label');
    require(
        !files.keys.any((f) =>
            f.contains('RoomService') || f.startsWith('vendor/zero-room/')),
        'unexpected-room-contribution-$label');
    await jsonFile('$record-inventory.json',
        {'tree': inventory, 'ownership': ownership.toJson()});
    await textFile('$record-bound-blueprint.json', codec.encode(blueprint));
    await textFile('$record-repository-source.json',
        await projectText(label, 'reports/repository-source.json'));
    await jsonFile('$record-checks.json', {
      'passed': true,
      'features': features.map((f) => f.name).toList(),
      'modules': expected.toList()..sort(),
      'snapshotSha256': manifest['snapshotSha256'],
      'managedFiles': ownership.files.length,
      'actualFiles': files.length,
      'sourceBindingVerified': true,
      'ownershipHashesVerified': true,
      'operationsAndConditionalResourcesVerified': true,
      'effectiveConfigurationVerified': true,
      'runtimeVerified': false,
      'productionReady': false
    });
  }

  Future<void> checkPom(
      String label, Set<String> expected, Map manifest) async {
    final pom =
        XmlDocument.parse(await projectText(label, 'pom.xml')).rootElement;
    require(pom.getElement('parent') == null, 'generated-pom-has-parent');
    final sources =
        pom.findAllElements('source').map((e) => e.innerText).toList();
    require(
        equalSet(sources, expected.map((m) => 'vendor/$m/src/main/java')) &&
            sources.length == expected.length,
        'pom-vendor-roots-$label');
    final actual = {
      for (final d
          in pom.getElement('dependencies')!.findElements('dependency'))
        '${d.getElement('groupId')!.innerText}:${d.getElement('artifactId')!.innerText}':
            {
          'version': d.getElement('version')!.innerText,
          'scope': d.getElement('scope')?.innerText ?? 'compile'
        }
    };
    final wanted = <String, Object?>{
      for (final d in manifest['externalDependencies'] as List)
        '${d['groupId']}:${d['artifactId']}': {
          'version': d['version'],
          'scope': 'compile'
        },
      'com.google.code.gson:gson': {'version': '2.13.2', 'scope': 'compile'},
      'org.junit.jupiter:junit-jupiter': {'version': '5.11.4', 'scope': 'test'}
    };
    require(
        same(actual, wanted) &&
            actual.length ==
                pom
                    .getElement('dependencies')!
                    .findElements('dependency')
                    .length,
        'pom-exact-dependencies-$label');
    final vendors = <String>[];
    final retainedEmptyDirectories = <String>[];
    await for (final entry in Directory(path.join(output, label, 'vendor'))
        .list(followLinks: false)) {
      if (entry is! Directory) continue;
      var containsFile = false;
      await for (final item
          in entry.list(recursive: true, followLinks: false)) {
        require(item is! Link, 'linked-vendor-entry');
        if (item is File) containsFile = true;
      }
      (containsFile ? vendors : retainedEmptyDirectories)
          .add(path.basename(entry.path));
    }
    require(equalSet(vendors, expected), 'actual-vendor-file-modules-$label');
    await jsonFile('$label-vendor-tree.json', {
      'modulesWithFiles': vendors..sort(),
      'retainedEmptyDirectories': retainedEmptyDirectories..sort(),
      'note':
          'SafeProjectWriter removes obsolete managed files; empty parent directories own no runtime/source contribution and are not manually cleaned'
    });
  }

  Future<void> checkContributions(
      String label, Set<OnlineCapability> features, Set<String> paths) async {
    final business =
        await projectText(label, '${javaRoot}DefaultServiceBusiness.java');
    final resources =
        await projectText(label, '${javaRoot}ServiceResources.java');
    final rules = await projectText(label, '${javaRoot}ServiceRules.java');
    for (final e in operations.entries) {
      for (final operation in e.value) {
        require(business.contains('"$operation"') == features.contains(e.key),
            'business-operation-$label-$operation');
      }
    }
    for (final e in adapters.entries) {
      require(
          paths.contains('$javaRoot${e.value}.java') ==
              features.contains(e.key),
          'operation-adapter-$label-${e.key.name}');
      require(resources.contains('new ${e.value}(') == features.contains(e.key),
          'adapter-resource-$label-${e.key.name}');
    }
    const constructors = <OnlineCapability, String>{
      OnlineCapability.chat: 'ChatChannelService',
      OnlineCapability.friends: 'FriendshipService',
      OnlineCapability.ranking: 'LocalRankingService',
      OnlineCapability.worldBoss: 'WorldBossService',
      OnlineCapability.userData: 'UserDocumentService'
    };
    for (final e in constructors.entries) {
      require(resources.contains('new ${e.value}(') == features.contains(e.key),
          'selected-owner-constructor-$label-${e.key.name}');
    }
    const hooks = <OnlineCapability, String>{
      OnlineCapability.chat: 'chatAccess()',
      OnlineCapability.friends: 'friendshipAccess()',
      OnlineCapability.ranking: 'rankingReadAccess()',
      OnlineCapability.worldBoss: 'bossValidator()'
    };
    for (final e in hooks.entries)
      require(rules.contains(e.value) == features.contains(e.key),
          'selected-rule-hook-$label-${e.key.name}');
    final topics = usesTopics(features);
    require(
        paths.contains('${javaRoot}ServiceSubscriptions.java') == topics &&
            resources.contains('new BoundedTopicSnapshots(') == topics,
        'topic-contribution-$label');
    if (topics) {
      final subscriptions =
          await projectText(label, '${javaRoot}ServiceSubscriptions.java');
      require(
          subscriptions.contains('"chat"') ==
                  features.contains(OnlineCapability.chat) &&
              subscriptions.contains('"boss"') ==
                  features.contains(OnlineCapability.worldBoss) &&
              subscriptions.contains('ServiceResources.topic(subject)') ==
                  features.contains(OnlineCapability.statePush),
          'subscription-kind-contribution-$label');
    }
    require(
        !business.contains('"rankingSubmit"') &&
            !business.contains('"publish"'),
        'client-authoritative-write-exposed-$label');
  }

  Future<void> checkConfiguration(String label, ServiceAssemblyPlan plan,
      Set<OnlineCapability> features) async {
    final selectedFamilies = {
      'network',
      if (usesTopics(features)) 'topics',
      ...features.map((f) => f.name)
    };
    final selectedParameters = serviceRuntimeParameters
        .where((p) => selectedFamilies.contains(p.appliesTo))
        .toList();
    final values = plan.configurations[role]!.values;
    require(equalSet(values.keys, selectedParameters.map((p) => p.path)),
        'selected-parameter-set-$label');
    final properties = <String, String>{};
    for (final raw in (await projectText(
            label, 'src/main/resources/service-runtime.properties'))
        .split('\n')) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final position = line.indexOf('=');
      require(position > 0, 'properties-line-$label');
      final key = line.substring(0, position);
      require(!properties.containsKey(key), 'duplicate-property-$label');
      properties[key] = line.substring(position + 1);
    }
    final expected = {
      for (final e in values.entries) '$role.${e.key}': '${e.value.value}',
      '$role.credentialsFile': '',
      '$role.tcp.host': '127.0.0.1',
      '$role.tcp.port': '0'
    };
    require(same(properties, expected), 'effective-property-values-$label');
    final assembly =
        jsonDecode(await projectText(label, 'reports/service-assembly.json'))
            as Map;
    final service = (assembly['services'] as List).single as Map;
    require(
        assembly['renderer'] == serviceAssemblyProfileId &&
            assembly['productionReady'] == false &&
            service['id'] == role &&
            service['stateOwner'] == role &&
            service['location'] == 'server' &&
            equalSet((service['features'] as List).cast<String>(),
                features.map((f) => f.name)),
        'assembly-report-$label');
    require(
        same(service['configuration'],
            {for (final e in values.entries) e.key: e.value.toJson()}),
        'parameter-provenance-report-$label');
    final connections = values['runtime.network.maxConnections']!;
    require(
        connections.value == 41 &&
            connections.source == 'role:$role:formal-selection-acceptance' &&
            connections.sourceChain.length == 3,
        'project-service-override-chain-$label');
    require(
        equalSet((assembly['modules'] as List).cast<String>(),
            expectedModules(features)),
        'assembly-module-report-$label');
    final input = await saved(label);
    final retainedUnselected = input.configuration
        .where((entry) => !values.containsKey(entry.path))
        .map((entry) => entry.path)
        .toSet()
        .toList()
      ..sort();
    await jsonFile('$label-effective-parameters.json', {
      'selectedFamilies': selectedFamilies.toList()..sort(),
      'parameters': service['configuration'],
      'retainedUnselectedInputPaths': retainedUnselected,
      'retainedUnselectedInputsAbsentFromEffectiveProperties':
          retainedUnselected
              .every((name) => !properties.containsKey('$role.$name')),
    });
  }

  Future<void> addUserAndRegenerate() async {
    final file = File(path.join(output, 'switch', userFile));
    require(
        await FileSystemEntity.type(file.path, followLinks: false) ==
            FileSystemEntityType.notFound,
        'user-file-already-exists');
    await file.parent.create(recursive: true);
    await file.create(exclusive: true);
    await file.writeAsString(userContents, flush: true);
    await unchanged('switch', 'combined-unchanged');
  }

  Future<void> unchanged(String label, String record) async {
    final before = await tree(path.join(output, label));
    final write = await generate(await saved(label), label);
    require(same(before, await tree(path.join(output, label))),
        'identical-regeneration-changed-bytes-$record');
    require(write.created.isEmpty && write.removed.isEmpty,
        'identical-regeneration-path-change-$record');
    require(await projectText(label, userFile) == userContents,
        'user-source-not-preserved-$record');
    await jsonFile('$record.json', {
      ...writeJson(write),
      'allFileBytesAndDirectoriesUnchanged': true,
      'userFileSha256': digest(utf8.encode(userContents))
    });
  }

  Future<void> mutationRefusal(
      String relative,
      Future<BlueprintDocument> Function() input,
      ProjectGenerationFailureKind kind,
      String record) async {
    final root = path.join(output, 'switch');
    final file = await acceptanceInsideFile(root, relative);
    final original = await readAcceptanceBytes(file.path, 16 * 1024 * 1024);
    final untouched = await tree(root);
    await File(path.join(evidence, '$record-original.bin'))
        .writeAsBytes(original, flush: true);
    final edited = [
      ...original,
      ...utf8.encode('\n// task-owned exact modification conflict probe\n')
    ];
    await file.writeAsBytes(edited, flush: true);
    final before = await tree(root);
    try {
      final failure = await rejected(await input(), 'switch');
      require(failure.failureKind == kind && failure.relatedFile == relative,
          'wrong-file-protection-diagnostic-$record');
      require(same(before, await tree(root)),
          'refusal-partially-wrote-project-$record');
      await jsonFile('$record-refusal.json', {
        ...failureJson(failure),
        'originalSha256': digest(original),
        'probeSha256': digest(edited),
        'treeBefore': before,
        'noPartialWriteOrDeletion': true
      });
    } finally {
      require(digest(await file.readAsBytes()) == digest(edited),
          'owned-probe-changed-do-not-overwrite-$record');
      await file.writeAsBytes(original, flush: true);
      final restored = same(untouched, await tree(root));
      await jsonFile('$record-restoration.json', {
        'exactOriginalRestored': restored,
        'originalSha256': digest(original)
      });
      require(restored, 'exact-project-restoration-failed-$record');
    }
  }

  Future<BlueprintDocument> staleBindings() async {
    final previous = await saved('switch');
    final selected = ServiceDesign.read(previous.architecture.roles.single)!;
    require(
        previous.artifacts.length == 1 &&
            previous.artifacts.single.id == sourceId &&
            previous.bindings.length == 6 &&
            previous.bindings.every((b) => b.artifactRef == sourceId),
        'switch-must-not-discard-unrelated-bindings');
    final domain = previous.architecture.dataDomains.single;
    final component = previous.architecture.components.single;
    require(
        domain.id == 'data.$role.userData' &&
            component.id == 'store.$role.userData',
        'only-owned-data-contribution-may-be-removed');
    final attrs = {...selected.role.attributes}..remove('stateOwnerFor');
    var changed = editing.save(
        previous,
        ServiceDesign(
            role: selected.role.copyWith(attributes: attrs),
            location: selected.location,
            features: const [OnlineCapability.friends]));
    final raw = changed.toJson();
    (raw['architecture'] as Map)['dataDomains'] = <Object>[];
    (raw['architecture'] as Map)['components'] = <Object>[];
    raw['extensions'] = {
      ...previous.extensions,
      RuntimeBoundary.extensionKey: RuntimeBoundary.read(previous.extensions)!
          .copyWith(
              onlineCapabilities: const [OnlineCapability.friends]).toJson(),
    };
    changed = BlueprintDocument.fromJson(raw);
    require(
        same(changed.configuration.map((v) => v.toJson()).toList(),
            previous.configuration.map((v) => v.toJson()).toList()),
        'switch-lost-configuration-input');
    final readiness = ready(changed);
    require(
        !readiness.ready &&
            readiness.blockers
                .any((b) => b.diagnostic?.path.startsWith('bindings.') == true),
        'stale-bindings-not-diagnosed');
    final before = await tree(path.join(output, 'switch'));
    final failure = await rejected(changed, 'switch');
    require(
        failure.message == readiness.blockers.first.message &&
            same(before, await tree(path.join(output, 'switch'))),
        'stale-binding-refusal-partial-write');
    await jsonFile('switch-design-review.json', {
      'decision':
          'explicitly remove five deselected responsibilities and their sole owned userData domain/store; keep service/process/endpoint IDs and every valid config input',
      'removedDataDomain': domain.toJson(),
      'removedComponent': component.toJson(),
      'oldBindingsRetainedUntilDiagnostic': true,
      'diagnostics': readiness.blockers.map(issueJson).toList(),
      'rejection': failureJson(failure),
      'projectTreeUnchanged': true
    });
    await textFile(
        'switch-stale-bindings-blueprint.json', codec.encode(changed));
    final expected = ServiceAssemblyPlan.resolve(changed).bindings;
    final desired = expected.map((b) => b.contractRef).toSet();
    final removed = changed.bindings
        .where((b) => !desired.contains(b.contractRef))
        .toList();
    require(removed.length == 5 && desired.length == 1,
        'unexpected-binding-review-scope');
    final boundRaw = changed.toJson();
    boundRaw['bindings'] = changed.bindings
        .where((b) => desired.contains(b.contractRef))
        .map((b) => b.toJson())
        .toList();
    changed = BlueprintDocument.fromJson(boundRaw);
    require(
        ready(changed).ready, 'remaining-bindings-did-not-resolve-admission');
    await jsonFile('switch-binding-review.json', {
      'decision':
          'explicitly remove only bindings of deselected contracts; source snapshot retained pending separate review',
      'removedBindings': removed.map((b) => b.toJson()).toList(),
      'remainingBindings': changed.bindings.map((b) => b.toJson()).toList()
    });
    return changed;
  }

  Future<BlueprintDocument> reviewSource(BlueprintDocument changed) async {
    final before = await tree(path.join(output, 'switch'));
    final failure = await rejected(changed, 'switch');
    require(
        failure.message.contains('仓库来源与当前源码不一致') &&
            same(before, await tree(path.join(output, 'switch'))),
        'source-drift-not-refused-without-writes');
    final plan = ServiceAssemblyPlan.resolve(changed);
    final snapshot =
        await const RepositorySourceLoader(modules: serviceRepositoryModules)
            .load(repository, selected: plan.requiredModules.toList());
    final newManifest = jsonDecode(snapshot.manifest) as Map;
    final oldManifest = jsonDecode(
        await projectText('switch', 'reports/repository-source.json')) as Map;
    final oldFiles = {
      for (final f in oldManifest['files'] as List)
        f['sourcePath'] as String: f['sha256']
    };
    final newFiles = {
      for (final f in newManifest['files'] as List)
        f['sourcePath'] as String: f['sha256']
    };
    require(newFiles.entries.every((e) => oldFiles[e.key] == e.value),
        'retained-source-changed-outside-removal-review');
    final removed =
        oldFiles.keys.where((p) => !newFiles.containsKey(p)).toList()..sort();
    final removedModules = expectedModules(OnlineCapability.values.toSet())
        .difference(expectedModules({OnlineCapability.friends}));
    require(
        removed.isNotEmpty &&
            removed.every((p) => removedModules.contains(p.split('/').first)),
        'source-removal-beyond-selected-capabilities');
    final source = ArtifactSource(
        kind: SourceKind.local,
        id: sourceId,
        version: newManifest['version'] as String,
        digest: newManifest['snapshotSha256'] as String,
        license: 'MIT',
        relativeRoot: 'vendor',
        metadata: const {'manifest': 'reports/repository-source.json'});
    require(source.digest != changed.artifacts.single.digest,
        'source-closure-did-not-change');
    await jsonFile('switch-explicit-source-review.json', {
      'decision':
          'approve only selected source closure removal after explicit stale-source rejection',
      'rejection': failureJson(failure),
      'noPartialWrite': true,
      'oldSource': changed.artifacts.single.toJson(),
      'newSource': source.toJson(),
      'removedSourcePaths': removed,
      'removedModules': removedModules.toList()..sort(),
      'allRetainedSourceShaUnchanged': true
    });
    final clean = changed.toJson()
      ..['bindings'] = <Object>[]
      ..['artifacts'] = <Object>[];
    final reviewed = const RepositoryImplementationBinding()
        .bind(BlueprintDocument.fromJson(clean), source);
    require(ready(reviewed).ready, 'explicit-reviewed-design-not-ready');
    await textFile('switch-reviewed-blueprint.json', codec.encode(reviewed));
    await textFile('switch-reviewed-source.json', snapshot.manifest);
    return reviewed;
  }

  Future<void> removeContributions(BlueprintDocument reviewed) async {
    final root = path.join(output, 'switch');
    final before = OwnershipManifest.fromJson(jsonDecode(
            await projectText('switch', '.prototype-builder/ownership.json'))
        as Map<String, dynamic>);
    final write = await generate(reviewed, 'switch');
    final after = OwnershipManifest.fromJson(jsonDecode(
            await projectText('switch', '.prototype-builder/ownership.json'))
        as Map<String, dynamic>);
    final newPaths = after.files.map((f) => f.path).toSet();
    final obsolete = before.files
        .map((f) => f.path)
        .where((p) => !newPaths.contains(p))
        .toSet();
    require(obsolete.isNotEmpty && equalSet(write.removed, obsolete),
        'reported-removal-not-exact-old-contribution-difference');
    for (final removed in obsolete)
      require(
          await FileSystemEntity.type(path.join(root, removed),
                  followLinks: false) ==
              FileSystemEntityType.notFound,
          'obsolete-file-still-present');
    require(
        await projectText('switch', userFile) == userContents &&
            !newPaths.contains(userFile),
        'user-source-modified-or-claimed');
    require(
        obsolete.contains('${javaRoot}BossOperations.java') &&
            obsolete.contains('${javaRoot}RankingOperations.java') &&
            obsolete.contains('${javaRoot}ChatOperations.java') &&
            obsolete.contains('${javaRoot}ServiceSubscriptions.java'),
        'obsolete-adapter-contributions-not-removed');
    await inspect('switch', {OnlineCapability.friends}, 'switch-final');
    final finalBlueprint = await saved('switch');
    require(
        same(finalBlueprint.configuration.map((c) => c.toJson()).toList(),
            reviewed.configuration.map((c) => c.toJson()).toList()),
        'valid-old-config-input-not-preserved');
    await jsonFile('switch-removal.json', {
      ...writeJson(write),
      'removedExactlyOldManagedContributions': true,
      'userSourcePreserved': true,
      'userSourceSha256': digest(utf8.encode(userContents)),
      'unselectedConfigInputPreservedButNotEmitted': true
    });
  }

  Future<ProjectGenerationException> rejected(
      BlueprintDocument blueprint, String label) async {
    try {
      await generate(blueprint, label);
    } on ProjectGenerationException catch (failure) {
      return failure;
    }
    throw StateError('expected-generation-rejection-absent');
  }

  Future<Map<String, String>> pipelineHashes() async {
    final result = <String, String>{};
    var bytes = 0;
    for (final package in [
      'prototype-domain',
      'prototype-catalog',
      'prototype-application',
      'prototype-infrastructure'
    ]) {
      final root = Directory(path.join(
          repository, 'tools/prototype-builder/packages', package, 'lib'));
      await for (final entity
          in root.list(recursive: true, followLinks: false)) {
        require(entity is! Link, 'pipeline-source-link');
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final content = await readAcceptanceBytes(entity.path, 4 * 1024 * 1024);
        bytes += content.length;
        require(bytes <= 64 * 1024 * 1024 && result.length < 2000,
            'pipeline-source-budget');
        result[path
            .relative(entity.path, from: repository)
            .replaceAll('\\', '/')] = digest(content);
      }
    }
    for (final name in [
      'verify_service_capability_generation.dart',
      'acceptance_managed_project.dart'
    ]) {
      final relative =
          'tools/prototype-builder/packages/prototype-infrastructure/tool/$name';
      result[relative] = digest(await readAcceptanceBytes(
          path.join(repository, relative), 4 * 1024 * 1024));
    }
    return Map.fromEntries(
        result.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  }

  Future<String> projectText(String label, String relative) async =>
      utf8.decode(await readAcceptanceBytes(
          (await acceptanceInsideFile(path.join(output, label), relative)).path,
          16 * 1024 * 1024));
  Future<void> textFile(String name, String text) =>
      File(path.join(evidence, name)).writeAsString(text, flush: true);
  Future<void> jsonFile(String name, Object? value) =>
      textFile(name, const JsonEncoder.withIndent('  ').convert(value));
  Future<void> save() => jsonFile('result.json', report);
}

Set<String> expectedModules(Set<OnlineCapability> features) => {
      ...baseModules,
      if (features.contains(OnlineCapability.chat) ||
          features.contains(OnlineCapability.friends))
        'zero-social',
      if (usesTopics(features)) 'zero-state-sync',
      if (features.contains(OnlineCapability.ranking)) ...{
        'zero-actor',
        'zero-ranking'
      },
      if (features.contains(OnlineCapability.worldBoss)) 'zero-boss',
      if (features.contains(OnlineCapability.userData)) ...{
        'zero-data',
        'zero-data-json'
      }
    };
bool usesTopics(Set<OnlineCapability> features) => features.any((f) => {
      OnlineCapability.chat,
      OnlineCapability.worldBoss,
      OnlineCapability.statePush
    }.contains(f));
List<String> bindings(Iterable<ProviderBinding> values) =>
    values.map((v) => canonical(v.toJson())).toList()..sort();
Map<String, Object?> writeJson(ProjectWriteReport write) => {
      'output': write.outputDirectory,
      'created': write.created,
      'updated': write.updated,
      'removed': write.removed
    };
Map<String, Object?> failureJson(ProjectGenerationException failure) => {
      'type': failure.runtimeType.toString(),
      'message': failure.message,
      'failureKind': failure.failureKind?.code,
      'relatedFile': failure.relatedFile
    };
Map<String, Object?> issueJson(GenerationReadinessIssue issue) => {
      'area': issue.area.name,
      'message': issue.message,
      if (issue.diagnostic != null)
        'diagnostic': {
          'code': issue.diagnostic!.code,
          'path': issue.diagnostic!.path,
          'explanation': issue.diagnostic!.explanation
        }
    };
String now() => DateTime.now().toUtc().toIso8601String();
String digest(List<int> bytes) => sha256.convert(bytes).toString();
String canonical(Object? object) => jsonEncode(ordered(object));
Object? ordered(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return {for (final k in keys) k: ordered(value[k])};
  }
  if (value is List) return value.map(ordered).toList();
  return value;
}

bool same(Object? a, Object? b) => canonical(a) == canonical(b);
bool equalSet(Iterable<String> a, Iterable<String> b) {
  final left = a.toSet(), right = b.toSet();
  return left.length == right.length && left.containsAll(right);
}

void require(bool condition, String code) {
  if (!condition) throw StateError(code);
}

bool overlaps(String a, String b) =>
    path.equals(a, b) || path.isWithin(a, b) || path.isWithin(b, a);

/// 所有祖先逐级拒绝链接；不以符号解析后的路径偷偷接受一个链接输入。
Future<String> checkedPath(String supplied, {required bool fresh}) async {
  final absolute = path.normalize(path.absolute(supplied));
  var current = absolute;
  while (true) {
    final type = await FileSystemEntity.type(current, followLinks: false);
    require(
        type == FileSystemEntityType.directory ||
            type == FileSystemEntityType.notFound,
        'path-link-file-or-special-node');
    final parent = path.dirname(current);
    if (path.equals(parent, current)) break;
    current = parent;
  }
  final type = await FileSystemEntity.type(absolute, followLinks: false);
  require(
      fresh
          ? type == FileSystemEntityType.notFound
          : type == FileSystemEntityType.directory,
      fresh ? 'fresh-root-already-exists' : 'source-directory-missing');
  var existing = Directory(absolute);
  while (!await existing.exists()) {
    existing = existing.parent;
  }
  final resolved = await existing.resolveSymbolicLinks();
  require(path.equals(existing.path, resolved),
      'path-canonicalization-changed-ancestor');
  return absolute;
}

/// 保存所有文件和目录（包括staging残留），真实拒绝前后逐项比较；不忽略target或临时文件。
Future<Map<String, Object?>> tree(String root) async {
  final files = <String, String>{};
  final directories = <String>[];
  var total = 0;
  await for (final entity
      in Directory(root).list(recursive: true, followLinks: false)) {
    require(entity is! Link, 'unexpected-link-in-owned-output');
    final relative =
        path.relative(entity.path, from: root).replaceAll('\\', '/');
    if (entity is Directory) {
      directories.add(relative);
      continue;
    }
    require(entity is File, 'unexpected-special-output-node');
    final bytes = await readAcceptanceBytes(entity.path, 16 * 1024 * 1024);
    total += bytes.length;
    require(
        total <= 128 * 1024 * 1024 &&
            files.length < 10000 &&
            directories.length < 20000,
        'output-inventory-budget');
    files[relative] = digest(bytes);
  }
  return {
    'files': Map.fromEntries(
        files.entries.toList()..sort((a, b) => a.key.compareTo(b.key))),
    'directories': directories..sort()
  };
}
