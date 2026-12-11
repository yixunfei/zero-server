import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 状态声明留在现有职责阶段；所有写入走共享应用用例。
class ServiceStateEditor extends StatelessWidget {
  final BlueprintDocument blueprint;
  final String? selectedService;
  final ValueChanged<BlueprintDocument> onChanged;
  final bool onlySelected;
  final String? focusedStateId;
  const ServiceStateEditor({
    super.key,
    required this.blueprint,
    required this.selectedService,
    required this.onChanged,
    this.onlySelected = false,
    this.focusedStateId,
  });

  List<ServiceDesign> get _services {
    final counts = <String, int>{};
    for (final object in blueprint.architecture.allObjects) {
      counts.update(object.id, (v) => v + 1, ifAbsent: () => 1);
    }
    return [
      for (final role in blueprint.architecture.roles)
        if (counts[role.id] == 1) ?_remote(role),
    ];
  }

  ServiceDesign? _remote(BlueprintObject role) {
    try {
      final service = ServiceDesign.read(role);
      return service?.remote == true ? service : null;
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = _services;
    final addOwners = onlySelected
        ? services.where((service) => service.id == selectedService).toList()
        : services;
    final names = {
      for (final role in blueprint.architecture.roles) role.id: role.name,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const Text('哪些数据需要服务持久保存', style: TextStyle(fontSize: 16)),
        const Text(ServiceStateDomain.description),
        const Text('同一服务的数据域共用该服务的存储材料和连接预算。普通用户文档或本地内存能力仍可分别选择。'),
        for (final object in blueprint.architecture.dataDomains.where(
          (domain) =>
              domain.attributes['purpose'] == ServiceStateDomain.purpose &&
              (!onlySelected ||
                  domain.id == focusedStateId ||
                  domain.attributes['ownerRef'] == selectedService),
        ))
          _row(context, object, names, services),
        if (!onlySelected || addOwners.isNotEmpty)
          OutlinedButton.icon(
            key: const ValueKey('service-state-add'),
            onPressed: addOwners.isEmpty
                ? null
                : () => _edit(context, null, addOwners),
            icon: const Icon(Icons.add),
            label: Text(onlySelected ? '添加 PostgreSQL 持久状态' : '添加持久状态域'),
          ),
        if (services.isEmpty) const Text('先添加或修正一个在线服务，再指定由它负责持久状态。'),
        const Text('数据域参加同一生成审查；未接通的组合会明确阻断，不会用内存替代。'),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    BlueprintObject object,
    Map<String, String> names,
    List<ServiceDesign> services,
  ) {
    ServiceStateDomain? domain;
    String? error;
    try {
      domain = ServiceStateDomain.read(object);
    } on FormatException catch (failure) {
      error = failure.message;
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(object.name.trim().isEmpty ? '未命名状态域' : object.name),
            if (domain != null) ...[
              Text('负责服务：${names[domain.owner] ?? '原服务已失效，请重新选择'}'),
              const Text(
                '存储方式：${ServiceStateDomain.providerLabel}；失租停止写入，未知结果按原提交查询。',
              ),
              ExpansionTile(
                title: const Text('数据域详情'),
                children: [
                  SelectableText('稳定标识：${domain.id}'),
                  Text('数据代际：${domain.generation}'),
                  SelectableText('存储来源标识：${domain.component}'),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: services.isEmpty
                        ? null
                        : () => _edit(context, domain, services),
                    child: const Text('修改状态归属'),
                  ),
                  TextButton(
                    onPressed: () => _remove(context, object),
                    child: const Text('移除此声明'),
                  ),
                ],
              ),
            ],
            if (error != null)
              Text(
                '$error 原声明保留，请在架构详情修正。',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    );
  }

  void _report(BuildContext context, String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _remove(BuildContext context, BlueprintObject domain) async {
    if (onlySelected) {
      final callers = blueprint.architecture.links
          .where((link) => link.attributes['stateDomainRef'] == domain.id)
          .map((link) => link.name)
          .join('、');
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('移除“${domain.name}”？'),
          content: Text(
            '移除本项目对该状态的存储绑定。数据库中的数据与收据继续保留。'
            '${callers.isEmpty ? '' : '\n保留以下调用待修复状态引用：$callers'}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('移除声明'),
            ),
          ],
        ),
      );
      if (!context.mounted || confirmed != true) return;
    }
    try {
      onChanged(const ServiceStateEditing().remove(blueprint, domain.id));
    } on ProjectGenerationException catch (failure) {
      _report(context, failure.message);
    } on FormatException catch (failure) {
      _report(context, failure.message);
    }
  }

  Future<void> _edit(
    BuildContext context,
    ServiceStateDomain? domain,
    List<ServiceDesign> services,
  ) async {
    final next = await showDialog<BlueprintDocument>(
      context: context,
      builder: (_) => _StateDialog(
        blueprint: blueprint,
        domain: domain,
        services: services,
        selectedService: selectedService,
      ),
    );
    if (next != null && context.mounted) onChanged(next);
  }
}

class _StateDialog extends StatefulWidget {
  final BlueprintDocument blueprint;
  final ServiceStateDomain? domain;
  final List<ServiceDesign> services;
  final String? selectedService;
  const _StateDialog({
    required this.blueprint,
    required this.domain,
    required this.services,
    required this.selectedService,
  });
  @override
  State<_StateDialog> createState() => _StateDialogState();
}

class _StateDialogState extends State<_StateDialog> {
  late final TextEditingController _name;
  late final TextEditingController _generation;
  String? _owner;
  String? _error;
  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.domain?.name ?? '服务状态');
    _generation = TextEditingController(
      text: '${widget.domain?.generation ?? 0}',
    );
    _owner =
        widget.domain?.owner ??
        (widget.services.any((s) => s.id == widget.selectedService)
            ? widget.selectedService
            : widget.services.length == 1
            ? widget.services.single.id
            : null);
  }

  @override
  void dispose() {
    _name.dispose();
    _generation.dispose();
    super.dispose();
  }

  void _save() {
    try {
      if (_owner == null) {
        throw const ProjectGenerationException('请选择负责保存这份状态的在线服务。');
      }
      final generation = int.tryParse(_generation.text);
      if (generation == null || generation < 0) {
        throw const ProjectGenerationException('数据代际需要非负整数，不会自动改用默认值。');
      }
      const edit = ServiceStateEditing();
      final domain = widget.domain;
      final result = domain == null
          ? edit.add(
              widget.blueprint,
              owner: _owner!,
              name: _name.text,
              generation: generation,
            )
          : edit.update(
              widget.blueprint,
              domain.id,
              owner: _owner!,
              name: _name.text,
              generation: generation,
            );
      Navigator.of(context).pop(result);
    } on ProjectGenerationException catch (failure) {
      setState(() => _error = failure.message);
    } on FormatException catch (failure) {
      setState(() => _error = failure.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.domain == null ? '添加持久状态域' : '修改状态归属'),
    content: SizedBox(
      width: 540,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('service-state-name'),
              controller: _name,
              maxLength: 128,
              decoration: const InputDecoration(labelText: '这份状态叫什么'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const ValueKey('service-state-owner'),
              initialValue: _owner,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '由哪个服务负责'),
              items: [
                if (_owner != null &&
                    !widget.services.any((s) => s.id == _owner))
                  DropdownMenuItem(
                    value: _owner,
                    child: const Text('原负责服务已失效'),
                  ),
                for (final service in widget.services)
                  DropdownMenuItem(
                    value: service.id,
                    child: Text(service.name),
                  ),
              ],
              onChanged: (value) => setState(() => _owner = value),
            ),
            const SizedBox(height: 12),
            const Text('保存到PostgreSQL；框架管理连接和租约，业务实现状态规则。连接材料在运行配置中填写，不写入此设计。'),
            ExpansionTile(
              title: const Text('高级：稳定引用与数据代际'),
              children: [
                if (widget.domain != null)
                  SelectableText('稳定标识：${widget.domain!.id}'),
                TextField(
                  key: const ValueKey('service-state-generation'),
                  controller: _generation,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '数据代际'),
                ),
                const Text('普通编辑保留默认代际。更换代际表示重新建立逻辑数据域，不搬迁或删除旧数据。'),
              ],
            ),
            if (widget.domain != null)
              const Text('改换负责服务只更新设计，不搬迁数据库；须审查新服务的材料与旧实例停止责任。'),
            const Text('移除声明也只影响设计，不会删除数据库中的状态或收据。'),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存数据域')),
    ],
  );
}
