import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 先审阅现有蓝图的有效值变化，再用确认 ID 写入新的蓝图文件。
Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--help') {
    stdout.writeln('dart run tool/apply_generation_defaults.dart '
        '<blueprint.json> <default-overrides.json> [--apply <confirmationId> <new-blueprint.json>]');
    return;
  }
  try {
    final writing = args.length == 5 && args[2] == '--apply';
    if (!writing && args.length != 2)
      throw const FormatException('请提供输入蓝图和默认方案文件。');
    const reader = BlueprintFileReader();
    const codec = BlueprintCodec();
    final base = codec.decode(await reader.read(args[0]));
    final values = jsonDecode(await reader.read(args[1]));
    if (values is! Map<String, dynamic> ||
        values.values.any((value) => value == null)) {
      throw const FormatException('默认方案文件需要参数路径到显式值的 JSON 对象。');
    }
    final scheme =
        GenerationDefaultScheme.fromOverrides(values.cast<String, Object>());
    final preview = const GenerationDefaultEditing().preview(base, scheme);
    final id = sha256
        .convert(utf8.encode(codec.encode(scheme.install(base))))
        .toString();
    if (writing) {
      if (args[3] != id) throw const FormatException('蓝图或默认方案已改变，请重新预览。');
      await const BlueprintFileWriter()
          .write(args[4], codec.encode(preview.apply(base)));
    }
    stdout.writeln(jsonEncode({
      'status': writing ? 'applied' : 'review',
      'confirmationId': id,
      'changedPaths': preview.changedPaths.toList(),
      'affected': preview.affected.map(_impact).toList(),
      'preserved': preview.preserved.map(_impact).toList(),
      'blockers': preview.blockers.map((blocker) => blocker.toJson()).toList(),
    }));
  } on FormatException catch (failure) {
    stderr
        .writeln(jsonEncode({'status': 'refused', 'message': failure.message}));
    exitCode = 1;
  } on IOException {
    stderr.writeln(
        jsonEncode({'status': 'refused', 'message': '请检查输入路径及新蓝图文件是否可写。'}));
    exitCode = 1;
  }
}

Map<String, Object?> _impact(GenerationDefaultImpact impact) => {
      'path': impact.parameter.path,
      'target': impact.targetId,
      'process': impact.processId,
      'previous': impact.before.toJson(),
      'next': impact.after.toJson(),
      'overrideAllowed': impact.before.allowsOverride,
    };
