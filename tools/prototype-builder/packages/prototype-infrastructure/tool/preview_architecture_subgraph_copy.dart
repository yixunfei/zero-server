import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

const _usage = 'dart run tool/preview_architecture_subgraph_copy.dart '
    '<blueprint.json> <role-ids.json> '
    '[--into <destination-blueprint.json>] '
    '[--apply <confirmation-id> <new-blueprint.json>]';

Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--help') {
    stdout.writeln(_usage);
    return;
  }
  try {
    final transferring = args.length >= 4 && args[2] == '--into';
    final optionEnd = transferring ? 4 : 2;
    final applying =
        args.length == optionEnd + 3 && args[optionEnd] == '--apply';
    if (args.length != optionEnd && !applying) {
      throw const FormatException(_usage);
    }
    const files = BlueprintFileReader();
    const codec = BlueprintCodec();
    final input = await files.read(args[0], preserveUtf8Bom: true);
    BlueprintDocument decode(String text) =>
        codec.decode(text.startsWith('\uFEFF') ? text.substring(1) : text);
    final base = decode(input);
    final destinationInput =
        transferring ? await files.read(args[3], preserveUtf8Bom: true) : null;
    final destination =
        destinationInput == null ? null : decode(destinationInput);
    final selected = _readSelection(await files.read(args[1]));
    final inputDigest = _digest(input);
    final destinationDigest =
        destinationInput == null ? null : _digest(destinationInput);
    final preview = const ArchitectureSubgraphCopy()
        .preview(base, selected.toSet(), into: destination);
    final String? encoded = preview.canApply
        ? codec.encode(preview.accept(destination ?? base,
            source: destination == null ? null : base))
        : null;
    if (encoded != null &&
        utf8.encode(encoded).length > BlueprintFileReader.maximumBytes) {
      throw const FormatException('副本蓝图超过 4 MiB，请缩小选区后重试。');
    }
    final String? outputDigest = encoded == null ? null : _digest(encoded);
    final confirmation = encoded == null
        ? null
        : _digest(jsonEncode([
            transferring
                ? 'architecture-subgraph-transfer-v1'
                : 'architecture-subgraph-copy-v1',
            inputDigest,
            if (destinationDigest != null) destinationDigest,
            selected,
            outputDigest,
          ]));
    if (applying && encoded != null) {
      if (args[optionEnd + 1] != confirmation) {
        throw const FormatException('蓝图或选区已变化，请重新预览。');
      }
      final target = File(args[optionEnd + 2]);
      await target.create(exclusive: true);
      try {
        await target.writeAsString(encoded, flush: true);
      } on FileSystemException {
        await target.delete();
        rethrow;
      }
    }
    final report = {
      'status':
          applying ? (preview.canApply ? 'applied' : 'refused') : 'proposal',
      'inputSha256': inputDigest,
      if (destinationDigest != null) 'destinationSha256': destinationDigest,
      'selection': selected,
      'canApply': preview.canApply,
      if (confirmation != null) 'confirmationId': confirmation,
      if (outputDigest != null) 'outputSha256': outputDigest,
      'idMapping': preview.idMapping,
      'disconnectedLinks': preview.disconnectedLinks,
      'retainedContracts': preview.retainedContracts,
      if (transferring) 'importedContracts': preview.importedContracts,
      'cacheConfiguration': {
        for (final entry in preview.cacheConfiguration.entries)
          entry.key:
              entry.value.map((path, value) => MapEntry(path, value.toJson())),
      },
      'cacheAccesses': [
        for (final access in preview.cacheAccesses) access.toJson(),
      ],
      if (preview.requestCalls.isNotEmpty)
        'requestCalls': [
          for (final call in preview.requestCalls)
            {
              'id': call.id,
              'source': call.source,
              'target': call.target,
              'sourcePortRef': call.portLink!.sourcePortRef,
              'targetPortRef': call.portLink!.targetPortRef,
              if (call.sourceModuleRef != null)
                'sourceModuleRef': call.sourceModuleRef,
              if (call.targetModuleRef != null)
                'targetModuleRef': call.targetModuleRef,
              'contractRef': call.operationContract!.id,
              PortRequestBinding.field: call.portLink!.requestBinding!.toJson(),
            },
        ],
      if (preview.messageRoutes.isNotEmpty) ...{
        'messageRoutes': [
          for (final route in preview.messageRoutes)
            {
              'id': route.id,
              'source': route.source.id,
              'target': route.target.id,
              'sourcePortRef': route.link.sourcePortRef,
              'targetPortRef': route.link.targetPortRef,
              if (route.sourceModuleRef != null)
                'sourceModuleRef': route.sourceModuleRef,
              if (route.targetModuleRef != null)
                'targetModuleRef': route.targetModuleRef,
              'interaction': route.link.interaction.name,
              'contractRef': route.contract.id,
              'contractVersion': route.contract.version,
              PortMessageBinding.field: route.link.messageBinding!.toJson(),
            },
        ],
        'messageConfiguration': {
          for (final role in preview.messageConfiguration.entries)
            role.key: {
              for (final entry in role.value.entries)
                entry.key: {
                  ...entry.value.toJson(),
                  'allowOverride': entry.value.allowsOverride,
                },
            },
        },
      },
      if (preview.unboundMessageConfiguration.isNotEmpty)
        'unboundMessageConfiguration': [
          for (final value in preview.unboundMessageConfiguration)
            value.toJson(),
        ],
      'blockers': preview.blockers,
    };
    if (applying && !preview.canApply) {
      stderr.writeln(jsonEncode(report));
      exitCode = 1;
    } else {
      stdout.writeln(jsonEncode(report));
    }
  } on BlueprintFileReadException catch (failure) {
    _refuse(failure.message);
  } on BlueprintSchemaException catch (failure) {
    _refuse(failure.message);
  } on ProjectGenerationException catch (failure) {
    _refuse(failure.message);
  } on FormatException catch (failure) {
    _refuse(failure.message);
  } on TypeError {
    _refuse('蓝图或选区字段类型无效，请检查输入结构。');
  } on FileSystemException {
    _refuse('请核对输入可读，并指定尚不存在的新蓝图路径。');
  }
}

List<String> _readSelection(String input) {
  final Object? parsed;
  try {
    parsed = jsonDecode(input);
  } on FormatException {
    throw const FormatException('选区文件需要有效 JSON。');
  }
  if (parsed is! List ||
      parsed.isEmpty ||
      parsed.any((id) => id is! String || !ModuleInstanceSpec.isValidId(id)) ||
      parsed.toSet().length != parsed.length) {
    throw const FormatException('选区文件需要非空且无重复的职责 ID 数组。');
  }
  return parsed.cast<String>().toList()..sort();
}

String _digest(String value) => sha256.convert(utf8.encode(value)).toString();

void _refuse(String message) {
  stderr.writeln(jsonEncode({'status': 'refused', 'message': message}));
  exitCode = 1;
}
