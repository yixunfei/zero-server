import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 显式生成异步网络RPC与CSV配置组合。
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
    final blueprint = const NetworkRpcConfigRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'network-rpc-config', name: '异步RPC与启动配置')),
        args[2].split(','),
        schema);
    await RepositoryGenerationService().generate(
        repositoryRoot: args[0],
        outputDirectory: args[1],
        blueprint: blueprint,
        catalog: builtInCatalog());
    stdout.writeln('GENERATED $networkRpcConfigProfileId');
  } on ProjectGenerationException catch (e) {
    stderr.writeln('NETWORK_RPC_CONFIG_REJECTED ${e.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('NETWORK_RPC_CONFIG_INPUT_IO_FAILED');
    exitCode = 1;
  } on FormatException {
    stderr.writeln('NETWORK_RPC_CONFIG_INVALID_UTF8');
    exitCode = 1;
  }
}
