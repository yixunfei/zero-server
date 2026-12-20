import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'blueprint_requirement_summary.dart';
import 'shared_widgets.dart';
import 'terminology.dart';
import 'workbench_appearance.dart';
import 'workbench_input.dart';

/// 可选文字需求编辑器：补充业务规则、状态负责人、流程关系和验收案例。
class RequirementGraphEditor extends StatelessWidget {
  final BlueprintRequirementSummary summary;
  final RequirementGraph graph;
  final List<BlueprintObject> owners;
  final ServiceAssemblyPlan? serviceAssembly;
  final ValueChanged<RequirementGraph> onChanged;
  final String? focusedRequirementId;
  final Key? focusedRequirementKey;
  final String? focusedRequirementNotice;
  final VoidCallback? onReturnToReview;

  const RequirementGraphEditor({
    super.key,
    required this.summary,
    required this.graph,
    required this.owners,
    this.serviceAssembly,
    required this.onChanged,
    this.focusedRequirementId,
    this.focusedRequirementKey,
    this.focusedRequirementNotice,
    this.onReturnToReview,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ..._requirementSection(context),
      if (graph.nodes.isNotEmpty || graph.edges.isNotEmpty) ...[
        const SizedBox(height: 20),
        ..._workflowSection(context),
      ],
    ],
  );

  List<Widget> _requirementSection(BuildContext context) {
    final matches = graph.nodes.where(
      (node) => node.id == focusedRequirementId,
    );
    final focused = matches.length == 1 ? matches.single : null;
    return [
      Row(
        children: [
          const Expanded(
            child: Text(
              '文字需求与验收（可选）',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => _createRequirement(context),
            icon: const Icon(Icons.add, size: 17),
            label: const Text('添加需求'),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        serviceAssembly == null
            ? '可补充业务规则、契约和验收；在线需求在运行边界中单独记录。'
                  '文字需求的确认与验收只针对这些条目，生成条件请在审查页核对。'
            : '把文字需求关联到服务已选能力与验收计划，或明确提出待实现的运行规则。'
                  '确认仅表示意图与责任已明确，不表示文字规则已实现或验收通过。',
        style: TextStyle(
          color: context.workbenchColors.onSurfaceVariant,
          fontSize: 12,
          height: 1.45,
        ),
      ),
      const SizedBox(height: 10),
      if (graph.nodes.isEmpty)
        EmptyState(
          icon: Icons.alt_route_outlined,
          title: '没有补充文字需求',
          body: summary.invalidBoundary
              ? '运行边界仍有待修正内容；不需要通过添加重复文字来修复。'
                    '如需额外业务规则或验收，可点击“添加需求”。'
              : (summary.onlineCount ?? 0) > 0
              ? '运行边界已记录 ${summary.onlineCount} 项在线需求，不必重复补写。'
                    '可继续分配服务职责；实际实现与缺口仍在审查页说明。'
              : '运行边界与本地能力单独记录；没有文字条目不表示没有运行能力。'
                    '需要补充业务规则或验收时再点击“添加需求”。',
        ),
      for (final node in graph.nodes)
        _requirementTile(context, node, identical(node, focused)),
    ];
  }

  List<Widget> _workflowSection(BuildContext context) => [
    Row(
      children: [
        const Expanded(
          child: Text(
            '流程与关系',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
        ),
        OutlinedButton.icon(
          onPressed: graph.nodes.length < 2 ? null : () => _addEdge(context),
          icon: const Icon(Icons.add_link, size: 17),
          label: const Text('连接两条需求'),
        ),
      ],
    ),
    const SizedBox(height: 4),
    Text(
      '顺序不会根据列表位置推断；需要表达“先做什么、失败后做什么”时，显式添加关系。',
      style: TextStyle(
        color: context.workbenchColors.onSurfaceVariant,
        fontSize: 12,
        height: 1.45,
      ),
    ),
    const SizedBox(height: 10),
    if (graph.edges.isEmpty)
      Text(
        '还没有流程关系。',
        style: TextStyle(
          color: context.workbenchColors.onSurfaceVariant,
          fontSize: 12,
        ),
      ),
    for (var index = 0; index < graph.edges.length; index++)
      _edgeTile(context, index),
  ];

  Widget _requirementTile(
    BuildContext context,
    RequirementNode node,
    bool focused,
  ) {
    final acceptance = graph.acceptanceCases
        .where((item) => item.requirementRef == node.id)
        .toList(growable: false);
    final matchingOwners = owners
        .where((item) => item.id == node.ownerRef)
        .toList();
    final owner = matchingOwners.length == 1 ? matchingOwners.single : null;
    final capability = node.attributes['verticalCapabilityRef'];
    final entry =
        serviceAssembly?.requirementResolution.byRequirementId[node.id];
    return Container(
      key: focused ? focusedRequirementKey : null,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainer,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: focused
              ? context.workbenchColors.primary
              : context.workbenchColors.outlineVariant,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              node.decision == DecisionState.confirmed
                  ? Icons.check_circle_outline
                  : Icons.radio_button_unchecked,
              size: 17,
              color: node.decision == DecisionState.confirmed
                  ? context.workbenchColors.primary
                  : context.workbenchColors.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (focused)
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        '正在处理审查问题',
                        key: ValueKey('requirement-navigation-highlight'),
                      ),
                      if (onReturnToReview != null)
                        TextButton(
                          onPressed: onReturnToReview,
                          child: const Text('返回审查'),
                        ),
                    ],
                  ),
                if (focused && focusedRequirementNotice != null)
                  Text(
                    focusedRequirementNotice!,
                    key: const ValueKey('requirement-navigation-notice'),
                  ),
                Text(
                  node.description,
                  style: const TextStyle(fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusPill(
                      text: decisionLabel(node.decision),
                      color: context.workbenchColors.secondary,
                    ),
                    if (entry?.intent != null)
                      StatusPill(
                        text: entry!.intent!.capability.label,
                        color: context.workbenchColors.primary,
                      ),
                    if (capability is String)
                      StatusPill(
                        text: _capabilityLabel(capability),
                        color: context.workbenchColors.primary,
                      ),
                    Text(
                      '${serviceAssembly == null ? '状态负责人' : '负责服务'}：'
                      '${owner?.name ?? (node.ownerRef == null
                              ? '未指定'
                              : matchingOwners.length > 1
                              ? '原关联有歧义'
                              : '原关联已失效')}',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.workbenchColors.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      serviceAssembly == null
                          ? '验收：${acceptance.length} 个'
                          : '计划案例 ${acceptance.length} 项 · 尚未执行',
                      style: TextStyle(
                        fontSize: 11,
                        color: serviceAssembly != null || acceptance.length >= 5
                            ? context.workbenchColors.onSurfaceVariant
                            : context.workbenchWarning,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '编辑需求与验收',
            onPressed: () => _editRequirement(context, node: node),
            icon: const Icon(Icons.edit_outlined, size: 18),
          ),
          IconButton(
            tooltip: '删除需求',
            onPressed: () => _removeRequirement(node),
            icon: const Icon(Icons.delete_outline, size: 18),
          ),
        ],
      ),
    );
  }

  String _capabilityLabel(String capability) => switch (capability) {
    'CAP.ROOM_LIFECYCLE' => '双玩家房间',
    'CAP.IDENTITY_ACCESS' => '本地 guest/session',
    _ => capability,
  };

  Widget _edgeTile(BuildContext context, int index) {
    final edge = graph.edges[index];
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: const Icon(Icons.arrow_forward, size: 16),
      title: Text(
        '${_nodeLabel(edge.from)}  →  ${_nodeLabel(edge.to)}',
        style: const TextStyle(fontSize: 12),
      ),
      subtitle: Text(
        '${_relationLabel(edge.relation)}'
        '${edge.condition == null ? '' : ' · 条件：${edge.condition}'}',
        style: TextStyle(
          color: context.workbenchColors.onSurfaceVariant,
          fontSize: 11,
        ),
      ),
      trailing: IconButton(
        tooltip: '删除这条关系',
        onPressed: () {
          final edges = [...graph.edges]..removeAt(index);
          onChanged(_copyGraph(edges: edges));
        },
        icon: const Icon(Icons.close, size: 17),
      ),
    );
  }

  String _nodeLabel(String id) {
    for (final node in graph.nodes) {
      if (node.id == id) return node.description;
    }
    return id;
  }

  String _relationLabel(String relation) => switch (relation) {
    'then' => '然后',
    'onSuccess' => '成功之后',
    'onFailure' => '失败之后',
    'alternative' => '备选分支',
    'requires' => '依赖',
    'implies' => '隐含要求',
    'excludes' => '互斥',
    _ => relation,
  };

  Future<void> _createRequirement(BuildContext context) async {
    final existingIds = graph.nodes.map((node) => node.id).toSet();
    var number = graph.nodes.length + 1;
    var suggestedId = 'requirement.$number';
    while (existingIds.contains(suggestedId)) {
      number++;
      suggestedId = 'requirement.$number';
    }
    await _openDialog(
      context,
      suggestedId: suggestedId,
      existingIds: existingIds,
    );
  }

  Future<void> _editRequirement(
    BuildContext context, {
    required RequirementNode node,
  }) async {
    await _openDialog(
      context,
      node: node,
      suggestedId: node.id,
      existingIds: graph.nodes
          .where((item) => item.id != node.id)
          .map((item) => item.id)
          .toSet(),
    );
  }

  Future<void> _openDialog(
    BuildContext context, {
    RequirementNode? node,
    required String suggestedId,
    required Set<String> existingIds,
  }) async {
    final acceptances = node == null
        ? <AcceptanceCase>[]
        : graph.acceptanceCases
              .where((item) => item.requirementRef == node.id)
              .toList(growable: false);
    final result = await showDialog<_RequirementEdit>(
      context: context,
      builder: (_) => _RequirementDialog(
        node: node,
        acceptances: acceptances,
        owners: owners,
        serviceAssembly: serviceAssembly,
        suggestedId: suggestedId,
        existingIds: existingIds,
      ),
    );
    if (result == null) return;
    final requirement = result.node;
    final nodes = [...graph.nodes];
    final existingIndex = nodes.indexWhere((item) => item.id == node?.id);
    if (existingIndex >= 0) {
      nodes[existingIndex] = requirement;
    } else {
      nodes.add(requirement);
    }
    final remaining = [...result.acceptances];
    final acceptanceCases = <AcceptanceCase>[];
    for (final oldCase in graph.acceptanceCases) {
      if (oldCase.requirementRef != node?.id) {
        acceptanceCases.add(oldCase);
        continue;
      }
      final index = remaining.indexWhere((item) => item.id == oldCase.id);
      if (index >= 0) acceptanceCases.add(remaining.removeAt(index));
    }
    acceptanceCases.addAll(remaining);
    onChanged(_copyGraph(nodes: nodes, acceptanceCases: acceptanceCases));
  }

  void _removeRequirement(RequirementNode node) {
    final nodes = graph.nodes.where((item) => item.id != node.id).toList();
    onChanged(
      _copyGraph(
        nodes: nodes,
        edges: graph.edges
            .where((edge) => edge.from != node.id && edge.to != node.id)
            .toList(),
        acceptanceCases: graph.acceptanceCases
            .where((item) => item.requirementRef != node.id)
            .toList(),
      ),
    );
  }

  Future<void> _addEdge(BuildContext context) async {
    final edge = await showDialog<RequirementEdge>(
      context: context,
      builder: (_) => _EdgeDialog(nodes: graph.nodes),
    );
    if (edge == null) return;
    onChanged(_copyGraph(edges: [...graph.edges, edge]));
  }

  RequirementGraph _copyGraph({
    List<RequirementNode>? nodes,
    List<RequirementEdge>? edges,
    List<AcceptanceCase>? acceptanceCases,
  }) => RequirementGraph(
    rawDescription: graph.rawDescription,
    nodes: nodes ?? graph.nodes,
    edges: edges ?? graph.edges,
    acceptanceCases: acceptanceCases ?? graph.acceptanceCases,
    openQuestionRefs: graph.openQuestionRefs,
  );
}

class _RequirementEdit {
  final RequirementNode node;
  final List<AcceptanceCase> acceptances;

  const _RequirementEdit(this.node, this.acceptances);
}

class _RequirementDialog extends StatefulWidget {
  final RequirementNode? node;
  final List<AcceptanceCase> acceptances;
  final List<BlueprintObject> owners;
  final ServiceAssemblyPlan? serviceAssembly;
  final String suggestedId;
  final Set<String> existingIds;

  const _RequirementDialog({
    required this.node,
    required this.acceptances,
    required this.owners,
    required this.serviceAssembly,
    required this.suggestedId,
    required this.existingIds,
  });

  @override
  State<_RequirementDialog> createState() => _RequirementDialogState();
}

class _RequirementDialogState extends State<_RequirementDialog> {
  late final TextEditingController _id;
  late final TextEditingController _description;
  late final TextEditingController _states;
  late final TextEditingController _constraints;
  late final TextEditingController _inputs;
  late final TextEditingController _outputs;
  late final TextEditingController _executionDomain;
  late final TextEditingController _failurePolicy;
  late final TextEditingController _resourceBudget;
  final _originalContractFields = <String, String>{};
  late DecisionState _decision;
  late String? _ownerRef;
  late List<AcceptanceCase> _acceptances;
  final _removedAcceptanceIds = <String>{};
  final _intentChanges = <String, String?>{};
  String? _mode;
  String? _capability;
  String? _intentError;
  String? _error;

  bool get _serviceMode => widget.serviceAssembly != null;
  Set<String> get _ambiguousOwnerIds {
    final objectCounts = <String, int>{};
    final serviceCounts = <String, int>{};
    for (final owner in widget.owners) {
      objectCounts.update(owner.id, (count) => count + 1, ifAbsent: () => 1);
    }
    for (final service
        in widget.serviceAssembly?.services ?? const <ServiceDesign>[]) {
      serviceCounts.update(service.id, (count) => count + 1, ifAbsent: () => 1);
    }
    return {
      for (final entry in objectCounts.entries)
        if (entry.value > 1 &&
            (!_serviceMode ||
                serviceCounts.containsKey(entry.key) ||
                _ownerRef == entry.key))
          entry.key,
      for (final entry in serviceCounts.entries)
        if (entry.value > 1) entry.key,
    };
  }

  List<BlueprintObject> get _owners {
    final ambiguous = _ambiguousOwnerIds;
    final serviceIds = widget.serviceAssembly?.services
        .map((service) => service.id)
        .toSet();
    return widget.owners
        .where(
          (owner) =>
              !ambiguous.contains(owner.id) &&
              (serviceIds == null || serviceIds.contains(owner.id)),
        )
        .toList();
  }

  ServiceDesign? get _selectedService {
    if (_ambiguousOwnerIds.contains(_ownerRef)) return null;
    final matching =
        widget.serviceAssembly?.services
            .where((service) => service.id == _ownerRef)
            .toList() ??
        [];
    return matching.length == 1 ? matching.single : null;
  }

  ServiceCapabilityContract? _uniqueDeclaration(String? capability) {
    if (_selectedService == null) return null;
    final matching = widget.serviceAssembly!.serviceContracts
        .where(
          (entry) =>
              entry.service.id == _ownerRef && entry.feature.name == capability,
        )
        .toList();
    return matching.length == 1 ? matching.single : null;
  }

  ServiceCapabilityContract? get _declaration =>
      _uniqueDeclaration(_capability);

  Map<String, TextEditingController> get _contractEditors => {
    'inputs': _inputs,
    'outputs': _outputs,
    'executionDomainRef': _executionDomain,
    'failurePolicy': _failurePolicy,
    'resourceBudget': _resourceBudget,
  };

  @override
  void initState() {
    super.initState();
    final node = widget.node;
    _id = TextEditingController(text: node?.id ?? widget.suggestedId);
    _description = TextEditingController(text: node?.description ?? '');
    _states = TextEditingController(text: node?.stateRefs.join('\n') ?? '');
    _constraints = TextEditingController(
      text: node?.constraintRefs.join('\n') ?? '',
    );
    final contract = _contractMap(node);
    _inputs = TextEditingController(text: _listValue(contract['inputs']));
    _outputs = TextEditingController(text: _listValue(contract['outputs']));
    _executionDomain = TextEditingController(
      text: contract['executionDomainRef']?.toString() ?? '',
    );
    _failurePolicy = TextEditingController(
      text: _mapValue(contract['failurePolicy']),
    );
    _resourceBudget = TextEditingController(
      text: _mapValue(contract['resourceBudget']),
    );
    _originalContractFields.addAll(
      _contractEditors.map((key, controller) => MapEntry(key, controller.text)),
    );
    _decision = node?.decision ?? DecisionState.pending;
    _ownerRef = node?.ownerRef;
    _acceptances = [...widget.acceptances];
    final rawIntent = node?.attributes['serviceRequirement'];
    if (rawIntent is Map) {
      if (rawIntent['mode'] is String) _mode = rawIntent['mode'] as String;
      if (rawIntent['capability'] is String) {
        _capability = rawIntent['capability'] as String;
      }
    }
    if (node != null && _serviceMode) {
      try {
        ServiceRequirementIntent.read(node);
      } on FormatException catch (error) {
        _intentError = error.message;
      }
    }
  }

  @override
  void dispose() {
    _id.dispose();
    _description.dispose();
    _states.dispose();
    _constraints.dispose();
    _inputs.dispose();
    _outputs.dispose();
    _executionDomain.dispose();
    _failurePolicy.dispose();
    _resourceBudget.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.node == null ? '添加需求' : '编辑需求'),
    content: SizedBox(
      width: 640,
      child: WorkbenchDialogBody(
        error: _error,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _description,
              autofocus: true,
              minLines: 2,
              maxLines: 4,
              onChanged: (_) => setState(() => _error = null),
              decoration: pendingInput(
                context,
                InputDecoration(
                  labelText: '需求描述',
                  hintText: _serviceMode
                      ? '例如：重新订阅频道后，能查询当前水位并明确识别历史缺口。'
                      : '例如：两名玩家创建房间、准备并开始一局；断线后在同一进程内恢复。',
                  helperText: '描述可观察的行为和规则，不需要写技术实现。',
                ),
                pending: _description.text.trim().isEmpty,
              ),
            ),
            if (_serviceMode) ...[const SizedBox(height: 10), _purposeField()],
            const SizedBox(height: 10),
            DropdownButtonFormField<DecisionState>(
              key: const ValueKey('requirement-decision'),
              initialValue: _decision,
              decoration: InputDecoration(
                labelText: _serviceMode ? '需求意图与责任状态' : '设计状态',
                helperText: _serviceMode
                    ? '“已确认”不表示实现或验收通过；生成仍检查关联与缺口。'
                    : '只有“已确认”的功能需求可以进入运行工程生成。',
              ),
              items: [
                for (final state in DecisionState.values)
                  DropdownMenuItem(
                    value: state,
                    child: Text(decisionLabel(state)),
                  ),
              ],
              onChanged: (value) =>
                  setState(() => _decision = value ?? _decision),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String?>(
              key: const ValueKey('requirement-owner'),
              initialValue: _ownerRef,
              decoration: InputDecoration(
                labelText: _serviceMode ? '由哪个服务负责' : '状态负责人',
                helperText: _serviceMode
                    ? '第 2 步建立服务后，可返回补齐；不会自动转绑其他服务。'
                    : '拥有这条需求可变状态的逻辑职责；可以稍后补。',
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('暂不指定'),
                ),
                if (_ownerRef != null &&
                    !_owners.any((owner) => owner.id == _ownerRef) &&
                    !_ambiguousOwnerIds.contains(_ownerRef))
                  DropdownMenuItem<String?>(
                    value: _ownerRef,
                    child: const Text('原负责人已失效（保留待修正）'),
                  ),
                for (final id in _ambiguousOwnerIds)
                  DropdownMenuItem<String?>(
                    value: id,
                    enabled: false,
                    child: const Text('负责人引用有歧义（保留待修正）'),
                  ),
                ..._owners.map(
                  (owner) => DropdownMenuItem<String?>(
                    value: owner.id,
                    child: Text(
                      _serviceMode ? owner.name : '${owner.name} · ${owner.id}',
                    ),
                  ),
                ),
              ],
              onChanged: (value) => setState(() => _ownerRef = value),
            ),
            if (_serviceMode) ...[
              const SizedBox(height: 10),
              _capabilityField(),
              const SizedBox(height: 10),
              _contractSummary(),
            ],
            const SizedBox(height: 16),
            _acceptanceSection(context),
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                '高级：状态、约束与交互约定',
                style: TextStyle(
                  fontSize: 12,
                  color: context.workbenchColors.onSurfaceVariant,
                ),
              ),
              children: [
                if (_serviceMode)
                  Text(
                    '下列字段只作与实际派生契约的一致性声明，不覆盖运行参数。'
                    '普通关联无需重填；冲突请到“配置与策略”或实际业务实现处理。',
                    style: TextStyle(
                      fontSize: 11,
                      color: context.workbenchColors.onSurfaceVariant,
                    ),
                  ),
                TextField(
                  controller: _id,
                  readOnly: widget.node != null,
                  onChanged: (_) => setState(() => _error = null),
                  decoration: pendingInput(
                    context,
                    InputDecoration(
                      labelText: '稳定 ID',
                      helperText: widget.node == null
                          ? '建立后用于流程、契约和缺口引用。'
                          : '已有标识只读，保留流程与验收引用。',
                    ),
                    pending: widget.node == null && _id.text.trim().isEmpty,
                  ),
                ),
                if (_serviceMode)
                  Text(
                    '服务引用：${_ownerRef ?? '未指定'}；'
                    '能力引用：${_capability ?? '未指定'}；用途引用：${_mode ?? '未指定'}',
                  ),
                if (_intentError != null) Text('原关联格式需修正：$_intentError'),
                const SizedBox(height: 8),
                TextField(
                  controller: _states,
                  decoration: InputDecoration(
                    labelText: '状态引用，每行一个',
                    helperText: _serviceMode
                        ? '只声明已选服务或其数据域；其他状态需要真实贡献。'
                        : '例如：room.lifecycle.state；可选。',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _constraints,
                  decoration: InputDecoration(
                    labelText: '约束引用，每行一个',
                    helperText: _serviceMode
                        ? '约束需要真实读取方，仅填写文本不会生效。'
                        : '例如：room.lifecycle.players=2；可选。',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _inputs,
                  minLines: 2,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: '交互输入，每行一个',
                    helperText: _serviceMode
                        ? '可留空；填写时须与上方实际契约一致。'
                        : '例如：sessionToken、commandId；留空时使用组合器默认值。',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _outputs,
                  minLines: 2,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: '交互输出，每行一个',
                    helperText: _serviceMode
                        ? '可留空；填写时须与上方实际契约一致。'
                        : '例如：roomSnapshot、accepted；留空时使用组合器默认值。',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _executionDomain,
                  decoration: InputDecoration(
                    labelText: '执行域引用（可选）',
                    helperText: _serviceMode
                        ? '须与实际契约一致，不在此创建或切换执行器。'
                        : '填写“执行与任务”页建立的执行域 ID。',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _failurePolicy,
                  minLines: 3,
                  maxLines: 8,
                  decoration: InputDecoration(
                    labelText: '失败策略，每行 key=value',
                    helperText: _serviceMode
                        ? '须与实际失败责任一致，不在此新增重试或降级。'
                        : '键：normal、timeout、duplicate、failure、overload、restart、drain、close、recovery、unknownResult',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _resourceBudget,
                  minLines: 2,
                  maxLines: 6,
                  decoration: InputDecoration(
                    labelText: '资源预算，每行 key=数字',
                    helperText: _serviceMode
                        ? '到“配置与策略”修改最终运行值；此处声明不覆盖。'
                        : '例如：maxPlayers=2、timeoutMs=3000',
                  ),
                ),
              ],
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
      FilledButton(onPressed: _save, child: const Text('保存需求')),
    ],
  );

  Widget _purposeField() => DropdownButtonFormField<String>(
    key: const ValueKey('requirement-purpose'),
    initialValue: _mode,
    hint: const Text('请选择用途（不会根据描述猜测）'),
    decoration: const InputDecoration(
      labelText: '这条需求用于什么',
      helperText: '新增或改变运行规则需要实际实现；关联已有能力不证明自由文字已实现。',
    ),
    items: [
      if (_mode != null &&
          !ServiceRequirementMode.values.any((value) => value.name == _mode))
        DropdownMenuItem(value: _mode, child: const Text('原用途未知（保留待修正）')),
      for (final mode in ServiceRequirementMode.values)
        DropdownMenuItem(
          value: mode.name,
          child: Text(serviceRequirementModeLabel(mode)),
        ),
    ],
    onChanged: (value) => setState(() {
      _mode = value;
      _intentChanges['mode'] = value;
    }),
  );

  Widget _capabilityField() {
    final features =
        _selectedService?.features
            .where((feature) => _uniqueDeclaration(feature.name) != null)
            .toSet() ??
        const <OnlineCapability>{};
    return DropdownButtonFormField<String>(
      key: ValueKey('requirement-capability-$_ownerRef'),
      initialValue: _capability,
      hint: const Text('请选择该服务已选能力'),
      decoration: const InputDecoration(
        labelText: '关联该服务已选能力',
        helperText: '没有可选能力时，先在第 2、3 步完善服务职责，再返回此需求。',
      ),
      items: [
        if (_capability != null &&
            !features.any((feature) => feature.name == _capability))
          DropdownMenuItem(
            value: _capability,
            child: const Text('原能力未在当前服务选择（保留待修正）'),
          ),
        for (final feature in features)
          DropdownMenuItem(value: feature.name, child: Text(feature.label)),
      ],
      onChanged: (value) => setState(() {
        _capability = value;
        _intentChanges['capability'] = value;
      }),
    );
  }

  Widget _contractSummary() {
    final declaration = _declaration;
    if (declaration == null) {
      return Text(
        '可先保存待关联草稿；服务与能力确定后，此处复用实际契约，不必重填。',
        style: TextStyle(
          fontSize: 11,
          color: context.workbenchColors.onSurfaceVariant,
        ),
      );
    }
    final contract = declaration.contract;
    final configuration =
        widget.serviceAssembly!.configurations[declaration.service.id];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${declaration.service.name} · ${declaration.feature.label}；'
          '状态由此服务负责，${declaration.service.location.label}。'
          '关联不执行验收，也不把文字自动变成运行规则。',
          style: const TextStyle(fontSize: 11, height: 1.5),
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text(
            '查看实际契约、参数来源与失败责任（只读）',
            style: TextStyle(fontSize: 11),
          ),
          children: [
            Text(
              '输入：${contract.inputs.join('、')}\n输出：${contract.outputs.join('、')}',
            ),
            Text(
              '失败责任：${contract.failurePolicy.entries.map((entry) => '${entry.key}：${entry.value}').join('\n')}',
            ),
            if (configuration != null)
              Text(
                '有效参数与来源：\n${configuration.values.entries.map((entry) => '${entry.key}=${entry.value.value}；${entry.value.sourceChain.join(' → ')}').join('\n')}',
              ),
          ],
        ),
      ],
    );
  }

  Widget _acceptanceSection(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              '验收案例',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
          TextButton.icon(
            onPressed: () => _addAcceptance(context),
            icon: const Icon(Icons.add, size: 16),
            label: const Text('添加验收'),
          ),
        ],
      ),
      Text(
        _serviceMode
            ? '至少填写 1 项完整的标题、步骤与断言；这些是验收计划，尚未执行。'
                  '建议审查正常、非法输入、重复请求、恢复和结果未知五类覆盖。'
            : '运行工程要求功能需求至少覆盖正常、非法输入、重复请求、恢复和结果未知。',
        style: TextStyle(
          color: context.workbenchColors.onSurfaceVariant,
          fontSize: 11,
          height: 1.45,
        ),
      ),
      if (_serviceMode)
        Text(
          _acceptanceCoverageHint,
          style: TextStyle(
            fontSize: 11,
            color: context.workbenchColors.onSurfaceVariant,
          ),
        ),
      const SizedBox(height: 6),
      if (_acceptances.isEmpty)
        Text(
          '还没有验收案例。',
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 11,
          ),
        ),
      for (var index = 0; index < _acceptances.length; index++)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.fact_check_outlined, size: 16),
          title: Text(
            _acceptances[index].title,
            style: const TextStyle(fontSize: 12),
          ),
          subtitle: Text(
            acceptanceKindLabel(_acceptances[index].kind),
            style: TextStyle(
              fontSize: 10,
              color: context.workbenchColors.onSurfaceVariant,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: '编辑验收案例',
                onPressed: () => _editAcceptance(context, index),
                icon: const Icon(Icons.edit_outlined, size: 16),
              ),
              IconButton(
                tooltip: '删除验收案例',
                onPressed: () => setState(() {
                  _removedAcceptanceIds.add(_acceptances[index].id);
                  _acceptances.removeAt(index);
                }),
                icon: const Icon(Icons.delete_outline, size: 16),
              ),
            ],
          ),
        ),
    ],
  );

  String get _acceptanceCoverageHint {
    final missing = ServiceRequirementResolution.acceptanceKinds.difference(
      _acceptances.map((item) => item.kind).toSet(),
    );
    return missing.isEmpty
        ? '覆盖提示：五类均已列出（仍未执行）'
        : '覆盖提示：尚未列出${missing.map(acceptanceKindLabel).join('、')}';
  }

  Future<void> _addAcceptance(BuildContext context) async {
    final result = await showDialog<AcceptanceCase>(
      context: context,
      builder: (_) => _AcceptanceDialog(
        requireComplete: _serviceMode,
        requirementRef: _id.text.trim().isEmpty
            ? widget.suggestedId
            : _id.text.trim(),
        suggestedId: _nextAcceptanceId('positive'),
      ),
    );
    if (result == null) return;
    setState(() => _acceptances.add(result));
  }

  Future<void> _editAcceptance(BuildContext context, int index) async {
    final result = await showDialog<AcceptanceCase>(
      context: context,
      builder: (_) => _AcceptanceDialog(
        requireComplete: _serviceMode,
        requirementRef: _acceptances[index].requirementRef,
        initial: _acceptances[index],
        suggestedId: _acceptances[index].id,
      ),
    );
    if (result == null) return;
    setState(() => _acceptances[index] = result);
  }

  String _nextAcceptanceId(String kind) {
    final base =
        '${_id.text.trim().isEmpty ? widget.suggestedId : _id.text.trim()}.acceptance.$kind';
    final ids = _acceptances.map((item) => item.id).toSet();
    var value = base;
    var suffix = 2;
    while (ids.contains(value)) {
      value = '$base.$suffix';
      suffix++;
    }
    return value;
  }

  void _save() {
    final id = widget.node?.id ?? _id.text.trim();
    final description = _description.text.trim();
    if (id.isEmpty) {
      setState(() => _error = '稳定 ID 不能为空。');
      return;
    }
    if (widget.existingIds.contains(id)) {
      setState(() => _error = '已经有相同 ID 的需求：$id');
      return;
    }
    if (description.isEmpty) {
      setState(() => _error = '请填写需求描述。');
      return;
    }
    final attributes = <String, dynamic>{...?widget.node?.attributes};
    if (_serviceMode && _intentChanges.isNotEmpty) {
      final original = attributes[ServiceRequirementIntent.attributeKey];
      final intent = original is Map
          ? Map<String, dynamic>.from(original)
          : <String, dynamic>{};
      for (final change in _intentChanges.entries) {
        if (change.value == null) {
          intent.remove(change.key);
        } else {
          intent[change.key] = change.value;
        }
      }
      attributes[ServiceRequirementIntent.attributeKey] = intent;
    }
    if (!_saveContractEdits(attributes)) return;
    Navigator.pop(
      context,
      _RequirementEdit(
        RequirementNode(
          id: id,
          description: description,
          decision: _decision,
          ownerRef: _ownerRef,
          stateRefs: _lines(_states.text),
          constraintRefs: _lines(_constraints.text),
          acceptanceRefs: [
            ...?widget.node?.acceptanceRefs.where(
              (id) => !_removedAcceptanceIds.contains(id),
            ),
            for (final item in _acceptances)
              if (!(widget.node?.acceptanceRefs.contains(item.id) ?? false))
                item.id,
          ],
          attributes: attributes,
        ),
        [
          for (final item in _acceptances)
            AcceptanceCase(
              id: item.id,
              requirementRef: id,
              title: item.title,
              steps: item.steps,
              assertions: item.assertions,
              kind: item.kind,
            ),
        ],
      ),
    );
  }

  bool _saveContractEdits(Map<String, dynamic> attributes) {
    final contract = _contractMap(widget.node);
    var changed = false;
    for (final field in _contractEditors.entries) {
      if (field.value.text == _originalContractFields[field.key]) continue;
      final Object? value = switch (field.key) {
        'failurePolicy' => _parseMap(field.value.text, numeric: false),
        'resourceBudget' => _parseMap(field.value.text, numeric: true),
        'executionDomainRef' => field.value.text.trim(),
        _ => _lines(field.value.text),
      };
      if (value == null) return false;
      _setOptional(contract, field.key, value);
      changed = true;
    }
    if (changed) {
      if (contract.isEmpty) {
        attributes.remove('contract');
      } else {
        attributes['contract'] = contract;
      }
    }
    return true;
  }

  Map<String, dynamic>? _parseMap(String input, {required bool numeric}) {
    final result = <String, dynamic>{};
    for (final line in _lines(input)) {
      final separator = line.indexOf('=');
      if (separator <= 0) {
        setState(() => _error = '键值必须使用 key=value 格式：$line');
        return null;
      }
      final key = line.substring(0, separator).trim();
      final rawValue = line.substring(separator + 1).trim();
      if (key.isEmpty || rawValue.isEmpty) {
        setState(() => _error = '键和值都不能为空：$line');
        return null;
      }
      if (result.containsKey(key)) {
        setState(() => _error = '键不能重复：$key');
        return null;
      }
      if (numeric) {
        final value = num.tryParse(rawValue);
        if (value == null || !value.isFinite) {
          setState(() => _error = '资源预算必须是数字：$line');
          return null;
        }
        result[key] = value;
      } else {
        result[key] = rawValue;
      }
    }
    return result;
  }
}

class _AcceptanceDialog extends StatefulWidget {
  final String requirementRef;
  final AcceptanceCase? initial;
  final String suggestedId;
  final bool requireComplete;

  const _AcceptanceDialog({
    required this.requirementRef,
    this.initial,
    required this.suggestedId,
    this.requireComplete = false,
  });

  @override
  State<_AcceptanceDialog> createState() => _AcceptanceDialogState();
}

class _AcceptanceDialogState extends State<_AcceptanceDialog> {
  late final TextEditingController _title;
  late final TextEditingController _steps;
  late final TextEditingController _assertions;
  late String _kind;
  String? _error;

  Set<String> get _kinds => widget.requireComplete
      ? ServiceRequirementResolution.acceptanceKinds
      : const {
          'positive',
          'invalid',
          'duplicate',
          'timeout',
          'overload',
          'recovery',
          'unknownResult',
        };

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.initial?.title ?? '');
    _steps = TextEditingController(
      text: widget.initial?.steps.join('\n') ?? '',
    );
    _assertions = TextEditingController(
      text: widget.initial?.assertions.join('\n') ?? '',
    );
    _kind = widget.initial?.kind ?? 'positive';
  }

  @override
  void dispose() {
    _title.dispose();
    _steps.dispose();
    _assertions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.initial == null ? '添加验收案例' : '编辑验收案例'),
    content: SizedBox(
      width: 520,
      child: WorkbenchDialogBody(
        error: _error,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _title,
              autofocus: true,
              onChanged: (_) => setState(() => _error = null),
              decoration: pendingInput(
                context,
                const InputDecoration(labelText: '验收标题'),
                pending: _title.text.trim().isEmpty,
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _kind,
              decoration: const InputDecoration(labelText: '场景类型'),
              items: [
                if (!_kinds.contains(_kind))
                  DropdownMenuItem(
                    value: _kind,
                    child: const Text('原场景类型未知（保留待修正）'),
                  ),
                for (final kind in _kinds)
                  DropdownMenuItem(
                    value: kind,
                    child: Text(acceptanceKindLabel(kind)),
                  ),
              ],
              onChanged: (value) => setState(() => _kind = value ?? _kind),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _steps,
              minLines: 2,
              maxLines: 4,
              onChanged: (_) => setState(() => _error = null),
              decoration: pendingInput(
                context,
                const InputDecoration(
                  labelText: '驱动步骤，每行一个',
                  helperText: '描述如何触发这个场景。',
                ),
                pending: widget.requireComplete && _lines(_steps.text).isEmpty,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _assertions,
              minLines: 2,
              maxLines: 4,
              onChanged: (_) => setState(() => _error = null),
              decoration: pendingInput(
                context,
                const InputDecoration(
                  labelText: '断言，每行一个',
                  helperText: '描述可观察的结果，而不是实现细节。',
                ),
                pending:
                    widget.requireComplete && _lines(_assertions.text).isEmpty,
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
        onPressed: _save,
        child: Text(widget.initial == null ? '添加' : '保存'),
      ),
    ],
  );

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = '请填写验收标题。');
      return;
    }
    if (widget.requireComplete &&
        (_lines(_steps.text).isEmpty || _lines(_assertions.text).isEmpty)) {
      setState(() => _error = '请填写至少一个驱动步骤和一个可观察断言。');
      return;
    }
    Navigator.pop(
      context,
      AcceptanceCase(
        id: widget.initial?.id ?? widget.suggestedId,
        requirementRef: widget.requirementRef,
        title: title,
        steps: _lines(_steps.text),
        assertions: _lines(_assertions.text),
        kind: _kind,
      ),
    );
  }
}

class _EdgeDialog extends StatefulWidget {
  final List<RequirementNode> nodes;

  const _EdgeDialog({required this.nodes});

  @override
  State<_EdgeDialog> createState() => _EdgeDialogState();
}

class _EdgeDialogState extends State<_EdgeDialog> {
  late String _from = widget.nodes.first.id;
  late String _to = widget.nodes[1].id;
  String _relation = 'then';
  final _condition = TextEditingController();

  @override
  void dispose() {
    _condition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('连接两条需求'),
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _from,
            decoration: const InputDecoration(labelText: '从哪条需求'),
            items: _nodeOptions(),
            onChanged: (value) => setState(() => _from = value ?? _from),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _to,
            decoration: const InputDecoration(labelText: '到哪条需求'),
            items: _nodeOptions(),
            onChanged: (value) => setState(() => _to = value ?? _to),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _relation,
            decoration: const InputDecoration(labelText: '关系'),
            items: [
              for (final relation in const [
                'then',
                'onSuccess',
                'onFailure',
                'alternative',
                'requires',
                'implies',
                'excludes',
              ])
                DropdownMenuItem(
                  value: relation,
                  child: Text(_relationLabel(relation)),
                ),
            ],
            onChanged: (value) =>
                setState(() => _relation = value ?? _relation),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _condition,
            decoration: const InputDecoration(
              labelText: '条件（可选）',
              helperText: '例如：同一队伍、房间已开始。',
            ),
          ),
          if (_from == _to)
            Padding(
              padding: EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '起点和终点不能是同一条需求。',
                  style: TextStyle(
                    color: context.workbenchWarning,
                    fontSize: 11,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: _from == _to
            ? null
            : () => Navigator.pop(
                context,
                RequirementEdge(
                  from: _from,
                  to: _to,
                  relation: _relation,
                  condition: _condition.text.trim().isEmpty
                      ? null
                      : _condition.text.trim(),
                ),
              ),
        child: const Text('添加关系'),
      ),
    ],
  );

  String _relationLabel(String relation) => switch (relation) {
    'then' => '然后（顺序）',
    'onSuccess' => '成功之后',
    'onFailure' => '失败之后',
    'alternative' => '备选分支',
    'requires' => '依赖',
    'implies' => '隐含要求',
    'excludes' => '互斥',
    _ => relation,
  };

  List<DropdownMenuItem<String>> _nodeOptions() => widget.nodes
      .map(
        (node) => DropdownMenuItem(
          value: node.id,
          child: Text(
            node.description,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      )
      .toList();
}

List<String> _lines(String input) => input
    .split(RegExp(r'[\r\n,]'))
    .map((value) => value.trim())
    .where((value) => value.isNotEmpty)
    .toList(growable: false);

Map<String, dynamic> _contractMap(RequirementNode? node) {
  final raw = node?.attributes['contract'];
  return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
}

String _listValue(dynamic value) =>
    value is List ? value.whereType<String>().join('\n') : '';

String _mapValue(dynamic value) => value is Map
    ? value.entries.map((entry) => '${entry.key}=${entry.value}').join('\n')
    : '';

void _setOptional(Map<String, dynamic> map, String key, dynamic value) {
  final isEmpty = value is String
      ? value.isEmpty
      : value is Iterable
      ? value.isEmpty
      : value is Map
      ? value.isEmpty
      : false;
  if (isEmpty) {
    map.remove(key);
  } else {
    map[key] = value;
  }
}
