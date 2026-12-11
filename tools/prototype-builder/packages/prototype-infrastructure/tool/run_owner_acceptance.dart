import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'network_acceptance_config.dart';
import 'owner_acceptance_config.dart';
import 'owner_acceptance_runner.dart';

/// 显式设置与新证据目录；不覆盖报告，不在生成工程中写验收输出。
Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('settings.json new-evidence-directory');
    exitCode = 2;
    return;
  }
  final String output;
  try {
    output = await networkProspectivePath(path.absolute(args[1]));
    if (await FileSystemEntity.type(output, followLinks: false) !=
        FileSystemEntityType.notFound)
      throw const FormatException('new evidence required');
    var ancestor = Directory(output).parent;
    while (true) {
      if (await FileSystemEntity.type(
              path.join(ancestor.path, '.prototype-builder/ownership.json'),
              followLinks: false) !=
          FileSystemEntityType.notFound)
        throw const FormatException(
            'evidence inside generated project refused');
      final parent = ancestor.parent;
      if (path.equals(parent.path, ancestor.path)) break;
      ancestor = parent;
    }
    OwnerAcceptanceConfig? config;
    try {
      config = await OwnerAcceptanceConfig.load(path.absolute(args[0]));
    } on Object {/* safe report is written by runner */}
    if (config != null &&
        [config.providerDirectory, config.callerDirectory]
            .any((root) => networkPathsOverlap(root, output)))
      throw const FormatException('overlapping evidence refused');
  } on Object {
    stderr.writeln('OWNER_ACCEPTANCE_EVIDENCE_REJECTED');
    exitCode = 2;
    return;
  }
  final evidence = await Directory(output).create(recursive: true);
  final runner = OwnerAcceptanceRunner(path.absolute(args[0]), evidence);
  final interrupt = ProcessSignal.sigint.watch().listen((_) => runner.cancel());
  try {
    exitCode = await runner.execute();
  } finally {
    await interrupt.cancel();
  }
}
