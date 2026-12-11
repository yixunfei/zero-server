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
      throw const ProjectGenerationException('GM schema 超过16 KiB');
    final schema = GmMaintenanceSchema.parse(utf8.decode(bytes));
    final b = const GmMaintenanceRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'gm-maintenance-local', name: '本机维护开关')),
        schema);
    await RepositoryGenerationService().generate(
        repositoryRoot: args[0],
        outputDirectory: args[1],
        blueprint: b,
        catalog: builtInCatalog());
    stdout.writeln('GENERATED $gmMaintenanceProfileId');
  } on ProjectGenerationException catch (e) {
    stderr.writeln('GM_GENERATION_REJECTED ${e.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('GM_GENERATION_INPUT_IO_FAILED');
    exitCode = 1;
  } on FormatException {
    stderr.writeln('GM_GENERATION_INVALID_UTF8');
    exitCode = 1;
  }
}
