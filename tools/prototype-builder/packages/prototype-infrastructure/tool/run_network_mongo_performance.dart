import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'network_acceptance_config.dart';
import 'network_mongo_performance_config.dart';
import 'network_mongo_performance_runner.dart';

/// 仅读取预先构建工程；不接收任意命令、真实URI或自动服务生命周期操作。
Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('settings.json new-evidence-directory');
    exitCode = 2;
    return;
  }
  late NetworkMongoPerformanceSettings settings;
  late Directory evidence;
  try {
    final original =
        await NetworkMongoPerformanceSettings.load(path.absolute(args[0]));
    final root = await networkProspectivePath(original.generatedDirectory);
    final output = await networkProspectivePath(args[1]);
    if (networkPathsOverlap(root, output) ||
        await FileSystemEntity.type(output, followLinks: false) !=
            FileSystemEntityType.notFound) {
      throw const NetworkAcceptanceFailure(
          'new evidence outside generated project required');
    }
    final file = await File(original.environmentFile).resolveSymbolicLinks();
    if (networkPathsOverlap(root, file) || networkPathsOverlap(output, file)) {
      throw const NetworkAcceptanceFailure(
          'provider file must remain outside project and evidence');
    }
    settings = NetworkMongoPerformanceSettings(root, file,
        concurrencies: original.concurrencies,
        warmupOperations: original.warmupOperations,
        measuredOperations: original.measuredOperations,
        timeout: original.timeout);
    evidence = await Directory(output).create(recursive: true);
  } on Object catch (failure) {
    stderr.writeln('MONGO_PERFORMANCE_INPUT_REJECTED ${failure.runtimeType}');
    exitCode = 2;
    return;
  }
  final runner = NetworkMongoPerformanceRunner(settings, evidence);
  final interrupt = ProcessSignal.sigint.watch().listen((_) {
    unawaited(runner.cancel());
  });
  try {
    exitCode = await runner.execute();
  } finally {
    await interrupt.cancel();
  }
  stdout.writeln(
      'MONGO_PERFORMANCE_${exitCode == 0 ? 'PASSED' : 'FAILED'} ${evidence.path}');
}
