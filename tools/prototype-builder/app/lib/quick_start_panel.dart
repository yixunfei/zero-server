import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'server_slot_controls.dart';
import 'shared_widgets.dart';
import 'workbench_appearance.dart';

/// 首屏快速开局：先得到完整的四层架构草案，再逐项修改。
class QuickStartPanel extends StatefulWidget {
  final QuickStartRequest initialRequest;
  final ValueChanged<QuickStartRequest> onChanged;
  final ValueChanged<QuickStartRequest> onApply;

  const QuickStartPanel({
    super.key,
    required this.initialRequest,
    required this.onChanged,
    required this.onApply,
  });

  @override
  State<QuickStartPanel> createState() => _QuickStartPanelState();
}

class _QuickStartPanelState extends State<QuickStartPanel> {
  static const _headroomOptions = [0, 20, 30, 50, 100, 200];

  late GameArchetype _archetype;
  late ArchitectureScale _scale;
  late bool _identity;
  late bool _persistence;
  late bool _observability;
  late bool _operations;
  late bool _hotUpdate;
  late ServerTopology _topology;
  late List<ServerSlot> _serverSlots;
  late int _headroomPercent;
  late AvailabilityTier _availability;
  late DeploymentTarget _deploymentTarget;
  late Set<String> _capabilityIds;
  late Map<String, List<String>> _rolePlacementPlans;
  late Set<String> _componentIds;
  late bool _deriveDefaultComponents;
  late int _actorShardCount;
  late bool _persistentActorMailbox;
  late RoomStateOwner _roomStateOwner;
  late final TextEditingController _ccuController;
  late final TextEditingController _shardController;
  bool _collapsed = false;

  @override
  void initState() {
    super.initState();
    _archetype = widget.initialRequest.archetype;
    _scale = widget.initialRequest.scale;
    _identity = widget.initialRequest.includeIdentity;
    _persistence = widget.initialRequest.includePersistence;
    _observability = widget.initialRequest.includeObservability;
    _operations = widget.initialRequest.includeOperations;
    _hotUpdate = widget.initialRequest.includeHotUpdate;
    _topology = widget.initialRequest.topology;
    _serverSlots = [...widget.initialRequest.serverSlots];
    if (_serverSlots.isEmpty &&
        _scale.commercial &&
        _topology != ServerTopology.monolith) {
      _serverSlots = _requiredServerSlots();
    }
    _headroomPercent =
        _headroomOptions.contains(widget.initialRequest.headroomPercent)
        ? widget.initialRequest.headroomPercent
        : 30;
    _availability = _scale.commercial
        ? (widget.initialRequest.availability ?? _scale.defaultAvailability)
        : AvailabilityTier.single;
    if (_scale.commercial && _topology == ServerTopology.monolith) {
      _availability = AvailabilityTier.single;
    }
    _deploymentTarget = _scale.commercial
        ? (widget.initialRequest.deploymentTarget ??
              _scale.defaultDeploymentTarget)
        : DeploymentTarget.localProcess;
    _capabilityIds = {
      for (final id in widget.initialRequest.capabilities)
        if (id.trim().isNotEmpty) id.trim(),
    };
    _rolePlacementPlans = {
      for (final entry in widget.initialRequest.rolePlacementPlans.entries)
        entry.key: entry.value
            .map(
              (value) =>
                  value.trim().replaceFirst(RegExp(r'^deployment\.'), ''),
            )
            .where((value) => value.isNotEmpty)
            .toSet()
            .toList(),
    };
    _componentIds = {
      for (final id in widget.initialRequest.components)
        if (id.trim().isNotEmpty) id.trim(),
    };
    _deriveDefaultComponents = widget.initialRequest.deriveDefaultComponents;
    _actorShardCount = widget.initialRequest.actorShardCount < 0
        ? 0
        : widget.initialRequest.actorShardCount;
    _persistentActorMailbox = widget.initialRequest.persistentActorMailbox;
    _roomStateOwner = widget.initialRequest.roomStateOwner;
    final requestedPeak = widget.initialRequest.peakConcurrentPlayers;
    final peak = requestedPeak != null && requestedPeak > 0
        ? requestedPeak.clamp(1, 1000000).toInt()
        : _scale.defaultPeakCcu;
    _ccuController = TextEditingController(text: '$peak');
    _shardController = TextEditingController(
      text: _actorShardCount > 0 ? '$_actorShardCount' : '',
    );
  }

  @override
  void dispose() {
    _ccuController.dispose();
    _shardController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (_collapsed) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 18),
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        decoration: BoxDecoration(
          color: context.workbenchColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: context.workbenchColors.outlineVariant),
        ),
        child: Row(
          children: [
            Icon(Icons.auto_awesome_outlined, size: 17, color: colors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '快速开局已收起；你仍然可以从空白需求开始。',
                style: TextStyle(
                  fontSize: 11,
                  color: context.workbenchColors.onSurfaceVariant,
                ),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _collapsed = false),
              child: const Text('展开快速开局'),
            ),
          ],
        ),
      );
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 22),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.workbenchColors.outlineVariant),
        boxShadow: const [
          BoxShadow(
            color: Color(0x22000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _header(context),
          const SizedBox(height: 4),
          Text(
            '选择游戏形态和规模，先得到一套包含接入、逻辑、数据、运行四层的架构草案。'
            '它会同时写入示例需求、五类验收、目录选择、配置初值和场景参考；'
            '所有内容都可以在后续页面逐项修改。',
            style: TextStyle(
              color: context.workbenchColors.onSurfaceVariant,
              fontSize: 12,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 14),
          _archetypeGrid(context),
          const SizedBox(height: 18),
          _scaleSelector(context),
          const SizedBox(height: 14),
          _topologySelector(context),
          if (_splitTopology) ...[
            const SizedBox(height: 12),
            _customServerEditor(
              context,
              structural: _topology == ServerTopology.custom,
            ),
            if (_serverSlots.length > 1) ...[
              const SizedBox(height: 12),
              _rolePlacementSelector(context),
            ],
          ],
          const SizedBox(height: 14),
          _capacitySelector(context),
          const SizedBox(height: 14),
          _capabilitySelector(context),
          const SizedBox(height: 14),
          _componentSelector(context),
          const SizedBox(height: 14),
          _baselineSelector(context),
          const SizedBox(height: 16),
          _summary(context),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: .16),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(Icons.auto_awesome, size: 19, color: colors.primary),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '商业拓扑规划',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                    ),
                  ),
                  StatusPill(
                    text: '可编辑起点',
                    color: context.workbenchColors.primary,
                  ),
                ],
              ),
              SizedBox(height: 4),
              Text(
                '不是模板锁定：先生成结构，再逐项确认与替换。',
                style: TextStyle(
                  color: context.workbenchColors.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        FilledButton.icon(
          onPressed: _apply,
          icon: const Icon(Icons.arrow_forward, size: 16),
          label: const Text('生成草案'),
        ),
        const SizedBox(width: 4),
        TextButton(
          onPressed: () => setState(() => _collapsed = true),
          child: const Text('收起'),
        ),
      ],
    );
  }

  Widget _archetypeGrid(BuildContext context) => Wrap(
    spacing: 10,
    runSpacing: 10,
    children: [
      for (final archetype in GameArchetype.values)
        _ArchetypeCard(
          archetype: archetype,
          selected: _archetype == archetype,
          onTap: () {
            setState(() => _archetype = archetype);
            _notifyChanged();
          },
        ),
    ],
  );

  Widget _scaleSelector(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const _MiniHeading(
        title: '1  运行规模',
        body: '规模决定是否拆分接入/登录/游戏、是否启用持久化与生产基线；不会改变玩法需求。',
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final scale in ArchitectureScale.values)
            ChoiceChip(
              label: Text(scale.label),
              tooltip: scale.description,
              selected: _scale == scale,
              onSelected: (_) => _changeScale(scale),
            ),
        ],
      ),
    ],
  );

  Widget _topologySelector(BuildContext context) {
    if (!_scale.commercial) {
      return const _MiniHeading(
        title: '2  服务器拓扑',
        body: '原型验证固定为单进程，不拆独立登录、中心或管理服务器；切换到商业规模后可选择拆分。',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _MiniHeading(
          title: '2  服务器拓扑',
          body:
              '单进程也可以用于商业单服或小规模部署；网关+逻辑不自动等于中心服，'
              '中心服和观测节点不会在没有开启对应基线时被默认生成。',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final topology in ServerTopology.values)
              ChoiceChip(
                label: Text(topology.label),
                tooltip: topology.description,
                selected: _topology == topology,
                onSelected: (_) => _changeTopology(topology),
              ),
          ],
        ),
        if (_scale.commercial && _topology == ServerTopology.monolith)
          _inlineWarning(
            '单进程固定单实例，不提供进程级高可用；需要多副本或故障切换时请选择网关+逻辑、控制面+数据面或自定义拆分。',
          ),
      ],
    );
  }

  Widget _rolePlacementSelector(BuildContext context) {
    final roles = _placementRoles;
    if (roles.isEmpty) return const SizedBox.shrink();
    final deploymentKeys = _serverSlots.map((slot) => slot.key).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _MiniHeading(
          title: '角色放置计划',
          body: '这里指定同一角色可以落在哪些部署。留空表示沿用形态默认位置；多选后会按实际放置生成区域副本、容量和消息端点。',
        ),
        const SizedBox(height: 8),
        for (final role in roles)
          Container(
            key: ValueKey('role-placement-plan-${role.id}'),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 7),
            decoration: BoxDecoration(
              color: context.workbenchColors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: context.workbenchColors.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${role.name} · ${role.id}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final key in deploymentKeys)
                      FilterChip(
                        key: ValueKey('role-placement-${role.id}-$key'),
                        label: Text(_slotName(key)),
                        selected:
                            _rolePlacementPlans[role.id]?.contains(key) ??
                            false,
                        onSelected: (selected) =>
                            _toggleRolePlacement(role.id, key, selected),
                      ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  List<({String id, String name})> get _placementRoles =>
      const ArchitectureStarterUseCase().previewRoles(
        request: _request(includePlacementPlans: false),
      );

  String _slotName(String key) =>
      _serverSlots
          .where((slot) => slot.key == key)
          .map((slot) => slot.name)
          .firstOrNull ??
      key;

  void _toggleRolePlacement(
    String roleId,
    String deploymentKey,
    bool selected,
  ) {
    setState(() {
      final next = [...?_rolePlacementPlans[roleId]];
      if (selected) {
        if (!next.contains(deploymentKey)) next.add(deploymentKey);
      } else {
        next.remove(deploymentKey);
      }
      if (next.isEmpty) {
        _rolePlacementPlans.remove(roleId);
      } else {
        _rolePlacementPlans[roleId] = next;
      }
    });
    _notifyChanged();
  }

  Widget _customServerEditor(
    BuildContext context, {
    required bool structural,
  }) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
    decoration: BoxDecoration(
      color: context.workbenchColors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: context.workbenchColors.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                structural ? '自定义服务器节点' : '服务器配置',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (structural)
              OutlinedButton.icon(
                onPressed: _addServerSlot,
                icon: const Icon(Icons.add, size: 15),
                label: const Text('增加服务器'),
              ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          structural
              ? '每个节点声明定位、内部传输、服务间验证、对外服务与职能；'
                    '对外可达时必须给出协议、端口和访问限制。'
                    '必需节点用于保持登录、接入和业务链路闭合；'
                    '开启观测或 GM 时会自动补充对应节点；关闭身份与会话时不会补充登录节点。'
                    '新节点先以定位职责进入草案，具体职责拆分可在“服务器职责”页继续调整。'
              : '节点集合由拓扑决定；每台服务器可以配置对外服务、协议、端口、访问限制、'
                    '职能与热更参与。对外可达时必须给出协议、端口和访问限制；'
                    '关闭观测或 GM 时会同步移除对应节点。',
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 10.5,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 8),
        for (var index = 0; index < _serverSlots.length; index++)
          _serverSlotCard(context, index, structural: structural),
      ],
    ),
  );

  Widget _serverSlotCard(
    BuildContext context,
    int index, {
    bool structural = true,
  }) {
    final slot = _serverSlots[index];
    return Container(
      key: ValueKey('server-slot-${slot.key}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainer,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: context.workbenchColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  key: ValueKey('server-slot-name-${slot.key}'),
                  initialValue: slot.name,
                  onChanged: (value) =>
                      _updateServerSlot(index, slot.copyWith(name: value)),
                  decoration: const InputDecoration(
                    labelText: '服务器名称',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: !structural
                    ? '节点集合由拓扑决定'
                    : (slot.required ? '必需节点不可删除' : '删除服务器'),
                onPressed: (!structural || slot.required)
                    ? null
                    : () => _removeServerSlot(index),
                icon: const Icon(Icons.delete_outline, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<ServerPosition>(
                  key: ValueKey(
                    'server-slot-position-${slot.key}-${slot.position.name}',
                  ),
                  initialValue: slot.position,
                  isDense: true,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '服务器定位',
                    isDense: true,
                  ),
                  items: [
                    for (final position in ServerPosition.values)
                      DropdownMenuItem(
                        value: position,
                        child: Text(position.label),
                      ),
                  ],
                  onChanged: (!structural || slot.required)
                      ? null
                      : (value) {
                          if (value == null) return;
                          final previous = slot.position;
                          final previousExposure = defaultServerExposure(
                            position: previous.name,
                            entryProcess: slot.key == _entryServerKey,
                            commercial: _scale.commercial,
                          );
                          final nextExposure = defaultServerExposure(
                            position: value.name,
                            entryProcess: slot.key == _entryServerKey,
                            commercial: _scale.commercial,
                          );
                          final nextSecurity =
                              slot.security == previous.defaultSecurity
                              ? value.defaultSecurity
                              : slot.security;
                          final previousLogic =
                              ServerLogicRole.defaultForPosition(previous.name);
                          var next = slot.copyWith(
                            position: value,
                            security: nextSecurity,
                            exposure:
                                slot.exposure.isEmpty ||
                                    slot.exposure == previousExposure
                                ? nextExposure
                                : slot.exposure,
                            logicRole:
                                slot.logicRole.isEmpty ||
                                    slot.logicRole == previousLogic
                                ? ServerLogicRole.defaultForPosition(value.name)
                                : slot.logicRole,
                          );
                          if (slot.transport == previous.defaultTransport) {
                            next = next.copyWith(
                              transport: value.defaultTransport,
                            );
                          }
                          if (slot.restriction.isEmpty ||
                              slot.restriction ==
                                  defaultServerRestriction(
                                    exposure: previousExposure,
                                    security: previous.defaultSecurity,
                                  )) {
                            next = next.copyWith(
                              restriction: defaultServerRestriction(
                                exposure: next.exposure,
                                security: nextSecurity,
                              ),
                            );
                          }
                          _updateServerSlot(index, next);
                        },
                ),
              ),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(
                    'server-slot-transport-${slot.key}-${slot.transport}',
                  ),
                  initialValue: slot.transport,
                  isDense: true,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '内部传输',
                    isDense: true,
                  ),
                  items: [
                    for (final transport in serverInternalTransports)
                      DropdownMenuItem(
                        value: transport,
                        child: Text(transport),
                      ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    _updateServerSlot(index, slot.copyWith(transport: value));
                  },
                ),
              ),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(
                    'server-slot-security-${slot.key}-${slot.security}',
                  ),
                  initialValue: slot.security,
                  isDense: true,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '服务间验证',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'mTLS', child: Text('mTLS')),
                    DropdownMenuItem(
                      value: '服务 Token',
                      child: Text('服务 Token'),
                    ),
                    DropdownMenuItem(value: '网络隔离', child: Text('网络隔离')),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    _updateServerSlot(index, slot.copyWith(security: value));
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          ServerSlotControls(
            slot: slot,
            monolith:
                !_scale.commercial || _topology == ServerTopology.monolith,
            onChanged: (next) => _updateServerSlot(index, next),
          ),
          const SizedBox(height: 7),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SizedBox(
                width: 120,
                child: TextFormField(
                  key: ValueKey('server-slot-replicas-${slot.key}'),
                  initialValue: slot.replicas > 0 ? '${slot.replicas}' : '',
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (value) => _updateServerSlot(
                    index,
                    slot.copyWith(replicas: int.tryParse(value) ?? 0),
                  ),
                  decoration: const InputDecoration(
                    labelText: '副本数',
                    hintText: '自动',
                    isDense: true,
                  ),
                ),
              ),
              SizedBox(
                width: 120,
                child: TextFormField(
                  key: ValueKey('server-slot-cpu-${slot.key}'),
                  initialValue: slot.cpu > 0 ? '${slot.cpu}' : '',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  onChanged: (value) => _updateServerSlot(
                    index,
                    slot.copyWith(cpu: double.tryParse(value) ?? 0),
                  ),
                  decoration: const InputDecoration(
                    labelText: '单副本 CPU',
                    hintText: '自动',
                    isDense: true,
                  ),
                ),
              ),
              SizedBox(
                width: 140,
                child: TextFormField(
                  key: ValueKey('server-slot-memory-${slot.key}'),
                  initialValue: slot.memoryMiB > 0 ? '${slot.memoryMiB}' : '',
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (value) => _updateServerSlot(
                    index,
                    slot.copyWith(memoryMiB: int.tryParse(value) ?? 0),
                  ),
                  decoration: const InputDecoration(
                    labelText: '内存 MiB',
                    hintText: '自动',
                    isDense: true,
                  ),
                ),
              ),
              SizedBox(
                width: 150,
                child: TextFormField(
                  key: ValueKey('server-slot-capacity-${slot.key}'),
                  initialValue: slot.capacityPerReplica > 0
                      ? '${slot.capacityPerReplica}'
                      : '',
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (value) => _updateServerSlot(
                    index,
                    slot.copyWith(capacityPerReplica: int.tryParse(value) ?? 0),
                  ),
                  decoration: const InputDecoration(
                    labelText: '单实例容量',
                    hintText: '自动',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.only(top: 5),
            child: Text(
              '留空或 0 表示按容量与可用性自动推算；副本数会同步到实例组，资源覆盖和单实例容量会进入部署与预算。',
              style: TextStyle(
                fontSize: 9.5,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
          ),
          if (slot.required)
            Padding(
              padding: EdgeInsets.only(top: 5),
              child: Text(
                '必需节点：保持登录、接入或业务链路闭合。',
                style: TextStyle(
                  fontSize: 9.5,
                  color: context.workbenchColors.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _capacitySelector(BuildContext context) {
    if (!_scale.commercial) {
      return const _MiniHeading(
        title: '3  容量、可用性与部署',
        body: '原型验证固定为 200 CCU 设计点、单实例和本地进程；切换到商业规模后可以设置目标容量、故障域与部署目标。',
      );
    }
    final monolith = _topology == ServerTopology.monolith;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _MiniHeading(
          title: '3  容量、可用性与部署',
          body: '容量只用于推算副本和资源预算，不是压测承诺；部署后可以在“部署与资源”页逐项覆盖。',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 190,
              child: TextField(
                key: const ValueKey('quick-start-ccu'),
                controller: _ccuController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) {
                  setState(() {});
                  _notifyChanged();
                },
                decoration: const InputDecoration(
                  labelText: '目标峰值 CCU',
                  helperText: '留空按规模默认',
                  isDense: true,
                ),
              ),
            ),
            SizedBox(
              width: 160,
              child: DropdownButtonFormField<int>(
                key: ValueKey('quick-start-headroom-$_headroomPercent'),
                initialValue: _headroomPercent,
                isDense: true,
                decoration: const InputDecoration(
                  labelText: '容量余量',
                  isDense: true,
                ),
                items: [
                  for (final value in _headroomOptions)
                    DropdownMenuItem(value: value, child: Text('$value%')),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _headroomPercent = value);
                  _notifyChanged();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '当前假设：业务实例 $_businessCapacity 在线、登录 4,000、网关 8,000；'
          '单进程取三者最小值，管理/任务/观测不按玩家容量扩容。'
          '存储容量、IOPS、带宽和连接池仍需单独确认，所有数字都需要压测校准。',
          style: TextStyle(
            fontSize: 10,
            color: context.workbenchColors.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          '可用性档位',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final tier in AvailabilityTier.values)
              ChoiceChip(
                label: Text(tier.label),
                tooltip: tier.description,
                selected: _availability == tier,
                onSelected: monolith
                    ? null
                    : (_) {
                        setState(() => _availability = tier);
                        _notifyChanged();
                      },
              ),
          ],
        ),
        const SizedBox(height: 10),
        const Text(
          '部署目标',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final target in DeploymentTarget.values)
              ChoiceChip(
                label: Text(target.label),
                tooltip: target.description,
                selected: _deploymentTarget == target,
                onSelected: (_) {
                  setState(() => _deploymentTarget = target);
                  _notifyChanged();
                },
              ),
          ],
        ),
        if (monolith)
          _inlineWarning('单进程固定 1 副本；容量估算只用于确认单机上限，超出时请拆分拓扑或显式覆盖副本。'),
        if (!monolith &&
            _scale.isMultiRegion &&
            _availability == AvailabilityTier.single)
          _inlineWarning('多区商业选择单实例会让区域故障直接中断服务；建议至少跨可用区。'),
        if (!monolith &&
            _availability == AvailabilityTier.multiAz &&
            _deploymentTarget != DeploymentTarget.kubernetes)
          _inlineWarning('跨可用区打散通常需要编排层维持反亲和；Compose 更适合单机或单可用区验证。'),
        if (!monolith &&
            _deploymentTarget == DeploymentTarget.localProcess &&
            _availability != AvailabilityTier.single)
          _inlineWarning(
            '本地进程目标没有编排层，无法保证多副本和自动接管；多副本请选择 Compose 或 Kubernetes。',
          ),
        if (_scale.isMultiRegion &&
            _deploymentTarget != DeploymentTarget.kubernetes)
          _inlineWarning('多区部署通常需要编排层维持副本与区域亲和；Compose 更适合单区域验证。'),
      ],
    );
  }

  /// 当前功能组合对应的预设；没有匹配预设时返回 null（界面显示“自定义”）。
  ServiceCapabilityBundle? get _matchedBundle {
    for (final bundle in serviceCapabilityBundles) {
      if (bundle.capabilityIds.length != _capabilityIds.length) continue;
      if (bundle.capabilityIds.every(_capabilityIds.contains)) return bundle;
    }
    return null;
  }

  /// 目录顺序的稳定功能列表；未知功能保留在末尾，由生成器记为 gap。
  List<String> get _orderedCapabilityIds => [
    for (final capability in serviceCapabilities)
      if (_capabilityIds.contains(capability.id)) capability.id,
    for (final id in _capabilityIds)
      if (serviceCapabilityById(id) == null) id,
  ];

  int get _defaultShardCount => switch (_scale) {
    ArchitectureScale.prototype => 1,
    ArchitectureScale.singleRegion => 4,
    ArchitectureScale.multiRegion => 8,
  };

  int get _effectiveShardCount =>
      _actorShardCount > 0 ? _actorShardCount : _defaultShardCount;

  bool get _ownsRoomState => _capabilityIds.contains('room.own');

  bool get _delegatesRoomAllocation =>
      _capabilityIds.contains('match.queue') &&
      _capabilityIds.contains('room.allocate');

  Widget _capabilitySelector(BuildContext context) {
    final bundle = _matchedBundle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _MiniHeading(
          title: '4  中心职责与业务功能',
          body:
              '中心只是部署位置，职责由这里的功能组合决定。选中功能会派生角色、放置、'
              '执行域、数据 owner、消息契约和验收；只展开已选功能的细节，避免把目录'
              '摊平成一张长表。',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in serviceCapabilityBundles)
              ChoiceChip(
                key: ValueKey('capability-bundle-${option.id}'),
                label: Text(option.label),
                tooltip: option.description,
                selected: bundle?.id == option.id,
                onSelected: (_) => _applyBundle(option),
              ),
            ChoiceChip(
              key: const ValueKey('capability-bundle-custom'),
              label: const Text('自定义'),
              tooltip: '逐项勾选功能时进入自定义组合；没有匹配的预设时显示为选中。',
              selected: bundle == null,
              onSelected: (_) {},
            ),
          ],
        ),
        if (bundle != null) ...[
          const SizedBox(height: 6),
          Text(
            bundle.description,
            style: TextStyle(
              fontSize: 10.5,
              color: context.workbenchColors.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
        const SizedBox(height: 10),
        for (final group in serviceCapabilityGroups) ...[
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Text(
              group,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
          ),
          for (final capability in serviceCapabilities)
            if (capability.group == group) _capabilityCard(context, capability),
        ],
        if (_capabilityIds.contains('global.userActor')) ...[
          const SizedBox(height: 6),
          _actorControls(context),
        ],
        if (_ownsRoomState || _delegatesRoomAllocation) ...[
          const SizedBox(height: 6),
          _roomOwnerSelector(context),
        ],
      ],
    );
  }

  Widget _capabilityCard(BuildContext context, ServiceCapability capability) {
    final selected = _capabilityIds.contains(capability.id);
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: ValueKey('capability-card-${capability.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: selected
            ? context.workbenchColors.secondaryContainer
            : context.workbenchColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: selected
              ? colors.primary.withValues(alpha: .35)
              : context.workbenchColors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => _toggleCapability(capability.id, !selected),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 12, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    key: ValueKey('capability-checkbox-${capability.id}'),
                    value: selected,
                    visualDensity: VisualDensity.compact,
                    onChanged: (value) =>
                        _toggleCapability(capability.id, value ?? false),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          capability.label,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          capability.summary,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: context.workbenchColors.onSurfaceVariant,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusPill(
                    text: selected ? '已选' : capability.archetype,
                    color: selected
                        ? colors.primary
                        : context.workbenchColors.secondary,
                  ),
                ],
              ),
            ),
          ),
          if (selected)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: _CapabilityDetail(capability: capability),
            ),
        ],
      ),
    );
  }

  Widget _actorControls(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: context.workbenchColors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: context.workbenchColors.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '全局 Actor 运行参数',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 190,
              child: TextField(
                key: const ValueKey('quick-start-actor-shards'),
                controller: _shardController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (value) {
                  final parsed = int.tryParse(value.trim());
                  setState(() {
                    _actorShardCount = parsed == null || parsed <= 0
                        ? 0
                        : parsed.clamp(1, 512).toInt();
                  });
                  _notifyChanged();
                },
                decoration: InputDecoration(
                  labelText: 'Actor 分片数',
                  helperText: '留空或 0 = 按规模默认（$_defaultShardCount）',
                  isDense: true,
                ),
              ),
            ),
            SizedBox(
              width: 320,
              child: InkWell(
                key: const ValueKey('quick-start-actor-mailbox-row'),
                onTap: () {
                  setState(
                    () => _persistentActorMailbox = !_persistentActorMailbox,
                  );
                  _notifyChanged();
                },
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Checkbox(
                      key: const ValueKey('quick-start-actor-mailbox'),
                      value: _persistentActorMailbox,
                      visualDensity: VisualDensity.compact,
                      onChanged: (value) {
                        setState(() => _persistentActorMailbox = value ?? true);
                        _notifyChanged();
                      },
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '持久 mailbox',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '重启后先重放未确认命令；关闭后重启会丢未处理命令，'
                            '但原型可以用内存队列。',
                            style: TextStyle(
                              fontSize: 9.5,
                              color: context.workbenchColors.onSurfaceVariant,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (_effectiveShardCount == 1)
          _inlineWarning(
            '分片数为 1：同一用户的顺序成立，但所有用户共享一条执行通道，'
            '容量和可用性都受单实例限制。',
          ),
      ],
    ),
  );

  Widget _roomOwnerSelector(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: context.workbenchColors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: context.workbenchColors.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '房间状态写 owner',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 3),
        Text(
          _ownsRoomState
              ? '房间状态默认随对局实例部署；放到中心会改变放置、容量和故障语义。'
              : '匹配与房间分配不拥有房间内部状态；这里选择房间状态 owner 放在哪里。',
          style: TextStyle(
            fontSize: 10,
            color: context.workbenchColors.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final owner in RoomStateOwner.values)
              ChoiceChip(
                key: ValueKey('room-owner-${owner.name}'),
                label: Text(
                  owner == RoomStateOwner.center
                      ? '${owner.label}（高级）'
                      : owner.label,
                ),
                tooltip: owner.description,
                selected: _roomStateOwner == owner,
                onSelected: (_) {
                  setState(() => _roomStateOwner = owner);
                  _notifyChanged();
                },
              ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          _roomStateOwner.description,
          style: TextStyle(
            fontSize: 9.5,
            color: context.workbenchColors.onSurfaceVariant,
          ),
        ),
        if (_roomStateOwner == RoomStateOwner.center)
          _inlineWarning(
            '房间状态放到中心后，中心故障、容量上限和网络跳数都会直接影响对局；'
            '已有房间的写 owner 仍在中心，不会自动回落游戏服。',
          ),
      ],
    ),
  );

  void _applyBundle(ServiceCapabilityBundle bundle) {
    setState(() => _capabilityIds = {...bundle.capabilityIds});
    _notifyChanged();
  }

  void _toggleCapability(String id, bool selected) {
    setState(() {
      final next = {..._capabilityIds};
      if (selected) {
        next.add(id);
      } else {
        next.remove(id);
      }
      _capabilityIds = next;
    });
    _notifyChanged();
  }

  /// 目录顺序的组件列表；未知组件保留在末尾，由生成器记为 gap。
  List<String> get _orderedComponentIds => [
    for (final component in architectureComponents)
      if (_componentIds.contains(component.id)) component.id,
    for (final id in _componentIds)
      if (architectureComponentById(id) == null) id,
  ];

  Widget _componentSelector(BuildContext context) {
    final selected = _orderedComponentIds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _MiniHeading(
          title: '5  通用组件',
          body:
              '数据库、缓存、消息、配置、观测和入口是独立于逻辑职责的组件；'
              '不显式选择时按持久化、观测、运营和消息基线自动推荐。组件只是设计对象，'
              '不代表已开通真实中间件。',
        ),
        const SizedBox(height: 8),
        FilterChip(
          key: const ValueKey('component-defaults'),
          label: const Text('按基线自动推荐'),
          selected: _deriveDefaultComponents,
          onSelected: (value) {
            setState(() {
              _deriveDefaultComponents = value;
              // 自动推荐与显式清单互斥：重新打开自动推荐时清掉旧的手选，
              // 否则生成器会继续使用显式清单，界面却显示“自动推荐”。
              if (value) _componentIds.clear();
            });
            _notifyChanged();
          },
          visualDensity: VisualDensity.compact,
          selectedColor: context.workbenchColors.primaryContainer,
          side: BorderSide(color: context.workbenchColors.outlineVariant),
          backgroundColor: context.workbenchColors.surfaceContainerHigh,
        ),
        const SizedBox(height: 8),
        for (final category in componentCategories) ...[
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Text(
              componentCategoryLabels[category] ?? category,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final component in architectureComponentsByCategory(
                category,
              ))
                FilterChip(
                  key: ValueKey('component-chip-${component.id}'),
                  label: Text(component.label),
                  tooltip:
                      '${component.summary}\n运行方式：${component.runtime}\n'
                      '代价：${component.operationalCost}',
                  selected: _componentIds.contains(component.id),
                  onSelected: (value) {
                    setState(() {
                      _deriveDefaultComponents = false;
                      if (value) {
                        _componentIds.add(component.id);
                      } else {
                        _componentIds.remove(component.id);
                      }
                    });
                    _notifyChanged();
                  },
                  visualDensity: VisualDensity.compact,
                  selectedColor: context.workbenchColors.primaryContainer,
                  side: BorderSide(
                    color: context.workbenchColors.outlineVariant,
                  ),
                  backgroundColor: context.workbenchColors.surfaceContainerHigh,
                ),
            ],
          ),
        ],
        if (selected.isNotEmpty) ...[
          const SizedBox(height: 6),
          TechnicalDetailPanel(
            title: '已选组件 · ${selected.length}',
            subtitle: '自托管组件会落到部署并参与依赖/健康校验；外部组件只声明 provider 边界。',
            lines: [
              for (final component in architectureComponents)
                if (selected.contains(component.id))
                  '${component.label}：${component.summary} 代价：${component.operationalCost}',
            ],
          ),
        ] else if (!_deriveDefaultComponents)
          _inlineWarning('未选择组件且关闭自动推荐：数据、消息和外部集成会保留组件缺口。'),
      ],
    );
  }

  Widget _baselineSelector(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const _MiniHeading(
        title: '6  商业基线',
        body: '以下项目只决定草案是否包含对应结构；真实实现、容量和验收仍按后续批次确认。',
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _baselineChip(
            label: '身份与会话',
            icon: Icons.badge_outlined,
            selected: _identity,
            onSelected: _setIdentity,
          ),
          _baselineChip(
            label: '持久化与恢复',
            icon: Icons.storage_outlined,
            selected: _persistence,
            onSelected: (value) {
              setState(() => _persistence = value);
              _notifyChanged();
            },
          ),
          _baselineChip(
            label: '观测与告警',
            icon: Icons.monitor_heart_outlined,
            selected: _observability,
            onSelected: _setObservability,
          ),
          _baselineChip(
            label: 'GM 与第三方',
            icon: Icons.hub_outlined,
            selected: _operations,
            onSelected: _setOperations,
          ),
          _baselineChip(
            label: '热更与灰度',
            icon: Icons.system_update_alt_outlined,
            selected: _hotUpdate,
            onSelected: (value) {
              setState(() => _hotUpdate = value);
              _notifyChanged();
            },
          ),
        ],
      ),
      if (_scale.commercial) ...[
        const SizedBox(height: 8),
        _baselineHints(context),
      ],
    ],
  );

  Widget _baselineHints(BuildContext context) {
    final hints = <String>[
      if (!_identity) '关闭身份与会话后不会生成登录职责和登录链路，商业基线检查会标记“身份与会话”未覆盖。',
      if (!_persistence) '关闭持久化后数据域回落到内存，重启不可恢复；商业基线检查会标记持久化和恢复目标未覆盖。',
      if (!_observability) '关闭观测后不会生成指标、追踪、健康检查和告警基线，也不会生成独立观测节点。',
      if (!_operations) '关闭 GM 与第三方后不会生成管理入口、审批和审计结构。',
      if (!_hotUpdate) '未启用热更与灰度时，配置发布仍按启动加载；需要在线调整时再回此页开启。',
    ];
    if (hints.isEmpty) {
      return Text(
        '当前商业基线项已全部启用；仍需要真实压测、故障演练和安全评审才能确认生产就绪。',
        style: TextStyle(
          fontSize: 10.5,
          color: context.workbenchColors.onSurfaceVariant,
          height: 1.45,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final hint in hints) _inlineWarning(hint)],
    );
  }

  Widget _inlineWarning(String text) => Padding(
    padding: const EdgeInsets.only(top: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline, size: 13, color: context.workbenchWarning),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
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

  Widget _baselineChip({
    required String label,
    required IconData icon,
    required bool selected,
    required ValueChanged<bool> onSelected,
  }) => FilterChip(
    avatar: Icon(icon, size: 15),
    label: Text(label, style: const TextStyle(fontSize: 11)),
    selected: selected,
    onSelected: onSelected,
    visualDensity: VisualDensity.compact,
    selectedColor: context.workbenchColors.primaryContainer,
    side: BorderSide(color: context.workbenchColors.outlineVariant),
    backgroundColor: context.workbenchColors.surfaceContainerHigh,
  );

  Widget _summary(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: context.workbenchColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    _summaryItem(Icons.layers_outlined, '四层结构'),
                    _summaryItem(
                      Icons.speed_outlined,
                      '${_ccuLabel()} CCU · ${_availability.label}',
                    ),
                    _summaryItem(
                      Icons.dns_outlined,
                      '${_deploymentTarget.label} · 服务器定位与验证',
                    ),
                    _summaryItem(
                      Icons.widgets_outlined,
                      '组件 ${_orderedComponentIds.isEmpty ? (_deriveDefaultComponents ? '自动推荐' : '无') : '${_orderedComponentIds.length} 个'}',
                    ),
                    _summaryItem(Icons.alt_route, '示例需求 + 5 类验收'),
                    _summaryItem(Icons.tune, '目录选择与配置初值'),
                    _summaryItem(Icons.info_outline, '待确认状态，不绕过生成门禁'),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: _apply,
                icon: const Icon(Icons.arrow_forward, size: 17),
                label: const Text('生成架构草案'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _derivedObjectSummary(),
            style: TextStyle(
              fontSize: 10,
              color: context.workbenchColors.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _deliveryHint(),
            style: TextStyle(
              fontSize: 10,
              color: context.workbenchColors.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  /// 当前功能选择的派生规模；只统计设计对象，不声称运行时已生成。
  String _derivedObjectSummary() {
    final selected = [
      for (final capability in serviceCapabilities)
        if (_capabilityIds.contains(capability.id)) capability,
    ];
    final roles = selected
        .map((capability) => capability.roleId)
        .toSet()
        .length;
    final messages = selected.fold<int>(
      0,
      (total, capability) => total + capability.messages.length,
    );
    final dataDomains = selected
        .where((capability) => capability.dataId != null)
        .length;
    return '当前功能选择将派生 $roles 个角色、$messages 条消息契约、'
        '$dataDomains 个数据域（设计对象；运行时实现与验收仍未开始）。';
  }

  String _deliveryHint() {
    if (_archetype == GameArchetype.turnBasedRoom) {
      return '房间形态在需求确认后可进入已交付的房间 profile；容量、商业基线和验收仍需逐项审查。';
    }
    return '当前形态生成可审阅的架构草案和计划资料包；运行工程仍按已交付 profile 门禁，不会伪造 provider。';
  }

  Widget _summaryItem(IconData icon, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 13, color: context.workbenchColors.primary),
      const SizedBox(width: 5),
      Text(
        label,
        style: TextStyle(
          fontSize: 10,
          color: context.workbenchColors.onSurfaceVariant,
        ),
      ),
    ],
  );

  int? get _parsedCcu {
    final value = int.tryParse(_ccuController.text.trim());
    if (value == null || value <= 0) return null;
    return value.clamp(1, 1000000).toInt();
  }

  int get _businessCapacity => switch (_archetype) {
    GameArchetype.turnBasedRoom || GameArchetype.realtimeArena => 2000,
    GameArchetype.persistentWorld || GameArchetype.asyncService => 4000,
  };

  String _ccuLabel() {
    final value = _parsedCcu;
    return value == null ? '默认' : '$value';
  }

  void _changeScale(ArchitectureScale scale) {
    final previousDefault = _scale.defaultPeakCcu;
    final currentCcu = int.tryParse(_ccuController.text.trim());
    setState(() {
      _scale = scale;
      if (scale.commercial) {
        _persistence = true;
        _observability = true;
        _availability = _topology == ServerTopology.monolith
            ? AvailabilityTier.single
            : scale.defaultAvailability;
        _deploymentTarget = scale.defaultDeploymentTarget;
      } else {
        _persistence = false;
        _observability = false;
        _operations = false;
        _hotUpdate = false;
        _topology = ServerTopology.monolith;
        _availability = AvailabilityTier.single;
        _deploymentTarget = DeploymentTarget.localProcess;
      }
      if (currentCcu == null || currentCcu == previousDefault) {
        _ccuController.text = '${scale.defaultPeakCcu}';
      }
    });
    _notifyChanged();
  }

  void _changeTopology(ServerTopology topology) {
    setState(() {
      _topology = topology;
      if (topology == ServerTopology.monolith && _scale.commercial) {
        _availability = AvailabilityTier.single;
      }
      // 拆分布局下服务器配置始终可见；切换拓扑时按新节点集合重建，
      // 保留同键节点已改的暴露方式、端口、职能与热更参与。
      if (_scale.commercial && topology != ServerTopology.monolith) {
        if (topology == ServerTopology.custom) {
          if (_serverSlots.isEmpty) _serverSlots = _requiredServerSlots();
        } else {
          final defaults = _requiredServerSlots();
          _serverSlots = [
            for (final slot in defaults)
              _serverSlots.firstWhere(
                (existing) => existing.key == slot.key,
                orElse: () => slot,
              ),
          ];
        }
      }
    });
    _notifyChanged();
  }

  /// 直接接玩家连接的服务器键；异步 API 形态没有独立网关，入口在业务进程。
  String get _entryServerKey =>
      _archetype == GameArchetype.asyncService ? 'game' : 'gateway';

  /// 非单进程的商业拓扑都需要展示服务器配置。
  bool get _splitTopology =>
      _scale.commercial && _topology != ServerTopology.monolith;

  /// 新建服务器节点时的配置默认值：暴露方式、职能和访问限制一起给出，
  /// 用户改定位或暴露方式后仍可逐项覆盖。
  ServerSlot _newSlot({
    required String key,
    required String name,
    required ServerPosition position,
    bool required = false,
    String? transport,
    String? security,
  }) {
    final effectiveTransport = transport ?? position.defaultTransport;
    final effectiveSecurity = security ?? position.defaultSecurity;
    final exposure = defaultServerExposure(
      position: position.name,
      entryProcess: key == _entryServerKey,
      commercial: _scale.commercial,
    );
    return ServerSlot(
      key: key,
      name: name,
      position: position,
      transport: effectiveTransport,
      security: effectiveSecurity,
      exposure: exposure,
      externalProtocol: position == ServerPosition.management ? 'HTTP/1.1' : '',
      restriction: defaultServerRestriction(
        exposure: exposure,
        security: effectiveSecurity,
      ),
      logicRole: ServerLogicRole.defaultForPosition(position.name),
      hotUpdate: true,
      required: required,
    );
  }

  List<ServerSlot> _requiredServerSlots() => [
    _newSlot(
      key: 'gateway',
      name: '接入网关',
      position: ServerPosition.gateway,
      required: true,
    ),
    if (_identity)
      _newSlot(
        key: 'login',
        name: '登录与会话',
        position: ServerPosition.login,
        required: true,
      ),
    if (_topology == ServerTopology.controlPlane)
      _newSlot(key: 'center', name: '中心部署', position: ServerPosition.center),
    _newSlot(
      key: 'game',
      name: '业务逻辑',
      position: ServerPosition.business,
      required: true,
    ),
    if (_operations)
      _newSlot(
        key: 'admin',
        name: 'GM 管理后台',
        position: ServerPosition.management,
        transport: ServerPosition.management.defaultTransport,
        security: ServerPosition.management.defaultSecurity,
      ),
    if (_observability)
      _newSlot(
        key: 'observability',
        name: '观测与运维',
        position: ServerPosition.observability,
        transport: ServerPosition.observability.defaultTransport,
        security: ServerPosition.observability.defaultSecurity,
      ),
  ];

  void _setIdentity(bool value) {
    setState(() {
      _identity = value;
      if (_splitTopology) {
        if (value) {
          if (!_serverSlots.any((slot) => slot.key == 'login')) {
            _serverSlots.insert(
              1,
              _newSlot(
                key: 'login',
                name: '登录与会话',
                position: ServerPosition.login,
                required: true,
              ),
            );
          }
        } else {
          _serverSlots.removeWhere(
            (slot) => slot.key == 'login' && slot.required,
          );
        }
      }
    });
    _notifyChanged();
  }

  void _setOperations(bool value) {
    setState(() {
      _operations = value;
      if (_splitTopology) {
        if (value) {
          if (!_serverSlots.any((slot) => slot.key == 'admin')) {
            _serverSlots.add(
              _newSlot(
                key: 'admin',
                name: 'GM 管理后台',
                position: ServerPosition.management,
                transport: 'HTTP/REST',
                security: '服务 Token',
              ),
            );
          }
        } else {
          // 关闭管理面时同步移除由开关添加的管理节点；用户手动标记为
          // 必需节点的 admin 保留，由用户在拓扑中显式删除。
          _serverSlots.removeWhere(
            (slot) => slot.key == 'admin' && !slot.required,
          );
        }
      }
    });
    _notifyChanged();
  }

  /// 观测节点与开关同步：关闭观测时移除面板节点，重新开启时补回默认节点。
  void _setObservability(bool value) {
    setState(() {
      _observability = value;
      if (_splitTopology) {
        if (value) {
          if (!_serverSlots.any((slot) => slot.key == 'observability')) {
            _serverSlots.add(
              _newSlot(
                key: 'observability',
                name: '观测与运维',
                position: ServerPosition.observability,
                transport: ServerPosition.observability.defaultTransport,
                security: ServerPosition.observability.defaultSecurity,
              ),
            );
          }
        } else {
          _serverSlots.removeWhere(
            (slot) => slot.key == 'observability' && !slot.required,
          );
        }
      }
    });
    _notifyChanged();
  }

  void _addServerSlot() {
    var number = 1;
    while (_serverSlots.any((slot) => slot.key == 'custom$number')) {
      number++;
    }
    setState(() {
      _serverSlots.add(
        _newSlot(
          key: 'custom$number',
          name: '新服务器 $number',
          position: ServerPosition.business,
        ),
      );
    });
    _notifyChanged();
  }

  void _removeServerSlot(int index) {
    if (index < 0 ||
        index >= _serverSlots.length ||
        _serverSlots[index].required) {
      return;
    }
    setState(() => _serverSlots.removeAt(index));
    _notifyChanged();
  }

  void _updateServerSlot(int index, ServerSlot slot) {
    if (index < 0 || index >= _serverSlots.length) return;
    setState(() => _serverSlots[index] = slot);
    _notifyChanged();
  }

  QuickStartRequest _request({bool includePlacementPlans = true}) =>
      QuickStartRequest(
        archetype: _archetype,
        scale: _scale,
        includeIdentity: _identity,
        includePersistence: _persistence,
        includeObservability: _observability,
        includeOperations: _operations,
        includeHotUpdate: _hotUpdate,
        topology: _scale.commercial ? _topology : ServerTopology.monolith,
        serverSlots: _serverSlots,
        rolePlacementPlans: includePlacementPlans
            ? _effectiveRolePlacementPlans()
            : const {},
        peakConcurrentPlayers: _parsedCcu,
        headroomPercent: _headroomPercent,
        availability: _scale.commercial
            ? _availability
            : AvailabilityTier.single,
        deploymentTarget: _scale.commercial
            ? _deploymentTarget
            : DeploymentTarget.localProcess,
        capabilities: _orderedCapabilityIds,
        components: _orderedComponentIds,
        deriveDefaultComponents: _deriveDefaultComponents,
        roomStateOwner: _roomStateOwner,
        actorShardCount: _actorShardCount,
        persistentActorMailbox: _persistentActorMailbox,
      );

  void _notifyChanged() => widget.onChanged(_request());

  /// 只提交当前拓扑中可见的放置，避免删除服务器后留下无法取消的选择。
  Map<String, List<String>> _effectiveRolePlacementPlans() {
    if (!_splitTopology) return const {};
    final keys = _serverSlots.map((slot) => slot.key).toSet();
    final roles = _placementRoles.map((role) => role.id).toSet();
    return {
      for (final entry in _rolePlacementPlans.entries)
        if (roles.contains(entry.key) && entry.value.any(keys.contains))
          entry.key: List.unmodifiable(entry.value.where(keys.contains)),
    };
  }

  void _apply() => widget.onApply(_request());
}

/// 选中功能后展开的细节：业务场景、流程、技术细节、派生消息与派生对象。
///
/// 这里全部是设计级推导；业务目录明确声明未实现的部分显示为“运行时缺口”，
/// 不把设计对象当成运行时功能。
class _CapabilityDetail extends StatelessWidget {
  final ServiceCapability capability;

  const _CapabilityDetail({required this.capability});

  @override
  Widget build(BuildContext context) {
    return TechnicalDetailPanel(
      title: '${capability.label} · 设计级派生',
      subtitle: '下列内容由业务目录推导；设计对象成立不等于运行时已实现。',
      lines: [
        '适用场景：${catalogNaturalizeText(capability.scenario)}',
        '流程关系：${catalogNaturalizeText(capability.flow)}',
        for (final detail in capability.details)
          '技术细节：${catalogNaturalizeText(detail)}',
        '失败语义：${catalogNaturalizeText(capability.failure)}',
        '运行时缺口：${catalogNaturalizeText(capability.runtimeGap)}',
      ],
      children: [
        const SizedBox(height: 8),
        Text(
          '派生消息契约（${capability.messages.length}）',
          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
        ),
        for (final message in capability.messages) _message(context, message),
        const SizedBox(height: 6),
        const Text(
          '派生对象',
          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
        ),
        _line(context, '角色：${capability.roleId}（${capability.roleName}）'),
        _line(context, '角色原型：${capability.archetype}'),
        _line(context, '执行模型：${capability.executionModelKey}'),
        _line(
          context,
          '分片键：${capability.shardKey.isEmpty ? '不分片' : capability.shardKey}',
        ),
        _line(context, '数据域：${capability.dataId ?? '无（该功能不拥有状态）'}'),
        _line(
          context,
          '状态 owner 模式：${capability.dataId == null ? '无状态（不拥有数据域）' : capability.stateOwnerMode}',
        ),
        _line(context, '放置目标：${capability.placement}'),
      ],
    );
  }

  Widget _message(BuildContext context, ServiceCapabilityMessage message) {
    final keys = <String>[
      if (message.orderingKey != null) '顺序键 ${message.orderingKey}',
      if (message.idempotencyKey != null) '幂等键 ${message.idempotencyKey}',
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
        decoration: BoxDecoration(
          color: context.workbenchColors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: context.workbenchColors.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${message.id} · ${message.name}',
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                fontFamily: 'Consolas',
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '语义 ${message.semantic} · 交付 ${message.delivery} · '
              '重试 owner ${message.retryOwner}'
              '${keys.isEmpty ? '' : ' · ${keys.join(' · ')}'}',
              style: TextStyle(
                fontSize: 9.5,
                color: context.workbenchColors.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              message.detail,
              style: TextStyle(
                fontSize: 9.5,
                color: context.workbenchColors.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _line(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '·  ',
          style: TextStyle(
            fontSize: 9.5,
            color: context.workbenchColors.primary,
          ),
        ),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 9.5,
              color: context.workbenchColors.onSurfaceVariant,
              height: 1.45,
            ),
          ),
        ),
      ],
    ),
  );
}

class _ArchetypeCard extends StatelessWidget {
  final GameArchetype archetype;
  final bool selected;
  final VoidCallback onTap;

  const _ArchetypeCard({
    required this.archetype,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 210,
      child: Material(
        color: selected
            ? context.workbenchColors.primaryContainer
            : context.workbenchColors.surfaceContainer,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(
            color: selected
                ? colors.primary.withValues(alpha: .55)
                : context.workbenchColors.outlineVariant,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      _iconFor(archetype),
                      size: 18,
                      color: selected
                          ? colors.primary
                          : context.workbenchColors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        archetype.label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? context.workbenchColors.onSurface
                              : context.workbenchColors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (selected)
                      Icon(Icons.check_circle, size: 16, color: colors.primary),
                  ],
                ),
                const SizedBox(height: 7),
                Text(
                  archetype.description,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.45,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  archetype.recipeId,
                  style: TextStyle(
                    fontSize: 9,
                    fontFamily: 'Consolas',
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  IconData _iconFor(GameArchetype archetype) => switch (archetype) {
    GameArchetype.turnBasedRoom => Icons.meeting_room_outlined,
    GameArchetype.realtimeArena => Icons.sports_esports_outlined,
    GameArchetype.persistentWorld => Icons.public_outlined,
    GameArchetype.asyncService => Icons.schedule_outlined,
  };
}

class _MiniHeading extends StatelessWidget {
  final String title;
  final String body;

  const _MiniHeading({required this.title, required this.body});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 2),
      Text(
        body,
        style: TextStyle(
          color: context.workbenchColors.onSurfaceVariant,
          fontSize: 10.5,
          height: 1.4,
        ),
      ),
    ],
  );
}
