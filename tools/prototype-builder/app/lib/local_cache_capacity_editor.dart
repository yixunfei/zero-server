import 'package:flutter/material.dart';
import 'draft_session.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 示例与实例侧栏共用容量字段、覆盖预览和提交规则。
class LocalCacheCapacityEditor extends StatefulWidget {
  static const path = '${serviceLocalCacheParameterPrefix}maxEntries';

  final BlueprintDocument blueprint;
  final String moduleId;
  final int? exampleDefault;
  final VoidCallback? onLocateSource;
  final String? initialInput;
  final ValueChanged<BlueprintDocument> onChanged;

  const LocalCacheCapacityEditor({
    super.key,
    required this.blueprint,
    required this.moduleId,
    this.exampleDefault,
    this.onLocateSource,
    this.initialInput,
    required this.onChanged,
  });

  @override
  State<LocalCacheCapacityEditor> createState() =>
      LocalCacheCapacityEditorState();
}

class LocalCacheCapacityEditorState extends State<LocalCacheCapacityEditor> {
  static const _edit = LocalCacheBatchEdit();
  static final _field = LocalCacheModule.fields[LocalCacheCapacityEditor.path]!;

  final _controller = TextEditingController();
  final _focus = FocusNode(debugLabel: 'local cache capacity');
  late BlueprintDocument _base;
  LocalCacheBatchPreview? _current;
  String? _error;
  bool _confirming = false;

  EffectiveServiceParameter? get _effective =>
      _current?.instances[widget.moduleId]?.before[_field.path];
  bool get hasUncommittedChanges =>
      _effective != null && _controller.text != _effective!.value.toString();

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.initialInput case final input?) _controller.text = input;
  }

  String get input => _controller.text;

  @override
  void didUpdateWidget(covariant LocalCacheCapacityEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.moduleId != oldWidget.moduleId ||
        (!identical(widget.blueprint, oldWidget.blueprint) &&
            !hasUncommittedChanges)) {
      _load();
    }
  }

  void _load() {
    _base = widget.blueprint;
    _current = null;
    _error = null;
    try {
      _current = _edit.preview(_base, [widget.moduleId], const {});
    } on FormatException catch (failure) {
      _error = failure.message;
    }
    _controller.text = _effective?.value.toString() ?? '';
  }

  bool _apply({bool inherit = false}) {
    if (!inherit && !hasUncommittedChanges) return true;
    final value = int.tryParse(_controller.text.trim(), radix: 10);
    if (!inherit && (value == null || !_field.accepts(value))) {
      setState(() => _error = '请输入${_field.valueDescription}。');
      return false;
    }
    try {
      if (!identical(_base, widget.blueprint)) {
        throw const FormatException('设计已更新，请放弃当前输入并重新编辑。');
      }
      final preview = _edit.preview(
        _base,
        [widget.moduleId],
        {_field.path: inherit ? null : value},
      );
      if (preview.diagnostics.isEmpty && !preview.canApply) {
        setState(_load);
        return true;
      }
      final next = preview.accept(widget.blueprint);
      setState(_load);
      widget.onChanged(next);
      return true;
    } on FormatException catch (failure) {
      setState(() => _error = failure.message);
      return false;
    }
  }

  Future<bool> confirmLeave() async {
    if (!hasUncommittedChanges) return true;
    if (_confirming) return false;
    _confirming = true;
    final choice = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('容量有未应用的修改'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('继续编辑'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('放弃修改'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('应用并继续'),
          ),
        ],
      ),
    );
    _confirming = false;
    if (!mounted) return false;
    if (choice == null) {
      _focus.requestFocus();
      return false;
    }
    if (choice) return _apply();
    setState(_load);
    return true;
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    DraftEditNotification.check(context);
    final effective = _effective;
    final error = _error ?? _current?.diagnostics.firstOrNull?.explanation;
    if (effective == null) {
      return Text(error ?? '容量将在模块与配置有效后显示。');
    }
    final overridden = effective.source == 'module:${widget.moduleId}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${widget.moduleId} · 生效值 ${effective.value} ${_field.unit} · 启动时',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Tooltip(
          message: effective.sourceChain.join(' → '),
          child: Text(
            '来源  ${effective.sourceChain.map((source) => switch (source.split(':').first) {
              'catalog.default' => '目录默认',
              'project' => '项目默认',
              'role' => '服务覆盖',
              'module' => '当前实例',
              'deployment' => '进程覆盖',
              'environment' => '环境覆盖',
              _ => source,
            }).join(' → ')}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (!effective.allowsOverride && widget.onLocateSource != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: widget.onLocateSource,
              child: const Text('查看锁定来源'),
            ),
          ),
        const SizedBox(height: 8),
        TextField(
          key: ValueKey('cache-capacity:${widget.moduleId}'),
          controller: _controller,
          focusNode: _focus,
          readOnly: !effective.allowsOverride,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: _field.label,
            suffixText: _field.unit,
            helperText: effective.allowsOverride
                ? _field.valueDescription
                : '由 ${effective.source} 锁定',
            errorText: error,
            errorMaxLines: 3,
          ),
          onChanged: (_) => setState(() => _error = null),
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton.tonal(
              key: ValueKey('apply-cache-capacity:${widget.moduleId}'),
              onPressed: effective.allowsOverride && hasUncommittedChanges
                  ? () => _apply()
                  : null,
              child: const Text('应用'),
            ),
            if (hasUncommittedChanges)
              TextButton(
                key: ValueKey('cancel-cache-capacity:${widget.moduleId}'),
                onPressed: () => setState(_load),
                child: const Text('取消输入'),
              ),
            if (widget.exampleDefault case final exampleDefault?)
              TextButton(
                onPressed:
                    effective.value == exampleDefault && !hasUncommittedChanges
                    ? null
                    : () {
                        if (effective.value == exampleDefault) {
                          setState(_load);
                          return;
                        }
                        _controller.text = exampleDefault.toString();
                        _apply();
                      },
                child: const Text('恢复示例默认值'),
              )
            else if (overridden)
              TextButton(
                onPressed: () => _apply(inherit: true),
                child: const Text('恢复继承'),
              ),
          ],
        ),
      ],
    );
  }
}
