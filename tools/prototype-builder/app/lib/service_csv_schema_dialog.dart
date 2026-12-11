import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';

typedef ServiceCsvSchemaChange = ({ConfigCsvSchema? schema});

Future<ServiceCsvSchemaChange?> showServiceCsvSchemaDialog(
  BuildContext context,
  ConfigCsvSchema? current, {
  required bool canClear,
}) =>
    showDialog<ServiceCsvSchemaChange>(
      context: context,
      builder: (context) => _ServiceCsvSchemaDialog(current, canClear),
    );

class _ServiceCsvSchemaDialog extends StatefulWidget {
  final ConfigCsvSchema? current;
  final bool canClear;
  const _ServiceCsvSchemaDialog(this.current, this.canClear);

  @override
  State<_ServiceCsvSchemaDialog> createState() => _ServiceCsvSchemaDialogState();
}

class _ServiceCsvSchemaDialogState extends State<_ServiceCsvSchemaDialog> {
  late final _schema = TextEditingController(text: widget.current?.toText());
  String? _error;

  @override
  void dispose() {
    _schema.dispose();
    super.dispose();
  }

  void _save() {
    try {
      Navigator.of(context).pop<ServiceCsvSchemaChange>((schema: ConfigCsvSchema.parse(_schema.text)));
    } on ProjectGenerationException catch (failure) {
      setState(() => _error = failure.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('CSV 表结构（项目）'),
        content: SizedBox(
          width: 560,
          child: TextField(
            key: const ValueKey('service-csv-schema-json'),
            controller: _schema,
            minLines: 7,
            maxLines: 12,
            decoration: InputDecoration(
              labelText: '表结构 JSON',
              helperText: 'CSV 模块共用表结构，各实例的部署目录独立。',
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
        ),
        actions: [
          if (widget.current != null && widget.canClear)
            TextButton(
              key: const ValueKey('service-csv-schema-clear'),
              onPressed: () => Navigator.of(context).pop<ServiceCsvSchemaChange>((schema: null)),
              child: const Text('清除表结构'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('service-csv-schema-save'),
            onPressed: _save,
            child: const Text('保存表结构'),
          ),
        ],
      );
}
