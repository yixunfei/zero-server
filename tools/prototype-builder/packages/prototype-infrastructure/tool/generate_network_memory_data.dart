import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 显式生成业务入口与固定单域有界内存文档组合。
Future<void> main(List<String> args) async {
  try {
    if (args.length != 3) {
      throw const ProjectGenerationException(
          '需要 repository output tcp,websocket');
    }
    final blueprint = const NetworkMemoryDataRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'network-memory-data', name: '业务接入与内存文档')),
        args[2].split(','));
    await RepositoryGenerationService().generate(
        repositoryRoot: args[0],
        outputDirectory: args[1],
        blueprint: blueprint,
        catalog: builtInCatalog());
    stdout.writeln('GENERATED $networkMemoryDataProfileId');
  } on ProjectGenerationException catch (e) {
    stderr.writeln('NETWORK_MEMORY_DATA_REJECTED ${e.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('NETWORK_MEMORY_DATA_IO_FAILED');
    exitCode = 1;
  }
}
