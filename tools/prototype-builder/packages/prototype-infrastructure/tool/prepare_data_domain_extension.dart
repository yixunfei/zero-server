import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_domain/prototype_domain.dart';

import 'acceptance_managed_project.dart';
import 'data_domain_acceptance_config.dart';
import 'data_domain_extension_fixtures.dart';
import 'network_acceptance_config.dart';

/// Adds two ordinary, unowned Java files to an already generated data project.
/// It never builds, starts a provider, reads credentials or replaces user files.
Future<void> main(List<String> args) async {
  try {
    if (args.length != 1) throw const FormatException('generated-directory');
    final report = await prepareDataDomainExtension(args.single);
    stdout.writeln('DATA_USER_EXTENSION_PREPARED ${report['directory']}');
  } on Object catch (failure) {
    stderr.writeln('DATA_USER_EXTENSION_PREPARE_FAILED ${failure.runtimeType}');
    exitCode = 1;
  }
}

Future<Map<String, Object?>> prepareDataDomainExtension(
    String directory) async {
  final root = absoluteNetworkPath(directory);
  _require(path.equals(root, await Directory(root).resolveSymbolicLinks()),
      'project alias refused');
  _require(
      await FileSystemEntity.type(path.join(root, '.git'),
              followLinks: false) ==
          FileSystemEntityType.notFound,
      'source checkout refused');
  final (ownership, managed) = await verifyAcceptanceOwnership(root);
  final blueprint = const BlueprintCodec().decode(await readNetworkText(
      (await acceptanceInsideFile(root, 'blueprint.json')).path,
      4 * 1024 * 1024));
  _require(
      blueprint.project.id == ownership.projectId, 'project identity mismatch');
  final profile =
      DataDomainAcceptanceProfile.resolve(ownership.profileId, blueprint);
  final files = dataDomainExtensionFiles(profile);
  final receipt = path.join(root, 'data-domain-user.json');
  final targets = [...files.keys.map((name) => path.join(root, name)), receipt];
  // Validate every collision before the first write. Partial IO failures are
  // preserved for review; rerunning cannot overwrite an earlier user file.
  for (final target in targets) {
    _require(path.isWithin(root, target) && !managed.contains(target),
        'user target is managed');
    _require(
        path.equals(path.dirname(target),
                await networkProspectivePath(path.dirname(target))) &&
            await FileSystemEntity.type(target, followLinks: false) ==
                FileSystemEntityType.notFound,
        'user file exists or parent redirected');
  }
  final hashes = <String, String>{};
  for (final entry in files.entries) {
    final file = File(path.join(root, entry.key));
    await file.parent.create(recursive: true);
    await file.create(exclusive: true);
    await file.writeAsString(entry.value, flush: true);
    hashes[entry.key] = sha256.convert(utf8.encode(entry.value)).toString();
  }
  await verifyAcceptanceOwnership(root);
  final result = <String, Object?>{
    'schema': 'zero.prototype.data-domain-user-extension',
    'schemaVersion': '1.0.0',
    'directory': root,
    'profile': profile.id,
    'provider': profile.provider,
    'http': profile.http,
    'userMainClass': dataDocumentUserMain,
    'files': hashes,
    'ownership': 'user files; excluded from generator ownership',
    'build': 'not-executed',
    'runtime': 'not-executed',
    'regeneration': 'not-executed',
    'productionReady': false
  };
  final file = File(receipt);
  await file.create(exclusive: true);
  await file.writeAsString(const JsonEncoder.withIndent('  ').convert(result),
      flush: true);
  return result;
}

void _require(bool condition, String message) {
  if (!condition) throw NetworkAcceptanceFailure(message);
}
