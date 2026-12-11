import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 显式生成TCP/WS业务入口到认证Kafka只读查询，不读取本机安全材料。
Future<void> main(List<String> args) async {
  try {
    if (args.length != 3) {
      throw const ProjectGenerationException(
          '需要 repository output tcp,websocket');
    }
    final blueprint = const NetworkRpcQueryRequirementUseCase().apply(
        const BlueprintDocument(
            project:
                ProjectSpec(id: 'network-rpc-query', name: '业务网络与认证RPC查询')),
        args[2].split(','));
    await RepositoryGenerationService().generate(
        repositoryRoot: args[0],
        outputDirectory: args[1],
        blueprint: blueprint,
        catalog: builtInCatalog());
    stdout.writeln('GENERATED $networkRpcQueryProfileId');
  } on ProjectGenerationException catch (e) {
    stderr.writeln('NETWORK_RPC_QUERY_REJECTED ${e.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('NETWORK_RPC_QUERY_IO_FAILED');
    exitCode = 1;
  }
}
