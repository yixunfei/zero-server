import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 显式Mongo文档业务工程；可重新导入已审查蓝图，不隐式更新来源绑定。
Future<void> main(List<String> args) async {
  try {
    if (args.length < 3 || args.length > 4) {
      throw const ProjectGenerationException(
          '需要 repository output tcp|websocket|tcp,websocket [blueprint.json]');
    }
    final transports =
        args[2] == 'both' ? ['tcp', 'websocket'] : args[2].split(',');
    if (transports.isEmpty ||
        transports.any((value) => value != 'tcp' && value != 'websocket') ||
        transports.toSet().length != transports.length) {
      throw const ProjectGenerationException('仅支持非空且不重复的TCP/WebSocket选择。');
    }
    final BlueprintDocument blueprint;
    if (args.length == 4) {
      final file = File(args[3]);
      if (await file.length() > 256 * 1024) {
        throw const ProjectGenerationException('蓝图超过256KiB预算。');
      }
      blueprint = const BlueprintCodec().decode(await file.readAsString());
      final plan = NetworkMongoDataPlan.resolve(blueprint);
      if (plan.blockers.isNotEmpty ||
          plan.transports.length != transports.length ||
          !plan.transports.toSet().containsAll(transports)) {
        throw const ProjectGenerationException('导入蓝图必须与所选Mongo业务传输精确匹配。');
      }
    } else {
      blueprint = const NetworkMongoDataRequirementUseCase().apply(
          const BlueprintDocument(
              project: ProjectSpec(
                  id: 'network-mongo-data', name: '业务接入与MongoDB文档')),
          transports);
    }
    await RepositoryGenerationService().generate(
        repositoryRoot: args[0],
        outputDirectory: args[1],
        blueprint: blueprint,
        catalog: builtInCatalog());
    stdout.writeln('GENERATED $networkMongoDataProfileId');
  } on ProjectGenerationException catch (e) {
    stderr.writeln('NETWORK_MONGO_DATA_REJECTED ${e.message}');
    exitCode = 1;
  } on FormatException {
    stderr.writeln('NETWORK_MONGO_DATA_BLUEPRINT_INVALID');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('NETWORK_MONGO_DATA_IO_FAILED');
    exitCode = 1;
  }
}
