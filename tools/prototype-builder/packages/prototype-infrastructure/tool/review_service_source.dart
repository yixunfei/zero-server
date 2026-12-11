import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 与桌面共用只读候选准备；先展示确认标识，再显式应用至一个新蓝图文件。
Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--help') {
    stdout.writeln('dart run tool/review_service_source.dart '
        '<repository-root> <edited-blueprint.json> '
        '[--apply <confirmationId> <new-reviewed-blueprint.json>]');
    return;
  }
  try {
    if (args.length != 2 && !(args.length == 5 && args[2] == '--apply')) {
      throw const FormatException('usage');
    }
    final blueprint = const BlueprintCodec()
        .decode(await const BlueprintFileReader().read(args[1]));
    final review = await RepositoryGenerationService().reviewServiceSource(
        repositoryRoot: args[0],
        blueprint: blueprint,
        catalog: builtInCatalog());
    if (args.length == 5) {
      if (args[3] != review.confirmationId)
        throw const FormatException('review changed');
      final contents = const BlueprintCodec().encode(review.apply(blueprint));
      await const BlueprintFileWriter().write(args[4], contents);
    }
    stdout.writeln(jsonEncode({
      'status': args.length == 5 ? 'applied' : 'review',
      ...review.toJson()
    }));
  } on ProjectGenerationException catch (failure) {
    stderr.writeln(jsonEncode({
      'status': 'refused',
      'message': failure.safeSummary ?? failure.message,
    }));
    exitCode = 1;
  } on BlueprintFileSizeException catch (failure) {
    stderr.writeln(jsonEncode({
      'status': 'refused',
      'message': failure.message,
    }));
    exitCode = 1;
  } on Object {
    stderr.writeln(jsonEncode({
      'status': 'refused',
      'message': '请核对两个输入路径、设计与来源声明；应用需本次审查标识和不存在的新蓝图路径。原蓝图和工程不改写。'
    }));
    exitCode = 1;
  }
}
