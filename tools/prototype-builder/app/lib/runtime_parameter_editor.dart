import 'dart:async';

import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

enum _SettingScope { project, service }

/// 共享整数/开关编辑与覆盖操作；有效性由应用层解析，不在UI复制范围判断。
class RuntimeParameterEditor extends StatefulWidget {
  final BlueprintDocument blueprint;

  /// 为空时编辑整个工程的唯一入口，不显示没有实际消费者的服务覆盖。
  final String? serviceId;
  final EffectiveRuntimeParameter effective;
  final bool invalid;
  final bool reveal;
  final String? inactiveReason;
  final ValueChanged<BlueprintDocument> onChanged;
  const RuntimeParameterEditor({
    super.key,
    required this.blueprint,
    required this.serviceId,
    required this.effective,
    required this.invalid,
    this.reveal = false,
    this.inactiveReason,
    required this.onChanged,
  });

  @override
  State<RuntimeParameterEditor> createState() => RuntimeParameterEditorState();
}

class RuntimeParameterEditorState extends State<RuntimeParameterEditor> {
  final _inputAnchor = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.reveal) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _inputAnchor.currentContext;
        if (mounted && widget.reveal && target != null) {
          Scrollable.ensureVisible(target, alignment: 0.35);
        }
      });
    }
  }

  late final TextEditingController _input = TextEditingController(
    text: _displayValue,
  );
  RuntimeParameterDefinition<Object> get _parameter =>
      widget.effective.parameter;
  List<ConfigValue> _at(_SettingScope scope) => widget.blueprint.configuration
      .where(
        (v) =>
            v.path == _parameter.path &&
            (scope == _SettingScope.project
                ? v.scope == ScopeKind.project &&
                      (v.scopeRef == null ||
                          v.scopeRef == widget.blueprint.project.id)
                : widget.serviceId != null &&
                      v.scope == ScopeKind.role &&
                      v.scopeRef == widget.serviceId),
      )
      .toList();
  _SettingScope get _scope => _at(_SettingScope.service).isEmpty
      ? _SettingScope.project
      : _SettingScope.service;
  ConfigValue? get _existing => _at(_scope).firstOrNull;
  String get _displayValue =>
      _existing?.value?.toString() ??
      (_existing == null ? '${_parameter.defaultValue}' : '');

  @override
  void didUpdateWidget(covariant RuntimeParameterEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_input.text != _displayValue) _input.text = _displayValue;
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _replace(_SettingScope scope, ConfigValue? replacement) {
    final removed = _at(scope).toSet();
    final json = widget.blueprint.toJson();
    json['configuration'] = [
      for (final value in widget.blueprint.configuration)
        if (!removed.contains(value)) value.toJson(),
      if (replacement != null) replacement.toJson(),
    ];
    final candidate = BlueprintDocument.fromJson(json);
    final targets = _cacheTargets(scope);
    if (targets.isEmpty) {
      widget.onChanged(candidate);
    } else {
      unawaited(_previewCacheImpact(candidate, targets));
    }
  }

  List<String> _cacheTargets(_SettingScope scope) {
    if (!LocalCacheModule.fields.containsKey(_parameter.path)) return const [];
    return [
      for (final module in widget.blueprint.architecture.moduleInstances)
        if (module.definitionRef == LocalCacheModule.definitionRef &&
            module.providerRef == LocalCacheModule.providerRef &&
            (scope == _SettingScope.project ||
                module.ownerRef == widget.serviceId))
          module.id,
    ];
  }

  Future<void> _previewCacheImpact(
    BlueprintDocument candidate,
    List<String> ids,
  ) async {
    final base = widget.blueprint;
    const edit = LocalCacheBatchEdit();
    final path = _parameter.path;
    final LocalCacheBatchPreview previous;
    final LocalCacheBatchPreview preview;
    try {
      previous = edit.preview(base, ids, const {});
      preview = edit.preview(candidate, ids, const {});
    } on FormatException catch (failure) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure.message)));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('预览${_parameter.label}的影响'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final id in ids)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _cacheImpactLine(id, previous, preview, path),
              ),
            for (final issue in preview.diagnostics)
              Text(
                issue.explanation,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('apply-shared-cache-impact'),
            onPressed: preview.diagnostics.isEmpty
                ? () => Navigator.pop(context, true)
                : null,
            child: const Text('应用共享配置'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true && identical(widget.blueprint, base)) {
      widget.onChanged(candidate);
    }
  }

  Widget _cacheImpactLine(
    String id,
    LocalCacheBatchPreview previous,
    LocalCacheBatchPreview preview,
    String path,
  ) {
    final from = previous.instances[id]?.before[path];
    final to = preview.instances[id]?.before[path];
    final module = widget.blueprint.architecture.moduleInstances.singleWhere(
      (item) => item.id == id,
    );
    final unit = _parameter.unit ?? '';
    final same = from?.value == to?.value && from?.source == to?.source;
    return Text(
      '${module.name} · $id\n'
      '${from?.value ?? '待修正'}$unit · ${from?.source ?? '无'} → '
      '${to?.value ?? '待修正'}$unit · ${to?.source ?? '无'}'
      '${same ? '（生效值与来源相同）' : ''}',
    );
  }

  Future<void> _editSharedCacheValue() async {
    final base = widget.blueprint;
    final field = LocalCacheModule.fields[_parameter.path]!;
    final form = GlobalKey<FormState>();
    var input = _displayValue;
    final edited = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('修改${field.label}'),
        content: Form(
          key: form,
          child: TextFormField(
            key: const ValueKey('shared-cache-parameter-input'),
            initialValue: input,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(suffixText: field.unit),
            onChanged: (raw) => input = raw,
            validator: (raw) {
              final number = int.tryParse(raw?.trim() ?? '', radix: 10);
              return number != null && field.accepts(number)
                  ? null
                  : '请输入${field.valueDescription}。';
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(context, input.trim());
              }
            },
            child: const Text('预览影响'),
          ),
        ],
      ),
    );
    if (mounted && edited != null && identical(widget.blueprint, base)) {
      _write(edited);
    }
  }

  void _write(String raw, {bool? allowOverride, _SettingScope? scope}) {
    final selected = scope ?? _scope;
    final existing = _at(selected).firstOrNull;
    _replace(
      selected,
      ConfigValue(
        path: _parameter.path,
        type: _parameter.type,
        value: _parameter.type == 'bool'
            ? (raw == 'true'
                  ? true
                  : raw == 'false'
                  ? false
                  : raw)
            : int.tryParse(raw) ?? raw,
        unit: _parameter.unit,
        source: 'workbench.service-configuration',
        sourceChain: existing?.sourceChain ?? const [],
        scope: selected == _SettingScope.project
            ? ScopeKind.project
            : ScopeKind.role,
        scopeRef: selected == _SettingScope.project
            ? widget.blueprint.project.id
            : widget.serviceId,
        allowOverride:
            widget.serviceId != null &&
            (allowOverride ?? existing?.allowOverride ?? true),
      ),
    );
  }

  String _humanValue(Object value) =>
      value is bool ? (value ? '启用' : '关闭') : '$value';

  String _sourceName(String source) => source == 'catalog.default'
      ? '目录默认'
      : source.startsWith('project:')
      ? '项目默认'
      : source.startsWith('role:')
      ? '当前服务覆盖'
      : '待核对来源';

  @override
  Widget build(BuildContext context) {
    final parameter = _parameter;
    final current = _existing;
    final scope = _scope;
    final previewCacheUpdate = _cacheTargets(scope).isNotEmpty;
    return ExpansionTile(
      key: ValueKey('parameter:${parameter.path}'),
      initiallyExpanded: widget.reveal,
      title: Text(parameter.label),
      subtitle: Text(
        widget.invalid
            ? '存在无效或冲突的设置，修正后才能确认最终值。'
            : '最终值：${_humanValue(widget.effective.value)}${parameter.unit ?? ''} · ${_sourceName(widget.effective.source)}',
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        if (widget.inactiveReason case final reason?) Text(reason),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(parameter.description),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            parameter.type == 'bool'
                ? '默认 ${_humanValue(parameter.defaultValue)}；启用或关闭，启动时读取。'
                : '默认 ${parameter.defaultValue}${parameter.unit ?? ''}；范围 ${parameter.minimum}–${parameter.maximum}${parameter.unit ?? ''}；启动时读取。',
          ),
        ),
        const SizedBox(height: 12),
        if (widget.serviceId != null)
          DropdownButtonFormField<_SettingScope>(
            key: ValueKey('parameter-scope:${parameter.path}:$scope'),
            initialValue: scope,
            decoration: const InputDecoration(labelText: '这项参数如何设置'),
            items: const [
              DropdownMenuItem(
                value: _SettingScope.project,
                child: Text('沿用项目默认'),
              ),
              DropdownMenuItem(
                value: _SettingScope.service,
                child: Text('为当前服务单独设置'),
              ),
            ],
            onChanged: (value) {
              if (value == null || value == scope) return;
              if (value == _SettingScope.project) {
                _replace(_SettingScope.service, null);
              } else {
                _write(
                  '${widget.effective.value}',
                  scope: _SettingScope.service,
                );
              }
            },
          ),
        if (widget.serviceId == null)
          const Text('这项配置应用到整个工程的唯一HTTP入口，所有数据域共享该预算。')
        else if (scope == _SettingScope.project)
          const Text('修改项目默认会应用到所有沿用该值的服务。切回项目默认会移除当前服务的覆盖设置。'),
        if (_at(scope).length > 1)
          const Text('这个位置存在重复设置；修改数值会将此处合并为一项，其他位置保持原样。'),
        KeyedSubtree(
          key: _inputAnchor,
          child: parameter.type == 'bool'
              ? SwitchListTile(
                  key: ValueKey('parameter-input:${parameter.path}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    scope == _SettingScope.project ? '项目默认启用' : '当前服务启用',
                  ),
                  subtitle: widget.invalid
                      ? const Text('存在无效或冲突的设置，请检查配置来源。')
                      : null,
                  value: _displayValue == 'true',
                  onChanged: (value) => _write('$value'),
                )
              : TextField(
                  key: ValueKey('parameter-input:${parameter.path}'),
                  controller: _input,
                  readOnly: previewCacheUpdate,
                  obscureText: current?.sensitive ?? false,
                  decoration: InputDecoration(
                    labelText: scope == _SettingScope.project
                        ? '项目默认值'
                        : '当前服务的值',
                    suffixText: parameter.unit,
                    suffixIcon: previewCacheUpdate
                        ? IconButton(
                            key: ValueKey('edit-shared-cache:${parameter.path}'),
                            onPressed: _editSharedCacheValue,
                            tooltip: '编辑并预览实例影响',
                            icon: const Icon(Icons.edit_outlined),
                          )
                        : null,
                    errorText: widget.invalid
                        ? '请按范围填写整数，并修正上方冲突。空值不会解释为零。'
                        : null,
                  ),
                  keyboardType: TextInputType.number,
                  onChanged: (value) => _write(value),
                ),
        ),
        if (scope == _SettingScope.project) ...[
          if (widget.serviceId != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('允许各服务单独覆盖这个项目值'),
              value: current?.allowOverride ?? true,
              onChanged: (value) => _write(_input.text, allowOverride: value),
            ),
          TextButton(
            onPressed: () => _replace(_SettingScope.project, null),
            child: const Text('还原目录默认值'),
          ),
        ],
        ExpansionTile(
          title: const Text('参数与来源详情'),
          children: [
            ListTile(
              title: const Text('稳定参数标识'),
              subtitle: Text(parameter.path),
            ),
            ListTile(
              title: const Text('优先级与来源链'),
              subtitle: Text(widget.effective.sourceChain.join(' → ')),
            ),
          ],
        ),
      ],
    );
  }
}
