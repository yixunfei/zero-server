import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'message_contract_draft.dart';
import 'workbench_appearance.dart';

/// 打开发起/编辑手写消息契约的表单。
///
/// 目录派生的契约不走这个表单：它们的语义、交付和链路来自业务目录，只允许
/// 在消息列表里调整 deadline 与重试 owner。手写契约没有目录来源，因此必须
/// 在这里一次选定 owner、端点、链路和治理字段，避免存出一个立即被
/// `MESSAGE-02..06` 阻断的半成品。
Future<MessageContractCreation?> showMessageContractForm(
  BuildContext context, {
  required BlueprintDocument blueprint,
  BlueprintObject? contract,
}) => showDialog<MessageContractCreation>(
  context: context,
  builder: (_) =>
      _MessageContractFormDialog(blueprint: blueprint, contract: contract),
);

class _MessageContractFormDialog extends StatefulWidget {
  final BlueprintDocument blueprint;
  final BlueprintObject? contract;

  const _MessageContractFormDialog({required this.blueprint, this.contract});

  @override
  State<_MessageContractFormDialog> createState() =>
      _MessageContractFormDialogState();
}

class _MessageContractFormDialogState
    extends State<_MessageContractFormDialog> {
  late final TextEditingController _name;
  late final TextEditingController _family;
  late final TextEditingController _orderingKey;
  late final TextEditingController _idempotencyKey;
  late final TextEditingController _deadline;
  late final TextEditingController _schemaRef;
  String? _ownerRef;
  late Set<String> _producers;
  late Set<String> _consumers;
  late Set<String> _linkRefs;
  late String _semantic;
  late String _delivery;
  late String _retryOwner;
  late bool _dlq;
  List<String> _issues = const [];

  bool get _editing => widget.contract != null;

  @override
  void initState() {
    super.initState();
    final attributes = widget.contract?.attributes ?? const <String, dynamic>{};
    _name = TextEditingController(text: widget.contract?.name ?? '');
    _family = TextEditingController(
      text: _editing ? _familyOf(widget.contract!.id) : '',
    );
    _orderingKey = TextEditingController(
      text: '${attributes['orderingKey'] ?? ''}',
    );
    _idempotencyKey = TextEditingController(
      text: '${attributes['idempotencyKey'] ?? ''}',
    );
    _deadline = TextEditingController(
      text: '${attributes['deadlineMs'] ?? 3000}',
    );
    _schemaRef = TextEditingController(
      text: '${attributes['schemaRef'] ?? _defaultSchemaRef()}',
    );
    _ownerRef = _stringOrNull(attributes['ownerRef']);
    _producers = _stringList(attributes['producers']).toSet();
    _consumers = _stringList(attributes['consumers']).toSet();
    _linkRefs = _stringList(attributes['linkRefs']).toSet();
    _semantic = '${attributes['semantic'] ?? 'command'}';
    _delivery = '${attributes['delivery'] ?? 'at-least-once'}';
    _retryOwner = '${attributes['retryOwner'] ?? 'producer'}';
    _dlq = attributes['dlq'] == true;
    _syncRetryOwner();
  }

  @override
  void dispose() {
    _name.dispose();
    _family.dispose();
    _orderingKey.dispose();
    _idempotencyKey.dispose();
    _deadline.dispose();
    _schemaRef.dispose();
    super.dispose();
  }

  ArchitectureBlueprint get _architecture => widget.blueprint.architecture;

  /// 默认把 schemaRef 指向蓝图里的内部协议；没有协议时留空，由表单提示。
  String _defaultSchemaRef() {
    final protocols = _architecture.protocols;
    final protocol =
        protocols.where((item) => item.id == 'protocol.internal').firstOrNull ??
        protocols.firstOrNull;
    if (protocol == null) return '';
    final version = protocol.attributes['version'] ?? '1';
    return '${protocol.id}@$version';
  }

  List<String> get _retryOwnerOptions {
    final endpoints = [
      for (final role in _architecture.roles)
        if (_producers.contains(role.id) || _consumers.contains(role.id))
          role.id,
    ];
    return [...endpoints, ...retryOwnerLiterals];
  }

  void _syncRetryOwner() {
    if (!_retryOwnerOptions.contains(_retryOwner)) _retryOwner = 'producer';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(_editing ? '编辑手写消息契约' : '新增消息契约'),
    content: SizedBox(
      width: 640,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _identity(),
            const SizedBox(height: 12),
            _owner(),
            const SizedBox(height: 12),
            _roleChips('生产者', _producers, 'producer'),
            const SizedBox(height: 10),
            _roleChips('消费者', _consumers, 'consumer'),
            const SizedBox(height: 10),
            _linkChips(),
            const SizedBox(height: 12),
            _semantics(),
            const SizedBox(height: 12),
            _governance(),
            if (_issues.isNotEmpty) ...[
              const SizedBox(height: 10),
              _issuePanel(),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: Text(_editing ? '保存契约' : '创建契约')),
    ],
  );

  Widget _identity() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextField(
        key: const ValueKey('message-draft-name'),
        controller: _name,
        decoration: const InputDecoration(
          labelText: '显示名',
          helperText: '只影响阅读；引用和生成物使用消息 ID。',
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        key: const ValueKey('message-draft-family'),
        controller: _family,
        enabled: !_editing,
        decoration: InputDecoration(
          labelText: '消息 ID',
          prefixText: _editing ? null : 'message.',
          helperText: _editing
              ? 'ID 是稳定引用，创建后不在这里改号；需要换 ID 请删除后重建。'
              : '小写字母、数字和下划线，例如 actor_state；完整 ID 为 message.<ID>。',
        ),
      ),
    ],
  );

  Widget _owner() => DropdownButtonFormField<String>(
    initialValue: _ownerRef,
    decoration: const InputDecoration(
      labelText: '语义 owner',
      helperText: '消息契约拥有语义；owner 只回答“谁定义并维护这条契约”。',
    ),
    hint: const Text('选择角色'),
    items: [
      for (final role in _architecture.roles)
        DropdownMenuItem(
          value: role.id,
          child: Text('${role.name} · ${role.id}'),
        ),
    ],
    onChanged: (value) => setState(() => _ownerRef = value),
  );

  Widget _roleChips(String label, Set<String> selected, String kind) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '$label · ${selected.length} 个',
        style: TextStyle(
          fontSize: 11,
          color: context.workbenchColors.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 4),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final role in _architecture.roles)
            FilterChip(
              key: ValueKey('message-$kind-${role.id}'),
              label: Text(role.name),
              selected: selected.contains(role.id),
              onSelected: (value) => setState(() {
                if (value) {
                  selected.add(role.id);
                } else {
                  selected.remove(role.id);
                }
                _syncRetryOwner();
              }),
            ),
        ],
      ),
      const SizedBox(height: 3),
      Text(
        selected.isEmpty
            ? '未选择：$label端缺失会被 MESSAGE-02 阻断。'
            : selected.join('、'),
        style: TextStyle(
          fontSize: 9.5,
          color: context.workbenchColors.onSurfaceVariant,
        ),
      ),
    ],
  );

  Widget _linkChips() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '承载链路 · ${_linkRefs.length} 条',
        style: TextStyle(
          fontSize: 11,
          color: context.workbenchColors.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 4),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final link in _architecture.links)
            FilterChip(
              key: ValueKey('message-link-${link.id}'),
              label: Text(link.name),
              selected: _linkRefs.contains(link.id),
              onSelected: (value) => setState(() {
                if (value) {
                  _linkRefs.add(link.id);
                } else {
                  _linkRefs.remove(link.id);
                }
              }),
            ),
        ],
      ),
      const SizedBox(height: 3),
      Text(
        _linkRefs.isEmpty
            ? '未选择：链路只负责传输，但每条消息至少需要一条承载链路。'
            : _linkRefs.join('、'),
        style: TextStyle(
          fontSize: 9.5,
          color: context.workbenchColors.onSurfaceVariant,
        ),
      ),
    ],
  );

  Widget _semantics() => Row(
    children: [
      Expanded(
        child: DropdownButtonFormField<String>(
          initialValue: _semantic,
          decoration: const InputDecoration(labelText: '消息语义'),
          items: [
            for (final semantic in messageSemantics)
              DropdownMenuItem(value: semantic, child: Text(semantic)),
          ],
          onChanged: (value) => setState(() => _semantic = value ?? _semantic),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: DropdownButtonFormField<String>(
          initialValue: _delivery,
          decoration: const InputDecoration(labelText: '交付保证'),
          items: [
            for (final delivery in messageDeliveries)
              DropdownMenuItem(value: delivery, child: Text(delivery)),
          ],
          onChanged: (value) => setState(() => _delivery = value ?? _delivery),
        ),
      ),
    ],
  );

  Widget _governance() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('message-draft-ordering'),
              controller: _orderingKey,
              decoration: const InputDecoration(
                labelText: 'orderingKey（可选）',
                helperText: '按业务键保序，例如 userId、roomId。',
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              key: const ValueKey('message-draft-idempotency'),
              controller: _idempotencyKey,
              decoration: const InputDecoration(
                labelText: 'idempotencyKey（可选）',
                helperText: '命令按此键去重；事件由消费端去重。',
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('message-draft-deadline'),
              controller: _deadline,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'deadlineMs',
                helperText: '超时后进入未知结果，由重试 owner 处理。',
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: '重试 owner',
                helperText: '只能有一个；可来自端点角色或显式字面量。',
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  key: const ValueKey('message-draft-retry-owner'),
                  value: _retryOwner,
                  isExpanded: true,
                  isDense: true,
                  items: [
                    for (final option in _retryOwnerOptions)
                      DropdownMenuItem(value: option, child: Text(option)),
                  ],
                  onChanged: (value) =>
                      setState(() => _retryOwner = value ?? _retryOwner),
                ),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      TextField(
        key: const ValueKey('message-draft-schema'),
        controller: _schemaRef,
        decoration: InputDecoration(
          labelText: 'schemaRef',
          helperText: _architecture.protocols.isEmpty
              ? '蓝图还没有协议对象；先确定协议，再填写引用。'
              : '引用蓝图中的协议与版本，例如 protocol.internal@1。',
        ),
      ),
      const SizedBox(height: 2),
      SwitchListTile(
        value: _dlq,
        contentPadding: EdgeInsets.zero,
        dense: true,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('死信队列', style: TextStyle(fontSize: 12)),
        subtitle: const Text(
          '消费失败进入死信，由人工或补偿任务处理；不自动重复非幂等命令。',
          style: TextStyle(fontSize: 10),
        ),
        onChanged: (value) => setState(() => _dlq = value),
      ),
    ],
  );

  Widget _issuePanel() => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
    decoration: BoxDecoration(
      color: context.workbenchColors.errorContainer,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: context.workbenchWarning.withValues(alpha: .4)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '还不能创建',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: context.workbenchWarning,
          ),
        ),
        const SizedBox(height: 4),
        for (final issue in _issues)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              '· $issue',
              style: TextStyle(
                fontSize: 10.5,
                color: context.workbenchColors.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
      ],
    ),
  );

  void _save() {
    final result = MessageContractDraftBuilder.build(
      draft: MessageContractDraft(
        family: _family.text,
        name: _name.text,
        ownerRef: _ownerRef,
        producers: _ordered(_producers, _architecture.roles),
        consumers: _ordered(_consumers, _architecture.roles),
        linkRefs: _ordered(_linkRefs, _architecture.links),
        semantic: _semantic,
        delivery: _delivery,
        deadlineMs: int.tryParse(_deadline.text.trim()),
        retryOwner: _retryOwner,
        schemaRef: _schemaRef.text,
        orderingKey: _orderingKey.text,
        idempotencyKey: _idempotencyKey.text,
        dlq: _dlq,
      ),
      architecture: _architecture,
      replacingId: widget.contract?.id,
    );
    if (!result.isSuccess) {
      setState(() => _issues = result.issues);
      return;
    }
    Navigator.pop(context, result.creation);
  }
}

/// 选中项按架构对象顺序排序，保证同一选择得到同一份蓝图。
List<String> _ordered(Set<String> selected, List<BlueprintObject> objects) => [
  for (final object in objects)
    if (selected.contains(object.id)) object.id,
];

String _familyOf(String id) =>
    id.startsWith('message.') ? id.substring('message.'.length) : id;

String? _stringOrNull(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

List<String> _stringList(Object? value) => [
  if (value is List)
    for (final item in value)
      if (item.toString().trim().isNotEmpty) item.toString(),
];
