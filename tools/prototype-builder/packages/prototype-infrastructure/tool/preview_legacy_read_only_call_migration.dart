import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

const _usage = 'dart run tool/preview_legacy_read_only_call_migration.dart '
    '<blueprint.json> <link-id> <contract-id|--local-state|--kafka-state> '
    '[--apply <confirmation-id> <new-blueprint.json>]';

Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--help') {
    stdout.writeln(_usage);
    return;
  }
  try {
    final applying = args.length == 6 && args[3] == '--apply';
    if (args.length != 3 && !applying) throw const FormatException(_usage);
    const codec = BlueprintCodec();
    final input =
        await const BlueprintFileReader().read(args[0], preserveUtf8Bom: true);
    final base =
        codec.decode(input.startsWith('\uFEFF') ? input.substring(1) : input);
    final stateTransport = switch (args[2]) {
      '--local-state' => ServiceCallTransport.inProcess,
      '--kafka-state' => ServiceCallTransport.kafka,
      _ => null,
    };
    final (blueprint, details) = stateTransport == null
        ? _readOnlyPreview(base, args[1], args[2])
        : _statePreview(base, args[1], stateTransport);
    final encoded = codec.encode(blueprint);
    if (utf8.encode(encoded).length > BlueprintFileReader.maximumBytes) {
      throw const FormatException('迁移蓝图超过 4 MiB。');
    }
    final inputDigest = _digest(input);
    final outputDigest = _digest(encoded);
    final confirmation = _digest(jsonEncode([
      switch (stateTransport) {
        ServiceCallTransport.inProcess => 'legacy-local-state-call-port-migration-v1',
        ServiceCallTransport.kafka => 'legacy-kafka-state-call-port-migration-v1',
        _ => 'legacy-read-only-call-port-migration-v1',
      },
      inputDigest,
      args[1],
      args[2],
      outputDigest,
    ]));
    if (applying) {
      if (args[4] != confirmation) {
        throw const FormatException('蓝图或所选契约已变化，请重新预览迁移。');
      }
      final output = File(args[5]);
      await output.create(exclusive: true);
      try {
        await output.writeAsString(encoded, flush: true);
      } on FileSystemException {
        await output.delete();
        rethrow;
      }
    }
    stdout.writeln(jsonEncode({
      'status': applying ? 'applied' : 'proposal',
      'confirmationId': confirmation,
      'inputSha256': inputDigest,
      'outputSha256': outputDigest,
      ...details,
    }));
  } on BlueprintFileReadException catch (failure) {
    _refuse(failure.message);
  } on BlueprintSchemaException catch (failure) {
    _refuse(failure.message);
  } on FormatException catch (failure) {
    _refuse(failure.message);
  } on TypeError {
    _refuse('蓝图字段类型无效，请检查输入结构。');
  } on FileSystemException {
    _refuse('请核对输入可读，并指定尚不存在的新蓝图路径。');
  }
}

(BlueprintDocument, Map<String, Object>) _readOnlyPreview(
    BlueprintDocument base, String linkId, String contractId) {
  final preview = const LegacyReadOnlyCallMigration().preview(
    base,
    linkId: linkId,
    contractId: contractId,
  );
  final call = preview.call;
  final contract = call.operationContract!;
  return (preview.accept(base), {
    'id': call.id,
    'contractRef': contract.id,
    'contractVersion': contract.version,
    'operation': contract.operation,
    if (call.brokerRef case final broker?) 'brokerRef': broker,
    'sourcePort': preview.sourcePort.toJson(),
    'targetPort': preview.targetPort.toJson(),
    PortRequestBinding.field: call.portLink!.requestBinding!.toJson(),
  });
}

(BlueprintDocument, Map<String, Object>) _statePreview(
    BlueprintDocument base, String linkId, ServiceCallTransport transport) {
  final preview = const LegacyStateCallMigration()
      .preview(base, linkId: linkId, transport: transport);
  return (preview.accept(base), {
    'id': linkId,
    'stateDomainRef': preview.domainRef,
    'relations': [
      for (final change in preview.changes)
        for (final call in change.calls.values)
          {
            'id': call.id,
            if (preview.changes.length > 1) 'originalId': change.original.id,
            if (call.brokerRef case final broker?) ...{
              'brokerRef': broker,
              'sourceProcess': change.sourceProcess,
              'targetProcess': change.targetProcess,
            },
            'sourcePortRef': call.portLink!.sourcePortRef,
            'targetPortRef': call.portLink!.targetPortRef,
            'contract': call.operationContract!.object.toJson(),
            PortRequestBinding.field: call.portLink!.requestBinding!.toJson(),
          },
    ],
  });
}

String _digest(String value) => sha256.convert(utf8.encode(value)).toString();

void _refuse(String message) {
  stderr.writeln(jsonEncode({'status': 'refused', 'message': message}));
  exitCode = 1;
}
