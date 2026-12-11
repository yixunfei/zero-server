import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

import 'network_acceptance_config.dart';
import 'network_probe_acceptance_config.dart';
import 'network_probe_acceptance_fixtures.dart';
import 'network_probe_acceptance_project.dart';

Future<void> main(List<String> args) async {
  try {
    if (args.length != 1) throw const FormatException('generated-directory');
    await prepareNetworkProbeAcceptance(args.single);
    stdout.writeln('NETWORK_PROBE_ACCEPTANCE_PREPARED');
  } on Object catch (failure) {
    stderr.writeln('NETWORK_PROBE_PREPARE_FAILED ${failure.runtimeType}');
    exitCode = 1;
  }
}

/// Only adds an ordinary unowned assertion client and receipt. Never builds or
/// initializes security; a collision refuses before the first write.
Future<void> prepareNetworkProbeAcceptance(String directory) async {
  final project = await NetworkProbeAcceptanceProject.inspect(directory,
      requireBuild: false);
  final relative =
      'src/main/java/${probeFixtureClass.replaceAll('.', '/')}.java';
  final file = File(path.join(project.root, relative));
  final receipt = File(path.join(project.root, 'probe-acceptance-user.json'));
  for (final target in [file, receipt]) {
    requireProbe(
        path.equals(path.dirname(target.path),
                await networkProspectivePath(path.dirname(target.path))) &&
            await FileSystemEntity.type(target.path, followLinks: false) ==
                FileSystemEntityType.notFound,
        'user fixture exists or parent redirected');
  }
  await file.parent.create(recursive: true);
  await file.create(exclusive: true);
  await file.writeAsString(probeBoundarySource, flush: true);
  await receipt.create(exclusive: true);
  await receipt.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'profile': project.evidence['profile'],
        'transports': project.transports,
        'sourceSnapshotSha256': project.evidence['sourceSnapshotSha256'],
        'files': {
          relative: sha256.convert(utf8.encode(probeBoundarySource)).toString()
        },
        'ownership':
            'ordinary user assertion client; generator does not own it',
        'build': 'not-executed',
        'runtime': 'not-executed',
        'productionReady': false
      }),
      flush: true);
}
