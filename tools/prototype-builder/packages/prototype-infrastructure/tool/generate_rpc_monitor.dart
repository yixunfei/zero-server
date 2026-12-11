import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 显式生成认证查询与 JVM 监控组合。
Future<void> main(List<String> args) async {
  try {
    if (args.length != 3)
      throw const ProjectGenerationException(
          '需要 repository output monitor-schema.json');
    final file = await File(args[2]).open();
    late final List<int> bytes;
    try {
      bytes = await file.read(16385);
    } finally {
      await file.close();
    }
    if (bytes.length > 16384)
      throw const ProjectGenerationException('schema 超出预算');
    final schema = MonitorSchema.parse(utf8.decode(bytes));
    final blueprint = const RpcMonitorRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'rpc-monitor', name: '认证查询与监控')),
        schema);
    await RepositoryGenerationService().generate(
        repositoryRoot: args[0],
        outputDirectory: args[1],
        blueprint: blueprint,
        catalog: builtInCatalog());
    stdout.writeln('GENERATED $rpcMonitorProfileId');
  } on ProjectGenerationException catch (e) {
    stderr.writeln('RPC_MONITOR_REJECTED ${e.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('RPC_MONITOR_INPUT_IO_FAILED');
    exitCode = 1;
  } on FormatException {
    stderr.writeln('RPC_MONITOR_INVALID_UTF8');
    exitCode = 1;
  }
}
