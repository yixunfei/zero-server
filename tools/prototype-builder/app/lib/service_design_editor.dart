import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'service_module_editor.dart';
import 'service_configuration_editor.dart';
import 'service_declaration_dialog.dart';
import 'service_call_editor.dart';
import 'service_material_fields.dart';
import 'service_process_node_editor.dart';
import 'service_process_move_dialog.dart';
import 'service_state_editor.dart';
import 'terminology.dart';
import 'workbench_input.dart';
import 'connection_options.dart';
import 'preset_input.dart';

/// 同一个类型化编辑器的展示分段；不改变模型、保存或装配判断。
enum ServiceEditorSection { complete, responsibilities, capabilities, userData }

/// 编辑既有角色事实源；保存与推导只调用共享用例，不自行判断运行准入。
class ServiceDesignEditor extends StatefulWidget {
  final BlueprintDocument blueprint;
  final ValueChanged<BlueprintDocument> onChanged;
  final ServiceEditorSection section;
  final String? selectedServiceId;
  final Key? userDataRepairKey;
  final ValueChanged<String>? onServiceSelected;
  final VoidCallback? onOpenResponsibilities;
  final VoidCallback? onOpenCapabilities;

  const ServiceDesignEditor({
    super.key,
    required this.blueprint,
    required this.onChanged,
    this.section = ServiceEditorSection.complete,
    this.selectedServiceId,
    this.userDataRepairKey,
    this.onServiceSelected,
    this.onOpenResponsibilities,
    this.onOpenCapabilities,
  });

  @override
  State<ServiceDesignEditor> createState() => _ServiceDesignEditorState();
}

class _ServiceDesignEditorState extends State<ServiceDesignEditor> {
  String? _selectedId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.selectedServiceId;
  }

  @override
  void didUpdateWidget(covariant ServiceDesignEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedServiceId != oldWidget.selectedServiceId) {
      _selectedId = widget.selectedServiceId;
    }
  }

  void _add(ServiceRuntimeLocation location) {
    try {
      final next = const ServiceDesignEditing().add(widget.blueprint, location);
      final id = next.architecture.roles.last.id;
      setState(() {
        _selectedId = id;
        _error = null;
      });
      widget.onChanged(next);
      widget.onServiceSelected?.call(id);
    } on ProjectGenerationException catch (error) {
      setState(() => _error = error.message);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final roles = widget.blueprint.architecture.roles;
    final counts = <String, int>{};
    for (final object in widget.blueprint.architecture.allObjects) {
      counts.update(object.id, (count) => count + 1, ifAbsent: () => 1);
    }
    final rolesById = {for (final role in roles) role.id: role};
    final selectedId =
        _selectedId ?? (roles.length == 1 ? roles.single.id : null);
    final selected = counts[selectedId] == 1 ? rolesById[selectedId] : null;
    final assignment = const ServiceDesignEditing()
        .previewUnassignedOnlineCapabilities(
          widget.blueprint,
          roleId: selectedId,
        );
    final diagnostics = assignment.assembly.diagnostics;
    final capabilities = widget.section == ServiceEditorSection.capabilities;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              capabilities ? '为服务分配能力与连接' : '服务职责与本地模块',
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 8),
            Text(
              capabilities
                  ? '选择由哪个服务承担功能，再设置所需数据和接入。未选择的能力不会自动加入。'
                  : '先建立服务并说明在哪里运行。数据的负责服务与游戏房间、频道和部署节点分别设置。',
            ),
            const Text('这里保存设计；是否能生成和运行，以审查结果为准。'),
            const SizedBox(height: 12),
            if (!capabilities)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    key: const ValueKey('service-add-server'),
                    onPressed: () => _add(ServiceRuntimeLocation.server),
                    child: const Text('添加在线服务'),
                  ),
                  OutlinedButton(
                    key: const ValueKey('service-add-local'),
                    onPressed: () => _add(ServiceRuntimeLocation.local),
                    child: const Text('添加本地模块'),
                  ),
                ],
              ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (roles.isEmpty && selectedId == null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  capabilities
                      ? '请先在“服务职责与状态归属”中添加服务或本地模块。'
                      : '还没有服务。可从空白添加，再进入能力与连接分配功能。',
                ),
              )
            else ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                key: ValueKey('service-selection:$selectedId'),
                initialValue: selectedId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '正在编辑哪个服务或模块'),
                items: [
                  if (selectedId != null && !rolesById.containsKey(selectedId))
                    DropdownMenuItem(
                      value: selectedId,
                      enabled: false,
                      child: const Text(
                        '原服务已失效，请重新选择；引用保留',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  for (final entry in rolesById.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      enabled: counts[entry.key] == 1,
                      child: Text(
                        counts[entry.key] == 1
                            ? entry.value.name
                            : '标识重复，无法确定服务（${entry.key}）',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (id) {
                  if (id == null) return;
                  setState(() => _selectedId = id);
                  widget.onServiceSelected?.call(id);
                },
              ),
              if (selected == null)
                const Text('请选择唯一的服务；重复标识或失效引用需先在架构详情修正，原输入保留。')
              else
                ServiceFields(
                  key: ValueKey(selected.id),
                  role: selected,
                  blueprint: widget.blueprint,
                  onChanged: widget.onChanged,
                  section: widget.section,
                  assignment: assignment,
                  userDataRepairKey: widget.userDataRepairKey,
                ),
            ],
            if (widget.section != ServiceEditorSection.capabilities)
              ServiceStateEditor(
                blueprint: widget.blueprint,
                selectedService: selectedId,
                onChanged: widget.onChanged,
              ),
            if (widget.section != ServiceEditorSection.responsibilities)
              ServiceCallEditor(
                blueprint: widget.blueprint,
                selectedService: selectedId,
                onChanged: widget.onChanged,
              ),
            if (capabilities && widget.onOpenResponsibilities != null)
              TextButton.icon(
                key: const ValueKey('service-open-responsibilities'),
                onPressed: widget.onOpenResponsibilities,
                icon: const Icon(Icons.arrow_back),
                label: const Text('返回职责：添加、改名或调整运行位置'),
              ),
            if (widget.section == ServiceEditorSection.responsibilities &&
                widget.onOpenCapabilities != null &&
                selected != null)
              FilledButton.icon(
                key: const ValueKey('service-open-capabilities'),
                onPressed: widget.onOpenCapabilities,
                icon: const Icon(Icons.arrow_forward),
                label: const Text('继续分配能力与连接'),
              ),
            if (diagnostics.isNotEmpty) const Text('当前设计还需要修正'),
            for (final diagnostic in diagnostics)
              Text(
                diagnostic.explanation,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    );
  }
}

/// 同一服务的职责与能力字段，供表单和画板属性面板使用。
class ServiceFields extends StatefulWidget {
  final BlueprintObject role;
  final BlueprintDocument blueprint;
  final ValueChanged<BlueprintDocument> onChanged;
  final ServiceEditorSection section;
  final ServiceCapabilityAssignmentPreview? assignment;
  final bool showConnections;
  final Widget? frameworkModuleSettings;
  final Key? userDataRepairKey;
  final bool revealUserDataRepair;
  const ServiceFields({
    super.key,
    required this.role,
    required this.blueprint,
    required this.onChanged,
    required this.section,
    this.assignment,
    this.showConnections = true,
    this.frameworkModuleSettings,
    this.userDataRepairKey,
    this.revealUserDataRepair = false,
  });

  @override
  State<ServiceFields> createState() => _ServiceFieldsState();
}

class _ServiceFieldsState extends State<ServiceFields> {
  late final TextEditingController _name = TextEditingController(
    text: widget.role.name,
  );
  final _userDataRepairAnchor = GlobalKey();
  String? _error;

  bool get _editsResponsibilities =>
      widget.section == ServiceEditorSection.complete ||
      widget.section == ServiceEditorSection.responsibilities;

  @override
  void initState() {
    super.initState();
    _revealUserDataRepairAfterLayout();
  }

  @override
  void didUpdateWidget(covariant ServiceFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.role.name != oldWidget.role.name &&
        widget.role.name != _name.text) {
      _name.text = widget.role.name;
    }
    if (!oldWidget.revealUserDataRepair ||
        oldWidget.role.id != widget.role.id) {
      _revealUserDataRepairAfterLayout();
    }
  }

  void _revealUserDataRepairAfterLayout() {
    if (!widget.revealUserDataRepair) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _userDataRepairAnchor.currentContext;
      if (mounted && widget.revealUserDataRepair && target != null) {
        Scrollable.ensureVisible(target, alignment: 0.1);
      }
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _apply(
    ServiceRuntimeLocation location,
    Iterable<OnlineCapability> features,
  ) {
    try {
      final next = const ServiceDesignEditing().save(
        widget.blueprint,
        ServiceDesign(
          // 能力与数据编辑保持当前名称，避免提交隐藏的名称输入。
          role: widget.role.copyWith(
            name: _editsResponsibilities ? _name.text.trim() : widget.role.name,
          ),
          location: location,
          features: features,
        ),
      );
      setState(() => _error = null);
      widget.onChanged(next);
    } on ProjectGenerationException catch (error) {
      setState(() => _error = error.message);
    }
  }

  void _deriveData() {
    try {
      final next = const ServiceDesignEditing().addDefaultDataDomain(
        widget.blueprint,
        widget.role.id,
      );
      setState(() => _error = null);
      widget.onChanged(next);
    } on ProjectGenerationException catch (error) {
      setState(() => _error = error.message);
    } on FormatException catch (error) {
      setState(() => _error = error.message.toString());
    }
  }

  void _setFrameworkModule(String attribute, bool enabled) {
    try {
      const editing = ServiceDesignEditing();
      final configure = switch (attribute) {
        ServiceDesign.localCacheAttribute => editing.configureLocalCache,
        ServiceDesign.discoveryAttribute => editing.configureNacosDiscovery,
        ServiceDesign.otlpTraceAttribute => editing.configureOtlpTrace,
        _ => throw StateError('Unknown framework module'),
      };
      final next = configure(
        widget.blueprint,
        roleId: widget.role.id,
        enabled: enabled,
      );
      setState(() => _error = null);
      widget.onChanged(next);
    } on ProjectGenerationException catch (error) {
      setState(() => _error = error.message);
    } on FormatException catch (error) {
      setState(() => _error = error.message.toString());
    }
  }

  Future<void> _migrateFramework(LegacyServiceModule kind) async {
    try {
      final preview = const ServiceFrameworkMigration().preview(
        widget.blueprint,
        widget.role.id,
        kind,
      );
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('迁移${kind.label}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${preview.module.ownerRef}.${kind.attribute} → ${preview.module.id}'),
                Text('运行归属 ${preview.process ?? '本机进程'}'),
                const Text('保留职责级参数和部署键，生成前请重新审查来源。'),
                if (preview.discovery case final impact?) ...[
                  Text('材料键 ${impact.materialKey}'),
                  Text('发布端点 ${impact.endpoints.join('、')}'),
                  if (impact.kafkaCalls.isNotEmpty)
                    Text('Kafka 选路关系 ${impact.kafkaCalls.join('、')}'),
                ],
                for (final value in preview.parameters)
                  Text('${value.parameter.label} ${value.value} ${value.parameter.unit ?? ''} · ${value.sourceChain.join(' → ')}'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              key: ValueKey('confirm-${kind.name}-module-migration'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认迁移'),
            ),
          ],
        ),
      );
      if (!mounted || accepted != true) return;
      final next = preview.accept(widget.blueprint);
      setState(() => _error = null);
      widget.onChanged(next);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  void _assignUnassigned(Set<OnlineCapability> expectedAdditions) {
    try {
      final next = const ServiceDesignEditing()
          .assignUnassignedOnlineCapabilities(
            widget.blueprint,
            roleId: widget.role.id,
            expectedAdditions: expectedAdditions,
          );
      setState(() => _error = null);
      widget.onChanged(next);
    } on ProjectGenerationException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Widget? _assignmentPreview() {
    final preview = widget.assignment;
    if (preview == null) return null;
    if (preview.blockedReason != null) return Text(preview.blockedReason!);
    if (preview.additions.isEmpty) {
      return const Text('当前在线需求均已有服务承担；仍可逐项调整职责。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('接收服务：${preview.target!.name}（远端）'),
        Text('尚未分配：${preview.additions.map((item) => item.label).join('、')}'),
        const Text('只增加列出的职责；数据、接入和进程仍由你审查配置。'),
        FilledButton(
          key: const ValueKey('service-assign-unassigned'),
          onPressed: () => _assignUnassigned(preview.additions),
          child: Text(
            '将这 ${preview.additions.length} 项分配给${preview.target!.name}',
          ),
        ),
      ],
    );
  }

  Future<void> _repairDeclaration() async {
    final original = widget.role;
    final repaired = await repairServiceDeclaration(context, original);
    if (!mounted || repaired == null) return;
    // Never overwrite a design changed while the dialog was open.
    if (!identical(original, widget.role)) {
      setState(() => _error = '设计已更新，请重新打开修正窗口检查当前内容。');
      return;
    }
    try {
      final next = const ServiceDesignEditing().save(
        widget.blueprint,
        repaired,
      );
      setState(() => _error = null);
      widget.onChanged(next);
    } on ProjectGenerationException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Widget _feature(ServiceDesign service, OnlineCapability feature) =>
      CheckboxListTile(
        key: ValueKey('service-feature:${feature.name}'),
        contentPadding: EdgeInsets.zero,
        title: Text(feature.label),
        subtitle: Text(serviceCapabilityDescription(feature, service.location)),
        value: service.features.contains(feature),
        onChanged: (enabled) {
          final next = {...service.features};
          enabled == true ? next.add(feature) : next.remove(feature);
          _apply(service.location, next);
        },
      );

  Widget _deriveDataButton() => KeyedSubtree(
    key: widget.revealUserDataRepair
        ? _userDataRepairAnchor
        : widget.userDataRepairKey,
    child: OutlinedButton(
      key: const ValueKey('service-derive-data'),
      onPressed: _deriveData,
      child: const Text('添加默认私有用户数据'),
    ),
  );

  List<Widget> _ownedData(
    BuildContext context,
    ServiceDesign service,
    Iterable<BlueprintObject> domains,
  ) => [
    if (domains.isNotEmpty) ...[
      const SizedBox(height: 12),
      const Text('由此服务负责的数据'),
      for (final domain in domains) ...[
        Text(domain.name),
        if (domain.attributes['provider'] == 'bounded-memory')
          const Text('保存在当前进程内存，退出后丢失；没有外部数据库连接。'),
        if (domain.attributes['serviceFeature'] is String &&
            !service.features.any(
              (f) => f.name == domain.attributes['serviceFeature'],
            ))
          Text(
            '“${domain.name}”仍保留，但相应职责已取消。请审查数据归属或重新选择职责。',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ],
  ];

  @override
  Widget build(BuildContext context) {
    ServiceDesign? service;
    String? formatError;
    try {
      service = ServiceDesign.read(widget.role);
    } on FormatException catch (error) {
      formatError = error.message.toString();
    }
    final current = service;
    final hasOtlpModule = widget.blueprint.architecture.moduleInstances.any(
      (module) => module.isOtlpTrace && module.ownerRef == widget.role.id,
    );
    final hasNacosModule = widget.blueprint.architecture.moduleInstances.any(
      (module) => module.isNacosDiscovery && module.ownerRef == widget.role.id,
    );
    final moduleLabels = serviceModuleLabels(widget.blueprint, widget.role.id);
    final editResponsibilities = _editsResponsibilities;
    final userDataOnly = widget.section == ServiceEditorSection.userData;
    final editCapabilities =
        widget.section == ServiceEditorSection.complete ||
        widget.section == ServiceEditorSection.capabilities;
    final invalidModules = [
      for (final entry in {
        ServiceDesign.localCacheAttribute: '本地缓存',
        ServiceDesign.discoveryAttribute: 'Nacos 发现',
        ServiceDesign.otlpTraceAttribute: '本机 OTLP 出口',
      }.entries)
        if (widget.role.attributes.containsKey(entry.key) &&
            widget.role.attributes[entry.key] is! bool)
          entry,
    ];
    final domains = widget.blueprint.architecture.dataDomains
        .where((d) => d.attributes['ownerRef'] == widget.role.id)
        .toList();
    final userDomains = domains.where(
      (d) => d.attributes['serviceFeature'] == OnlineCapability.userData.name,
    );
    final canDeriveData =
        current?.features.contains(OnlineCapability.userData) == true &&
        userDomains.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        if (userDataOnly && current != null) ...[
          _feature(current, OnlineCapability.userData),
          if (canDeriveData) _deriveDataButton(),
          ..._ownedData(context, current, userDomains),
        ] else if (current == null) ...[
          Text(formatError ?? '这个已有角色尚未指定运行位置和职责。原有内容保留，选择后才转换。'),
          if (formatError != null && invalidModules.isNotEmpty)
            for (final entry in invalidModules)
              OutlinedButton(
                onPressed: () => _setFrameworkModule(entry.key, false),
                child: Text('清除无效的${entry.value}开关'),
              )
          else if (formatError != null) ...[
            const Text('原值和引用均保留；可重新指定当前工具能够识别的运行位置与职责。'),
            OutlinedButton(
              key: const ValueKey('service-repair-declaration'),
              onPressed: _repairDeclaration,
              child: const Text('重新指定运行位置与职责'),
            ),
          ] else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () =>
                      _apply(ServiceRuntimeLocation.server, const []),
                  child: const Text('作为在线服务继续编辑'),
                ),
                OutlinedButton(
                  onPressed: () =>
                      _apply(ServiceRuntimeLocation.local, const []),
                  child: const Text('作为本地模块继续编辑'),
                ),
              ],
            ),
        ] else ...[
          if (editResponsibilities) ...[
            TextField(
              key: const ValueKey('service-name'),
              controller: _name,
              decoration: pendingInput(
                context,
                const InputDecoration(
                  labelText: '显示名称',
                  helperText: '改名不会改变已有引用。',
                ),
                pending: _name.text.trim().isEmpty,
              ),
              onChanged: (_) => _apply(current.location, current.features),
            ),
            if (_error != null && _name.text.trim().isEmpty)
              WorkbenchNotice(_error!, error: true),
            const SizedBox(height: 12),
            DropdownButtonFormField<ServiceRuntimeLocation>(
              key: ValueKey('service-location:${current.location.name}'),
              initialValue: current.location,
              decoration: const InputDecoration(labelText: '在哪里执行这些职责'),
              items: [
                for (final value in ServiceRuntimeLocation.values)
                  DropdownMenuItem(value: value, child: Text(value.label)),
              ],
              onChanged: (value) {
                if (value != null) _apply(value, current.features);
              },
            ),
            Text(current.location.description),
          ] else
            Text('${current.name} · ${current.location.label}'),
          const SizedBox(height: 12),
          if (editCapabilities) ...[
            const Text('框架模块'),
            if (widget.blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion)
              SwitchListTile(
                key: const ValueKey('service-local-cache'),
                contentPadding: EdgeInsets.zero,
                title: const Text('本地缓存'),
                subtitle: const Text('当前服务实例独享。支持有界读写和失效，退出后丢失。'),
                value: current.localCache,
                onChanged: (enabled) => _setFrameworkModule(
                  ServiceDesign.localCacheAttribute,
                  enabled,
                ),
              ),
            ServiceModuleEditor(
              key: ValueKey('cache-module-editor:${current.id}'),
              blueprint: widget.blueprint,
              serviceId: current.id,
              onChanged: widget.onChanged,
            ),
            if (!hasNacosModule) SwitchListTile(
              key: const ValueKey('service-nacos-discovery'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Nacos 发现'),
              subtitle: const Text('向外部 Nacos 发布本服务已启动的接入端点。'),
              value: current.nacosDiscovery,
              onChanged: current.remote || current.nacosDiscovery
                  ? (enabled) => _setFrameworkModule(
                      ServiceDesign.discoveryAttribute,
                      enabled,
                    )
                  : null,
            ),
            if (current.nacosDiscovery &&
                widget.blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion)
              TextButton(
                key: ValueKey('preview-nacos-module-migration:${current.id}'),
                onPressed: () => _migrateFramework(LegacyServiceModule.nacos),
                child: const Text('迁移旧 Nacos 发现…'),
              ),
            if (!hasOtlpModule && (current.remote ||
                current.otlpTrace ||
                ServiceCallPlan.nonKafkaTraceCandidates(
                  widget.blueprint.architecture,
                ).contains(current.id)))
              SwitchListTile(
                key: const ValueKey('service-otlp-trace'),
                contentPadding: EdgeInsets.zero,
                title: const Text('本机 OTLP 出口'),
                subtitle: const Text('需要已装配的通信关系和调用链诊断。向本机 Collector 发送采样记录。'),
                value: current.otlpTrace,
                onChanged: (enabled) => _setFrameworkModule(
                  ServiceDesign.otlpTraceAttribute,
                  enabled,
                ),
              ),
            if (current.otlpTrace &&
                widget.blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion)
              TextButton(
                key: ValueKey('preview-otlp-module-migration:${current.id}'),
                onPressed: () => _migrateFramework(LegacyServiceModule.otlp),
                child: const Text('迁移旧 OTLP 出口…'),
              ),
            if (current.otlpTrace || hasOtlpModule)
              ExpansionTile(
                key: ValueKey('service-otlp-parameters:${current.id}'),
                title: const Text('调用链与本机 Collector 参数'),
                children: [
                  ServiceConfigurationEditor(
                    blueprint: widget.blueprint,
                    serviceId: current.id,
                    parameterPrefix: serviceTraceParameterPrefix,
                    onChanged: widget.onChanged,
                  ),
                ],
              ),
            ?widget.frameworkModuleSettings,
            if (widget.blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) ...[
              ?_assignmentPreview(),
              const SizedBox(height: 12),
              const Text('按需添加现成能力'),
              const Text('可以全部不选，生成通用业务扩展入口；具体业务由你实现。网络、配置和资源生命周期仍由框架负责。'),
              for (final feature in OnlineCapability.values)
                _feature(current, feature),
              if (canDeriveData) _deriveDataButton(),
            ],
          ] else ...[
            const Text('已分配的能力'),
            Text(
              [
                for (final feature in current.features) feature.label,
                if (moduleLabels.isNotEmpty) '已声明模块 $moduleLabels',
                if (current.features.isEmpty && moduleLabels.isEmpty)
                  '自定义业务扩展入口。可按需添加能力，已声明的在线需求仍须分配。',
              ].join('、'),
            ),
          ],
          if (domains.isEmpty && !editCapabilities)
            const Text('尚无归属此服务的数据；在下一步选择用户数据后可推导私有数据域。'),
          ..._ownedData(context, current, domains),
          if (editCapabilities && widget.showConnections)
            ServiceConnections(
              key: ValueKey('connections:${current.id}'),
              blueprint: widget.blueprint,
              service: current,
              onChanged: widget.onChanged,
            ),
          if (current.remote && widget.showConnections)
            ExpansionTile(
              title: const Text('本服务的部署材料键'),
              children: [
                ServiceMaterialFields(
                  blueprint: widget.blueprint,
                  references: ServiceAssemblyPlan.resolve(widget.blueprint)
                      .materialReferences
                      .values
                      .where((reference) => reference.roleId == current.id),
                  onChanged: widget.onChanged,
                ),
              ],
            ),
        ],
        if (_error != null &&
            (!editResponsibilities ||
                _name.text.trim().isNotEmpty ||
                current == null))
          WorkbenchNotice(_error!, error: true),
        if (!userDataOnly)
          ExpansionTile(
            title: const Text('标识与引用详情'),
            children: [
              ListTile(
                title: const Text('稳定标识'),
                subtitle: Text(widget.role.id),
              ),
              ListTile(
                title: const Text('已有引用'),
                subtitle: Text(
                  widget.role.refs.isEmpty ? '无' : widget.role.refs.join('、'),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// 服务接入与进程位置复用现有 endpoints/deployments，不增加平行配置。
class ServiceConnections extends StatefulWidget {
  final BlueprintDocument blueprint;
  final ServiceDesign service;
  final String? focusedEndpointId;
  final ValueChanged<BlueprintDocument> onChanged;
  const ServiceConnections({
    super.key,
    required this.blueprint,
    required this.service,
    this.focusedEndpointId,
    required this.onChanged,
  });

  @override
  State<ServiceConnections> createState() => _ServiceConnectionsState();
}

class _ServiceConnectionsState extends State<ServiceConnections> {
  String? _error;

  void _createProcess() {
    final used = widget.blueprint.architecture.allObjects
        .map((o) => o.id)
        .toSet();
    var sequence = 1;
    while (used.contains('process.service$sequence')) {
      sequence++;
    }
    _place('process.service$sequence', '${widget.service.name}独立进程');
  }

  void _removeEmptyProcess(String id) {
    try {
      final next = const ServiceDesignEditing().removeEmptyProcess(
        widget.blueprint,
        processId: id,
      );
      setState(() => _error = null);
      widget.onChanged(next);
    } on ProjectGenerationException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Future<void> _place(String id, String name) async {
    try {
      final preview = const ServiceProcessMove().preview(
        widget.blueprint,
        roleId: widget.service.id,
        processId: id,
        processName: name,
      );
      if (!preview.changed) return;
      if (preview.sources.isNotEmpty) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (_) => ServiceProcessMoveDialog(preview: preview),
        );
        if (!mounted || confirmed != true) return;
      }
      final next = preview.accept(widget.blueprint);
      setState(() => _error = null);
      widget.onChanged(next);
    } on ProjectGenerationException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final allDeployments = widget.blueprint.architecture.deployments;
    final deployments = allDeployments.where(isSimpleServiceProcess).toList();
    final counts = <String, int>{};
    for (final object in widget.blueprint.architecture.allObjects) {
      counts.update(object.id, (count) => count + 1, ifAbsent: () => 1);
    }
    final connectionObjects = [
      ...deployments,
      ...widget.blueprint.architecture.endpoints,
    ];
    if (connectionObjects.any((object) => counts[object.id] != 1)) {
      return const Text('接入或进程标识重复，无法确定修改对象；请在架构详情修正，原输入保留。');
    }
    final assigned = deployments
        .where(
          (deployment) =>
              deploymentReferencesRole(deployment, widget.service.id),
        )
        .toList();
    final owned = widget.blueprint.architecture.endpoints
        .where((e) => e.attributes['ownerRef'] == widget.service.id)
        .toList();
    final focused = owned
        .where((e) => e.id == widget.focusedEndpointId)
        .firstOrNull;
    return ExpansionTile(
      title: const Text('接入方式与运行进程'),
      initiallyExpanded:
          widget.service.remote || widget.focusedEndpointId != null,
      childrenPadding: const EdgeInsets.only(bottom: 12),
      children: [
        if (!widget.service.remote && owned.isNotEmpty)
          Text(
            '当前模块在用户本地执行，但仍有已配置入口。请审查并取消不需要的监听。',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (widget.service.remote || owned.isNotEmpty) ...[
          const Text(
            '按需开放 TCP、WebSocket、KCP 或 HTTP 接入。KCP 使用 TLS TCP 控制端口和 UDP 数据端口。仅由其他服务调用时，可以关闭客户端入口。',
          ),
          for (final transport in const ['tcp', 'websocket', 'kcp', 'http'])
            _EndpointFields(
              key: ValueKey((
                widget.service.id,
                transport,
                focused?.attributes['transport'] == transport
                    ? focused?.id
                    : null,
              )),
              blueprint: widget.blueprint,
              roleId: widget.service.id,
              transport: transport,
              focusedEndpointId: focused?.attributes['transport'] == transport
                  ? focused?.id
                  : null,
              onChanged: widget.onChanged,
            ),
        ],
        if (widget.service.remote) ...[
          const SizedBox(height: 12),
          InputDecorator(
            isEmpty: assigned.length != 1,
            decoration: const InputDecoration(labelText: '由哪个进程运行'),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: ValueKey(
                  'service-process:${widget.service.id}:${assigned.map((d) => d.id).join(',')}',
                ),
                isExpanded: true,
                isDense: true,
                value: assigned.singleOrNull?.id,
                hint: const Text('选择已有进程，或在下方创建'),
                items: [
                  for (final process in deployments)
                    DropdownMenuItem(
                      value: process.id,
                      child: Text(
                        process.name,
                        key: ValueKey('service-process-option:${process.id}'),
                      ),
                    ),
                ],
                onChanged: (id) {
                  if (id != null) {
                    _place(id, deployments.firstWhere((d) => d.id == id).name);
                  }
                },
              ),
            ),
          ),
          if (assigned.length > 1)
            Text(
              '此服务被多个进程引用，请明确选择运行进程并审查已有放置。',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (assigned.singleOrNull case final process?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: ServiceProcessNodeEditor(
                blueprint: widget.blueprint,
                process: process,
                onChanged: widget.onChanged,
              ),
            ),
          OutlinedButton(
            key: const ValueKey('service-default-process'),
            onPressed: () => _place('process.main', '服务进程'),
            child: const Text('放入默认服务进程'),
          ),
          OutlinedButton(
            key: const ValueKey('service-new-process'),
            onPressed: _createProcess,
            child: const Text('新建进程运行此服务'),
          ),
          const Text('一个进程可承载多个服务。不同进程独立启动和关闭，内存状态不共享。请在运行边界按实际部署选择一台或多台机器。'),
          if (allDeployments.length > deployments.length)
            const Text('详细部署单元与实例组可在“部署与资源”编辑。'),
          for (final process in deployments.where(
            (d) =>
                d.attributes['roleRefs'] is List &&
                (d.attributes['roleRefs'] as List).isEmpty,
          ))
            ListTile(
              title: Text('“${process.name}”已没有服务'),
              subtitle: const Text('移除前检查引用；详细放置或仍被引用的进程会保留并提示。'),
              trailing: TextButton(
                key: ValueKey('service-remove-empty-process:${process.id}'),
                onPressed: () => _removeEmptyProcess(process.id),
                child: const Text('移除空进程'),
              ),
            ),
        ] else
          const Text('本地模块随用户程序运行，不需要远端服务进程。'),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}

class _EndpointFields extends StatefulWidget {
  final BlueprintDocument blueprint;
  final String roleId;
  final String transport;
  final String? focusedEndpointId;
  final ValueChanged<BlueprintDocument> onChanged;
  const _EndpointFields({
    super.key,
    required this.blueprint,
    required this.roleId,
    required this.transport,
    required this.focusedEndpointId,
    required this.onChanged,
  });

  @override
  State<_EndpointFields> createState() => _EndpointFieldsState();
}

class _EndpointFieldsState extends State<_EndpointFields> {
  final _fieldsAnchor = GlobalKey();

  @override
  void initState() {
    super.initState();
    _revealAfterLayout();
  }

  void _revealAfterLayout() {
    if (widget.focusedEndpointId == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _fieldsAnchor.currentContext;
      if (mounted && widget.focusedEndpointId != null && target != null) {
        Scrollable.ensureVisible(target, alignment: 0.1);
      }
    });
  }

  BlueprintObject? _uniqueEndpoint(BlueprintDocument blueprint) {
    final id =
        widget.focusedEndpointId ??
        'endpoint.${widget.roleId}.${widget.transport}';
    final matches = blueprint.architecture.endpoints.where((e) => e.id == id);
    return matches.length == 1 ? matches.single : null;
  }

  BlueprintObject? get _endpoint => _uniqueEndpoint(widget.blueprint);
  Map get _bind => _endpoint?.attributes['bind'] is Map
      ? _endpoint!.attributes['bind'] as Map
      : const {};
  late final TextEditingController _host = TextEditingController(
    text:
        _bind['address']?.toString() ?? (_endpoint == null ? '127.0.0.1' : ''),
  );
  late final TextEditingController _port = TextEditingController(
    text: _bind['port']?.toString() ?? (_endpoint == null ? '0' : ''),
  );
  late final TextEditingController _dataPort = TextEditingController(
    text: _bind['dataPort']?.toString() ?? '0',
  );
  bool get _kcp => widget.transport == 'kcp';
  String? _error;

  @override
  void didUpdateWidget(covariant _EndpointFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = _uniqueEndpoint(oldWidget.blueprint);
    if (old?.attributes['bind'].toString() !=
            _endpoint?.attributes['bind'].toString() &&
        _endpoint != null) {
      final address = _bind['address']?.toString() ?? '';
      final port = _bind['port']?.toString() ?? '';
      if (_host.text != address) _host.text = address;
      if (_port.text != port) _port.text = port;
      if (_kcp) {
        final dataPort = _bind['dataPort']?.toString() ?? '0';
        if (_dataPort.text != dataPort) _dataPort.text = dataPort;
      }
    }
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    if (_kcp) _dataPort.dispose();
    super.dispose();
  }

  void _save(bool enabled, {ServiceEndpointSecurity? security}) {
    final port = int.tryParse(_port.text);
    final udp = _kcp ? int.tryParse(_dataPort.text) : null;
    final invalid = enabled &&
        (port == null || port < 0 || port > 65535 || _host.text.trim().isEmpty ||
            (_kcp && (udp == null || udp < 0 || udp > 65535)));
    try {
      final next = const ServiceDesignEditing().configureEndpoint(
        widget.blueprint,
        roleId: widget.roleId,
        transport: widget.transport,
        enabled: enabled,
        endpointId: widget.focusedEndpointId,
        security: security,
        host: _host.text,
        port: port ?? _port.text,
        dataPort: _kcp ? (udp ?? _dataPort.text) : null,
      );
      setState(() => _error = invalid ? '请填写监听地址和 0–65535 的整数端口；输入已保留。' : null);
      widget.onChanged(next);
    } on ProjectGenerationException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = switch (widget.transport) {
      'tcp' => 'TCP',
      'kcp' => 'KCP',
      'http' => 'HTTP/HTTPS',
      _ => 'WebSocket',
    };
    ServiceEndpointSecurity? security;
    String? securityError;
    if (_endpoint != null) {
      try {
        security = ServiceEndpointSecurity.read(_endpoint!);
      } on FormatException catch (error) {
        securityError = error.message;
      }
    }
    final extra = widget.blueprint.architecture.endpoints.where(
      (e) =>
          e.attributes['ownerRef'] == widget.roleId &&
          e.attributes['transport'] == widget.transport &&
          e.id != _endpoint?.id,
    );
    return Column(
      key: _fieldsAnchor,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          key: ValueKey('service-transport:${widget.transport}'),
          contentPadding: EdgeInsets.zero,
          title: Text('$label 接入'),
          value: _endpoint != null,
          onChanged: (value) => _save(value == true),
        ),
        if (_endpoint != null) ...[
          if (_kcp) const Text('TLS TCP 控制连接认证后签发受保护的 UDP 会话。'),
          if (!_kcp) DropdownButtonFormField<ServiceEndpointSecurity>(
            key: ValueKey(
              'service-security:${widget.transport}:${security?.name ?? 'unknown'}',
            ),
            initialValue: security,
            decoration: InputDecoration(
              labelText: '$label 传输保护',
              errorText: securityError,
            ),
            items: [
              for (final option in ServiceEndpointSecurity.values)
                DropdownMenuItem(value: option, child: Text(option.label)),
            ],
            onChanged: (value) {
              if (value != null) _save(true, security: value);
            },
          ),
          if (!_kcp && security != null) Text(security.description),
          const SizedBox(height: 12),
          PresetInput(
            id: 'service-host:${widget.transport}',
            controller: _host,
            options: listenAddresses,
            requiredValue: true,
            decoration: InputDecoration(labelText: '$label 监听地址'),
            onChanged: (_) => _save(true),
          ),
          const SizedBox(height: 10),
          PresetInput(
            id: 'service-port:${widget.transport}',
            controller: _port,
            options: listenerPorts,
            requiredValue: true,
            decoration: InputDecoration(
                labelText: _kcp ? 'TLS TCP 控制端口' : '$label 端口',
                helperText: '0 仅表示由操作系统分配临时端口，不表示默认、关闭或无限。',
            ),
            keyboardType: TextInputType.number,
            onChanged: (_) => _save(true),
          ),
          if (_kcp)
            PresetInput(
              id: 'service-data-port:kcp',
              controller: _dataPort,
              options: listenerPorts,
              requiredValue: true,
              decoration: const InputDecoration(labelText: 'UDP 数据端口'),
              keyboardType: TextInputType.number,
              onChanged: (_) => _save(true),
            ),
        ],
        if (extra.isNotEmpty)
          Text(
            '已有其他 $label 入口仍保留，请在入口详情中审查：${extra.map((e) => e.name).join('、')}。',
          ),
        if (_error != null) WorkbenchNotice(_error!, error: true),
      ],
    );
  }
}
