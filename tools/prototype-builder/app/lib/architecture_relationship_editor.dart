import 'dart:convert';

import 'package:flutter/material.dart';
import 'draft_session.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_interface_fields.dart';
import 'legacy_read_only_call_migration_dialog.dart';
import 'relationship_endpoint_fields.dart';
import 'service_call_editor.dart';

/// 关系的暂存输入、提交区和滚动内容共享同一个生命周期。
class ArchitectureRelationshipEditor extends StatefulWidget {
  final BlueprintDocument blueprint;
  final RelationshipEnds initialEnds;
  final String? broker;
  final ArchitectureInterface? initialType;
  final BlueprintObject? link;
  final ServiceCallLink? savedCall;
  final bool focusBroker;
  final Widget? notice;
  final Widget? savedSettings;
  final ValueChanged<BlueprintDocument> onSaved;
  final VoidCallback onCancel;
  final VoidCallback? onRemove;

  const ArchitectureRelationshipEditor({
    super.key,
    required this.blueprint,
    required this.initialEnds,
    this.broker,
    this.initialType,
    this.link,
    this.savedCall,
    this.focusBroker = false,
    this.notice,
    this.savedSettings,
    required this.onSaved,
    required this.onCancel,
    this.onRemove,
  });

  @override
  ArchitectureRelationshipEditorState createState() =>
      ArchitectureRelationshipEditorState();
}

class ArchitectureRelationshipEditorState
    extends State<ArchitectureRelationshipEditor> {
  final _scroll = ScrollController();
  var _call = GlobalKey<ServiceCallFieldsState>();
  var _direct = GlobalKey<ArchitectureInterfaceFieldsState>();
  late RelationshipEnds _ends = widget.initialEnds;
  late ArchitectureInterface? _type = _savedType;
  bool _edited = false;
  bool _persistenceBlocked = false;
  bool _confirming = false;
  bool _savedSuccessfully = false;
  String? _error;

  ArchitectureInterface? get _savedType => widget.link == null
      ? widget.initialType
      : ArchitectureInterface.read(widget.link!);

  @override
  void didUpdateWidget(covariant ArchitectureRelationshipEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialEnds != widget.initialEnds ||
        oldWidget.broker != widget.broker ||
        oldWidget.initialType != widget.initialType ||
        (!identical(oldWidget.link, widget.link) &&
            jsonEncode(oldWidget.link?.toJson()) !=
                jsonEncode(widget.link?.toJson()))) {
      _reset(widget.initialEnds, _savedType);
    }
  }

  void _reset(RelationshipEnds ends, ArchitectureInterface? type) {
    _call = GlobalKey();
    _direct = GlobalKey();
    _ends = ends;
    _type = type;
    _error = null;
    _edited = false;
    _persistenceBlocked = false;
  }

  bool get hasUncommittedRelationship => widget.link == null || _edited;

  bool canWriteBlueprint() {
    if (!hasUncommittedRelationship) return true;
    if (!_persistenceBlocked) setState(() => _persistenceBlocked = true);
    return false;
  }

  void revealConfiguration() {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// 导航、替换或删除前显式处理正在编辑的关系。
  Future<bool> confirmDiscard({bool offerApply = false}) async {
    if (!hasUncommittedRelationship) return true;
    if (_confirming) return false;
    _confirming = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('放弃未保存的关系设置？'),
        content: const Text('可以继续编辑并保存，也可以放弃这次修改后继续。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('继续编辑'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('放弃修改'),
          ),
          if (offerApply)
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('应用并继续'),
            ),
        ],
      ),
    );
    _confirming = false;
    if (!mounted || discard == null) return false;
    if (discard) {
      _savedSuccessfully = false;
      _save();
      return _savedSuccessfully;
    }
    setState(() => _reset(widget.initialEnds, _savedType));
    return true;
  }

  Future<void> _switchType(ArchitectureInterface? type) async {
    final saved = widget.link;
    final fields = _call.currentState;
    final ends = saved == null
        ? _direct.currentState?.ends ??
              (source: fields?.source, target: fields?.target)
        : widget.initialEnds;
    if (_edited && !await confirmDiscard()) return;
    if (!mounted || !identical(saved, widget.link)) return;
    setState(() {
      _reset(ends, type);
      _edited = saved != null;
    });
  }

  void _save() {
    if (_type == null) {
      _call.currentState?.save();
    } else {
      _direct.currentState?.save();
    }
  }

  void _saved(BlueprintDocument next) {
    _savedSuccessfully = true;
    setState(() {
      if (identical(next, widget.blueprint)) {
        _reset(widget.initialEnds, _savedType);
      } else {
        _error = null;
        _edited = false;
        _persistenceBlocked = false;
      }
    });
    widget.onSaved(next);
  }

  Future<void> _migrateCall(ServiceCallLink call) async {
    final preview = await showLegacyReadOnlyCallMigration(
      context,
      widget.blueprint,
      call,
    );
    if (!mounted || preview == null) return;
    try {
      _saved(preview.accept(widget.blueprint));
    } on FormatException catch (failure) {
      _showValidation(failure.message);
    }
  }

  Future<void> _migrateStateCall(ServiceCallLink call) async {
    try {
      final preview = const LegacyStateCallMigration().preview(
        widget.blueprint,
        linkId: call.id,
      );
      final accepted = await confirmLegacyStateCallMigration(context, preview);
      if (!mounted || !accepted) return;
      _saved(preview.accept(widget.blueprint));
    } on FormatException catch (failure) {
      if (mounted) _showValidation(failure.message);
    }
  }

  void _markEdited() {
    if (!_edited) setState(() => _edited = true);
  }

  void _showValidation(String? message) {
    if (_error != message) setState(() => _error = message);
  }

  @override
  Widget build(BuildContext context) {
    DraftEditNotification.check(context);
    final theme = Theme.of(context);
    final link = widget.link;
    final type = _type;
    final converting = link != null && type != _savedType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            key: ValueKey((link?.id, type == null)),
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ?widget.notice,
                Text(
                  link?.name ?? (type == null ? '新建调用' : '新建直连接口'),
                  style: theme.textTheme.titleMedium,
                ),
                if (link != null)
                  SelectableText(link.id, style: theme.textTheme.bodySmall),
                if (converting)
                  _conversionNotice(type)
                else if (link == null && widget.broker == null)
                  _typeActions(type)
                else if (widget.savedCall case final call?)
                  _savedTypeActions(call),
                const SizedBox(height: 10),
                if (type == null)
                  ServiceCallFields(
                    key: _call,
                    blueprint: widget.blueprint,
                    source: _ends.source,
                    target: _ends.target,
                    broker: widget.broker,
                    link: link,
                    focusBroker: widget.focusBroker,
                    onSaved: _saved,
                    onEdited: _markEdited,
                    onValidation: _showValidation,
                    showActions: false,
                  )
                else
                  ArchitectureInterfaceFields(
                    key: _direct,
                    blueprint: widget.blueprint,
                    initialEnds: _ends,
                    initialType: type,
                    link: link,
                    convertedCall: converting ? widget.savedCall : null,
                    onSaved: _saved,
                    onEdited: _markEdited,
                    onValidation: _showValidation,
                  ),
                if (widget.savedSettings case final settings? when !_edited)
                  settings,
                if (widget.onRemove case final remove?)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const ValueKey('board-remove-link'),
                      onPressed: remove,
                      icon: const Icon(Icons.link_off),
                      label: Text(type == null ? '删除连线' : '删除接口关系'),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_error case final error?)
                Text(error, style: TextStyle(color: theme.colorScheme.error)),
              if (_persistenceBlocked)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    link == null
                        ? '请先保存关系设置，或取消新建关系，再保存草稿或导出蓝图。'
                        : '请先保存关系设置，或还原这次关系编辑，再保存草稿或导出蓝图。',
                  ),
                )
              else if (_edited && _error == null)
                const Text('有未保存的关系设置'),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton(
                    onPressed: _save,
                    child: Text(type == null ? '保存调用' : '保存接口关系'),
                  ),
                  if (link == null)
                    TextButton(
                      onPressed: widget.onCancel,
                      child: const Text('取消'),
                    )
                  else if (_edited)
                    TextButton(
                      onPressed: () => setState(
                        () => _reset(widget.initialEnds, _savedType),
                      ),
                      child: const Text('还原更改'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _conversionNotice(ArchitectureInterface? type) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      type == null
          ? '保存后按所选调用方式接线。原直连的路由、监听、期限和材料设置将由新方式替换。'
          : '保存后按直连配置接线。请填写路由、监听和材料。原 Kafka 绑定、发现和重试配置只适用于原方式。',
      key: const ValueKey('board-relationship-conversion'),
    ),
  );

  Widget _savedTypeActions(ServiceCallLink call) => Wrap(
    spacing: 6,
    children: [
      if (widget.blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion &&
          const LegacyReadOnlyCallMigration().supports(call))
        TextButton(
          key: ValueKey('board-preview-call-migration:${call.id}'),
          onPressed: _edited ? null : () => _migrateCall(call),
          child: const Text('迁移到类型化端口'),
        ),
      if (widget.blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion &&
          const LegacyStateCallMigration().supports(call))
        TextButton(
          key: ValueKey('board-preview-state-call-migration:${call.id}'),
          onPressed: _edited ? null : () => _migrateStateCall(call),
          child: const Text('迁移提交与原结果查询'),
        ),
      if (call.direct != null)
        TextButton(
          onPressed: () => _switchType(null),
          child: const Text('改为同进程或 Kafka 调用'),
        )
      else if (call.canConvertToDirect) ...[
        TextButton(
          onPressed: () => _switchType(ArchitectureInterface.http),
          child: const Text('改为 HTTP / HTTPS 直连'),
        ),
        TextButton(
          onPressed: () => _switchType(ArchitectureInterface.grpc),
          child: const Text('改为 gRPC 直连'),
        ),
      ],
    ],
  );

  Widget _typeActions(ArchitectureInterface? type) => Wrap(
    spacing: 6,
    children: type == null
        ? [
            TextButton(
              onPressed: () => _switchType(ArchitectureInterface.http),
              child: const Text('改为 HTTP 接口规划'),
            ),
            TextButton(
              onPressed: () => _switchType(ArchitectureInterface.grpc),
              child: const Text('改为 gRPC 接口规划'),
            ),
          ]
        : [
            TextButton(
              onPressed: () => _switchType(null),
              child: const Text('改为运行调用'),
            ),
          ],
  );
}
