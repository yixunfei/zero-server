import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'network_acceptance_config.dart';
import 'rpc_acceptance_config.dart';
import 'rpc_acceptance_runner.dart';

/// 参数：显式settings.json与新证据目录。配置错误也保留失败报告。
Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('settings.json new-evidence-directory');
    exitCode = 2;
    return;
  }
  final String output;
  try {
    output = await networkProspectivePath(args[1]);
    if (await FileSystemEntity.type(output, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw const FormatException('new evidence required');
    }
    var ancestor = Directory(output).parent;
    while (true) {
      if (await FileSystemEntity.type(
              path.join(ancestor.path, '.prototype-builder', 'ownership.json'),
              followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw const FormatException(
            'evidence inside generated project refused');
      }
      final parent = ancestor.parent;
      if (path.equals(parent.path, ancestor.path)) break;
      ancestor = parent;
    }
    RpcAcceptanceConfig? config;
    try {
      config = await RpcAcceptanceConfig.load(path.absolute(args[0]));
    } on Object {/* 无效设置由runner写安全失败报告，仍不允许污染已有工程。 */}
    if (config != null) {
      for (final root in [config.providerDirectory, config.callerDirectory]) {
        if (networkPathsOverlap(await networkProspectivePath(root), output)) {
          throw const FormatException(
              'evidence must remain outside both projects');
        }
      }
    }
  } on Object {
    stderr.writeln('RPC_ACCEPTANCE_EVIDENCE_REJECTED');
    exitCode = 2;
    return;
  }
  final evidence = await Directory(output).create(recursive: true);
  final runner = RpcAcceptanceRunner(path.absolute(args[0]), evidence);
  final interrupts = ProcessSignal.sigint.watch().listen((_) {
    unawaited(runner.cancel());
  });
  try {
    exitCode = await runner.execute();
  } finally {
    await interrupts.cancel();
  }
}
