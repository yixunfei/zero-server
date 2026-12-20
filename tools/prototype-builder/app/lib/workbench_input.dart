import 'package:flutter/material.dart';

import 'workbench_appearance.dart';

/// 仅在已知缺少必需值时提示。保留原有字段标签、帮助、恢复按钮和校验规则。
InputDecoration pendingInput(
  BuildContext context,
  InputDecoration decoration, {
  required bool pending,
  bool choice = false,
}) {
  if (!pending || !decoration.enabled || decoration.errorText != null) {
    return decoration;
  }
  final accent = context.workbenchWarning;
  return decoration.copyWith(
    filled: true,
    fillColor: context.workbenchPending,
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(7),
      borderSide: BorderSide(color: accent, width: 1.5),
    ),
    suffixIcon: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.only(left: 8, right: choice ? 2 : 10),
          child: Text(
            choice ? '待选择' : '待填写',
            style: TextStyle(
              color: accent,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (choice) Icon(Icons.arrow_drop_down, color: accent),
        ?decoration.suffixIcon,
      ],
    ),
  );
}

/// 弹窗的临时值仍由原表单持有。仅跨越空值边界时更新待填样式。
Widget requiredTextInput({
  required Key key,
  required String label,
  required String initial,
  required ValueChanged<String> onChanged,
  bool autofocus = false,
  TextInputType? keyboardType,
  FormFieldValidator<String>? validator,
  ValueChanged<String>? onFieldSubmitted,
}) {
  var empty = initial.trim().isEmpty;
  return StatefulBuilder(
    key: ValueKey(key),
    builder: (context, update) => TextFormField(
      key: key,
      initialValue: initial,
      autofocus: autofocus,
      keyboardType: keyboardType,
      validator: validator,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      onFieldSubmitted: onFieldSubmitted,
      decoration: pendingInput(
        context,
        InputDecoration(labelText: label),
        pending: empty,
      ),
      onChanged: (text) {
        onChanged(text);
        final next = text.trim().isEmpty;
        if (next != empty) update(() => empty = next);
      },
    ),
  );
}

/// 提示带有状态图标和实时播报，避免只靠文字颜色传达状态。
class WorkbenchNotice extends StatelessWidget {
  final String message;
  final bool error;
  const WorkbenchNotice(this.message, {super.key, this.error = false});

  @override
  Widget build(BuildContext context) {
    final colors = context.workbenchColors;
    final accent = error ? colors.error : context.workbenchWarning;
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: error ? colors.errorContainer : context.workbenchPending,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: accent),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              error ? Icons.error_outline : Icons.info_outline,
              size: 19,
              color: accent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 长表单独立滚动，保存失败的原因固定在操作按钮上方。
class WorkbenchDialogBody extends StatelessWidget {
  final Widget child;
  final String? error;
  const WorkbenchDialogBody({super.key, required this.child, this.error});

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: child,
        ),
      ),
      if (error != null)
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .16,
          ),
          child: SingleChildScrollView(
            child: WorkbenchNotice(error!, error: true),
          ),
        ),
    ],
  );
}
