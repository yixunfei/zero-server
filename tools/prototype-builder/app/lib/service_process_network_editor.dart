import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 通过共享事务编辑进程网络预算，并预览各职责实际取得的值。
class ServiceProcessNetworkEditor extends StatefulWidget {
  final BlueprintDocument blueprint;
  final BlueprintObject target;
  final ScopeKind scope;
  final ValueChanged<BlueprintDocument> onChanged;

  const ServiceProcessNetworkEditor({
    super.key,
    required this.blueprint,
    required BlueprintObject process,
    required this.onChanged,
  }) : target = process, scope = ScopeKind.deployment;

  const ServiceProcessNetworkEditor.environment({
    super.key,
    required this.blueprint,
    required BlueprintObject environment,
    required this.onChanged,
  }) : target = environment, scope = ScopeKind.environment;

  String get keyPrefix => scope == ScopeKind.environment ? 'environment' : 'process';

  @override
  State<ServiceProcessNetworkEditor> createState() =>
      _ServiceProcessNetworkEditorState();
}

class _ServiceProcessNetworkEditorState
    extends State<ServiceProcessNetworkEditor> {
  Future<void> _edit() async {
    final base = widget.blueprint;
    final updated = await showDialog<BlueprintDocument>(
      context: context,
      builder: (_) => _BudgetDialog(
        blueprint: base,
        target: widget.target,
        scope: widget.scope,
        keyPrefix: widget.keyPrefix,
      ),
    );
    if (!mounted || updated == null || identical(updated, base)) return;
    if (!identical(widget.blueprint, base)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('设计已变化，请重新打开网络预算。')));
      return;
    }
    widget.onChanged(updated);
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    key: ValueKey('configure-${widget.keyPrefix}-network:${widget.target.id}'),
    onPressed: _edit,
    icon: const Icon(Icons.tune),
    label: Text(widget.scope == ScopeKind.environment ? '配置环境网络预算' : '配置进程网络预算'),
  );
}

class ServiceProcessEnvironmentEditor extends StatelessWidget {
  final BlueprintDocument blueprint;
  final BlueprintObject process;
  final ValueChanged<BlueprintDocument> onChanged;

  const ServiceProcessEnvironmentEditor({
    super.key,
    required this.blueprint,
    required this.process,
    required this.onChanged,
  });

  void _assign(BuildContext context, String id) {
    try {
      final edited = ServiceProcessEnvironment.assign(
        blueprint, process.id, id.isEmpty ? null : id, base: blueprint,
      );
      if (!identical(edited, blueprint)) onChanged(edited);
    } on FormatException catch (failure) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final architecture = blueprint.architecture;
    final current = ServiceProcessEnvironment.forProcess(architecture, process);
    final environments = [
      for (final item in architecture.environments)
        if (ServiceProcessEnvironment.target(architecture, item.id) != null) item,
    ];
    final invalid = current == null &&
        process.attributes.containsKey(serviceProcessEnvironmentField);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (invalid) const Text('运行环境引用待修正'),
        if (environments.isEmpty && !invalid)
          const Text('可在“部署与资源”新增运行环境。'),
        if (environments.isNotEmpty || invalid)
          DropdownButton<String>(
            key: ValueKey('service-process-environment:${process.id}'),
            value: current?.id ?? '',
            isExpanded: true,
            items: [
              const DropdownMenuItem(value: '', child: Text('运行环境待分配')),
              for (final item in environments)
                DropdownMenuItem(
                  value: item.id,
                  child: Text('${item.name} · ${item.id}'),
                ),
            ],
            onChanged: (id) {
              if (id != null) _assign(context, id);
            },
          ),
        if (current != null)
          ServiceProcessNetworkEditor.environment(
            blueprint: blueprint,
            environment: current,
            onChanged: onChanged,
          ),
      ],
    );
  }
}

class _BudgetDialog extends StatefulWidget {
  final BlueprintDocument blueprint;
  final BlueprintObject target;
  final ScopeKind scope;
  final String keyPrefix;

  const _BudgetDialog({
    required this.blueprint,
    required this.target,
    required this.scope,
    required this.keyPrefix,
  });

  @override
  State<_BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<_BudgetDialog> {
  late final _saved = {
    for (final entry in widget.blueprint.configuration)
      if (ServiceProcessNetworkBudget.isDeclaration(entry, scope: widget.scope) &&
          entry.scopeRef == widget.target.id)
        entry.path: entry,
  };
  late final _inputs = {
    for (final path in ServiceProcessNetworkBudget.paths)
      path: TextEditingController(text: _saved[path]?.value?.toString() ?? ''),
  };
  late final _allowOverrides = {
    for (final path in ServiceProcessNetworkBudget.paths)
      path: _saved[path]?.allowOverride ?? true,
  };

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  BlueprintDocument _preview() {
    final values = <String, ({int value, bool allowOverride})>{};
    for (final entry in _inputs.entries) {
      final text = entry.value.text.trim();
      if (text.isEmpty) continue;
      final value = int.tryParse(text, radix: 10);
      if (value == null) {
        final parameter = ServiceProcessNetworkBudget.parameters[entry.key]!;
        throw FormatException('${parameter.label}需要整数。');
      }
      values[entry.key] = (
        value: value,
        allowOverride: _allowOverrides[entry.key]!,
      );
    }
    return ServiceProcessNetworkBudget.apply(
      widget.blueprint,
      widget.target.id,
      values,
      base: widget.blueprint,
      scope: widget.scope,
    );
  }

  List<Widget> _affectedRoles(BlueprintDocument preview) {
    final roles = ServiceProcessNetworkBudget.consumers(
      preview,
      widget.target.id,
      scope: widget.scope,
    );
    if (roles.isEmpty) return [const Text('此配置目标没有明确放置的网络职责。')];
    return [
      for (final role in roles)
        if (ServiceDesign.read(role) case final service?)
          _rolePreview(preview, service),
    ];
  }

  Widget _rolePreview(BlueprintDocument preview, ServiceDesign service) {
    final resolved = const ServiceConfigurationResolver().resolve(
      preview,
      service,
    );
    final parameters = ServiceProcessNetworkBudget.parameters.values;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(service.name),
        for (final parameter in parameters)
          if (resolved.values[parameter.path] case final value?)
            Text(
              '${parameter.label} ${value.value}${parameter.unit ?? ''}'
              ' · ${value.sourceChain.map(_scope).join(' → ')}',
              key: ValueKey((
                '${widget.keyPrefix}-budget-preview',
                service.id,
                parameter.path,
              )),
            ),
        for (final diagnostic in resolved.diagnostics)
          if (parameters.any(
            (parameter) => diagnostic.path == 'configuration.${parameter.path}',
          ))
            Text(diagnostic.explanation),
      ],
    );
  }

  String _scope(String source) => switch (source.split(':').first) {
    'catalog.default' => '目录默认',
    'project' => '项目',
    'deployment' => '进程',
    'role' => '职责',
    'environment' => '环境',
    _ => source,
  };

  @override
  Widget build(BuildContext context) {
    BlueprintDocument? preview;
    List<Widget> affected;
    try {
      preview = _preview();
      affected = _affectedRoles(preview);
    } on FormatException catch (failure) {
      preview = null;
      affected = [
        Text(
          failure.message,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ];
    }
    return AlertDialog(
      scrollable: true,
      title: Text('${widget.target.name}的网络预算'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.scope == ScopeKind.environment
                ? '环境预算应用于此环境中的全部网络职责。留空沿用各职责已有的有效值。'
                : '留空沿用项目或目录默认值。每个网络职责独立执行自己的预算。'),
            for (final parameter
                in ServiceProcessNetworkBudget.parameters.values) ...[
              const SizedBox(height: 12),
              TextField(
                key: ValueKey((
                  '${widget.keyPrefix}-budget-field',
                  widget.target.id,
                  parameter.path,
                )),
                controller: _inputs[parameter.path],
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: parameter.label,
                  suffixText: parameter.unit,
                  helperText: parameter.valueDescription,
                ),
                onChanged: (_) => setState(() {}),
              ),
              CheckboxListTile(
                key: ValueKey((
                  '${widget.keyPrefix}-budget-allow',
                  widget.target.id,
                  parameter.path,
                )),
                contentPadding: EdgeInsets.zero,
                title: Text(widget.scope == ScopeKind.environment
                    ? '允许副本成员覆盖${parameter.label}'
                    : '允许职责、环境或副本成员覆盖${parameter.label}'),
                value: _allowOverrides[parameter.path],
                onChanged: (checked) => setState(
                  () => _allowOverrides[parameter.path] = checked ?? false,
                ),
              ),
            ],
            const SizedBox(height: 12),
            ...affected,
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: ValueKey('save-${widget.keyPrefix}-network:${widget.target.id}'),
          onPressed: preview == null
              ? null
              : () => Navigator.of(context).pop(preview),
          child: const Text('保存网络预算'),
        ),
      ],
    );
  }
}
