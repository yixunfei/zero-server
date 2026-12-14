import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 以最近一次成功写入或打开的完整快照为基线。布局参与存盘，但不参与来源审查。
class DraftSession {
  String? _baseline;
  BlueprintDocument? _design;
  String? _designSignature;
  String designSignature(BlueprintDocument document) {
    if (!identical(_design, document)) {
      _designSignature = signature(document);
      _design = document;
    }
    return _designSignature!;
  }

  BlueprintDocument? _document;
  Map<String, dynamic>? _view;
  String? _current;
  DateTime? savedAt;
  bool saving = false;
  bool leaving = false;
  bool staged = false;
  String origin = '新设计';

  String signature(BlueprintDocument doc) =>
      jsonEncode(const BlueprintCodec().normalize(doc));

  String current(
    BlueprintDocument doc,
    Map<String, dynamic> view,
    BlueprintDocument Function() snapshot,
  ) {
    if (!identical(_document, doc) || !identical(_view, view)) {
      _current = view.isEmpty ? designSignature(doc) : signature(snapshot());
      _document = doc;
      _view = view;
    }
    return _current!;
  }

  void open(BlueprintDocument doc, String label, {bool clean = true}) {
    _baseline = clean ? signature(doc) : null;
    origin = label;
    staged = false;
    savedAt = null;
  }

  void saved(BlueprintDocument doc) {
    _baseline = signature(doc);
    savedAt = DateTime.now();
    origin = '已保存';
  }

  bool dirty(String current) => current != _baseline;

  String status(String current) {
    final time = savedAt?.toString().substring(11, 19);
    final state = saving
        ? '正在保存…'
        : dirty(current)
        ? '未保存'
        : origin;
    return [if (staged) '未应用', state, ?time].join(' · ');
  }
}

enum LeaveChoice { save, discard }

Future<LeaveChoice?> askToLeave(BuildContext context, {required bool exit}) =>
    showDialog<LeaveChoice>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(exit ? '退出前保存草稿？' : '替换未保存的设计？'),
        content: const Text('当前设计有尚未保存的修改。保存草稿会保留名称、配置和画板布局。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, LeaveChoice.discard),
            child: Text(exit ? '放弃更改' : '替换当前设计'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, LeaveChoice.save),
            child: Text(exit ? '保存并退出' : '保存并继续'),
          ),
        ],
      ),
    );

/// 编辑器完成本帧构建后再读取真实暂存状态，避免在父级构建期间更新标题。
class DraftEditNotification extends Notification {
  static void check(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) DraftEditNotification().dispatch(context);
    });
  }
}
