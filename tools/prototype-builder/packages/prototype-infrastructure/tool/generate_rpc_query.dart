import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 只生成受审查查询 profile，不读取本机安全材料。
Future<void> main(List<String> args) async {
  if (args.length != 2) throw ArgumentError('repository output');
  final blueprint = const RpcQueryRequirementUseCase().apply(
      const BlueprintDocument(
          project: ProjectSpec(id: 'rpc-query', name: 'Kafka RPC query')));
  await RepositoryGenerationService().generate(
      repositoryRoot: args[0],
      outputDirectory: args[1],
      blueprint: blueprint,
      catalog: builtInCatalog());
  stdout.writeln('GENERATED rpc.kafka-query-v1');
}
