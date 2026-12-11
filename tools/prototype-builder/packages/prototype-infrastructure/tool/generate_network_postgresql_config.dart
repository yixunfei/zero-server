import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 显式生成业务接入与 CSV 启动配置组合。
Future<void> main(List<String> args) async {
  try {
    if (args.length != 4)
      throw const ProjectGenerationException(
          '需要 repository output tcp,websocket config-schema.json');
    final file = await File(args[3]).open();
    late final List<int> bytes;
    try {
      bytes = await file.read(262145);
    } finally {
      await file.close();
    }
    if (bytes.length > 262144)
      throw const ProjectGenerationException('schema 超出预算');
    final schema = ConfigCsvSchema.parse(utf8.decode(bytes));
    final blueprint = const NetworkPostgresqlConfigRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(
                id: 'network-postgresql-config', name: '持久数据业务与配置')),
        args[2].split(','),
        schema);
    await RepositoryGenerationService().generate(
        repositoryRoot: args[0],
        outputDirectory: args[1],
        blueprint: blueprint,
        catalog: builtInCatalog());
    stdout.writeln('GENERATED $networkPostgresqlConfigProfileId');
  } on ProjectGenerationException catch (e) {
    stderr.writeln('NETWORK_POSTGRESQL_CONFIG_REJECTED ${e.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('NETWORK_POSTGRESQL_CONFIG_INPUT_IO_FAILED');
    exitCode = 1;
  } on FormatException {
    stderr.writeln('NETWORK_POSTGRESQL_CONFIG_INVALID_UTF8');
    exitCode = 1;
  }
}
