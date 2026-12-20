import 'package:flutter/material.dart';

import 'workbench_input.dart';

/// 菜单展示用途和将写入的原始值，保存仍走原字段的 onChanged 和校验。
typedef InputOption = ({String label, String value});

enum InputListFormat { fields, codes }

/// 单值可以随时改写，多值仅追加。外部控制器仍由原编辑器管理。
class PresetInput extends StatefulWidget {
  final String id;
  final String initial;
  final TextEditingController? controller;
  final InputDecoration decoration;
  final List<InputOption> options;
  final ValueChanged<String> onChanged;
  final FormFieldValidator<String>? validator;
  final bool requiredValue;
  final TextInputType? keyboardType;
  final InputListFormat? list;
  final Future<String?> Function(BuildContext, String)? addCustom;

  PresetInput({
    required this.id,
    required this.decoration,
    required this.options,
    required this.onChanged,
    this.initial = '',
    this.controller,
    this.requiredValue = false,
    this.validator,
    this.keyboardType,
    this.list,
    this.addCustom,
  }) : super(key: ValueKey('preset-input:$id'));

  @override
  State<PresetInput> createState() => _PresetInputState();
}

class _PresetInputState extends State<PresetInput> {
  TextEditingController? _local;
  final _focus = FocusNode();
  TextEditingController get _text =>
      widget.controller ??
      (_local ??= TextEditingController(text: widget.initial));
  String? _previous;
  String? _applied;
  String? _custom;

  @override
  void didUpdateWidget(PresetInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller || _applied != _text.text) {
      _forgetChoice();
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _local?.dispose();
    super.dispose();
  }

  void _forgetChoice() {
    _previous = _applied = _custom = null;
  }

  void _write(String value, {bool restore = false}) {
    if (!mounted) return;
    final before = _text.text;
    if (restore) {
      _forgetChoice();
    } else {
      _previous = before;
      _applied = value;
      if (widget.list == null &&
          before.trim().isNotEmpty &&
          !widget.options.any((item) => item.value == before)) {
        _custom = before;
      }
    }
    _text.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    if (before != value) widget.onChanged(value);
    if (mounted) setState(() {});
  }

  void _edit() {
    final custom = _custom;
    if (custom != null) _write(custom, restore: true);
    if (!mounted) return;
    _focus.requestFocus();
    if (widget.list == null) {
      _text.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _text.text.length,
      );
    } else {
      _text.selection = TextSelection.collapsed(offset: _text.text.length);
    }
  }

  // 已有同名字段（包括手写的其他类型）优先，不重排或重写原始文本。
  String? _next(String option) {
    final current = _text.text;
    final format = widget.list;
    if (format == null) return current == option ? null : option;
    final fields = format == InputListFormat.fields;
    final split = fields ? '\n' : ',';
    String identity(String value) =>
        fields ? value.split(':').first.trim() : value.trim();
    final present = current
        .split(split)
        .map(identity)
        .where((v) => v.isNotEmpty)
        .toSet();
    final additions = option
        .split(split)
        .where((v) => present.add(identity(v)))
        .toList();
    if (additions.isEmpty) return null;
    final delimiter = fields ? '\n' : ', ';
    final join =
        current.trim().isEmpty ||
            current.endsWith(split) ||
            (!fields && current.trimRight().endsWith(','))
        ? ''
        : delimiter;
    return '$current$join${additions.join(delimiter)}';
  }

  Future<void> _customField() async {
    final value = await widget.addCustom!(context, _text.text);
    if (!mounted || value == null) return;
    final next = _next(value);
    if (next != null) _write(next);
  }

  List<PopupMenuEntry<VoidCallback>> _menu(BuildContext context) {
    final theme = Theme.of(context);
    return [
      if (widget.addCustom != null)
        _action('add', '自定义字段…', Icons.add, _customField),
      _action(
        'custom',
        _custom == null ? '自定义输入' : '恢复自定义输入',
        Icons.edit_outlined,
        _edit,
      ),
      if (_previous case final previous? when previous != _custom)
        _action(
          'undo',
          '撤销上次选择',
          Icons.undo,
          () => _write(previous, restore: true),
        ),
      if (widget.options.isNotEmpty) const PopupMenuDivider(),
      for (final item in widget.options)
        _OptionItem(
          id: widget.id,
          item: item,
          next: _next(item.value),
          theme: theme,
          commit: _write,
        ),
    ];
  }

  PopupMenuItem<VoidCallback> _action(
    String action,
    String label,
    IconData icon,
    VoidCallback select,
  ) => PopupMenuItem(
    key: ValueKey('preset-$action:${widget.id}'),
    value: select,
    child: Row(
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 10),
        Flexible(child: Text(label)),
      ],
    ),
  );

  Future<void> _openOptions() async {
    // 在弹窗和属性栏旁有空间时，将列表放在字段外侧，方便对照原值。
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final field = context.findRenderObject()! as RenderBox;
    final rect =
        field.localToGlobal(Offset.zero, ancestor: overlay) & field.size;
    const width = 264.0;
    final right = overlay.size.width - rect.right >= width + 20;
    final left = !right && rect.left >= width + 20;
    final x = right
        ? rect.right + 12
        : left
        ? rect.left - width - 12
        : rect.right - width;
    final y = right || left ? rect.top : rect.bottom;
    final action = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromSize(
        Rect.fromLTWH(x, y, width, 0),
        overlay.size,
      ),
      constraints: const BoxConstraints.tightFor(width: width),
      items: _menu(context),
    );
    if (mounted) action?.call();
  }

  Widget _button() => Tooltip(
    message: '${widget.decoration.labelText} · 常用选项和自定义输入',
    child: TextButton(
      key: ValueKey('preset-menu:${widget.id}'),
      style: TextButton.styleFrom(
        minimumSize: const Size(40, 40),
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
      onPressed: _openOptions,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.keyboardType != TextInputType.number)
            Text(
              widget.list == null ? '常用' : '添加',
              style: const TextStyle(fontSize: 13),
            ),
          const Icon(Icons.arrow_drop_down),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final decoration = pendingInput(
      context,
      widget.decoration.copyWith(suffixIcon: _button()),
      pending: widget.requiredValue && _text.text.trim().isEmpty,
    );
    final key = ValueKey(widget.id);
    void changed(String value) {
      _forgetChoice();
      widget.onChanged(value);
      if (mounted && widget.requiredValue) setState(() {});
    }

    if (widget.controller != null) {
      return TextField(
        key: key,
        controller: _text,
        focusNode: _focus,
        keyboardType: widget.keyboardType,
        decoration: decoration,
        onChanged: changed,
      );
    }
    return TextFormField(
      key: key,
      controller: _text,
      focusNode: _focus,
      keyboardType: widget.keyboardType,
      maxLines: widget.list == InputListFormat.fields ? 3 : 1,
      decoration: decoration,
      validator: widget.validator,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      onChanged: changed,
    );
  }
}

class _OptionItem extends PopupMenuItem<VoidCallback> {
  _OptionItem({
    required String id,
    required InputOption item,
    required String? next,
    required ThemeData theme,
    required ValueChanged<String> commit,
  }) : super(
         key: ValueKey('preset-pick:$id:${item.value}'),
         enabled: next != null,
         value: next == null ? null : () => commit(next),
         child: Row(
           children: [
             Expanded(
               child: Padding(
                 padding: const EdgeInsets.symmetric(vertical: 6),
                 child: Column(
                   crossAxisAlignment: CrossAxisAlignment.start,
                   mainAxisSize: MainAxisSize.min,
                   children: [
                     Text(
                       item.label,
                       style: TextStyle(
                         fontWeight: FontWeight.w600,
                         color: next == null
                             ? theme.colorScheme.onSurfaceVariant
                             : theme.colorScheme.onSurface,
                       ),
                     ),
                     if (item.value.isNotEmpty)
                       Text(
                         item.value.replaceAll('\n', ' · '),
                         style: theme.textTheme.bodySmall?.copyWith(
                           color: theme.colorScheme.onSurfaceVariant,
                         ),
                       ),
                   ],
                 ),
               ),
             ),
             if (next == null)
               Icon(Icons.check, size: 17, color: theme.colorScheme.primary),
           ],
         ),
       );
}
