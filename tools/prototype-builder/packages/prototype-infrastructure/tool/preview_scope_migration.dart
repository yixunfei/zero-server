import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

const _usage = 'dart run tool/preview_scope_migration.dart '
    '<blueprint.json> <migration-id> <checkpoint-evidence.json>';

Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--help') {
    stdout.writeln(_usage);
    return;
  }
  try {
    if (args.length != 3 || !ScopeMigrationSpec.isIdentifier(args[1])) {
      throw const FormatException(_usage);
    }
    const reader = BlueprintFileReader();
    final blueprint = const BlueprintCodec().decode(await reader.read(args[0]));
    final assembly = ServiceAssemblyPlan.resolve(blueprint);
    if (!assembly.valid) {
      throw ProjectGenerationException(
        assembly.diagnostics.firstWhere((issue) => issue.blocking).explanation,
      );
    }
    final selected = assembly.scopeMigrations
        .where((migration) => migration.spec.id == args[1])
        .firstOrNull;
    if (selected == null) {
      throw const FormatException('迁移意图不存在，请核对蓝图中的稳定标识。');
    }
    final evidence = ScopeMigrationEvidence.parse(await reader.read(args[2]));
    final preview = selected.preview(evidence);
    stdout.writeln(jsonEncode(preview.toJson()));
    if (!preview.readyForReview) exitCode = 2;
  } on ProjectGenerationException catch (failure) {
    _refuse(failure.safeSummary ?? failure.message);
  } on BlueprintSchemaException catch (failure) {
    _refuse(failure.message);
  } on FormatException catch (failure) {
    _refuse(failure.message);
  } on Object {
    _refuse('读取预览输入失败，请核对两个文件路径。');
  }
}

void _refuse(String message) {
  stderr.writeln(
    jsonEncode({
      'status': 'refused',
      'executionAllowed': false,
      'message': message,
    }),
  );
  exitCode = 1;
}
