import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'blueprint_editing.dart';
import 'data_region_editor.dart';
import 'message_contract_draft.dart';
import 'message_contract_form_dialog.dart';
import 'role_placement_editing.dart';
import 'server_link_protocol_section.dart';
import 'shared_widgets.dart';
import 'terminology.dart';
import 'workbench_appearance.dart';

/// 架构对象编辑器：对象 ID 与显示名分离，引用由组合层校验。
class ArchitectureGraphEditor extends StatelessWidget {
  final ArchitectureBlueprint architecture;
  final List<ArchitectureCollectionSpec> collections;
  final ValueChanged<ArchitectureBlueprint> onChanged;

  const ArchitectureGraphEditor({
    super.key,
    required this.architecture,
    required this.collections,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // 链路协议只在编辑链路的步骤里出现，避免每个架构页都重复一遍。
      if (collections.any(
        (spec) => spec.collection == ArchitectureCollection.links,
      ))
        ServerLinkProtocolSection(
          architecture: architecture,
          onChanged: onChanged,
        ),
      for (final spec in collections) _collection(context, spec),
      // 数据域的作用域、覆盖区域和写区域必须一起看：放在对象列表之后，
      // 只在数据步骤出现，不在每个架构页重复。
      if (collections.any(
        (spec) => spec.collection == ArchitectureCollection.dataDomains,
      ))
        DataRegionEditor(architecture: architecture, onChanged: onChanged),
    ],
  );

  Widget _collection(BuildContext context, ArchitectureCollectionSpec spec) {
    final objects = BlueprintEditing.objects(architecture, spec.collection);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${spec.label} · ${objects.length} 个',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
              IconButton(
                tooltip: '添加${spec.label}',
                onPressed: () => _edit(context, spec),
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          if (objects.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.workbenchColors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                '还没有${spec.label}。引用该作用域的选项会提示先创建对象。',
                style: TextStyle(
                  color: context.workbenchColors.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
            ),
          for (final object in objects)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                color: context.workbenchColors.surfaceContainer,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: ListTile(
                  dense: true,
                  title: Text(object.name),
                  subtitle: Text(
                    '${object.id} · ${decisionLabel(object.status.decision)} · '
                    '${object.refs.length} 个引用',
                    style: TextStyle(
                      fontSize: 10,
                      color: context.workbenchColors.onSurfaceVariant,
                    ),
                  ),
                  trailing:
                      ArchitecturePortLink.isDeclared(object) ||
                          OperationContract.isDeclared(object)
                      ? const Text('在画板配置')
                      : Wrap(
                          spacing: 0,
                          children: [
                            IconButton(
                              tooltip: '编辑${spec.label}',
                              onPressed: () =>
                                  _edit(context, spec, object: object),
                              icon: const Icon(Icons.edit_outlined, size: 17),
                            ),
                            IconButton(
                              tooltip: _portUses(object.id)
                                  ? '请先在画板解除设计端口引用'
                                  : '删除${spec.label}',
                              onPressed: _portUses(object.id)
                                  ? null
                                  : () => _confirmDelete(context, spec, object),
                              icon: const Icon(Icons.delete_outline, size: 17),
                            ),
                          ],
                        ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  bool _portUses(String id) => architecture.ports.any(
    (port) =>
        port.ownerRef == id ||
        port.transportBindingRef == id ||
        port.contractRef == id,
  );

  Future<void> _confirmDelete(
    BuildContext context,
    ArchitectureCollectionSpec spec,
    BlueprintObject object,
  ) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除${spec.label}？'),
        content: Text(
          '将删除“${object.name}”（${object.id}）。'
          '如果需求、选择或链路仍引用这个对象，组合审查会出现引用诊断。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (accepted != true) return;
    final objects = BlueprintEditing.objects(
      architecture,
      spec.collection,
    ).where((item) => item.id != object.id).toList(growable: false);
    _replace(spec, objects);
  }

  Future<void> _edit(
    BuildContext context,
    ArchitectureCollectionSpec spec, {
    BlueprintObject? object,
  }) async {
    final result = await showDialog<BlueprintObject>(
      context: context,
      builder: (_) => _ArchitectureObjectDialog(
        spec: spec,
        object: object,
        objects: architecture.allObjects,
      ),
    );
    if (result == null) return;
    final objects = [
      ...BlueprintEditing.objects(architecture, spec.collection),
    ];
    final index = objects.indexWhere((item) => item.id == object?.id);
    if (index < 0) {
      objects.add(result);
    } else {
      objects[index] = result;
    }
    _replace(spec, objects);
  }

  void _replace(
    ArchitectureCollectionSpec spec,
    List<BlueprintObject> objects,
  ) {
    onChanged(
      BlueprintEditing.replaceObjects(architecture, spec.collection, objects),
    );
  }
}

class _ArchitectureObjectDialog extends StatefulWidget {
  final ArchitectureCollectionSpec spec;
  final BlueprintObject? object;
  final List<BlueprintObject> objects;

  const _ArchitectureObjectDialog({
    required this.spec,
    required this.object,
    required this.objects,
  });

  @override
  State<_ArchitectureObjectDialog> createState() =>
      _ArchitectureObjectDialogState();
}

class _ArchitectureObjectDialogState extends State<_ArchitectureObjectDialog> {
  late final TextEditingController _id;
  late final TextEditingController _name;
  late final TextEditingController _kind;
  late final TextEditingController _scopeRef;
  late final TextEditingController _refs;
  late final TextEditingController _attributes;
  late final TextEditingController _startAfterRefs;
  late final TextEditingController _readyAfterRefs;
  late ScopeKind _scope;
  late DecisionState _decision;
  String? _error;

  @override
  void initState() {
    super.initState();
    final object = widget.object;
    _id = TextEditingController(text: object?.id ?? _suggestId());
    _name = TextEditingController(text: object?.name ?? '');
    _kind = TextEditingController(text: object?.kind ?? _kindName);
    _scopeRef = TextEditingController(text: object?.scopeRef ?? '');
    _refs = TextEditingController(text: object?.refs.join('\n') ?? '');
    _attributes = TextEditingController(
      text: const JsonEncoder.withIndent(
        '  ',
      ).convert(_advancedAttributes(object)),
    );
    _startAfterRefs = TextEditingController(
      text: _attributeRefs(object, 'startAfterRefs'),
    );
    _readyAfterRefs = TextEditingController(
      text: _attributeRefs(object, 'readyAfterRefs'),
    );
    _scope = object?.scope ?? widget.spec.scope;
    _decision = object?.status.decision ?? DecisionState.pending;
  }

  @override
  void dispose() {
    _id.dispose();
    _name.dispose();
    _kind.dispose();
    _scopeRef.dispose();
    _refs.dispose();
    _attributes.dispose();
    _startAfterRefs.dispose();
    _readyAfterRefs.dispose();
    super.dispose();
  }

  String get _kindName {
    final name = widget.spec.collection.name;
    return name.endsWith('s') ? name.substring(0, name.length - 1) : name;
  }

  bool get _isDeployment =>
      widget.spec.collection == ArchitectureCollection.deployments;

  Map<String, dynamic> _advancedAttributes(BlueprintObject? object) {
    final values = <String, dynamic>{...?object?.attributes};
    if (_isDeployment) {
      values.remove('startAfterRefs');
      values.remove('readyAfterRefs');
    }
    return values;
  }

  String _attributeRefs(BlueprintObject? object, String key) {
    final raw = object?.attributes[key];
    return raw is List
        ? raw.whereType<String>().join('\n')
        : raw is String
        ? raw
        : '';
  }

  String _suggestId() {
    final base = _kindName;
    final ids = widget.objects.map((object) => object.id).toSet();
    var number = 1;
    var value = '$base.$number';
    while (ids.contains(value)) {
      number++;
      value = '$base.$number';
    }
    return value;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.object == null
          ? '新增${widget.spec.label}'
          : '编辑${widget.spec.label}',
    ),
    content: SizedBox(
      width: 580,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(
                labelText: '显示名称',
                helperText: '给人看的名称；可以随时修改，不影响引用。',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _id,
              decoration: const InputDecoration(
                labelText: '稳定 ID',
                helperText: '用于需求、选择和链路引用；建议使用小写点号命名，例如 role.room-owner。',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _kind,
              decoration: const InputDecoration(
                labelText: '对象类型',
                helperText: '标识对象的用途，例如 role、endpoint；默认使用集合名。',
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<ScopeKind>(
              initialValue: _scope,
              decoration: const InputDecoration(labelText: '作用域'),
              items: [
                for (final value in ScopeKind.values)
                  DropdownMenuItem(
                    value: value,
                    child: Text(scopeLabel(value)),
                  ),
              ],
              onChanged: (value) => setState(() => _scope = value ?? _scope),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<DecisionState>(
              initialValue: _decision,
              decoration: const InputDecoration(
                labelText: '设计状态',
                helperText: '只表示你是否确认这个设计；实现和验收状态由目录与生成结果决定。',
              ),
              items: [
                for (final value in DecisionState.values)
                  DropdownMenuItem(
                    value: value,
                    child: Text(decisionLabel(value)),
                  ),
              ],
              onChanged: (value) =>
                  setState(() => _decision = value ?? _decision),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _scopeRef,
              decoration: const InputDecoration(
                labelText: '上级作用域对象 ID（可选）',
                helperText: '例如区服内的实例组可以填写所属区服 ID。',
              ),
            ),
            const SizedBox(height: 8),
            if (_isDeployment) ...[
              TextField(
                controller: _startAfterRefs,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: '启动前等待的部署',
                  helperText: '每行一个部署 ID；等待这些部署的进程启动后，再启动当前部署。',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _readyAfterRefs,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: '就绪前等待的部署',
                  helperText: '每行一个部署 ID；当前进程可先启动，等待这些服务就绪后再接收业务请求。',
                ),
              ),
              const SizedBox(height: 8),
            ],
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                '高级：引用与类型化属性',
                style: TextStyle(
                  fontSize: 12,
                  color: context.workbenchColors.onSurfaceVariant,
                ),
              ),
              children: [
                TextField(
                  controller: _refs,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: '对象引用，每行一个',
                    helperText: '填写其他对象的稳定 ID。',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _attributes,
                  minLines: 4,
                  maxLines: 10,
                  style: const TextStyle(fontFamily: 'Consolas', fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: '类型化属性（JSON 对象）',
                    helperText: '例如端口绑定、资源预算；组合器会读取已知字段。',
                  ),
                ),
              ],
            ),
            if (_error != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _error!,
                  style: TextStyle(color: context.workbenchWarning),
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
      FilledButton(onPressed: _save, child: const Text('保存对象')),
    ],
  );

  void _save() {
    final id = _id.text.trim();
    final name = _name.text.trim();
    if (id.isEmpty || name.isEmpty) {
      setState(() => _error = '稳定 ID 和显示名称为必填项。');
      return;
    }
    if (widget.objects.any(
      (item) => item.id == id && item.id != widget.object?.id,
    )) {
      setState(() => _error = '蓝图中已有相同 ID。');
      return;
    }
    Object? decoded;
    try {
      decoded = jsonDecode(_attributes.text);
    } on FormatException catch (error) {
      setState(() => _error = '属性 JSON 无效：${error.message}');
      return;
    }
    if (decoded is! Map) {
      setState(() => _error = '属性必须是 JSON 对象。');
      return;
    }
    final attributes = Map<String, dynamic>.from(decoded);
    if (_isDeployment) {
      _saveLifecycleRefs(attributes, 'startAfterRefs', _startAfterRefs.text);
      _saveLifecycleRefs(attributes, 'readyAfterRefs', _readyAfterRefs.text);
    }
    final previous = widget.object?.status;
    Navigator.pop(
      context,
      BlueprintObject(
        id: id,
        kind: _kind.text.trim().isEmpty ? _kindName : _kind.text.trim(),
        name: name,
        scope: _scope,
        scopeRef: _scopeRef.text.trim().isEmpty ? null : _scopeRef.text.trim(),
        refs: _readLines(_refs.text),
        attributes: attributes,
        status: ObjectStatus(
          decision: _decision,
          tool: previous?.tool ?? ToolCapabilityState.editable,
          implementation:
              previous?.implementation ?? ImplementationState.absent,
          verification: previous?.verification ?? VerificationState.generatable,
        ),
      ),
    );
  }

  void _saveLifecycleRefs(
    Map<String, dynamic> attributes,
    String key,
    String text,
  ) {
    final refs = _readLines(text).toSet().toList(growable: false);
    if (refs.isEmpty) {
      attributes.remove(key);
    } else {
      attributes[key] = refs;
    }
  }
}

/// 角色放置编辑器：放置是“谁在哪里运行、谁拥有写状态”的权威表达。
///
/// 角色上的 `deploymentRef` 只是兼容视图。对话框保存前会拦下两类“落盘即
/// 错误”的输入：重复放置标识（会覆盖既有放置）和重复活跃写 owner
/// （OWNER-03）。拦截只解释冲突，不替用户改值——合并、改成备副本还是换
/// 作用域仍然由用户决定。
class RolePlacementEditor extends StatelessWidget {
  final BlueprintDocument blueprint;
  final ValueChanged<ArchitectureBlueprint> onChanged;

  const RolePlacementEditor({
    super.key,
    required this.blueprint,
    required this.onChanged,
  });

  static const _ownerModes = <String, String>{
    'active': '活跃写 owner',
    'passive': '备副本 / 只读',
    'shard': '分片 owner',
    'lease': '租约 owner',
    'readModel': '读模型',
    'stateless': '无状态',
  };

  @override
  Widget build(BuildContext context) {
    final placements = blueprint.architecture.placements;
    final diagnostics = _diagnostics();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '角色放置 · ${placements.length} 个',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
              IconButton(
                tooltip: '添加角色放置',
                onPressed:
                    blueprint.architecture.roles.isEmpty ||
                        blueprint.architecture.deployments.isEmpty
                    ? null
                    : () => _edit(context),
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          Text(
            '放置声明角色在哪个部署、哪个作用域运行，以及副本、状态所有权模式和 epoch。'
            '修改会立即进入组合诊断；重复活跃写 owner 不会被自动修复。',
            style: TextStyle(
              color: context.workbenchColors.onSurfaceVariant,
              fontSize: 11,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 6),
          if (placements.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.workbenchColors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                '还没有角色放置。快速开局会为每个角色派生放置；旧蓝图可以在这里补一条。',
                style: TextStyle(
                  color: context.workbenchColors.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
            ),
          for (final placement in placements) _row(context, placement),
          if (diagnostics.isNotEmpty) _ContractDiagnostics(diagnostics),
        ],
      ),
    );
  }

  List<Diagnostic> _diagnostics() => const BlueprintValidator()
      .validate(blueprint)
      .where(
        (diagnostic) =>
            diagnostic.code.startsWith('PLACEMENT-') ||
            diagnostic.code == 'OWNER-03',
      )
      .toList(growable: false);

  Widget _row(BuildContext context, BlueprintObject placement) {
    final attributes = placement.attributes;
    final active = attributes['active'] != false;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: context.workbenchColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  placement.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: '编辑角色放置',
                visualDensity: VisualDensity.compact,
                onPressed: () => _edit(context, placement: placement),
                icon: const Icon(Icons.edit_outlined, size: 16),
              ),
              IconButton(
                tooltip: '删除角色放置',
                visualDensity: VisualDensity.compact,
                onPressed: () => _confirmDelete(context, placement),
                icon: const Icon(Icons.delete_outline, size: 16),
              ),
            ],
          ),
          Text(
            placement.id,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Consolas',
              fontSize: 9,
              color: context.workbenchColors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 12,
            runSpacing: 3,
            children: [
              _field(context, 'roleRef', '${attributes['roleRef'] ?? '未声明'}'),
              _field(
                context,
                'deploymentRef',
                '${attributes['deploymentRef'] ?? '未声明'}',
              ),
              _field(context, 'scopeRef', '${attributes['scopeRef'] ?? '未声明'}'),
              _field(context, 'replicas', '${attributes['replicas'] ?? 1}'),
              _field(
                context,
                'stateOwnerMode',
                '${attributes['stateOwnerMode'] ?? 'stateless'}',
              ),
              _field(context, 'epoch', '${attributes['epoch'] ?? 1}'),
              _field(context, 'active', active ? 'true' : 'false'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _field(BuildContext context, String label, String value) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$label: ',
          style: TextStyle(color: context.workbenchColors.onSurfaceVariant),
        ),
        TextSpan(
          text: value,
          style: TextStyle(color: context.workbenchColors.onSurfaceVariant),
        ),
      ],
    ),
    style: const TextStyle(fontSize: 10),
  );

  Future<void> _edit(BuildContext context, {BlueprintObject? placement}) async {
    final result = await showDialog<BlueprintObject>(
      context: context,
      builder: (_) => _PlacementDialog(
        blueprint: blueprint,
        placement: placement,
        ownerModes: _ownerModes,
      ),
    );
    if (result == null) return;
    final objects = [...blueprint.architecture.placements];
    final index = objects.indexWhere((item) => item.id == placement?.id);
    if (index < 0) {
      objects.add(result);
    } else {
      objects[index] = result;
    }
    final oldRoleRef = placement?.attributes['roleRef']?.toString();
    final newRoleRef = result.attributes['roleRef']?.toString();
    final affectedRoles = {oldRoleRef, newRoleRef}.whereType<String>().toSet();
    if (placement != null) {
      affectedRoles.addAll(
        blueprint.architecture.roles
            .where((role) => _roleReferencesPlacement(role, placement.id))
            .map((role) => role.id),
      );
    }
    onChanged(
      RolePlacementEditing.replace(
        blueprint.architecture,
        objects,
        affectedRoles,
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    BlueprintObject placement,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除角色放置？'),
        content: Text(
          '将删除“${placement.name}”（${placement.id}）的放置声明。角色和部署仍会保留。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final placements = blueprint.architecture.placements
        .where((item) => item.id != placement.id)
        .toList(growable: false);
    final roleRef = placement.attributes['roleRef']?.toString();
    final affectedRoles = {
      for (final role in blueprint.architecture.roles)
        if (role.id == roleRef || _roleReferencesPlacement(role, placement.id))
          role.id,
    };
    onChanged(
      RolePlacementEditing.replace(
        blueprint.architecture,
        placements,
        affectedRoles,
      ),
    );
  }

  bool _roleReferencesPlacement(BlueprintObject role, String placementId) {
    final raw = role.attributes['placements'];
    return role.refs.contains(placementId) ||
        (raw is List && raw.any((value) => value.toString() == placementId));
  }
}

/// 消息契约编辑器：语义、交付、重试 owner 和幂等属于消息，不属于链路。
class MessageContractEditor extends StatelessWidget {
  final BlueprintDocument blueprint;
  final ValueChanged<ArchitectureBlueprint> onChanged;

  const MessageContractEditor({
    super.key,
    required this.blueprint,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final contracts = blueprint.architecture.messageContracts;
    final diagnostics = _diagnostics();
    final canCreate =
        blueprint.architecture.roles.isNotEmpty &&
        blueprint.architecture.links.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '消息契约 · ${contracts.length} 个',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
              IconButton(
                tooltip: canCreate ? '添加消息契约' : '添加消息契约（需要角色和链路）',
                onPressed: canCreate ? () => _create(context) : null,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          Text(
            '消息契约拥有语义、交付、顺序、幂等、deadline、重试 owner、死信和 schema；'
            '链路只负责传输。功能派生的契约在这里只能改 deadline 与重试 owner；'
            '手写契约可以改全部字段，也可以删除。',
            style: TextStyle(
              color: context.workbenchColors.onSurfaceVariant,
              fontSize: 11,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 6),
          if (contracts.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.workbenchColors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                '当前蓝图没有消息契约。在快速开局选择业务功能后会自动派生；'
                '也可以点右上角手写一条，但必须选定 owner、生产者、消费者和承载链路。',
                style: TextStyle(
                  color: context.workbenchColors.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
            ),
          for (final contract in contracts) _row(context, contract),
          if (diagnostics.isNotEmpty) _ContractDiagnostics(diagnostics),
        ],
      ),
    );
  }

  List<Diagnostic> _diagnostics() => const BlueprintValidator()
      .validate(blueprint)
      .where((diagnostic) => diagnostic.code.startsWith('MESSAGE-'))
      .toList(growable: false);

  Widget _row(BuildContext context, BlueprintObject contract) {
    final attributes = contract.attributes;
    final manual = attributes['manual'] == true;
    final producers = _stringList(attributes['producers']);
    final consumers = _stringList(attributes['consumers']);
    final linkRefs = _stringList(attributes['linkRefs']);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: context.workbenchColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${contract.name} · ${contract.id}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (manual)
                Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: StatusPill(
                    text: '手写',
                    color: context.workbenchColors.secondary,
                  ),
                ),
              IconButton(
                tooltip: manual ? '编辑手写消息契约' : '编辑消息契约',
                visualDensity: VisualDensity.compact,
                onPressed: () => manual
                    ? _editManual(context, contract)
                    : _edit(context, contract),
                icon: const Icon(Icons.edit_outlined, size: 16),
              ),
              if (manual)
                IconButton(
                  tooltip: '删除手写消息契约',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _delete(context, contract),
                  icon: const Icon(Icons.delete_outline, size: 16),
                ),
            ],
          ),
          Wrap(
            spacing: 12,
            runSpacing: 3,
            children: [
              _field(context, 'ownerRef', '${attributes['ownerRef'] ?? '未声明'}'),
              _field(context, 'semantic', '${attributes['semantic'] ?? '未声明'}'),
              _field(context, 'delivery', '${attributes['delivery'] ?? '未声明'}'),
              _field(
                context,
                'orderingKey',
                '${attributes['orderingKey'] ?? '—'}',
              ),
              _field(
                context,
                'idempotencyKey',
                '${attributes['idempotencyKey'] ?? '—'}',
              ),
              _field(
                context,
                'deadlineMs',
                '${attributes['deadlineMs'] ?? '未声明'}',
              ),
              _field(
                context,
                'retryOwner',
                '${attributes['retryOwner'] ?? '未声明'}',
              ),
              _field(context, 'dlq', '${attributes['dlq'] ?? false}'),
              _field(
                context,
                'schemaRef',
                '${attributes['schemaRef'] ?? '未声明'}',
              ),
            ],
          ),
          const SizedBox(height: 3),
          _field(
            context,
            'producers → consumers',
            '${producers.join('、')} → ${consumers.join('、')}',
          ),
          _field(
            context,
            'linkRefs',
            linkRefs.isEmpty ? '未声明' : linkRefs.join('、'),
          ),
        ],
      ),
    );
  }

  Widget _field(BuildContext context, String label, String value) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$label: ',
          style: TextStyle(color: context.workbenchColors.onSurfaceVariant),
        ),
        TextSpan(
          text: value,
          style: TextStyle(color: context.workbenchColors.onSurfaceVariant),
        ),
      ],
    ),
    style: const TextStyle(fontSize: 10),
  );

  Future<void> _edit(BuildContext context, BlueprintObject contract) async {
    final result = await showDialog<BlueprintObject>(
      context: context,
      builder: (_) => _MessageContractDialog(contract: contract),
    );
    if (result == null) return;
    final objects = [...blueprint.architecture.messageContracts];
    final index = objects.indexWhere((item) => item.id == contract.id);
    if (index < 0) {
      objects.add(result);
    } else {
      objects[index] = result;
    }
    onChanged(
      BlueprintEditing.replaceObjects(
        blueprint.architecture,
        ArchitectureCollection.messageContracts,
        objects,
      ),
    );
  }

  Future<void> _create(BuildContext context) async {
    final creation = await showMessageContractForm(
      context,
      blueprint: blueprint,
    );
    if (creation == null) return;
    _applyCreation(creation);
  }

  Future<void> _editManual(
    BuildContext context,
    BlueprintObject contract,
  ) async {
    final creation = await showMessageContractForm(
      context,
      blueprint: blueprint,
      contract: contract,
    );
    if (creation == null) return;
    _applyCreation(creation);
  }

  /// 消息与链路反向索引是一条关系的两侧，必须同时写回。
  void _applyCreation(MessageContractCreation creation) {
    final objects = [...blueprint.architecture.messageContracts];
    final index = objects.indexWhere((item) => item.id == creation.contract.id);
    if (index < 0) {
      objects.add(creation.contract);
    } else {
      objects[index] = creation.contract;
    }
    onChanged(
      BlueprintEditing.replaceMany(blueprint.architecture, {
        ArchitectureCollection.messageContracts: objects,
        ArchitectureCollection.links: creation.links,
      }),
    );
  }

  Future<void> _delete(BuildContext context, BlueprintObject contract) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除手写消息契约？'),
        content: Text(
          '将删除 ${contract.name}（${contract.id}），并从承载链路的 messageRefs 中移除它。'
          '功能派生的契约不在这里删除：它们由快速开局的功能选择决定。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    onChanged(
      BlueprintEditing.replaceMany(blueprint.architecture, {
        ArchitectureCollection.messageContracts: [
          for (final item in blueprint.architecture.messageContracts)
            if (item.id != contract.id) item,
        ],
        ArchitectureCollection.links:
            MessageContractDraftBuilder.removeFromLinks(
              blueprint.architecture.links,
              contract.id,
            ),
      }),
    );
  }
}

List<String> _stringList(Object? value) => [
  if (value is List)
    for (final item in value)
      if (item.toString().trim().isNotEmpty) item.toString(),
];

/// 校验诊断：只展示原文，不静默修复。
class _ContractDiagnostics extends StatelessWidget {
  final List<Diagnostic> diagnostics;

  const _ContractDiagnostics(this.diagnostics);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: TechnicalDetailPanel(
      title: '校验诊断（${diagnostics.length}，不会自动修复）',
      icon: Icons.warning_amber_outlined,
      accent: context.workbenchWarning,
      lines: [
        for (final diagnostic in diagnostics)
          '${diagnostic.code} · ${diagnostic.explanation}',
      ],
    ),
  );
}

class _PlacementDialog extends StatefulWidget {
  final BlueprintDocument blueprint;
  final BlueprintObject? placement;
  final Map<String, String> ownerModes;

  const _PlacementDialog({
    required this.blueprint,
    required this.placement,
    required this.ownerModes,
  });

  @override
  State<_PlacementDialog> createState() => _PlacementDialogState();
}

class _PlacementDialogState extends State<_PlacementDialog> {
  late final TextEditingController _epoch;
  late String _ownerMode;
  late bool _active;
  late String? _roleRef;
  late String? _deploymentRef;
  late String? _scopeRef;
  late final TextEditingController _writeDataRefs;
  late final TextEditingController _readDataRefs;
  late bool _limitWriteData;
  late bool _limitReadData;
  String? _error;

  @override
  void initState() {
    super.initState();
    final attributes =
        widget.placement?.attributes ?? const <String, dynamic>{};
    _epoch = TextEditingController(text: '${attributes['epoch'] ?? 1}');
    _ownerMode = '${attributes['stateOwnerMode'] ?? 'active'}';
    _active = attributes['active'] != false;
    _roleRef =
        _stringOrNull(attributes['roleRef']) ??
        widget.blueprint.architecture.roles.firstOrNull?.id;
    _deploymentRef =
        _stringOrNull(attributes['deploymentRef']) ??
        widget.blueprint.architecture.deployments.firstOrNull?.id;
    _scopeRef =
        _stringOrNull(attributes['scopeRef']) ??
        widget.blueprint.architecture.regions.firstOrNull?.id;
    _writeDataRefs = TextEditingController(
      text: _joinRefs(attributes['writeDataRefs']),
    );
    _readDataRefs = TextEditingController(
      text: _joinRefs(attributes['readDataRefs']),
    );
    _limitWriteData = attributes.containsKey('writeDataRefs');
    _limitReadData = attributes.containsKey('readDataRefs');
  }

  @override
  void dispose() {
    _epoch.dispose();
    _writeDataRefs.dispose();
    _readDataRefs.dispose();
    super.dispose();
  }

  String _joinRefs(Object? raw) => raw is List
      ? raw.map((value) => value.toString()).join('\n')
      : raw?.toString() ?? '';

  /// 作用域候选：角色放置按区域作用域定位，只允许 realm 对象。
  List<BlueprintObject> get _scopeCandidates =>
      widget.blueprint.architecture.regions.toList(growable: false);

  @override
  Widget build(BuildContext context) {
    final editing = widget.placement != null;
    final blocking = _blockingReason();
    final message = _error ?? (blocking == null ? null : '保存会被拒绝：$blocking');
    return AlertDialog(
      title: Text(editing ? '编辑角色放置' : '新增角色放置'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (editing) ...[
                Text(
                  widget.placement!.id,
                  style: TextStyle(
                    fontFamily: 'Consolas',
                    fontSize: 11,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              DropdownButtonFormField<String>(
                initialValue: _roleRef,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '角色'),
                items: [
                  for (final role in widget.blueprint.architecture.roles)
                    DropdownMenuItem(value: role.id, child: Text(role.name)),
                  if (_roleRef != null &&
                      !widget.blueprint.architecture.roles.any(
                        (role) => role.id == _roleRef,
                      ))
                    DropdownMenuItem(
                      value: _roleRef,
                      child: Text('未找到 · $_roleRef'),
                    ),
                ],
                onChanged: (value) => _update(() => _roleRef = value),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _deploymentRef,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '部署单元'),
                items: [
                  for (final deployment
                      in widget.blueprint.architecture.deployments)
                    DropdownMenuItem(
                      value: deployment.id,
                      child: Text(deployment.name),
                    ),
                  if (_deploymentRef != null &&
                      !widget.blueprint.architecture.deployments.any(
                        (deployment) => deployment.id == _deploymentRef,
                      ))
                    DropdownMenuItem(
                      value: _deploymentRef,
                      child: Text('未找到 · $_deploymentRef'),
                    ),
                ],
                onChanged: (value) => _update(() => _deploymentRef = value),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _scopeRef,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '作用域',
                  helperText: '通常是区服；放置表示角色在该作用域内运行。',
                ),
                items: [
                  for (final scope in _scopeCandidates)
                    DropdownMenuItem(
                      value: scope.id,
                      child: Text('${scope.name} · ${scope.id}'),
                    ),
                  if (_scopeRef != null &&
                      !_scopeCandidates.any((scope) => scope.id == _scopeRef))
                    DropdownMenuItem(
                      value: _scopeRef,
                      child: Text('未找到 · $_scopeRef'),
                    ),
                ],
                onChanged: (value) => _update(() => _scopeRef = value),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _ownerMode,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '状态所有权模式',
                  helperText: '只有 active 同时出现在同一角色/作用域时才构成重复写 owner。',
                ),
                items: [
                  for (final entry in widget.ownerModes.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text('${entry.value} · ${entry.key}'),
                    ),
                  if (!widget.ownerModes.containsKey(_ownerMode))
                    DropdownMenuItem(
                      value: _ownerMode,
                      child: Text(_ownerMode),
                    ),
                ],
                onChanged: (value) =>
                    _update(() => _ownerMode = value ?? _ownerMode),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _epoch,
                keyboardType: TextInputType.number,
                onChanged: (_) => _clearError(),
                decoration: const InputDecoration(
                  labelText: 'epoch',
                  helperText: '新 owner 使用更高 epoch；旧 epoch 写入应被 fencing 拦截。',
                ),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                value: _limitWriteData,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('限定可写数据域'),
                subtitle: const Text('关闭时沿用角色级写入范围；开启后留空表示不可写入任何数据域。'),
                onChanged: (value) =>
                    _update(() => _limitWriteData = value ?? false),
              ),
              TextField(
                controller: _writeDataRefs,
                enabled: _limitWriteData,
                minLines: 1,
                maxLines: 4,
                onChanged: (_) => _clearError(),
                decoration: const InputDecoration(
                  labelText: '可写数据域',
                  helperText: '每行一个数据域 ID；仅列出这条放置实际可写入的数据。',
                ),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                value: _limitReadData,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('限定可读数据域'),
                subtitle: const Text('开启后留空表示没有声明可读数据域。'),
                onChanged: (value) =>
                    _update(() => _limitReadData = value ?? false),
              ),
              TextField(
                controller: _readDataRefs,
                enabled: _limitReadData,
                minLines: 1,
                maxLines: 4,
                onChanged: (_) => _clearError(),
                decoration: const InputDecoration(
                  labelText: '可读数据域',
                  helperText: '每行一个数据域 ID；用于说明只读账号、会话或副本访问。',
                ),
              ),
              const SizedBox(height: 4),
              CheckboxListTile(
                value: _active,
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('活跃放置', style: TextStyle(fontSize: 12)),
                subtitle: const Text(
                  '关闭后该放置不参与写 owner 判定，但保留在蓝图里。',
                  style: TextStyle(fontSize: 10),
                ),
                onChanged: (value) => _update(() => _active = value ?? true),
              ),
              if (message != null) ...[
                const SizedBox(height: 6),
                Text(
                  message,
                  style: TextStyle(
                    color: context.workbenchWarning,
                    fontSize: 11,
                    height: 1.4,
                  ),
                ),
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
        FilledButton(onPressed: _save, child: const Text('保存放置')),
      ],
    );
  }

  void _update(VoidCallback change) => setState(() {
    change();
    _error = null;
  });

  void _clearError() {
    setState(() => _error = null);
  }

  String _roleLabel(String? roleRef) =>
      widget.blueprint.architecture.roles
          .where((role) => role.id == roleRef)
          .map((role) => role.name)
          .firstOrNull ??
      '$roleRef';

  /// 保存前拦截“落盘即错误”的输入。
  ///
  /// 只拦截这条放置自身的冲突：重复标识会覆盖既有放置，重复活跃写 owner
  /// 会被 OWNER-03 阻断。其他诊断不在这里拦截，避免把无关错误变成无法
  /// 保存的理由。
  String? _blockingReason() {
    final roleRef = _roleRef;
    final scopeRef = _scopeRef;
    final existing = widget.placement;
    final placements = widget.blueprint.architecture.placements;
    final identityConflicts = placementIdentityConflicts(
      placements,
      identityKey: placementIdentityKey(
        roleRef: roleRef,
        deploymentRef: _deploymentRef,
        scopeRef: scopeRef,
      ),
      ignorePlacementId: existing?.id,
    );
    if (identityConflicts.isNotEmpty) {
      return '同一角色、部署和作用域已有放置 ${identityConflicts.first.id}；'
          '再保存会覆盖它。请直接编辑该放置，或改用其他部署/作用域。';
    }
    final ownerConflicts = placementOwnerConflicts(
      placements,
      ownerKey: placementOwnerKey(
        roleRef: roleRef,
        scopeRef: scopeRef,
        active: _active,
        ownerMode: _ownerMode,
        shardKey: existing?.attributes['shardKey'],
        leaseKey: existing?.attributes['leaseKey'],
      ),
      ignorePlacementId: existing?.id,
      writeDataRefs: _limitWriteData
          ? _parseDataRefs(_writeDataRefs.text)
          : null,
    );
    if (ownerConflicts.isEmpty) return null;
    return '作用域 $scopeRef 上 ${_roleLabel(roleRef)} 已有活跃写 owner '
        '${ownerConflicts.first.id}；两条放置的写入范围存在重叠。'
        '请划分数据范围、改成备副本/只读，或换一个作用域。';
  }

  void _save() {
    final epoch = int.tryParse(_epoch.text.trim());
    if (epoch == null || epoch < 1) {
      setState(() => _error = 'epoch 必须是大于等于 1 的整数。');
      return;
    }
    final roleRef = _roleRef;
    final deploymentRef = _deploymentRef;
    final scopeRef = _scopeRef;
    if (roleRef == null || deploymentRef == null || scopeRef == null) {
      setState(() => _error = '角色、部署和作用域都必须指定。');
      return;
    }
    final blocking = _blockingReason();
    if (blocking != null) {
      setState(() => _error = '保存会被拒绝：$blocking');
      return;
    }
    final existing = widget.placement;
    final role = widget.blueprint.architecture.roles
        .where((item) => item.id == roleRef)
        .firstOrNull;
    final deployment = widget.blueprint.architecture.deployments
        .where((item) => item.id == deploymentRef)
        .firstOrNull;
    final attributes = <String, dynamic>{
      ...?existing?.attributes,
      'roleRef': roleRef,
      'deploymentRef': deploymentRef,
      'scopeRef': scopeRef,
      'replicas': existing?.attributes['replicas'] ?? 1,
      'stateOwnerMode': _ownerMode,
      'epoch': epoch,
      'active': _active,
    };
    _applyRefs(
      attributes,
      'writeDataRefs',
      _writeDataRefs.text,
      _limitWriteData,
    );
    _applyRefs(attributes, 'readDataRefs', _readDataRefs.text, _limitReadData);
    Navigator.pop(
      context,
      BlueprintObject(
        id: existing?.id ?? 'placement.$roleRef.$deploymentRef.$scopeRef',
        kind: existing?.kind ?? 'rolePlacement',
        name:
            existing?.name ??
            '${role?.name ?? roleRef} · ${deployment?.name ?? deploymentRef}',
        scope: ScopeKind.placement,
        scopeRef: scopeRef,
        refs: [roleRef, deploymentRef, scopeRef],
        attributes: attributes,
        status: existing?.status ?? const ObjectStatus(),
      ),
    );
  }

  void _applyRefs(
    Map<String, dynamic> attributes,
    String key,
    String text,
    bool limited,
  ) {
    if (!limited) {
      attributes.remove(key);
      return;
    }
    attributes[key] = _parseDataRefs(text);
  }

  List<String> _parseDataRefs(String text) => text
      .split(RegExp(r'[\r\n,]'))
      .map((value) => value.trim())
      .where((value) => value.isNotEmpty)
      .toSet()
      .toList(growable: false);
}

class _MessageContractDialog extends StatefulWidget {
  final BlueprintObject contract;

  const _MessageContractDialog({required this.contract});

  @override
  State<_MessageContractDialog> createState() => _MessageContractDialogState();
}

class _MessageContractDialogState extends State<_MessageContractDialog> {
  late final TextEditingController _deadline;
  late String _retryOwner;
  String? _error;

  @override
  void initState() {
    super.initState();
    _deadline = TextEditingController(
      text: '${widget.contract.attributes['deadlineMs'] ?? 3000}',
    );
    _retryOwner = '${widget.contract.attributes['retryOwner'] ?? 'producer'}';
  }

  @override
  void dispose() {
    _deadline.dispose();
    super.dispose();
  }

  List<String> get _retryOwnerOptions {
    final attributes = widget.contract.attributes;
    final options = <String>{
      ..._stringList(attributes['producers']),
      ..._stringList(attributes['consumers']),
      'producer',
      'consumer',
      'none',
      _retryOwner,
    };
    final ordered = options.toList()..sort();
    return ordered;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('编辑消息契约 · ${widget.contract.name}'),
    content: SizedBox(
      width: 560,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.contract.id,
              style: TextStyle(
                fontFamily: 'Consolas',
                fontSize: 11,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _deadline,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'deadlineMs',
                helperText: '命令/查询超时后进入未知结果，由重试 owner 处理。',
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _retryOwner,
              decoration: const InputDecoration(
                labelText: '重试 owner',
                helperText: '只能来自生产者、消费者或显式 producer/consumer/none。',
              ),
              items: [
                for (final option in _retryOwnerOptions)
                  DropdownMenuItem(value: option, child: Text(option)),
              ],
              onChanged: (value) =>
                  setState(() => _retryOwner = value ?? _retryOwner),
            ),
            const SizedBox(height: 8),
            Text(
              '语义、交付、顺序键、幂等键、死信和链路绑定由业务目录派生；'
              '需要修改它们时回到快速开局调整功能项，而不是在这里伪造。',
              style: TextStyle(
                fontSize: 10.5,
                color: context.workbenchColors.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: context.workbenchWarning)),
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
      FilledButton(onPressed: _save, child: const Text('保存契约')),
    ],
  );

  void _save() {
    final deadline = int.tryParse(_deadline.text.trim());
    if (deadline == null || deadline < 1) {
      setState(() => _error = 'deadlineMs 必须是大于 0 的整数。');
      return;
    }
    Navigator.pop(
      context,
      widget.contract.copyWith(
        attributes: {
          ...widget.contract.attributes,
          'deadlineMs': deadline,
          'retryOwner': _retryOwner,
        },
      ),
    );
  }
}

String? _stringOrNull(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

List<String> _readLines(String input) => input
    .split(RegExp(r'[\r\n,]'))
    .map((value) => value.trim())
    .where((value) => value.isNotEmpty)
    .toList(growable: false);
