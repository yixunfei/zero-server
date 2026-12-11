import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

class ArchitectureBoardDataScopes extends StatefulWidget {
  const ArchitectureBoardDataScopes({super.key, required this.blueprint});

  final BlueprintDocument blueprint;

  @override
  State<ArchitectureBoardDataScopes> createState() =>
      _ArchitectureBoardDataScopesState();
}

class _ArchitectureBoardDataScopesState
    extends State<ArchitectureBoardDataScopes> {
  static const _editing = DataScopeEditing();
  final _name = TextEditingController();
  final _namespace = TextEditingController();
  late var _draft = widget.blueprint;
  var _kind = DataScopeKind.parallelCluster;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _namespace.dispose();
    super.dispose();
  }

  void _apply(BlueprintDocument Function() change) {
    try {
      final next = change();
      setState(() {
        _draft = next;
        _error = null;
      });
    } on ProjectGenerationException catch (failure) {
      setState(() => _error = failure.message);
    } on FormatException catch (failure) {
      setState(() => _error = failure.message);
    }
  }

  String _kindLabel(DataScopeKind kind) => switch (kind) {
    DataScopeKind.realm => '逻辑区服',
    DataScopeKind.shard => '分片',
    DataScopeKind.parallelCluster => '平行集群',
  };

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('数据作用域'),
    content: SizedBox(
      width: 400,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('作用域与部署区域独立。添加持久状态时可以绑定一个作用域。'),
            for (final scope in _draft.architecture.dataScopes)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(scope.name),
                subtitle: Text(
                  scope.attributes['namespace']?.toString() ?? scope.id,
                ),
                trailing: IconButton(
                  tooltip: '移除 ${scope.name}',
                  onPressed: () =>
                      _apply(() => _editing.remove(_draft, scope.id)),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            TextField(
              key: const ValueKey('data-scope-name'),
              controller: _name,
              decoration: const InputDecoration(labelText: '作用域名称'),
            ),
            TextField(
              key: const ValueKey('data-scope-namespace'),
              controller: _namespace,
              decoration: const InputDecoration(
                labelText: '持久命名空间',
                helperText: '1 至 63 位小写字母、数字或连字符',
              ),
            ),
            DropdownButtonFormField<DataScopeKind>(
              initialValue: _kind,
              decoration: const InputDecoration(labelText: '作用域类型'),
              items: [
                for (final kind in DataScopeKind.values)
                  DropdownMenuItem(value: kind, child: Text(_kindLabel(kind))),
              ],
              onChanged: (kind) {
                if (kind != null) setState(() => _kind = kind);
              },
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _apply(() {
                  final namespace = _namespace.text.trim();
                  final next = _editing.add(
                    _draft,
                    id: 'scope.$namespace',
                    name: _name.text,
                    kind: _kind,
                    namespace: namespace,
                  );
                  _name.clear();
                  _namespace.clear();
                  return next;
                }),
                child: const Text('添加作用域'),
              ),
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
        onPressed: () => Navigator.pop(context, _draft),
        child: const Text('保存作用域'),
      ),
    ],
  );
}
