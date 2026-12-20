import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'preset_input.dart';

const _shared = <InputOption>[
  (label: '请求标识', value: 'requestId:text'),
  (label: '对象标识', value: 'id:text'),
  (label: '版本号', value: 'version:integer'),
  (label: '时间戳', value: 'timestamp:integer'),
  (label: '文本内容', value: 'content:text'),
  (label: '启用状态', value: 'enabled:boolean'),
];

const _requests = <InputOption>[
  (label: '分页参数', value: 'page:integer\npageSize:integer'),
  (label: '游标分页', value: 'cursor:text\nlimit:integer'),
  (label: '搜索关键词', value: 'keyword:text'),
];

const _responses = <InputOption>[
  (label: '处理结果', value: 'success:boolean\nmessage:text'),
  (label: '分页结果', value: 'total:integer\nhasMore:boolean'),
  (label: '下一页游标', value: 'nextCursor:text'),
];

const _messages = <InputOption>[
  (label: '事件信息', value: 'eventId:text\neventType:text\ntimestamp:integer'),
  (label: '消息标识', value: 'messageId:text'),
  (label: '消息内容', value: 'payload:text'),
];

const contractErrors = <InputOption>[
  (label: '参数无效', value: 'INVALID_ARGUMENT'),
  (label: '超出范围', value: 'OUT_OF_RANGE'),
  (label: '未找到', value: 'NOT_FOUND'),
  (label: '已存在', value: 'ALREADY_EXISTS'),
  (label: '状态冲突', value: 'CONFLICT'),
  (label: '操作超时', value: 'TIMEOUT'),
  (label: '暂不可用', value: 'UNAVAILABLE'),
];

/// 生成已有编辑器接受的名称和类型，允许继续粘贴或直接改写原文本。
Widget contractFieldInput({
  required String id,
  required String label,
  required String initial,
  required ValueChanged<String> onChanged,
  required String section,
}) => PresetInput(
  id: id,
  initial: initial,
  list: InputListFormat.fields,
  decoration: InputDecoration(
    labelText: label,
    helperText: '点“添加”选字段，或每行输入 名称:text / integer / boolean',
    helperMaxLines: 2,
  ),
  options: [
    ...switch (section) {
      'request' => _requests,
      'response' => _responses,
      _ => _messages,
    },
    ..._shared,
  ],
  addCustom: _customField,
  onChanged: onChanged,
);

Future<String?> _customField(BuildContext context, String text) {
  var name = '';
  var type = OperationFieldType.text;
  final names = text
      .split('\n')
      .map((line) => line.split(':').first.trim())
      .toSet();
  final form = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: const Text('添加自定义字段'),
      content: SizedBox(
        width: 340,
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const ValueKey('custom-field-name'),
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '字段名',
                  hintText: '例如 traceId',
                ),
                onChanged: (v) => name = v.trim(),
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                validator: (v) {
                  final value = v?.trim() ?? '';
                  if (names.contains(value) && value.isNotEmpty) {
                    return '已有同名字段，请换个名称。';
                  }
                  if (!OperationContract.isValidFieldName(value)) {
                    return '用英文字母开头，可含数字和下划线，最多 40 个字符。';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<OperationFieldType>(
                key: const ValueKey('custom-field-type'),
                initialValue: type,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '字段类型'),
                items: [
                  for (final value in OperationFieldType.values)
                    DropdownMenuItem(
                      value: value,
                      child: Text(switch (value) {
                        OperationFieldType.text => '文本 · text',
                        OperationFieldType.integer => '整数 · integer',
                        OperationFieldType.boolean => '布尔值 · boolean',
                      }),
                    ),
                ],
                onChanged: (v) => type = v ?? type,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('custom-field-add'),
          onPressed: () {
            if (form.currentState!.validate()) {
              Navigator.pop(context, '$name:${type.name}');
            }
          },
          child: const Text('添加字段'),
        ),
      ],
    ),
  );
}
