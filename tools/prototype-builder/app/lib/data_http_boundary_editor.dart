import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'blueprint_editing.dart';

/// 共用数据域 HTTP 边界的显式选择；不收集 token 或存储凭据。
class DataHttpBoundaryEditor extends StatelessWidget {
  final ArchitectureBlueprint architecture;
  final ValueChanged<ArchitectureBlueprint> onChanged;

  const DataHttpBoundaryEditor({
    super.key,
    required this.architecture,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = architecture.dataDomains.any(
      (domain) => domain.attributes.containsKey('httpApiRef'),
    );
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('启用数据域 HTTP API'),
      subtitle: const Text(
        '服务身份访问，仅本机监听；按数据域和读写操作授权。'
        '凭据由运行环境提供，不写入工程。所有数据域需绑定可运行实现。',
      ),
      value: enabled,
      onChanged: (value) {
        final domains = architecture.dataDomains.map((domain) {
          final attrs = {...domain.attributes}
            ..remove('httpApiRef')
            ..remove('httpAuthentication');
          if (value) {
            attrs['httpApiRef'] = 'zero-data-json-http';
            attrs['httpAuthentication'] = 'service-bearer';
          }
          return domain.copyWith(attributes: attrs);
        }).toList();
        onChanged(
          BlueprintEditing.replaceObjects(
            architecture,
            ArchitectureCollection.dataDomains,
            domains,
          ),
        );
      },
    );
  }
}
