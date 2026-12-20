import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_board_operation_editor.dart';

import 'relationship_endpoint_fields.dart';
import 'service_material_fields.dart';
import 'workbench_input.dart';

/// 普通流程直接选择调用两端；显示与准入均使用共享链路事实。
class ServiceCallEditor extends StatelessWidget {
  final BlueprintDocument blueprint;
  final String? selectedService;
  final ValueChanged<BlueprintDocument> onChanged;
  const ServiceCallEditor({
    super.key,
    required this.blueprint,
    required this.selectedService,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final roles = blueprint.architecture.roles;
    final names = {for (final role in roles) role.id: role.name};
    final stateNames = {
      for (final domain in blueprint.architecture.dataDomains)
        domain.id: domain.name,
    };
    final links = blueprint.architecture.links.where(
      (l) => l.attributes['kind'] == 'serviceCall',
    );
    final plan = ServiceAssemblyPlan.resolve(blueprint);
    final calls = {for (final call in plan.calls) call.id: call};
    void report(Object failure) => ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          failure is ProjectGenerationException
              ? failure.message
              : failure is FormatException
              ? failure.message
              : '调用声明未保存，请检查当前设计。',
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const Text('服务之间如何调用', style: TextStyle(fontSize: 16)),
        const Text(ServiceCallLink.description),
        const Text(ServiceCallLink.assemblyDescription),
        for (final link in links)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${names[link.attributes['sourceRef']] ?? '调用服务已失效'} → ${names[link.attributes['targetRef']] ?? '目标服务已失效'}',
                  ),
                  Text(
                    '此关系可调用的操作：${ServiceCallLink.operationSummary(link.attributes['operations'], stateBound: link.attributes.containsKey('stateDomainRef'))}',
                  ),
                  if (link.attributes.containsKey('stateDomainRef'))
                    Text(
                      '调用所负责的状态：${stateNames[link.attributes['stateDomainRef']] ?? '原状态域已失效，请修正'}',
                    ),
                  ExpansionTile(
                    title: const Text('调用详情'),
                    children: [
                      SelectableText('稳定标识：${link.id}'),
                      SelectableText('操作标识：${link.attributes['operations']}'),
                      Text(
                        '传输：${ServiceCallTransport.values.where((v) => v.name == link.attributes['transport']).firstOrNull?.label ?? '未知传输，请修正'}',
                      ),
                      Text(
                        '操作行为：${ServiceOperationSemantics.values.where((v) => v.name == (link.attributes.containsKey('semantics') ? link.attributes['semantics'] : 'unspecified')).firstOrNull?.label ?? '未知行为，请修正'}',
                      ),
                      if (calls[link.id]?.discoverTarget == true)
                        const Text(ServiceCallLink.discoveryRoutingLabel),
                      if (calls[link.id] case final ServiceCallLink call)
                        Text(call.responsibility),
                      if (calls[link.id] case final ServiceCallLink call
                          when call.transport == ServiceCallTransport.kafka)
                        ServiceMaterialFields(
                          blueprint: blueprint,
                          references: ServiceMaterialReference.callKeys(call)
                              .map((key) => plan.materialReferences[key])
                              .whereType<ServiceMaterialReference>(),
                          onChanged: onChanged,
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => _edit(context, link, report),
                        child: const Text('修改调用'),
                      ),
                      TextButton(
                        onPressed: () async {
                          try {
                            final next = const ServiceCallEditing().remove(
                              blueprint,
                              link.id,
                            );
                            final deployments = ServiceContainerSettings
                                .removedResources(blueprint, next);
                            if (deployments.isNotEmpty) {
                              final accepted = await showDialog<bool>(
                                context: context,
                                builder: (context) => AlertDialog(
                                  title: const Text('删除调用和 Kafka 部署选项？'),
                                  content: Text('将移除本地部署选项 ${deployments.join('、')}。已有数据卷继续保留。'),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(context),
                                      child: const Text('取消')),
                                    FilledButton(onPressed: () => Navigator.pop(context, true),
                                      child: const Text('确认删除')),
                                  ],
                                ),
                              );
                              if (!context.mounted || accepted != true) return;
                            }
                            onChanged(next);
                          } on Object catch (failure) {
                            if (context.mounted) report(failure);
                          }
                        },
                        child: const Text('移除此调用'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        OutlinedButton.icon(
          key: const ValueKey('service-call-add'),
          onPressed: () => _edit(context, null, report),
          icon: const Icon(Icons.call_split),
          label: const Text('添加服务调用'),
        ),
      ],
    );
  }

  Future<void> _edit(
    BuildContext context,
    BlueprintObject? link,
    void Function(Object) report,
  ) async {
    try {
      if (link != null) ServiceCallLink.read(link);
      final fields = GlobalKey<ServiceCallFieldsState>();
      final value = await showDialog<BlueprintDocument>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(link == null ? '添加服务调用' : '修改服务调用'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: ServiceCallFields(
                key: fields,
                blueprint: blueprint,
                source: selectedService,
                link: link,
                onSaved: (value) => Navigator.pop(dialogContext, value),
                showActions: false,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => fields.currentState?.save(),
              child: const Text('保存调用'),
            ),
          ],
        ),
      );
      if (value != null) onChanged(value);
    } on Object catch (failure) {
      report(failure);
    }
  }
}

/// 通信的共享输入面板。画板拉线可预填两端，表单仍可独立选择。
class ServiceCallFields extends StatefulWidget {
  final BlueprintDocument blueprint;
  final String? source;
  final String? target;
  final String? broker;
  final BlueprintObject? link;
  final ValueChanged<BlueprintDocument> onSaved;
  final VoidCallback? onEdited;
  final ValueChanged<String?>? onValidation;
  final VoidCallback? onCancel;
  final bool showActions;
  final bool focusBroker;
  const ServiceCallFields({
    super.key,
    required this.blueprint,
    required this.onSaved,
    this.onEdited,
    this.onValidation,
    this.onCancel,
    this.showActions = true,
    this.focusBroker = false,
    this.source,
    this.target,
    this.broker,
    this.link,
  });

  @override
  ServiceCallFieldsState createState() => ServiceCallFieldsState();
}

class ServiceCallFieldsState extends State<ServiceCallFields> {
  late final _original = widget.link == null
      ? null
      : ServiceCallLink.read(widget.link!);
  late var _options = RelationshipOptions(widget.blueprint.architecture);
  late String? source =
      widget.link?.attributes['sourceRef'] as String? ?? widget.source;
  late String? target =
      widget.link?.attributes['targetRef'] as String? ?? widget.target;
  late ServiceCallTransport? _explicitTransport =
      switch (_original?.transport) {
        final value? when !value.direct => value,
        _ => null,
      };
  ServiceCallTransport get transport =>
      _explicitTransport ?? _recommendedTransport;
  late ServiceOperationSemantics semantics = widget.link == null
      ? widget.broker == null
            ? ServiceOperationSemantics.unspecified
            : ServiceOperationSemantics.readOnly
      : _original!.semantics;
  late String? stateDomainRef = _original?.stateDomainRef;
  late bool retryReadOnly = widget.link?.attributes['retryReadOnly'] == true;
  late bool discoverTarget = widget.link?.attributes['discoverTarget'] == true;
  late bool returnDirectly = _original?.returnsDirectly ?? false;
  late String? brokerRef =
      widget.link?.attributes['brokerRef'] as String? ?? widget.broker;
  late final name = TextEditingController(text: widget.link?.name ?? '');
  late final operations = TextEditingController(
    text: _original?.operations.join(', ') ?? '',
  );
  String? error;
  static const _typedOperations = ServiceOperationLinkEditing();
  final _selectedTyped = <String, ServiceOperationChoice>{};
  BlueprintDocument? _contractDraft;
  BlueprintDocument? _contractBase;
  String _operationSearch = '';

  bool get _choosesTyped => widget.link == null &&
      widget.blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion &&
      source != null && target != null && !transport.direct;

  BlueprintDocument get _workingBlueprint => _contractDraft ?? widget.blueprint;

  List<ServiceOperationChoice> get _operationChoices => _choosesTyped
      ? _typedOperations.choices(_workingBlueprint, source: source, target: target,
          transport: transport, stateDomainRef: stateDomainRef)
      : const [];

  ServiceCallTransport get _recommendedTransport {
    if (widget.broker != null) return ServiceCallTransport.kafka;
    final from = _options.processes[source];
    final to = _options.processes[target];
    return from != null && to != null && from.id != to.id
        ? ServiceCallTransport.kafka
        : ServiceCallTransport.inProcess;
  }

  @override
  void didUpdateWidget(covariant ServiceCallFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.blueprint.architecture != widget.blueprint.architecture) {
      _options = RelationshipOptions(widget.blueprint.architecture);
    }
  }

  void _edited([VoidCallback? update]) {
    if (update != null || error != null) {
      setState(() {
        update?.call();
        error = null;
      });
    }
    widget.onValidation?.call(null);
    widget.onEdited?.call();
  }

  @override
  void dispose() {
    operations.dispose();
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final from = _options.processes[source];
    final to = _options.processes[target];
    final stateDomains = <String, ServiceStateDomain>{};
    for (final object in widget.blueprint.architecture.dataDomains) {
      try {
        final domain = ServiceStateDomain.read(object);
        if (domain != null && domain.owner == target) {
          domain.requireBinding(widget.blueprint.architecture);
          stateDomains[domain.id] = domain;
        }
      } on FormatException {
        // 不把损坏或归属不一致的声明列为有效选择；已有引用仍保留供修正。
      }
    }
    bool allowsReadRetry(ServiceOperationSemantics behavior) =>
        ServiceCallLink.allowsReadRetry(transport, behavior, stateDomainRef);
    final retryEligible = _selectedTyped.isEmpty
        ? allowsReadRetry(semantics)
        : _selectedTyped.values.every((choice) => allowsReadRetry(choice.contract.semantics));
    final directReturnEligible = _selectedTyped.isEmpty &&
        ServiceCallLink.allowsReturnDirectly(semantics, stateDomainRef);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('只配置业务需要的操作。不同操作行为可分别建立调用，失败时保留所选目标及原结果责任。'),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('service-call-name'),
          controller: name,
          onChanged: (_) => _edited(),
          decoration: const InputDecoration(labelText: '关系名称（可选）'),
        ),
        const SizedBox(height: 16),
        RelationshipEndpointFields(
          options: _options,
          ends: (source: source, target: target),
          onChanged: (ends) => _edited(() {
            source = ends.source;
            target = ends.target;
          }),
        ),
        if (source != null && target != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              from == null || to == null
                  ? '先确认两端的运行进程。'
                  : from.id == to.id
                  ? '共用进程 · ${_options.processLabel(from)}'
                  : '独立进程 · ${_options.processLabel(from)} → ${_options.processLabel(to)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        DropdownButtonFormField<ServiceCallTransport>(
          key: const ValueKey('service-call-transport'),
          initialValue: transport,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '服务之间怎样通信'),
          items: [
            for (final value in ServiceCallTransport.values)
              if (!value.direct)
                DropdownMenuItem(value: value, child: Text(value.label)),
          ],
          onChanged: (value) {
            if (value != null) _edited(() => _explicitTransport = value);
          },
        ),
        if (from != null &&
            to != null &&
            (from.id == to.id) != (transport == ServiceCallTransport.inProcess))
          Text(
            from.id == to.id ? 'Kafka 调用需要两个独立进程。' : '同进程调用需要两端共用一个进程。',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (transport == ServiceCallTransport.kafka) ...[
          const SizedBox(height: 12),
          _brokerChoice(),
          const Text(ServiceCallLink.remoteDescription),
        ],
        const SizedBox(height: 16),
        if (_selectedTyped.isEmpty) ...[
          DropdownButtonFormField<ServiceOperationSemantics>(
            key: const ValueKey('service-call-semantics'),
            initialValue: semantics,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '这些操作是否修改状态'),
            items: [
              for (final value in ServiceOperationSemantics.values)
                DropdownMenuItem(value: value, child: Text(value.label)),
            ],
            onChanged: (value) {
              if (value != null) _edited(() => semantics = value);
            },
          ),
          Text('请求重复到达时怎么处理？${semantics.description}'),
        ],
        const SizedBox(height: 16),
        if (stateDomains.isNotEmpty || stateDomainRef != null) ...[
          DropdownButtonFormField<String>(
            key: const ValueKey('service-call-state'),
            initialValue: stateDomainRef ?? '',
            isExpanded: true,
            decoration: const InputDecoration(labelText: '这次调用处理哪个状态域'),
            items: [
              const DropdownMenuItem(value: '', child: Text('未绑定状态域')),
              if (stateDomainRef != null &&
                  !stateDomains.containsKey(stateDomainRef))
                DropdownMenuItem(
                  value: stateDomainRef,
                  enabled: false,
                  child: const Text('原状态域已失效或不归目标服务负责，请修正'),
                ),
              for (final domain in stateDomains.values)
                DropdownMenuItem(value: domain.id, child: Text(domain.name)),
            ],
            onChanged: (value) =>
                _edited(() => stateDomainRef = value == '' ? null : value),
          ),
          const Text(ServiceCallLink.stateRoutingDescription),
          const SizedBox(height: 16),
        ],
        if (_choosesTyped) ..._typedOperationFields(),
        if (stateDomainRef != null && _selectedTyped.isEmpty) ...[
          for (final entry in ServiceCallLink.stateOperationLabels.entries)
            CheckboxListTile(
              key: ValueKey('service-call-operation-${entry.key}'),
              title: Text(entry.value),
              value: _operationIds.contains(entry.key),
              onChanged: (checked) => _edited(() {
                final ids = _operationIds.toList();
                if (checked == true) {
                  if (!ids.contains(entry.key)) ids.add(entry.key);
                } else {
                  ids.removeWhere((id) => id == entry.key);
                }
                operations.text = ids.join(', ');
              }),
            ),
          Text(
            ServiceCallLink.operationSummary(_operationIds, stateBound: true),
          ),
          ExpansionTile(
            title: const Text('操作标识与兼容声明'),
            children: [_operationField()],
          ),
        ] else if (_selectedTyped.isEmpty || _operationIds.isNotEmpty)
          _operationField(),
        if ((directReturnEligible && _selectedTyped.isEmpty) || returnDirectly)
          SwitchListTile(
            key: const ValueKey('service-call-return-directly'),
            contentPadding: EdgeInsets.zero,
            title: const Text(ServiceCallLink.returnDirectlyLabel),
            subtitle: Text(
              directReturnEligible
                  ? ServiceCallLink.returnDirectlyDescription
                  : '此选项适用于未绑定状态域的只读调用，请调整语义或关闭此选项。',
            ),
            value: returnDirectly,
            onChanged: (value) => _edited(() => returnDirectly = value),
          ),
        if (retryEligible || retryReadOnly)
          SwitchListTile(
            key: const ValueKey('service-call-retry-read'),
            contentPadding: EdgeInsets.zero,
            title: const Text('允许安全查询重试'),
            subtitle: Text(
              retryEligible
                  ? ServiceCallLink.readRetryDescription
                  : '当前组合无法安全重试。关闭重试或修正传输、语义和状态域。',
            ),
            value: retryReadOnly,
            onChanged: (value) => _edited(() => retryReadOnly = value),
          ),
        if (retryEligible || discoverTarget)
          SwitchListTile(
            key: const ValueKey('service-call-discover-target'),
            contentPadding: EdgeInsets.zero,
            title: const Text(ServiceCallLink.discoveryRoutingLabel),
            subtitle: Text(
              retryEligible
                  ? ServiceCallLink.discoveryRoutingDescription
                  : '当前组合需要关闭发现选路，或修正传输、语义和状态域。',
            ),
            value: discoverTarget,
            onChanged: (value) => _edited(() => discoverTarget = value),
          ),
        if (widget.onValidation == null && error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (widget.showActions) const SizedBox(height: 12),
        if (widget.showActions)
          Wrap(
            spacing: 8,
            children: [
              if (widget.onCancel != null)
                TextButton(onPressed: widget.onCancel, child: const Text('取消')),
              FilledButton(onPressed: save, child: const Text('保存调用')),
            ],
          ),
      ],
    );
  }

  Widget _brokerChoice() {
    final candidates = <String, String>{};
    for (final object in widget.blueprint.architecture.components.where(
      ServiceKafkaBroker.isBroker,
    )) {
      try {
        final broker = const ServiceKafkaEditing().find(
          widget.blueprint,
          object.id,
        );
        candidates[broker.id] = broker.name;
      } on FormatException {
        // 无效组件在画板诊断中修复。
      } on ProjectGenerationException {
        // 重复标识不能作为接线目标。
      }
    }
    final selected =
        brokerRef ??
        (!widget.focusBroker && candidates.length == 1
            ? candidates.keys.single
            : null);
    return DropdownButtonFormField<String>(
      key: const ValueKey('service-call-broker'),
      autofocus: widget.focusBroker,
      initialValue: selected ?? (candidates.isEmpty ? '' : null),
      isExpanded: true,
      decoration: pendingInput(context, InputDecoration(
        labelText: '此关系使用的 Kafka 集群',
        helperText: widget.focusBroker ? '选择此关系使用的 Kafka 节点' : null,
      ), pending: candidates.isNotEmpty && !candidates.containsKey(selected), choice: true),
      items: [
        if (candidates.isEmpty)
          const DropdownMenuItem(value: '', child: Text('保存时添加 Kafka 集群')),
        if (selected != null &&
            selected.isNotEmpty &&
            !candidates.containsKey(selected))
          DropdownMenuItem(
            value: selected,
            child: const Text('原 Kafka 节点失效，请重新选择'),
          ),
        for (final entry in candidates.entries)
          DropdownMenuItem(value: entry.key, child: Text(entry.value)),
      ],
      onChanged: (value) => _edited(() => brokerRef = value),
    );
  }

  List<String> get _operationIds => operations.text.trim().isEmpty
      ? []
      : operations.text.split(RegExp(r'[,，\n]')).map((s) => s.trim()).toList();

  Widget _operationField() => TextField(
    key: const ValueKey('service-call-operations'),
    controller: operations,
    onChanged: (_) => _edited(() {}),
    decoration: InputDecoration(
      labelText: stateDomainRef == null ? '此关系可调用的操作（旧式标识）' : '稳定操作标识',
      helperText: stateDomainRef == null
          ? '用逗号分隔，如 read, submit；与业务 Service 的 operation 一致'
          : '提交变更：commit；查询原结果：receipt。旧值不会自动删除，请按需修正。',
    ),
    maxLines: 2,
  );

  List<Widget> _typedOperationFields() {
    final options = _operationChoices;
    final available = options.map((choice) => choice.port.id).toSet();
    final incompatible = _selectedTyped.values.where((choice) => !available.contains(choice.port.id)).toList();
    final query = _operationSearch.trim().toLowerCase();
    return [
      Text('此关系可调用的操作', style: Theme.of(context).textTheme.titleSmall),
      if (options.isEmpty) const Text('当前处理服务没有与所选传输和状态绑定兼容的操作。'),
      if (options.isNotEmpty)
        TextFormField(key: const ValueKey('service-call-operation-search'), initialValue: _operationSearch,
          decoration: const InputDecoration(labelText: '搜索名称、操作标识或端口'),
          onChanged: (value) => setState(() => _operationSearch = value)),
      for (final choice in options)
        if (query.isEmpty || _operationDetails(choice).toLowerCase().contains(query))
          CheckboxListTile(
            key: ValueKey('service-call-typed:${choice.port.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text(choice.contract.object.name),
            subtitle: Text('${_operationDetails(choice)}\n${choice.contract.semantics.description}'),
            value: _selectedTyped.containsKey(choice.port.id),
            onChanged: (checked) => _edited(() {
              if (checked == true) {
                _selectedTyped[choice.port.id] = choice;
              } else {
                _selectedTyped.remove(choice.port.id);
              }
            }),
          ),
      if (incompatible.isNotEmpty) ...[
        Text('当前接收端、传输或状态绑定无法使用 ${incompatible.map((item) => item.contract.object.name).join('、')}。'),
        TextButton(onPressed: () => _edited(() {
          for (final choice in incompatible) { _selectedTyped.remove(choice.port.id); }
        }), child: const Text('取消这些选择')),
      ],
      if (_selectedTyped.isNotEmpty) ...[
        Text('将保存 ${_selectedTyped.length} 条关系，每条绑定一个提供端口。'),
        for (final item in _selectedTyped.values)
          Text('${item.contract.object.name} · ${item.contract.semantics.label} → ${item.port.name}'),
      ],
      TextButton.icon(key: const ValueKey('service-call-declare-contract'),
        onPressed: _declareOperation, icon: const Icon(Icons.add), label: const Text('为处理服务声明操作')),
    ];
  }

  String _operationDetails(ServiceOperationChoice choice) =>
      '${choice.contract.object.name} · ${choice.contract.id} · ${choice.contract.operation} · v${choice.contract.version} · '
      '${choice.contract.semantics.label} · ${choice.port.name} (${choice.port.id})';

  Future<void> _declareOperation() async {
    final receiver = target!;
    final base = widget.blueprint;
    await editBoardOperation(context, null, (command) {
      if (!mounted || base != widget.blueprint || _contractBase != null && _contractBase != base) {
        throw const FormatException('当前蓝图已变化，请重新打开操作契约。');
      }
      final declared = _typedOperations.declare(_workingBlueprint, receiver, command as SaveOperationContract);
      _edited(() {
        _contractBase = base;
        _contractDraft = declared.blueprint;
        final selected = _operationChoices.where((choice) => choice.port.id == declared.providePortId).firstOrNull;
        if (selected != null) _selectedTyped[selected.port.id] = selected;
        _operationSearch = '';
      });
    });
  }

  /// 保存当前编辑并由调用方决定关闭弹窗或保留在侧栏。
  void save() {
    try {
      if (source == null || target == null) {
        throw const FormatException('请明确选择调用的两个服务。');
      }
      if (!_options.servers.containsKey(source) ||
          !_options.servers.containsKey(target)) {
        throw const FormatException('请重新选择有效的服务器作为调用方和接收方。');
      }
      final names = _operationIds;
      if (_contractBase != null && _contractBase != widget.blueprint) {
        throw const FormatException('蓝图已变化，请重新声明本次编辑的操作契约。');
      }
      if (_selectedTyped.isNotEmpty) {
        if (names.isNotEmpty || returnDirectly) {
          throw const FormatException('请清除旧式操作标识或关闭直接返回，再保存所选类型化操作。');
        }
        final next = _typedOperations.connect(_workingBlueprint, source: source!, target: target!,
            transport: transport, providePortIds: _selectedTyped.keys.toSet(), name: name.text,
            brokerRef: brokerRef, stateDomainRef: stateDomainRef,
            discoverTarget: discoverTarget, retryReadOnly: retryReadOnly);
        _showError(null);
        widget.onSaved(next);
        return;
      }
      final next = widget.link == null
          ? const ServiceCallEditing().add(
              _workingBlueprint,
              source: source!,
              target: target!,
              operations: names,
              transport: transport,
              semantics: semantics,
              stateDomainRef: stateDomainRef,
              retryReadOnly: retryReadOnly,
              discoverTarget: discoverTarget,
              returnDirectly: returnDirectly,
              brokerRef: brokerRef,
              name: name.text,
            )
          : const ServiceCallEditing().update(
              widget.blueprint,
              widget.link!.id,
              source: source!,
              target: target!,
              operations: names,
              transport: transport,
              semantics: semantics,
              stateDomainRef: stateDomainRef,
              clearStateDomain: stateDomainRef == null,
              retryReadOnly: retryReadOnly,
              discoverTarget: discoverTarget,
              returnDirectly: returnDirectly,
              brokerRef: brokerRef,
              convertDirectInterface: _original?.direct != null,
              name: name.text,
            );
      _showError(null);
      widget.onSaved(next);
    } on ProjectGenerationException catch (e) {
      _showError(e.message);
    } on FormatException catch (e) {
      _showError(e.message);
    }
  }

  void _showError(String? message) {
    if (error != message) setState(() => error = message);
    widget.onValidation?.call(message);
  }
}
