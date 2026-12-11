import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'network_acceptance_config.dart';
import 'network_rpc_acceptance_config.dart';
import 'network_rpc_acceptance_runner.dart';

/// 参数：严格settings.json与工程外的新证据目录；Ctrl+C走同一可报告取消路径。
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
      throw const NetworkAcceptanceFailure('new evidence directory required');
    }
    // 无效settings也不能把诊断写进一个已有生成工程；逐级检查不创建任何路径。
    var ancestor = Directory(output).parent;
    while (true) {
      final marker =
          path.join(ancestor.path, '.prototype-builder', 'ownership.json');
      if (await FileSystemEntity.type(marker, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw const NetworkAcceptanceFailure(
            'evidence cannot be nested in a generated project');
      }
      final parent = ancestor.parent;
      if (path.equals(parent.path, ancestor.path)) break;
      ancestor = parent;
    }
    NetworkRpcAcceptanceSettings? settings;
    try {
      settings =
          await NetworkRpcAcceptanceSettings.load(path.absolute(args[0]));
    } on Object {/* 无效配置仍交由runner生成安全失败报告。 */}
    if (settings != null) {
      for (final root in [
        settings.rpc.providerDirectory,
        settings.rpc.callerDirectory
      ]) {
        if (networkPathsOverlap(await networkProspectivePath(root), output)) {
          throw const NetworkAcceptanceFailure(
              'evidence must be outside both projects');
        }
      }
    }
  } on Object {
    stderr.writeln('NETWORK_RPC_ACCEPTANCE_EVIDENCE_REJECTED');
    exitCode = 2;
    return;
  }
  final evidence = await Directory(output).create(recursive: true);
  final runner = NetworkRpcAcceptanceRunner(path.absolute(args[0]), evidence);
  final signals = ProcessSignal.sigint.watch().listen((_) {
    unawaited(runner.cancel());
  });
  try {
    exitCode = await runner.execute();
  } finally {
    await signals.cancel();
  }
}
