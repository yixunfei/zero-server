import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 有界读取本机运维 schema；凭据只在生成工程运行时读取。
Future<void> main(List<String> args) async {
  try {
    if (args.length != 3)
      throw const ProjectGenerationException(
          '需要 repository output schema.json');
    final input = await File(args[2]).open();
    late final List<int> bytes;
    try {
      bytes = await input.read(16385);
    } finally {
      await input.close();
    }
    if (bytes.length > 16384)
      throw const ProjectGenerationException('本机运维 schema 超过16 KiB');
    final schema = LocalOperationsSchema.parse(utf8.decode(bytes));
    final blueprint = const LocalOperationsRequirementUseCase().apply(
      const BlueprintDocument(
          project: ProjectSpec(id: 'ops-local', name: '本机运维组合')),
      schema,
    );
    await RepositoryGenerationService().generate(
        repositoryRoot: args[0],
        outputDirectory: args[1],
        blueprint: blueprint,
        catalog: builtInCatalog());
    stdout.writeln('GENERATED $localOperationsProfileId');
  } on ProjectGenerationException catch (error) {
    stderr.writeln('OPS_GENERATION_REJECTED ${error.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('OPS_GENERATION_INPUT_IO_FAILED');
    exitCode = 1;
  } on FormatException {
    stderr.writeln('OPS_GENERATION_INVALID_UTF8');
    exitCode = 1;
  }
}
