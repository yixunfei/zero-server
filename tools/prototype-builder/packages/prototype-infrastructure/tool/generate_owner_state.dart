import 'dart:io';
import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 两种发现组合共用单一准入；可传已有 blueprint.json 验证安全再生成。
Future<void> main(List<String> args) async {
  if (args.length < 3 ||
      args.length > 4 ||
      !{'static', 'nacos'}.contains(args[2])) {
    throw ArgumentError('repository output static|nacos [blueprint.json]');
  }
  final blueprint = args.length == 4
      ? BlueprintDocument.fromJson(
          jsonDecode(await File(args[3]).readAsString())
              as Map<String, dynamic>)
      : const OwnerStateRequirementUseCase().apply(
          const BlueprintDocument(
              project: ProjectSpec(id: 'owned-state', name: '有主资源状态原型')),
          nacos: args[2] == 'nacos');
  if (OwnerStatePlan.resolve(blueprint).nacos != (args[2] == 'nacos')) {
    throw const ProjectGenerationException('发现选择与蓝图不一致。');
  }
  await RepositoryGenerationService().generate(
      repositoryRoot: args[0],
      outputDirectory: args[1],
      blueprint: blueprint,
      catalog: builtInCatalog());
  stdout.writeln('GENERATED ${OwnerStatePlan.resolve(blueprint).profileId}');
}
