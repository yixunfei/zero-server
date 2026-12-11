import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// An explicit repair of just the typed declaration, leaving other input intact.
Future<ServiceDesign?> repairServiceDeclaration(
  BuildContext context,
  BlueprintObject role,
) => showDialog<ServiceDesign>(
  context: context,
  builder: (_) => _ServiceDeclarationDialog(role: role),
);

class _ServiceDeclarationDialog extends StatefulWidget {
  final BlueprintObject role;
  const _ServiceDeclarationDialog({required this.role});

  @override
  State<_ServiceDeclarationDialog> createState() =>
      _ServiceDeclarationDialogState();
}

class _ServiceDeclarationDialogState extends State<_ServiceDeclarationDialog> {
  ServiceRuntimeLocation? _location;
  final Set<OnlineCapability> _features = {};

  @override
  void initState() {
    super.initState();
    final attributes = widget.role.attributes;
    _location = ServiceRuntimeLocation.values
        .where((value) => value.name == attributes['runtimeLocation'])
        .firstOrNull;
    final raw = attributes['serviceFeatures'];
    if (raw is List) {
      _features.addAll(
        OnlineCapability.values.where((value) => raw.contains(value.name)),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('修正“${widget.role.name}”的职责声明'),
    content: SizedBox(
      width: 580,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '已预填能够识别的内容。保存会用以下选择替换运行位置与职责声明，'
              '其中无法识别的值会被移除；服务名称、稳定标识、其他属性及引用保留。'
              '若需保留未知能力供新版工具使用，请取消。',
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<ServiceRuntimeLocation>(
              key: const ValueKey('repair-service-location'),
              initialValue: _location,
              decoration: const InputDecoration(labelText: '在哪里执行这些职责'),
              items: [
                for (final value in ServiceRuntimeLocation.values)
                  DropdownMenuItem(value: value, child: Text(value.label)),
              ],
              onChanged: (value) => setState(() => _location = value),
            ),
            if (_location == null) const Text('选择运行位置后显示相应的能力说明。'),
            for (final feature in OnlineCapability.values)
              CheckboxListTile(
                key: ValueKey('repair-service-feature:${feature.name}'),
                contentPadding: EdgeInsets.zero,
                title: Text(feature.label),
                subtitle: switch (_location) {
                  final location? => Text(
                    serviceCapabilityDescription(feature, location),
                  ),
                  null => null,
                },
                value: _features.contains(feature),
                onChanged: (enabled) => setState(() {
                  enabled == true
                      ? _features.add(feature)
                      : _features.remove(feature);
                }),
              ),
            const Text('保存后仍由同一审查判断依赖、归属和运行接线是否完整。'),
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
        key: const ValueKey('repair-service-save'),
        onPressed: _location == null
            ? null
            : () => Navigator.pop(
                context,
                ServiceDesign(
                  role: widget.role,
                  location: _location!,
                  features: _features,
                ),
              ),
        child: const Text('保存新的职责声明'),
      ),
    ],
  );
}
