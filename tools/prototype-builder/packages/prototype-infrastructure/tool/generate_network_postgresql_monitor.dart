import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 显式生成业务接入与 JVM 监控组合。
Future<void> main(List<String> args) async {
  try {
    if (args.length != 4)
      throw const ProjectGenerationException(
          '需要 repository output tcp,websocket monitor-schema.json');
    final file = await File(args[3]).open();
    late final List<int> bytes;
    try {
      bytes = await file.read(16385);
    } finally {
      await file.close();
    }
    if (bytes.length > 16384)
      throw const ProjectGenerationException('schema 超出预算');
    final schema = MonitorSchema.parse(utf8.decode(bytes));
    final blueprint = const NetworkPostgresqlMonitorRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(
                id: 'network-postgresql-monitor', name: '持久文档业务与监控')),
        args[2].split(','),
        schema);
    await RepositoryGenerationService().generate(
        repositoryRoot: args[0],
        outputDirectory: args[1],
        blueprint: blueprint,
        catalog: builtInCatalog());
    stdout.writeln('GENERATED $networkPostgresqlMonitorProfileId');
  } on ProjectGenerationException catch (e) {
    stderr.writeln('NETWORK_POSTGRESQL_MONITOR_REJECTED ${e.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('NETWORK_POSTGRESQL_MONITOR_INPUT_IO_FAILED');
    exitCode = 1;
  } on FormatException {
    stderr.writeln('NETWORK_POSTGRESQL_MONITOR_INVALID_UTF8');
    exitCode = 1;
  }
}
