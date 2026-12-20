import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_board_port_editor.dart';
import 'contract_field_input.dart';
import 'preset_input.dart';
import 'workbench_input.dart';

Future<void> editBoardOperations(
  BuildContext context,
  Iterable<BlueprintObject> protocols,
  ValueChanged<PortEdit> onSave,
) async {
  final contracts = protocols.where(
    (protocol) =>
        OperationContract.isDeclared(protocol) ||
        MessagePayloadContract.isDeclared(protocol),
  );
  final selection = await showDialog<(BlueprintObject?, bool, bool)>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('操作与消息契约'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            children: [
              if (contracts.isEmpty) const Text('尚未声明操作契约或消息载荷。'),
              for (final protocol in contracts)
                ListTile(
                  key: ValueKey(
                    '${MessagePayloadContract.isDeclared(protocol) ? 'board-message' : 'board-operation'}:${protocol.id}',
                  ),
                  title: Text(protocol.name),
                  subtitle: Text(protocol.id),
                  onTap: () => Navigator.pop(context, (
                    protocol,
                    false,
                    MessagePayloadContract.isDeclared(protocol),
                  )),
                  trailing: IconButton(
                    tooltip: '移除 ${protocol.name}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => Navigator.pop(context, (
                      protocol,
                      true,
                      MessagePayloadContract.isDeclared(protocol),
                    )),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        FilledButton(
          key: const ValueKey('board-add-operation'),
          onPressed: () => Navigator.pop(context, (null, false, false)),
          child: const Text('添加操作契约'),
        ),
        FilledButton(
          key: const ValueKey('board-add-message'),
          onPressed: () => Navigator.pop(context, (null, false, true)),
          child: const Text('添加消息载荷'),
        ),
      ],
    ),
  );
  if (selection == null || !context.mounted) return;
  final (protocol, remove, message) = selection;
  if (remove) {
    await editBoardFields(
      context,
      message ? '移除消息载荷' : '移除操作契约',
      (_) => [Text(protocol!.name)],
      () => onSave(
        message
            ? RemoveMessagePayloadContract(protocol!.id)
            : RemoveOperationContract(protocol!.id),
      ),
    );
    return;
  }
  await (message
      ? _editMessage(context, protocol, onSave)
      : editBoardOperation(context, protocol, onSave));
}

Future<void> _editMessage(
  BuildContext context,
  BlueprintObject? protocol,
  ValueChanged<PortEdit> onSave,
) {
  final attributes = protocol?.attributes;
  var id = protocol?.id ?? '';
  var name = protocol?.name ?? '';
  var message = attributes?['message']?.toString() ?? '';
  var version = attributes?['version']?.toString() ?? '1';
  var payload = _displayFields(attributes?['payload']);
  return editBoardFields(
    context,
    protocol == null ? '添加消息载荷' : '编辑消息载荷',
    (_) => [
      if (protocol == null)
        _input('id', '载荷契约 ID', id, (value) => id = value, prefix: 'message'),
      _input('name', '名称', name, (value) => name = value, prefix: 'message'),
      _input(
        'message',
        '消息标识',
        message,
        (value) => message = value,
        prefix: 'message',
      ),
      _input(
        'version',
        '版本',
        version,
        (value) => version = value,
        prefix: 'message',
      ),
      _input(
        'payload',
        '载荷字段',
        payload,
        (value) => payload = value,
        fields: true,
        prefix: 'message',
      ),
    ],
    () => onSave(
      SaveMessagePayloadContract(
        BlueprintObject(
          id: id.trim(),
          name: name.trim(),
          kind: 'protocol',
          scope: ScopeKind.project,
          attributes: {
            'kind': MessagePayloadContract.kind,
            'version': int.tryParse(version.trim()),
            'message': message.trim(),
            'payload': _parseFields(payload),
          },
          status:
              protocol?.status ??
              const ObjectStatus(tool: ToolCapabilityState.plannable),
        ),
        replace: protocol != null,
      ),
    ),
  );
}

String _displayFields(Object? value) => value is List
    ? value
          .whereType<Map>()
          .map((field) => '${field['name']}:${field['type']}')
          .join('\n')
    : '';

Future<void> editBoardOperation(
  BuildContext context,
  BlueprintObject? protocol,
  ValueChanged<PortEdit> onSave,
) {
  final attributes = protocol?.attributes;
  var id = protocol?.id ?? '';
  var name = protocol?.name ?? '';
  var operation = attributes?['operation']?.toString() ?? '';
  var version = attributes?['version']?.toString() ?? '1';
  var semantics =
      ServiceOperationSemantics.values
          .where((value) => value.name == attributes?['semantics'])
          .firstOrNull ??
      ServiceOperationSemantics.unspecified;
  var request = _displayFields(attributes?['request']);
  var response = _displayFields(attributes?['response']);
  final previousErrors = attributes?['errors'];
  var errors = previousErrors is List ? previousErrors.join(', ') : '';
  return editBoardFields(
    context,
    protocol == null ? '添加操作契约' : '编辑操作契约',
    (update) => [
      if (protocol == null) _input('id', '契约 ID', id, (value) => id = value),
      _input('name', '名称', name, (value) => name = value),
      _input('operation', '操作标识', operation, (value) => operation = value),
      _input('version', '版本', version, (value) => version = value),
      DropdownButtonFormField<ServiceOperationSemantics>(
        key: const ValueKey('board-operation-semantics'),
        initialValue: semantics,
        decoration: pendingInput(
          context,
          const InputDecoration(labelText: '是否修改业务状态'),
          pending: semantics == ServiceOperationSemantics.unspecified,
          choice: true,
        ),
        items: [
          for (final value in ServiceOperationSemantics.values)
            DropdownMenuItem(value: value, child: Text(value.label)),
        ],
        onChanged: (value) => update(() => semantics = value!),
      ),
      Text('请求重复到达时怎么处理？${semantics.description}'),
      _input(
        'request',
        '请求字段',
        request,
        (value) => request = value,
        fields: true,
      ),
      _input(
        'response',
        '响应字段',
        response,
        (value) => response = value,
        fields: true,
      ),
      _input('errors', '错误码（逗号分隔）', errors, (value) => errors = value),
    ],
    () => onSave(
      SaveOperationContract(
        BlueprintObject(
          id: id.trim(),
          name: name.trim(),
          kind: 'protocol',
          scope: ScopeKind.project,
          attributes: {
            'kind': OperationContract.kind,
            'version': int.tryParse(version.trim()),
            'operation': operation.trim(),
            'semantics': semantics.name,
            'request': _parseFields(request),
            'response': _parseFields(response),
            'errors': errors
                .split(',')
                .map((code) => code.trim())
                .where((code) => code.isNotEmpty)
                .toList(),
          },
          status:
              protocol?.status ??
              const ObjectStatus(tool: ToolCapabilityState.plannable),
        ),
        replace: protocol != null,
      ),
    ),
  );
}

List<Map<String, String>> _parseFields(String input) => [
  for (final line
      in input
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty))
    switch (line.split(':').map((piece) => piece.trim()).toList()) {
      [final name, final type] => {'name': name, 'type': type},
      _ => throw const FormatException('每行使用 名称:类型。'),
    },
];

Widget _input(
  String key,
  String label,
  String initial,
  ValueChanged<String> changed, {
  bool fields = false,
  String prefix = 'operation',
}) {
  final id = 'board-$prefix-$key';
  if (fields) {
    return contractFieldInput(
      id: id,
      label: label,
      initial: initial,
      onChanged: changed,
      section: key,
    );
  }
  if (key == 'errors') {
    return PresetInput(
      id: id,
      initial: initial,
      decoration: InputDecoration(labelText: label),
      options: contractErrors,
      list: InputListFormat.codes,
      onChanged: changed,
    );
  }
  return requiredTextInput(
    key: ValueKey(id),
    label: label,
    initial: initial,
    onChanged: changed,
  );
}
