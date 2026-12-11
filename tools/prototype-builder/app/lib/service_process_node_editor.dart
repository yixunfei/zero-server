import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 进程属性和服务接入共用同一编辑入口，一次保存只修改进程的节点归属。
class ServiceProcessNodeEditor extends StatefulWidget {
  final BlueprintDocument blueprint;
  final BlueprintObject process;
  final ValueChanged<BlueprintDocument> onChanged;

  const ServiceProcessNodeEditor({
    super.key,
    required this.blueprint,
    required this.process,
    required this.onChanged,
  });

  @override
  State<ServiceProcessNodeEditor> createState() =>
      _ServiceProcessNodeEditorState();
}

class _ServiceProcessNodeEditorState extends State<ServiceProcessNodeEditor> {
  String? _node(BlueprintObject process) {
    try {
      return serviceProcessNodeId(process);
    } on FormatException {
      return null;
    }
  }

  Future<void> _edit() async {
    final process = widget.process;
    final candidates =
        widget.blueprint.architecture.deployments
            .where(isSimpleServiceProcess)
            .map(_node)
            .whereType<String>()
            .toSet()
            .toList()
          ..sort();
    final input = await showDialog<String>(
      context: context,
      builder: (_) => _NodeDialog(process: process, candidates: candidates),
    );
    if (!mounted || input == null) return;
    try {
      final edited = const ServiceDesignEditing().setProcessNode(
        widget.blueprint,
        processId: process.id,
        nodeId: input,
      );
      if (!identical(edited, widget.blueprint)) widget.onChanged(edited);
    } on ProjectGenerationException catch (failure) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final node = _node(widget.process);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(switch (node) {
          final String id => '部署节点 · $id',
          null
              when widget.process.attributes.containsKey(
                serviceProcessNodeField,
              ) =>
            '部署节点标识待修正',
          null => '部署节点待分配',
        }),
        OutlinedButton.icon(
          key: ValueKey('service-deployment-node:${widget.process.id}'),
          onPressed: _edit,
          icon: const Icon(Icons.dns_outlined),
          label: const Text('配置部署节点'),
        ),
      ],
    );
  }
}

class _NodeDialog extends StatefulWidget {
  final BlueprintObject process;
  final List<String> candidates;

  const _NodeDialog({required this.process, required this.candidates});

  @override
  State<_NodeDialog> createState() => _NodeDialogState();
}

class _NodeDialogState extends State<_NodeDialog> {
  final _form = GlobalKey<FormState>();
  late final _controller = TextEditingController(
    text: widget.process.attributes[serviceProcessNodeField] is String
        ? widget.process.attributes[serviceProcessNodeField] as String
        : '',
  );

  void _save() {
    if (_form.currentState!.validate()) {
      Navigator.of(context).pop(_controller.text.trim());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text('${widget.process.name}的部署节点'),
    content: SizedBox(
      width: 390,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('部署到同一台机器的进程填写相同标识。完成所有进程的归属后，端口按节点检查。'),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('service-deployment-node-id'),
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: '节点标识',
                hintText: 'node-a',
                helperText: '留空表示待分配',
                errorMaxLines: 3,
              ),
              onFieldSubmitted: (_) => _save(),
              validator: (text) {
                final input = text?.trim() ?? '';
                if (input.isEmpty) return null;
                try {
                  parseServiceProcessNodeId(input);
                  return null;
                } on FormatException catch (failure) {
                  return failure.message;
                }
              },
            ),
            if (widget.candidates.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('沿用已有节点'),
              Wrap(
                spacing: 6,
                children: [
                  for (final id in widget.candidates.take(8))
                    ActionChip(
                      label: Text(id),
                      onPressed: () => _controller.text = id,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存部署节点')),
    ],
  );
}
