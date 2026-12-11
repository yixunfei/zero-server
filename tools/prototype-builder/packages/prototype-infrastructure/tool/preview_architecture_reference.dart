import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

const _usage = 'dart run tool/preview_architecture_reference.dart '
    '--inspect <reference.excalidraw> | '
    '<blueprint.json> <reference.excalidraw> <mapping.json> '
    '[--apply <confirmation-id> <new-blueprint.json>]';

Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--help') {
    stdout.writeln(_usage);
    return;
  }
  try {
    const files = BlueprintFileReader();
    if (args.length == 2 && args[0] == '--inspect') {
      final source = await ArchitectureReferenceSource.read(args[1]);
      stdout.writeln(
        jsonEncode({
          'status': 'reference',
          'sourceSha256': source.sha256Digest,
          ...source.reference.toJson(),
        }),
      );
      return;
    }
    final applying = args.length == 6 && args[3] == '--apply';
    if (args.length != 3 && !applying) throw const FormatException(_usage);
    const codec = BlueprintCodec();
    final base = codec.decode(await files.read(args[0]));
    final source = await ArchitectureReferenceSource.read(args[1]);
    final mapping = await files.read(args[2]);
    final proposal = const ArchitectureReferencePlanning().preview(
      base,
      source.reference,
      ReferenceMappingSelection.parse(mapping),
      sourceSha256: source.sha256Digest,
    );
    final confirmation = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              'architecture-reference-v1',
              codec.encode(base),
              source.sha256Digest,
              mapping,
            ]),
          ),
        )
        .toString();
    if (applying) {
      if (args[4] != confirmation) {
        throw const FormatException('蓝图、参考图或映射已变化，请重新预览。');
      }
      final text = codec.encode(proposal.accept(base));
      await const BlueprintFileWriter().write(args[5], text);
    }
    stdout.writeln(
      jsonEncode({
        'status': applying ? 'applied' : 'proposal',
        'confirmationId': confirmation,
        'mapping': proposal.provenance.toJson(),
        'addedObjects': proposal.addedObjects,
        if (proposal.addedRoleContainers.isNotEmpty)
          'addedRoleContainers': proposal.addedRoleContainers,
        if (proposal.addedLegendElements.isNotEmpty)
          'addedLegendElements': proposal.addedLegendElements,
        if (proposal.addedExternalArrows.isNotEmpty)
          'addedExternalArrows': {
            for (final entry in proposal.addedExternalArrows.entries)
              entry.key: entry.value.toJson(),
          },
        'links': {
          for (final entry in proposal.links.entries)
            entry.key: entry.value.object.toJson(),
        },
        if (proposal.reusedArrows.isNotEmpty)
          'reusedArrows': proposal.reusedArrows.toList(),
        if (proposal.routeLinks.isNotEmpty)
          'routeLinks': {
            for (final entry in proposal.routeLinks.entries)
              entry.key: entry.value.object.toJson(),
          },
        'remainingObjects': proposal.remainingObjects,
        'remainingArrows': proposal.remainingArrows,
        'diagnostics':
            proposal.diagnostics.map((issue) => issue.toJson()).toList(),
      }),
    );
  } on BlueprintSchemaException catch (failure) {
    _refuse(failure.message);
  } on FormatException catch (failure) {
    _refuse(failure.message);
  } on Object {
    _refuse('请核对参考图、映射和蓝图。应用需要本次确认标识与新目标路径。');
  }
}

void _refuse(String message) {
  stderr.writeln(jsonEncode({'status': 'refused', 'message': message}));
  exitCode = 1;
}
