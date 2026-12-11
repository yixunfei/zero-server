import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 两份有界 schema 共用 UI 的严格应用层准入。
Future<void> main(List<String> args) async {
  try {
    if (args.length != 4)
      throw const ProjectGenerationException(
          '需要 repository output config-schema.json local-operations-schema.json');
    final config = ConfigCsvSchema.parse(await _read(args[2], 262144));
    final operations = LocalOperationsSchema.parse(await _read(args[3], 16384));
    final blueprint = const ConfigOperationsRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'config-ops', name: '配置运维')),
        config,
        operations);
    await RepositoryGenerationService().generate(
        repositoryRoot: args[0],
        outputDirectory: args[1],
        blueprint: blueprint,
        catalog: builtInCatalog());
    stdout.writeln('GENERATED $configOperationsProfileId');
  } on ProjectGenerationException catch (e) {
    stderr.writeln('CONFIG_OPS_REJECTED ${e.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('CONFIG_OPS_INPUT_IO_FAILED');
    exitCode = 1;
  } on FormatException {
    stderr.writeln('CONFIG_OPS_INVALID_UTF8');
    exitCode = 1;
  }
}

Future<String> _read(String path, int limit) async {
  final file = await File(path).open();
  try {
    final bytes = await file.read(limit + 1);
    if (bytes.length > limit)
      throw const ProjectGenerationException('schema 超出预算');
    return utf8.decode(bytes);
  } finally {
    await file.close();
  }
}
