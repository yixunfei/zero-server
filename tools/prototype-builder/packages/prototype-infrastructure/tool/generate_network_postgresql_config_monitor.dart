import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 显式生成业务接入与 CSV 启动配置组合。
Future<void> main(List<String> args) async {
  try {
    if (args.length != 5)
      throw const ProjectGenerationException(
          '需要 repository output tcp,websocket config-schema.json monitor-schema.json');
    Future<String> readSchema(String path, int budget) async {
      final file = await File(path).open();
      try {
        final bytes = await file.read(budget + 1);
        if (bytes.length > budget)
          throw const ProjectGenerationException('schema 超出预算');
        return utf8.decode(bytes);
      } finally {
        await file.close();
      }
    }

    final schema = ConfigCsvSchema.parse(await readSchema(args[3], 262144));
    final monitor = MonitorSchema.parse(await readSchema(args[4], 16384));
    final blueprint = const NetworkPostgresqlConfigMonitorRequirementUseCase()
        .apply(
            const BlueprintDocument(
                project: ProjectSpec(
                    id: 'network-postgresql-config-monitor',
                    name: '持久数据业务与配置')),
            args[2].split(','),
            schema,
            monitor);
    await RepositoryGenerationService().generate(
        repositoryRoot: args[0],
        outputDirectory: args[1],
        blueprint: blueprint,
        catalog: builtInCatalog());
    stdout.writeln('GENERATED $networkPostgresqlConfigMonitorProfileId');
  } on ProjectGenerationException catch (e) {
    stderr.writeln('NETWORK_POSTGRESQL_CONFIG_MONITOR_REJECTED ${e.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('NETWORK_POSTGRESQL_CONFIG_MONITOR_INPUT_IO_FAILED');
    exitCode = 1;
  } on FormatException {
    stderr.writeln('NETWORK_POSTGRESQL_CONFIG_MONITOR_INVALID_UTF8');
    exitCode = 1;
  }
}
