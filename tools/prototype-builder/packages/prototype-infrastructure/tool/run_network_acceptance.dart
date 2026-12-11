import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'network_acceptance_config.dart';
import 'network_acceptance_runner.dart';

/// 只读取已构建工程，不接收任意命令或自动管理外部服务。
Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('settings.json new-evidence-directory');
    exitCode = 2;
    return;
  }
  late NetworkAcceptanceSettings settings;
  late Directory evidence;
  try {
    final original =
        await NetworkAcceptanceSettings.load(path.absolute(args[0]));
    final root = await networkProspectivePath(original.generatedDirectory);
    final output = await networkProspectivePath(args[1]);
    if (networkPathsOverlap(root, output) ||
        await FileSystemEntity.type(output, followLinks: false) !=
            FileSystemEntityType.notFound) {
      throw const NetworkAcceptanceFailure(
          'evidence must be a new directory outside generated project');
    }
    // 凭据文件不能随受验工程或证据交付；只检查路径，不在入口读取内容。
    for (final reference in [
      original.environmentFile,
      original.mongoCommitFault?.adminEnvironmentFile
    ].whereType<String>()) {
      final file = await File(reference).resolveSymbolicLinks();
      if (path.isWithin(root, file) || path.isWithin(output, file)) {
        throw const NetworkAcceptanceFailure(
            'environment file must remain outside project and evidence');
      }
    }
    settings = NetworkAcceptanceSettings(root,
        environmentFile: original.environmentFile,
        userMainClass: original.userMainClass,
        userCheck: original.userCheck,
        fault: original.fault,
        mongoCommitFault: original.mongoCommitFault,
        timeout: original.timeout);
    evidence = await Directory(output).create(recursive: true);
  } on Object catch (failure) {
    // 参数错误尚无安全证据位置；不写调用者目录，不回显输入/秘密。
    stderr.writeln('NETWORK_ACCEPTANCE_INPUT_REJECTED ${failure.runtimeType}');
    exitCode = 2;
    return;
  }
  final runner = NetworkAcceptanceRunner(settings, evidence);
  final interrupts = ProcessSignal.sigint.watch().listen((_) {
    unawaited(runner.cancel());
  });
  try {
    exitCode = await runner.execute();
  } finally {
    await interrupts.cancel();
  }
}
