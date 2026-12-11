import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'foundation_acceptance_runner.dart';

/// 只读验收已构建的CSV/monitor/无GM组合；构建不是本命令的隐式步骤。
Future<void> main(List<String> args) async {
  if (args.length < 2 || args.length > 3) {
    stderr.writeln(
        'generated-directory new-evidence-directory [timeout-seconds:1..300]');
    exitCode = 2;
    return;
  }
  final seconds = args.length == 3 ? int.tryParse(args[2]) : 40;
  if (seconds == null || seconds < 1 || seconds > 300) {
    stderr.writeln('timeout-seconds must be 1..300');
    exitCode = 2;
    return;
  }
  // 在创建证据前解析现有父路径，拒绝通过符号链接把证据写入受验工程。
  final root = await prospectivePath(args[0]);
  final output = await prospectivePath(args[1]);
  if (path.equals(root, output) ||
      path.isWithin(root, output) ||
      path.isWithin(output, root) ||
      await FileSystemEntity.type(output) != FileSystemEntityType.notFound) {
    stderr.writeln('证据须为工程外的新目录，不能覆盖既有证据或包含工程。');
    exitCode = 2;
    return;
  }
  final evidence = await Directory(output).create(recursive: true);
  final runner =
      FoundationAcceptanceRunner(root, evidence, Duration(seconds: seconds));
  final signals = ProcessSignal.sigint.watch().listen((_) {
    unawaited(runner.cancel());
  });
  try {
    exitCode = await runner.execute();
  } finally {
    await signals.cancel();
  }
}

/// 解析最近现有祖先；不创建或修改任何路径。
Future<String> prospectivePath(String value) async {
  var current = path.normalize(path.absolute(value));
  final missing = <String>[];
  while (
      await FileSystemEntity.type(current) == FileSystemEntityType.notFound) {
    missing.add(path.basename(current));
    final parent = path.dirname(current);
    if (parent == current) break;
    current = parent;
  }
  final resolved = await Directory(current).resolveSymbolicLinks();
  return path.joinAll([resolved, ...missing.reversed]);
}
