import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

const _usage = 'dart run tool/preview_architecture_description.dart '
    '<blueprint.json> <description.txt> '
    '[--suggestions <provider-response.json>] '
    '[--apply <confirmation-id> <new-blueprint.json>]';

Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--help') {
    stdout.writeln(_usage);
    return;
  }
  try {
    final assisted = args.length >= 4 && args[2] == '--suggestions';
    final end = assisted ? 4 : 2;
    final applying = args.length == end + 3 && args[end] == '--apply';
    if (args.length != end && !applying) throw const FormatException(_usage);
    const files = BlueprintFileReader();
    const codec = BlueprintCodec();
    final base = codec.decode(await files.read(args[0]));
    final text = await files.read(args[1]);
    final response = assisted ? await files.read(args[3]) : null;
    const planning = StructuredArchitectureDescription();
    final preview = response == null
        ? planning.preview(base, text)
        : planning.previewSuggested(base, text, response);
    final confirmation = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              if (response == null)
                'structured-architecture-description-v1'
              else
                architectureDescriptionProviderSchema,
              codec.encode(base),
              text,
              if (response != null) response,
            ]),
          ),
        )
        .toString();
    if (applying) {
      if (args[end + 1] != confirmation) {
        throw const FormatException('设计、原文或辅助响应已变化，请重新预览。');
      }
      final candidate = codec.encode(preview.accept(base));
      await const BlueprintFileWriter().write(args[end + 2], candidate);
    }
    stdout.writeln(
      jsonEncode({
        'status': applying ? 'applied' : 'proposal',
        'confirmationId': confirmation,
        'sourceSha256': sha256.convert(utf8.encode(text)).toString(),
        if (assisted) 'sourceKind': 'providerSuggestion',
        'canAccept': preview.canAccept,
        'changes': [
          for (final change in preview.changes)
            {
              'line': change.line,
              'kind': change.kind,
              'objectId': change.objectId,
              if (change.suggestion case final statement?)
                'suggestion': statement,
            },
        ],
        'assumptions': [
          for (final assumption in preview.assumptions)
            {'line': assumption.line, 'explanation': assumption.explanation},
        ],
        'questions': [
          for (final question in preview.questions)
            {'line': question.line, 'explanation': question.explanation},
        ],
        'diagnostics': [
          for (final issue in preview.diagnostics) issue.toJson(),
        ],
      }),
    );
  } on BlueprintSchemaException catch (failure) {
    _refuse(failure.message);
  } on FormatException catch (failure) {
    _refuse(failure.message);
  } on Object {
    _refuse('请核对描述和蓝图输入。应用需要本次确认标识与新的目标路径。');
  }
}

void _refuse(String message) {
  stderr.writeln(jsonEncode({'status': 'refused', 'message': message}));
  exitCode = 1;
}
