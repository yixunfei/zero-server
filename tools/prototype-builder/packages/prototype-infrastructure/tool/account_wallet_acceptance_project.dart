import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'acceptance_managed_project.dart';
import 'network_acceptance_config.dart';

enum AccountWalletKind { account, wallet }

/// Only references are configuration: no credentials, executable or JVM options.
class AccountWalletSettings {
  final String generatedDirectory;
  final String? environmentFile;
  final String? runtimeClasspathFile;
  final String? redisFaultFile;
  final bool inheritedEnvironment;
  const AccountWalletSettings(this.generatedDirectory,
      {this.environmentFile,
      this.runtimeClasspathFile,
      this.redisFaultFile,
      this.inheritedEnvironment = false});

  static Future<AccountWalletSettings> load(
      String file, AccountWalletKind kind) async {
    final value = jsonDecode(await readNetworkText(file, 65536));
    requireAccountWallet(
        value is Map &&
            value.keys.every(const {
              'generatedDirectory',
              'environmentFile',
              'runtimeClasspathFile',
              'redisFaultFile'
            }.contains),
        'invalid settings fields');
    final map = value as Map;
    requireAccountWallet(map['environmentFile'] != null,
        'settings require an external environmentFile');
    requireAccountWallet(
        kind == AccountWalletKind.account || map['redisFaultFile'] == null,
        'wallet does not select a Redis fault');
    String? optional(String name) =>
        map[name] == null ? null : absoluteNetworkPath(map[name]);
    return AccountWalletSettings(absoluteNetworkPath(map['generatedDirectory']),
        environmentFile: optional('environmentFile'),
        runtimeClasspathFile: optional('runtimeClasspathFile'),
        redisFaultFile: optional('redisFaultFile'));
  }
}

class AccountWalletInvocation {
  final AccountWalletSettings settings;
  final Directory evidence;
  const AccountWalletInvocation(this.settings, this.evidence);

  static Future<AccountWalletInvocation> parse(
      List<String> args, AccountWalletKind kind) async {
    late AccountWalletSettings settings;
    late String output;
    if (args.length == 3 && args.first == '--settings') {
      settings = await AccountWalletSettings.load(path.absolute(args[1]), kind);
      output = path.absolute(args[2]);
    } else {
      requireAccountWallet(
          args.isNotEmpty &&
              !args.first.startsWith('--') &&
              args.length <= (kind == AccountWalletKind.account ? 2 : 1),
          'use --settings settings.json new-evidence-directory or generated-directory [exact-redis-fault.json]');
      final root = path.absolute(args.first);
      requireAccountWallet(
          Platform.environment['ZERO_ACCEPTANCE_COMPOSE'] == null,
          'Compose lifecycle control removed; pass exact Redis fault JSON');
      settings = AccountWalletSettings(root,
          runtimeClasspathFile:
              path.join(root, 'verification/runtime-classpath.txt'),
          redisFaultFile: args.length == 2
              ? path.absolute(args[1])
              : (kind == AccountWalletKind.account
                  ? Platform.environment['ZERO_ACCEPTANCE_FAULT_FILE']
                  : null),
          inheritedEnvironment: true);
      final random = Random.secure();
      final suffix = List.generate(
              8, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join();
      output = '$root-${kind.name}-acceptance-$suffix';
    }
    return AccountWalletInvocation(
        settings, await createAccountWalletEvidence(settings, output));
  }
}

/// No aliases, overlap, existing directory or credential copies in delivery.
Future<Directory> createAccountWalletEvidence(
    AccountWalletSettings settings, String output) async {
  final root = await networkProspectivePath(settings.generatedDirectory);
  final resolved = await networkProspectivePath(output);
  requireAccountWallet(
      path.equals(path.normalize(path.absolute(output)), resolved) &&
          !networkPathsOverlap(root, resolved) &&
          await FileSystemEntity.type(resolved, followLinks: false) ==
              FileSystemEntityType.notFound,
      'evidence must be a new unaliased directory outside project');
  for (final file in [settings.environmentFile, settings.redisFaultFile]
      .whereType<String>()) {
    final actual = await File(file).resolveSymbolicLinks();
    requireAccountWallet(
        !path.isWithin(root, actual) && !path.isWithin(resolved, actual),
        'external configuration must remain outside project and evidence');
  }
  return Directory(resolved).create(recursive: true);
}

/// Read-only admission shares the application profile decision and ownership.
class AccountWalletProject {
  final String root;
  final String profile;
  final bool composition;
  final bool config;
  final bool monitoring;
  final int ttlMillis;
  final String classpath;
  final Map<String, Object?> report;
  bool get outbox => profile == 'account-wallet-outbox-kafka-v1';
  const AccountWalletProject(
      this.root,
      this.profile,
      this.composition,
      this.config,
      this.monitoring,
      this.ttlMillis,
      this.classpath,
      this.report);

  static Future<AccountWalletProject> inspect(
      AccountWalletSettings settings, AccountWalletKind kind) async {
    final root =
        await Directory(settings.generatedDirectory).resolveSymbolicLinks();
    requireAccountWallet(
        path.equals(path.normalize(settings.generatedDirectory), root),
        'linked project alias refused');
    final (ownership, managed) = await verifyAcceptanceOwnership(root,
        blueprintPath: 'plans/blueprint.json');
    final blueprintFile =
        await acceptanceInsideFile(root, 'plans/blueprint.json');
    final blueprint = const BlueprintCodec()
        .decode(await readNetworkText(blueprintFile.path, 4 * 1024 * 1024));
    requireAccountWallet(blueprint.project.id == ownership.projectId,
        'project identity does not match ownership');
    final id = ownership.profileId;
    final allowed = kind == AccountWalletKind.account
        ? {
            'account-postgresql-redis-room-v1',
            ...accountRoomCompositionProfileIds,
            'account-wallet-mongo-replica-set-v1',
            'account-wallet-outbox-kafka-v1'
          }
        : {
            'account-wallet-mongo-replica-set-v1',
            'account-wallet-outbox-kafka-v1'
          };
    requireAccountWallet(
        allowed.contains(id), 'exact account/wallet profile required');
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
    final readiness = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    requireAccountWallet(readiness.ready && readiness.profileId == id,
        'blueprint failed shared readiness');
    final runtimeFile =
        await acceptanceInsideFile(root, 'configuration/runtime-profile.json');
    requireAccountWallet(
        managed.contains(runtimeFile.path), 'runtime profile must be managed');
    final runtime = jsonDecode(await readNetworkText(runtimeFile.path, 65536));
    requireAccountWallet(
        runtime is Map &&
            runtime['profile'] == id &&
            runtime['sessionTtlMillis'] is int &&
            runtime['sessionTtlMillis'] > 0,
        'runtime profile differs from managed design');
    final composition = accountRoomCompositionProfileIds.contains(id);
    final features = composition ? AccountRoomFeatures.fromProfile(id) : null;
    final source =
        await acceptanceInsideFile(root, 'reports/repository-source.json');
    final sourceMap =
        jsonDecode(await readNetworkText(source.path, 4 * 1024 * 1024));
    requireAccountWallet(
        sourceMap is Map &&
            sourceMap['snapshotSha256'] is String &&
            RegExp(r'^[a-f0-9]{64}$').hasMatch(sourceMap['snapshotSha256']),
        'invalid source manifest');
    final files = <String, String>{};
    for (final name in ['LoginServer', 'PrototypeServer']) {
      for (final item in [
        'src/main/java/group/zn/zero/prototype/$name.java',
        'target/classes/group/zn/zero/prototype/$name.class'
      ]) {
        final file = await acceptanceInsideFile(root, item);
        if (item.startsWith('src/')) {
          requireAccountWallet(managed.contains(file.path),
              'default entrypoint source must be managed');
        }
        files[item] = await _fileHash(file);
      }
    }
    final (classpath, dependencies) = await _classpath(settings, root);
    return AccountWalletProject(
        root,
        id,
        composition,
        features?.config ?? false,
        features?.monitoring ?? false,
        (runtime as Map)['sessionTtlMillis'] as int,
        classpath, {
      'directory': root,
      'profile': id,
      'managedFiles': ownership.files.length,
      'blueprintSha256': await _fileHash(blueprintFile),
      'runtimeProfileSha256': await _fileHash(runtimeFile),
      'sourceManifestSha256': await _fileHash(source),
      'snapshotSha256': (sourceMap as Map)['snapshotSha256'],
      'version': sourceMap['version'],
      'entrypointFiles': files,
      'classpath': dependencies,
      'build': 'prebuilt; no implicit build; class hashes recorded separately',
      'productionReady': false
    });
  }
}

Future<(String, Map<String, Object?>)> _classpath(
    AccountWalletSettings settings, String root) async {
  final entries = <String>[];
  final hashes = <String, String>{};
  if (settings.runtimeClasspathFile != null) {
    final input =
        await File(settings.runtimeClasspathFile!).resolveSymbolicLinks();
    requireAccountWallet(
        path.isWithin(root, input), 'classpath file must be inside project');
    hashes['classpath-file'] = await _fileHash(File(input));
    entries.addAll((await readNetworkText(input, 256 * 1024))
        .trim()
        .split(Platform.isWindows ? ';' : ':'));
  } else {
    final directory = path.join(root, 'target/dependency');
    final actual = await Directory(directory).resolveSymbolicLinks();
    requireAccountWallet(
        path.equals(directory, actual), 'linked dependency directory refused');
    await for (final file in Directory(actual).list(followLinks: false)) {
      requireAccountWallet(file is File && file.path.endsWith('.jar'),
          'dependency directory must contain regular JARs only');
      entries.add(file.path);
    }
    entries.sort();
  }
  requireAccountWallet(entries.isNotEmpty && entries.length <= 256,
      'invalid runtime classpath size');
  var bytes = 0;
  for (final entry in entries) {
    requireAccountWallet(
        path.isAbsolute(entry) &&
            entry.endsWith('.jar') &&
            !path.basename(entry).startsWith('zero-'),
        'runtime classpath requires explicit external dependency JARs');
    final actual = await File(entry).resolveSymbolicLinks();
    requireAccountWallet(path.equals(path.normalize(entry), actual),
        'linked dependency JAR refused');
    final content = await readAcceptanceBytes(actual, 128 * 1024 * 1024);
    bytes += content.length;
    requireAccountWallet(
        bytes <= 512 * 1024 * 1024, 'runtime dependencies exceed byte budget');
    hashes[actual] = sha256.convert(content).toString();
  }
  final delimiter = Platform.isWindows ? ';' : ':';
  requireAccountWallet(
      !root.contains(delimiter), 'project path contains classpath delimiter');
  return (
    [path.join(root, 'target/classes'), ...entries].join(delimiter),
    {
      'mode': settings.runtimeClasspathFile == null
          ? 'target/dependency'
          : 'explicit-classpath-file',
      'jars': entries.length,
      'bytes': bytes,
      'sha256': hashes
    }
  );
}

class AccountWalletEnvironment {
  final Map<String, String> values;
  final Map<String, Object?> report;
  const AccountWalletEnvironment(this.values, this.report);

  static Future<AccountWalletEnvironment> load(
      AccountWalletSettings settings, AccountWalletProject project,
      {Map<String, String>? parent}) async {
    final allowed = <String>{
      ...accountWalletLoginKeys,
      ...accountWalletGameKeys,
      if (project.config) 'ZERO_GAME_CONFIG_ROOT',
      if (project.monitoring) 'ZERO_GAME_MONITOR_BEARER_TOKEN',
      if (project.outbox) 'ZERO_OUTBOX_SOURCE_ID'
    };
    final values = <String, String>{};
    final report = <String, Object?>{};
    if (settings.environmentFile != null) {
      final file = await File(settings.environmentFile!).resolveSymbolicLinks();
      requireAccountWallet(!path.isWithin(project.root, file),
          'credential file must remain outside project');
      final content = await readNetworkBytes(file, 65536);
      values.addAll(parseNetworkEnvironment(
          utf8.decode(content).replaceFirst(RegExp('^\uFEFF'), ''), allowed));
      report.addAll({
        'file': file,
        'sha256': sha256.convert(content).toString(),
        'mode': 'strict-external-file'
      });
    } else {
      requireAccountWallet(
          settings.inheritedEnvironment, 'environmentFile required');
      final source = parent ?? Platform.environment;
      // Do not enumerate values before the selected role whitelist has matched.
      for (final key in allowed) {
        final value = source[key];
        if (value != null) values[key] = value;
      }
      report['mode'] =
          'legacy-selected-parent-environment; protected-file provenance unavailable';
    }
    for (final key in {
      ...accountWalletLoginKeys,
      ...accountWalletGameKeys,
      if (project.outbox) 'ZERO_OUTBOX_SOURCE_ID',
      if (project.monitoring) 'ZERO_GAME_MONITOR_BEARER_TOKEN'
    }.where((key) => key != 'ZERO_POSTGRESQL_TABLE')) {
      requireAccountWallet(values[key]?.isNotEmpty ?? false,
          'missing selected environment configuration');
    }
    if (project.config) {
      values.putIfAbsent(
          'ZERO_GAME_CONFIG_ROOT', () => path.join(project.root, 'config'));
      final configured = absoluteNetworkPath(values['ZERO_GAME_CONFIG_ROOT']);
      final actual = await Directory(configured).resolveSymbolicLinks();
      requireAccountWallet(
          path.equals(configured, actual), 'linked config root refused');
      report['roomRulesSha256'] =
          await _fileHash(await acceptanceInsideFile(actual, 'roomrules.csv'));
    }
    report['keys'] = values.keys.toList()..sort();
    return AccountWalletEnvironment(Map.unmodifiable(values), report);
  }

  Map<String, String> selected(String main, {String? configRoot}) => {
        for (final key in main == 'LoginServer'
            ? accountWalletLoginKeys
            : accountWalletGameKeys)
          if (values.containsKey(key)) key: values[key]!,
        if (main != 'LoginServer') ...{
          for (final key in [
            'ZERO_GAME_CONFIG_ROOT',
            'ZERO_GAME_MONITOR_BEARER_TOKEN',
            'ZERO_OUTBOX_SOURCE_ID'
          ])
            if (values.containsKey(key)) key: values[key]!,
          if (configRoot != null) 'ZERO_GAME_CONFIG_ROOT': configRoot
        }
      };

  /// Trusted persistence fixture borrows no login/game Redis configuration.
  Map<String, String> mongoPersistence() => {
        for (final key in [
          'ZERO_MONGO_URI',
          'ZERO_MONGO_DATABASE',
          'ZERO_OUTBOX_SOURCE_ID'
        ])
          if (values.containsKey(key)) key: values[key]!
      };
}

const accountWalletLoginKeys = {
  'ZERO_POSTGRESQL_URL',
  'ZERO_POSTGRES_USER',
  'ZERO_POSTGRES_PASSWORD',
  'ZERO_POSTGRESQL_TABLE',
  'ZERO_LOGIN_REDIS_URI'
};
const accountWalletGameKeys = {
  'ZERO_GAME_REDIS_URI',
  'ZERO_MONGO_URI',
  'ZERO_MONGO_DATABASE'
};

Future<String> _fileHash(File file) async => sha256
    .convert(await readAcceptanceBytes(file.path, 16 * 1024 * 1024))
    .toString();

void requireAccountWallet(bool condition, String message) {
  if (!condition) throw NetworkAcceptanceFailure(message);
}
