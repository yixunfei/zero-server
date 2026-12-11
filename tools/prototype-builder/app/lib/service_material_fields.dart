import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 画板与五阶段表单编辑同一服务用途的覆盖键。
class ServiceMaterialFields extends StatelessWidget {
  final BlueprintDocument blueprint;
  final Iterable<ServiceMaterialReference> references;
  final ValueChanged<BlueprintDocument> onChanged;

  const ServiceMaterialFields({
    super.key,
    required this.blueprint,
    required this.references,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (references.isNotEmpty) const Text('部署时在受保护的外部配置中提供文件路径。这里只编辑配置键。'),
      for (final reference in references)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('${reference.roleName} · ${reference.label}'),
          subtitle: SelectableText(reference.externalKey),
          trailing: IconButton(
            key: ValueKey('material-alias:${reference.key}'),
            tooltip: '编辑部署材料键',
            onPressed: () => _edit(context, reference),
            icon: const Icon(Icons.edit_outlined),
          ),
        ),
    ],
  );

  Future<void> _edit(
    BuildContext context,
    ServiceMaterialReference reference,
  ) async {
    final form = GlobalKey<FormState>();
    var alias = reference.alias ?? '';
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${reference.label}的部署材料键'),
        content: SizedBox(
          width: 400,
          child: Form(
            key: form,
            child: TextFormField(
              key: const ValueKey('material-alias-input'),
              initialValue: alias,
              autofocus: true,
              decoration: InputDecoration(
                labelText: '非秘密别名',
                prefixText: ServiceMaterialReference.externalPrefix,
                helperText: '留空使用 ${reference.key}',
                helperMaxLines: 3,
              ),
              onChanged: (text) => alias = text,
              validator: (text) =>
                  text == null ||
                      text.isEmpty ||
                      ServiceMaterialReference.validAlias(text)
                  ? null
                  : '输入 1–32 位小写字母、数字或横线，首位是字母。',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialogContext, alias);
              }
            },
            child: const Text('保存材料键'),
          ),
        ],
      ),
    );
    if (value == null || !context.mounted) return;
    try {
      onChanged(
        const ServiceDesignEditing().setMaterialAlias(
          blueprint,
          roleId: reference.roleId,
          field: reference.field,
          alias: value.isEmpty ? null : value,
        ),
      );
    } on ProjectGenerationException catch (failure) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }
}
