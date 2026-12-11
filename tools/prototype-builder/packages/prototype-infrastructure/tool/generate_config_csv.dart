import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// schema 文件由操作者提供；有界读取，坏 UTF-8、未知规则在写入前失败。
Future<void> main(List<String> args) async {
  if (args.length != 3) throw ArgumentError('repository output schema.json');
  final input = await File(args[2]).open();
  late List<int> bytes;
  try {
    bytes = await input.read(262145);
  } finally {
    await input.close();
  }
  if (bytes.length > 262144)
    throw const ProjectGenerationException('schema 超过 256 KiB');
  final schema = ConfigCsvSchema.parse(utf8.decode(bytes));
  final b = const ConfigCsvRequirementUseCase().apply(
      const BlueprintDocument(
          project: ProjectSpec(id: 'config-csv', name: 'CSV 游戏配置')),
      schema);
  await RepositoryGenerationService().generate(
      repositoryRoot: args[0],
      outputDirectory: args[1],
      blueprint: b,
      catalog: builtInCatalog());
  stdout.writeln('GENERATED $configCsvProfileId');
}
