import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 有界读取 schema，不读取运行时 Bearer 环境；失败不回显原始输入或路径。
Future<void> main(List<String> args) async {
  try {
    if (args.length != 3)
      throw const ProjectGenerationException(
          '需要 repository output schema.json');
    final input = await File(args[2]).open();
    late List<int> bytes;
    try {
      bytes = await input.read(16385);
    } finally {
      await input.close();
    }
    if (bytes.length > 16384)
      throw const ProjectGenerationException('监控 schema 超过16 KiB');
    final schema = MonitorSchema.parse(utf8.decode(bytes));
    final b = const MonitorRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'monitor-jvm-local', name: 'JVM 本机监控')),
        schema);
    await RepositoryGenerationService().generate(
        repositoryRoot: args[0],
        outputDirectory: args[1],
        blueprint: b,
        catalog: builtInCatalog());
    stdout.writeln('GENERATED $monitorProfileId');
  } on ProjectGenerationException catch (e) {
    stderr.writeln('MONITOR_GENERATION_REJECTED ${e.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('MONITOR_GENERATION_INPUT_IO_FAILED');
    exitCode = 1;
  } on FormatException {
    stderr.writeln('MONITOR_GENERATION_INVALID_UTF8');
    exitCode = 1;
  }
}
