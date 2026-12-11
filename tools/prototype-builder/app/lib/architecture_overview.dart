import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'shared_widgets.dart';
import 'terminology.dart';
import 'workbench_appearance.dart';

part 'architecture_overview_components.dart';
part 'architecture_overview_modules.dart';
part 'architecture_overview_traceability.dart';

/// 架构总览：用四层拓扑、链路和商业基线检查把蓝图变成可扫读的架构图。
///
/// 这里只展示蓝图事实和设计级覆盖，不宣称 provider、实现、容量或验收通过。
class ArchitectureOverviewDialog extends StatelessWidget {
  final BlueprintDocument blueprint;
  final CompositionPlan plan;
  final GenerationReadiness readiness;
  final CatalogSnapshot catalog;
  final ValueChanged<String> onOpenStep;
  final VoidCallback onOpenReview;

  const ArchitectureOverviewDialog({
    super.key,
    required this.blueprint,
    required this.plan,
    required this.readiness,
    required this.catalog,
    required this.onOpenStep,
    required this.onOpenReview,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
      backgroundColor: context.workbenchColors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(color: context.workbenchColors.outlineVariant),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180, maxHeight: 880),
        child: Column(
          children: [
            _header(context, colors),
            Divider(height: 1, color: context.workbenchColors.outlineVariant),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _metrics(context),
                    const SizedBox(height: 22),
                    _topology(context),
                    const SizedBox(height: 24),
                    _servers(context),
                    const SizedBox(height: 24),
                    _componentOverview(context, this),
                    const SizedBox(height: 24),
                    _links(context),
                    const SizedBox(height: 24),
                    _contracts(context),
                    const SizedBox(height: 24),
                    _TraceabilitySection(view: this),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context, ColorScheme colors) {
    final objects = blueprint.architecture.allObjects.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 16, 14, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: .16),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(
              Icons.account_tree_outlined,
              color: colors.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '架构总览 · ${blueprint.project.name}',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '$objects 个架构对象 · ${blueprint.architecture.links.length} 条链路 · '
                  '${blueprint.requirements.nodes.length} 条需求 · '
                  '${plan.diagnostics.where((item) => item.blocking).length} 项阻断诊断 · '
                  '${readiness.ready ? '运行工程就绪' : '运行工程未就绪'}',
                  style: TextStyle(
                    color: context.workbenchColors.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          StatusPill(
            text: _isPrototype ? '原型基线' : '商业基线',
            color: _isPrototype
                ? context.workbenchColors.secondary
                : context.workbenchColors.primary,
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            onPressed: onOpenReview,
            icon: const Icon(Icons.rule_folder_outlined, size: 16),
            label: const Text('组合审查'),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: '关闭架构总览',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  Widget _metrics(BuildContext context) {
    final roles = blueprint.architecture.roles;
    final endpoints = blueprint.architecture.endpoints;
    final dataDomains = blueprint.architecture.dataDomains;
    final deployments = blueprint.architecture.deployments;
    final placements = blueprint.architecture.placements;
    final messages = blueprint.architecture.messageContracts;
    final components = blueprint.architecture.components;
    final ownedRequirements = blueprint.requirements.nodes
        .where(
          (node) => node.ownerRef != null && _object(node.ownerRef!) != null,
        )
        .length;
    final activePlacements = placements
        .where((placement) => placement.attributes['active'] != false)
        .length;
    final retryCovered = messages
        .where(
          (message) =>
              (message.attributes['retryOwner'] as String?)
                  ?.trim()
                  .isNotEmpty ==
              true,
        )
        .length;
    return Wrap(
      spacing: 9,
      runSpacing: 9,
      children: [
        _MetricTile(
          value: '${roles.length}',
          label: '逻辑职责',
          icon: Icons.account_tree_outlined,
          detail:
              '$ownedRequirements/${blueprint.requirements.nodes.length} 条需求已绑定 owner',
          warning: ownedRequirements < blueprint.requirements.nodes.length,
        ),
        _MetricTile(
          value: '${endpoints.length} / ${blueprint.architecture.links.length}',
          label: '端点 / 链路',
          icon: Icons.swap_horiz_outlined,
          detail: '接入面与内部调用',
        ),
        _MetricTile(
          value: '${dataDomains.length}',
          label: '数据域',
          icon: Icons.storage_outlined,
          detail:
              '${_durableDomainCount()} 个使用持久化事实来源 · '
              '${_dataDomainOwnerCount()}/${dataDomains.length} 个声明 owner',
        ),
        _MetricTile(
          value: '${deployments.length}',
          label: '部署单元',
          icon: Icons.dns_outlined,
          detail: '${blueprint.architecture.environments.length} 个运行环境',
        ),
        _MetricTile(
          value: '${placements.length}',
          label: '角色放置',
          icon: Icons.place_outlined,
          detail:
              '$activePlacements 个活跃 · ${_activeWritePlacementCount()} 个写 owner',
          warning: placements.isEmpty,
        ),
        _MetricTile(
          value: '${components.length}',
          label: '通用组件',
          icon: Icons.widgets_outlined,
          detail:
              '${components.where((item) => _text(item, 'health') != null).length} 个声明健康检查 · '
              '${components.where((item) => _text(item, 'deploymentRef') != null).length} 个自托管落位',
          warning: components.isEmpty,
        ),
        _MetricTile(
          value: '${messages.length}',
          label: '消息契约',
          icon: Icons.forum_outlined,
          detail: '$retryCovered/${messages.length} 条声明唯一重试 owner',
          warning: messages.isNotEmpty && retryCovered < messages.length,
        ),
        _MetricTile(
          value: _peakCcu == null ? '—' : '$_peakCcu',
          label: '目标 CCU',
          icon: Icons.speed_outlined,
          detail: _capacityDetail,
          warning: _peakCcu == null,
        ),
      ],
    );
  }

  String get _capacityDetail {
    if (_peakCcu == null) return '未声明容量目标';
    final parts = <String>[
      ?_availabilityLabel,
      if (_designCcu != null) '设计 $_designCcu',
    ];
    return parts.isEmpty ? '设计推算' : parts.join(' · ');
  }

  Widget _topology(BuildContext context) {
    final roles = blueprint.architecture.roles;
    final endpoints = blueprint.architecture.endpoints;
    final dataDomains = blueprint.architecture.dataDomains;
    final deployments = blueprint.architecture.deployments;
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeading(
          title: '分层拓扑',
          subtitle: '从左到右看接入、逻辑、数据与运行；卡片上的标签来自当前目录选择。',
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _LayerColumn(
                title: '接入层',
                subtitle: '端点、传输与准入',
                icon: Icons.lan_outlined,
                accent: context.workbenchColors.secondary,
                total: endpoints.length,
                emptyText: '还没有监听端点',
                children: [
                  for (final endpoint in endpoints.take(6))
                    _NodeCard(
                      name: endpoint.name,
                      id: endpoint.id,
                      icon: Icons.settings_ethernet,
                      accent: context.workbenchColors.secondary,
                      details: _endpointDetails(endpoint),
                    ),
                ],
              ),
              const _LayerArrow(),
              _LayerColumn(
                title: '逻辑层',
                subtitle: '职责、状态 owner 与执行域',
                icon: Icons.account_tree_outlined,
                accent: colors.primary,
                total: roles.length,
                emptyText: '还没有逻辑职责',
                children: [
                  for (final role in roles.take(6))
                    _NodeCard(
                      name: role.name,
                      id: role.id,
                      icon: Icons.memory_outlined,
                      accent: colors.primary,
                      badge: _ownerBadge(role.id),
                      details: _selectionDetails(role.id),
                    ),
                ],
              ),
              const _LayerArrow(),
              _LayerColumn(
                title: '数据层',
                subtitle: '事实来源、缓存与恢复',
                icon: Icons.storage_outlined,
                accent: context.workbenchWarning,
                total: dataDomains.length,
                emptyText: '还没有数据域',
                children: [
                  for (final domain in dataDomains.take(6))
                    _NodeCard(
                      name: domain.name,
                      id: domain.id,
                      icon: Icons.storage_outlined,
                      accent: context.workbenchWarning,
                      details: _dataDomainDetails(domain),
                    ),
                ],
              ),
              const _LayerArrow(),
              _LayerColumn(
                title: '运行层',
                subtitle: '部署、实例与资源上限',
                icon: Icons.dns_outlined,
                accent: context.workbenchColors.tertiary,
                total: deployments.length,
                emptyText: '还没有部署单元',
                children: [
                  for (final deployment in deployments.take(6))
                    _NodeCard(
                      name: deployment.name,
                      id: deployment.id,
                      icon: Icons.dns_outlined,
                      accent: context.workbenchColors.tertiary,
                      details: _deploymentDetails(deployment),
                    ),
                  if (blueprint.architecture.environments.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 7),
                      child: Wrap(
                        spacing: 5,
                        runSpacing: 5,
                        children: [
                          for (final environment
                              in blueprint.architecture.environments)
                            StatusPill(
                              text: environment.name,
                              color: context.workbenchColors.tertiary,
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _servers(BuildContext context) {
    final deployments = blueprint.architecture.deployments;
    final roles = blueprint.architecture.roles;
    final rolesById = {for (final role in roles) role.id: role};
    final roleNamesByDeployment = <String, List<String>>{};
    final roleIdsByDeployment = <String, Set<String>>{};
    final deploymentIds = deployments.map((item) => item.id).toSet();
    for (final placement in blueprint.architecture.placements) {
      final roleRef = placement.attributes['roleRef']?.toString();
      final deploymentRef = placement.attributes['deploymentRef']?.toString();
      final role = roleRef == null ? null : rolesById[roleRef];
      if (role == null ||
          roleRef == null ||
          deploymentRef == null ||
          !deploymentIds.contains(deploymentRef)) {
        continue;
      }
      final assigned = roleIdsByDeployment.putIfAbsent(
        deploymentRef,
        () => <String>{},
      );
      if (assigned.add(roleRef)) {
        roleNamesByDeployment
            .putIfAbsent(deploymentRef, () => <String>[])
            .add(role.name);
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeading(
          title: '服务器定位与内部验证',
          subtitle:
              '定位说明该节点负责什么，不表示已经拆出独立进程；'
              '内部验证来自每条服务器链路的 COMM.SECURITY 选择。',
        ),
        const SizedBox(height: 10),
        if (deployments.isEmpty)
          const EmptyState(
            icon: Icons.dns_outlined,
            title: '还没有服务器节点',
            body: '在“服务器职责”或“部署与资源”中建立节点，再声明定位和链路。',
          )
        else
          for (final deployment in deployments)
            _ServerRow(
              name: deployment.name,
              id: deployment.id,
              position: _serverPositionLabel(deployment),
              replicas: deployment.attributes['replicas'],
              transport: deployment.attributes['internalTransport'],
              security: deployment.attributes['serviceSecurity'],
              exposure: deployment.attributes['exposure'],
              protocol: deployment.attributes['externalProtocol'],
              port: deployment.attributes['externalPort'],
              restriction: deployment.attributes['restriction'],
              listeners: serverListeners(deployment),
              logicRoles:
                  (deployment.attributes['logicRoles'] as List?)
                      ?.map((value) => value.toString())
                      .toList(growable: false) ??
                  const <String>[],
              hotUpdate: deployment.attributes['hotUpdate'] != false,
              empty: deployment.attributes['emptyDeployment'] == true,
              roles: roleNamesByDeployment[deployment.id] ?? const <String>[],
            ),
        if (deployments.isNotEmpty) ...[
          const SizedBox(height: 10),
          const _SectionHeading(
            title: '服务器连接矩阵',
            subtitle:
                '每条链路两端属于哪台服务器、用什么传输、验证方式和目标端口；'
                '数据访问与外部集成不进入服务器矩阵。',
          ),
          const SizedBox(height: 8),
          _serverMatrix(context, deployments),
          const SizedBox(height: 18),
          _ServerModuleSection(view: this),
        ],
      ],
    );
  }

  Widget _serverMatrix(
    BuildContext context,
    List<BlueprintObject> deployments,
  ) {
    final edges = serverTopologyEdges(
      blueprint.architecture,
    ).where((edge) => edge.isServerEdge).toList(growable: false);
    if (edges.isEmpty) {
      return const EmptyState(
        icon: Icons.device_hub_outlined,
        title: '还没有服务器之间的连接',
        body: '建立链路后，这里按“来源服务器 → 目标服务器”列出传输、验证和端口。',
      );
    }
    final names = {
      for (final deployment in deployments) deployment.id: deployment.name,
    };
    String name(String? ref) => ref == null ? '外部客户端' : (names[ref] ?? ref);
    String sourceName(ServerTopologyEdge edge) {
      if (edge.sourceDeploymentRef == null) return '外部客户端';
      // 本机管理入口是端点而不是服务器：显示“本机入口”，
      // 避免把 loopback 端点画成服务器到自身的一条边。
      if (edge.sourceRef.startsWith('endpoint.')) return '本机入口';
      return name(edge.sourceDeploymentRef);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final edge in edges)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(
              color: context.workbenchColors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: context.workbenchColors.outlineVariant),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.hub_outlined,
                  size: 15,
                  color: context.workbenchColors.secondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${sourceName(edge)} → '
                    '${name(edge.targetDeploymentRef)} · '
                    '${edge.transport ?? '传输未声明'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  '${edge.security ?? '验证未声明'} · 端口 ${edge.targetPort ?? '-'} · '
                  '消息 ${edge.messageRefs.length}',
                  style: TextStyle(
                    fontSize: 10,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _links(BuildContext context) {
    final links = blueprint.architecture.links;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeading(
          title: '通信链路与协议',
          subtitle: '链路先声明 owner、源/目标和语义；协议选择只说明设计，不代表 provider 已实现。',
        ),
        const SizedBox(height: 10),
        if (links.isEmpty)
          const EmptyState(
            icon: Icons.swap_horiz_outlined,
            title: '还没有通信链路',
            body: '在“服务器间通信”页建立链路后，这里会显示调用方向和 owner。',
          )
        else
          for (final link in links)
            _LinkRow(
              link: link,
              source: _objectName(_attribute(link, 'sourceRef')),
              target: _objectName(_attribute(link, 'targetRef')),
              owner: _objectName(
                _attribute(
                  link,
                  link.attributes['kind'] == 'serviceCall' ||
                          ServiceDirectRoute.isEnabled(link)
                      ? 'targetRef'
                      : 'ownerRef',
                ),
              ),
              protocol: _protocolSummary(link),
              transport: link.attributes['kind'] == 'serviceCall'
                  ? ServiceCallTransport.values
                            .where(
                              (value) =>
                                  value.name == link.attributes['transport'],
                            )
                            .firstOrNull
                            ?.label ??
                        '未知传输，请修正'
                  : ArchitectureInterface.read(link)?.label ??
                        _attribute(link, 'transport'),
              security: ServiceDirectRoute.isEnabled(link)
                  ? '回环 · 双向签名验证'
                  : link.attributes['kind'] == 'serviceCall'
                  ? '可信身份须同时被两端允许'
                  : _attribute(link, 'security'),
              targetPort:
                  link.attributes['port'] ?? link.attributes['targetPort'],
            ),
      ],
    );
  }

  /// 角色放置与消息契约：都是设计对象，展示字段而不是“已实现”结论。
  Widget _contracts(BuildContext context) {
    final placements = blueprint.architecture.placements;
    final messages = blueprint.architecture.messageContracts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeading(
          title: '角色放置与消息契约',
          subtitle:
              '放置声明角色在哪个部署、哪个作用域运行以及谁拥有写状态；'
              '消息契约拥有语义、交付、重试和幂等。两者都只是设计对象。',
        ),
        const SizedBox(height: 10),
        if (placements.isEmpty && messages.isEmpty)
          const EmptyState(
            icon: Icons.place_outlined,
            title: '还没有角色放置和消息契约',
            body: '旧蓝图或空白手写蓝图可能只有角色和链路；用快速开局选择业务职责会派生放置与消息。',
          )
        else ...[
          if (placements.isNotEmpty) ...[
            Text(
              '角色放置（${placements.length}）',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            for (final placement in placements)
              _PlacementRow(
                placement: placement,
                roleName: _objectName(_text(placement, 'roleRef')),
                deploymentName: _objectName(_text(placement, 'deploymentRef')),
              ),
          ],
          if (messages.isNotEmpty) ...[
            if (placements.isNotEmpty) const SizedBox(height: 12),
            Text(
              '消息契约（${messages.length}）',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            for (final message in messages) _messageRow(context, message),
          ],
        ],
      ],
    );
  }

  Widget _messageRow(BuildContext context, BlueprintObject message) {
    final producers = _stringList(message.attributes['producers']);
    final consumers = _stringList(message.attributes['consumers']);
    final retryOwner = _text(message, 'retryOwner') ?? '未声明';
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: context.workbenchColors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.forum_outlined, size: 15, color: context.workbenchWarning),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${message.name}  ·  ${message.id}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '语义 ${_text(message, 'semantic') ?? '未声明'} · '
                  '交付 ${_text(message, 'delivery') ?? '未声明'} · '
                  '重试 owner $retryOwner',
                  style: TextStyle(
                    fontSize: 10,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${producers.map(_objectName).join('、')} → '
                  '${consumers.map(_objectName).join('、')}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (retryOwner == '未声明')
            StatusPill(text: '缺重试 owner', color: context.workbenchWarning)
          else
            StatusPill(text: '设计对象', color: context.workbenchColors.secondary),
        ],
      ),
    );
  }

  int _dataDomainOwnerCount() {
    var count = 0;
    for (final domain in blueprint.architecture.dataDomains) {
      final ownerRef = _text(domain, 'ownerRef');
      final owner = ownerRef == null ? null : _object(ownerRef);
      if (owner != null && owner.kind == 'role') count++;
    }
    return count;
  }

  int _activeWritePlacementCount() => blueprint.architecture.placements
      .where(
        (placement) =>
            placement.attributes['active'] != false &&
            _text(placement, 'stateOwnerMode') == 'active',
      )
      .length;

  List<String> _stringList(Object? value) => [
    if (value is List)
      for (final item in value)
        if (item.toString().trim().isNotEmpty) item.toString(),
  ];

  String? _text(BlueprintObject object, String key) {
    final value = object.attributes[key];
    return value is String && value.trim().isNotEmpty ? value : null;
  }

  List<String> _endpointDetails(BlueprintObject endpoint) {
    final details = <String>[];
    final bind = endpoint.attributes['bind'];
    if (bind is Map) {
      final transport = bind['transport'];
      final port = bind['port'];
      if (transport != null || port != null) {
        details.add('${transport ?? 'unknown'}:${port ?? '?'}');
      }
    }
    final selected = _selectionDetails(endpoint.id);
    details.addAll(selected);
    return details;
  }

  List<String> _deploymentDetails(BlueprintObject deployment) {
    final details = <String>[];
    final exposure = deployment.attributes['exposure']?.toString();
    if (exposure != null) {
      final protocol = deployment.attributes['externalProtocol']?.toString();
      final port = deployment.attributes['externalPort'];
      details.add(
        exposure == ServerExposure.internal
            ? '暴露：仅内部'
            : '暴露：$exposure · ${protocol ?? '协议未声明'}:${port ?? '-'}',
      );
    }
    final restriction = deployment.attributes['restriction']?.toString();
    if (restriction != null && restriction.isNotEmpty) {
      details.add('访问限制：$restriction');
    }
    final logicRoles =
        (deployment.attributes['logicRoles'] as List?)
            ?.map((value) => value.toString())
            .toList(growable: false) ??
        const <String>[];
    if (logicRoles.isNotEmpty) details.add('职能：${logicRoles.join('、')}');
    details.add(
      deployment.attributes['hotUpdate'] == false ? '热更：不参与' : '热更：参与',
    );
    final replicas = deployment.attributes['replicas'];
    if (replicas is num) details.add('$replicas 副本');
    final budget = deployment.attributes['resourceBudget'];
    if (budget is Map && budget.isNotEmpty) {
      details.add(
        budget.entries
            .map((entry) => '${entry.key}=${entry.value}')
            .take(2)
            .join(' · '),
      );
    }
    final capacity = deployment.attributes['capacityPerReplica'];
    if (capacity is num) details.add('$capacity 在线/实例');
    final basis = deployment.attributes['replicaBasis'];
    if (basis == 'capacity') details.add('容量驱动');
    if (deployment.attributes['zoneSpread'] == true) details.add('跨可用区');
    final regions = deployment.attributes['regionRefs'];
    if (regions is List && regions.length > 1) {
      details.add('${regions.length} 区域');
    }
    details.addAll(_selectionDetails(deployment.id));
    return details;
  }

  /// 数据域明细：区域作用域决定写 owner 落在哪个区域，必须和选择一起展示。
  List<String> _dataDomainDetails(BlueprintObject domain) {
    final deploymentRef = domain.attributes['deploymentRef']?.toString();
    final regionScope = domain.attributes['regionScope']?.toString();
    if (regionScope == null) {
      return [
        if (deploymentRef != null) '服务器：${_objectName(deploymentRef)}',
        ..._selectionDetails(domain.id),
      ];
    }
    final regions =
        (domain.attributes['regions'] as List?)
            ?.map((value) => value.toString())
            .join('、') ??
        '未声明';
    final writeRegion = domain.attributes['writeRegion']?.toString();
    return [
      if (deploymentRef != null) '服务器：${_objectName(deploymentRef)}',
      regionScope == 'regional'
          ? '区域数据 · $regions（每区自写）'
          : '全局数据 · 写区域 $writeRegion',
      if (domain.attributes['replication'] != null)
        '复制：${domain.attributes['replication']}',
      ..._selectionDetails(domain.id),
    ];
  }

  List<String> _selectionDetails(String objectId) {
    final details = <String>[];
    for (final selection in blueprint.selections.where(
      (selection) => selection.scopeRef == objectId,
    )) {
      final title =
          catalog.option(selection.optionId)?.title ?? selection.optionId;
      final values = selection.values.isEmpty
          ? '待确认'
          : selection.values
                .map(
                  (value) =>
                      catalogCandidateDisplayLabel(selection.optionId, value),
                )
                .join('、');
      details.add('${catalogNaturalizeText(title)}：$values');
    }
    return details;
  }

  String? _ownerBadge(String roleId) {
    final count = blueprint.requirements.nodes
        .where((node) => node.ownerRef == roleId)
        .length;
    return count == 0 ? null : '承接 $count 条需求';
  }

  String? _attribute(BlueprintObject object, String key) {
    final value = object.attributes[key];
    return value is String && value.trim().isNotEmpty ? value : null;
  }

  String _protocolSummary(BlueprintObject link) {
    if (ArchitectureInterface.read(link) case final direct?) {
      final status = ServiceDirectRoute.isEnabled(link) ? '只读运行' : '待装配';
      return '${direct.summary(link)} · $status';
    }
    if (link.attributes['kind'] == 'serviceCall') {
      return '显式业务操作；不自动重试，沿用原请求期限';
    }
    final protocolRef = _attribute(link, 'protocolRef');
    final protocol = protocolRef == null
        ? null
        : blueprint.architecture.protocols
              .where((item) => item.id == protocolRef)
              .firstOrNull;
    final parts = <String>[
      if (protocol != null) protocol.name,
      if (protocol != null && protocol.attributes['format'] != null)
        '${protocol.attributes['format']}',
      if (protocol != null && protocol.attributes['sync'] != null)
        '${protocol.attributes['sync']}',
    ];
    return parts.isEmpty ? '未声明协议' : parts.join(' · ');
  }

  BlueprintObject? _object(String id) => blueprint.architecture.allObjects
      .where((item) => item.id == id)
      .firstOrNull;

  String _objectName(String? id) {
    if (id == null) return '未声明';
    return _object(id)?.name ?? id;
  }

  bool _hasSelection(String optionId) =>
      blueprint.selections.any((selection) => selection.optionId == optionId);

  bool _hasRole(String id) =>
      blueprint.architecture.roles.any((role) => role.id == id);

  bool _hasEndpoint(String id) =>
      blueprint.architecture.endpoints.any((endpoint) => endpoint.id == id);

  int _durableDomainCount() => blueprint.selections
      .where(
        (selection) =>
            selection.optionId == 'DATA.STORE' &&
            selection.values.any((value) => value != '内存'),
      )
      .length;

  String _serverPositionLabel(BlueprintObject deployment) {
    final value = deployment.attributes['serverPosition'];
    return switch (value) {
      'gateway' => '接入网关',
      'login' => '登录与会话',
      'center' => '中心部署',
      'business' => '业务逻辑',
      'support' => '业务支撑',
      'worker' => '后台任务',
      'management' => 'GM 管理',
      'observability' => '观测运维',
      _ => '未声明定位',
    };
  }

  int? get _peakCcu {
    final value =
        _quickStartValue('peakConcurrentPlayers') ??
        blueprint.project.coordinates['peakCcu'];
    return value is num ? value.toInt() : null;
  }

  int? get _designCcu {
    final value = _quickStartValue('designCcu');
    return value is num ? value.toInt() : null;
  }

  String? get _availabilityLabel {
    final value =
        _quickStartValue('availability') ??
        blueprint.project.coordinates['availability'];
    if (value is! String || value.trim().isEmpty) return null;
    return switch (value) {
      'single' => '单实例',
      'standard' => '标准高可用',
      'multiAz' => '跨可用区',
      _ => value,
    };
  }

  Object? _quickStartValue(String key) {
    final quickStart = blueprint.extensions['quickStart'];
    return quickStart is Map ? quickStart[key] : null;
  }

  bool get _isPrototype {
    final quickStart = blueprint.extensions['quickStart'];
    if (quickStart is Map && quickStart['scale'] == 'prototype') return true;
    return blueprint.project.coordinates['scale'] == 'prototype';
  }

  String _capabilityLabel(String value) => switch (value) {
    roomLifecycleCapabilityId => '双玩家房间生命周期',
    identityAccessCapabilityId => '本地 guest/session',
    _ => value,
  };
}

class _MetricTile extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  final String detail;
  final bool warning;

  const _MetricTile({
    required this.value,
    required this.label,
    required this.icon,
    required this.detail,
    this.warning = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = warning
        ? context.workbenchWarning
        : Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: 208,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: context.workbenchColors.surfaceContainer,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: context.workbenchColors.outlineVariant),
        ),
        child: Row(
          children: [
            Icon(icon, size: 19, color: accent),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: warning
                          ? context.workbenchWarning
                          : context.workbenchColors.onSurface,
                    ),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      color: context.workbenchColors.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9,
                      color: context.workbenchColors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LayerColumn extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final int total;
  final String emptyText;
  final List<Widget> children;

  const _LayerColumn({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.total,
    required this.emptyText,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 236,
    child: Container(
      padding: const EdgeInsets.fromLTRB(11, 11, 11, 12),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: context.workbenchColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '$total',
                style: TextStyle(
                  fontFamily: 'Consolas',
                  fontSize: 10,
                  color: accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 9.5,
              color: context.workbenchColors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 9),
          if (children.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: context.workbenchColors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                emptyText,
                style: TextStyle(
                  fontSize: 10,
                  color: context.workbenchColors.onSurfaceVariant,
                ),
              ),
            )
          else
            ...children,
          if (total > 6) ...[
            const SizedBox(height: 4),
            Text(
              '另有 ${total - 6} 个对象；到对应步骤查看全部。',
              style: TextStyle(
                fontSize: 9,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class _LayerArrow extends StatelessWidget {
  const _LayerArrow();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: 48, left: 5, right: 5),
    child: Icon(
      Icons.arrow_forward,
      size: 15,
      color: context.workbenchColors.outline,
    ),
  );
}

class _NodeCard extends StatelessWidget {
  final String name;
  final String id;
  final IconData icon;
  final Color accent;
  final String? badge;
  final List<String> details;

  const _NodeCard({
    required this.name,
    required this.id,
    required this.icon,
    required this.accent,
    this.badge,
    this.details = const [],
  });

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 6),
    padding: const EdgeInsets.fromLTRB(9, 8, 9, 8),
    decoration: BoxDecoration(
      color: context.workbenchColors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: context.workbenchColors.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (badge != null)
              StatusPill(text: badge!, color: accent.withValues(alpha: .9)),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          id,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Consolas',
            fontSize: 8.5,
            color: context.workbenchColors.onSurfaceVariant,
          ),
        ),
        if (details.isNotEmpty) ...[
          const SizedBox(height: 5),
          for (final detail in details.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9,
                  color: context.workbenchColors.onSurfaceVariant,
                ),
              ),
            ),
          if (details.length > 3)
            Text(
              '+${details.length - 3} 项选择',
              style: TextStyle(
                fontSize: 8.5,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
        ],
      ],
    ),
  );
}

class _ServerRow extends StatelessWidget {
  final String name;
  final String id;
  final String position;
  final Object? replicas;
  final Object? transport;
  final Object? security;
  final Object? exposure;
  final Object? protocol;
  final Object? port;
  final Object? restriction;
  final List<ServerListener> listeners;
  final List<String> logicRoles;
  final bool hotUpdate;
  final List<String> roles;
  final bool empty;

  const _ServerRow({
    required this.name,
    required this.id,
    required this.position,
    required this.replicas,
    required this.transport,
    required this.security,
    required this.exposure,
    required this.protocol,
    required this.port,
    required this.restriction,
    required this.listeners,
    required this.logicRoles,
    required this.hotUpdate,
    required this.roles,
    this.empty = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = position == '未声明定位'
        ? context.workbenchWarning
        : context.workbenchColors.tertiary;
    final restrictionText = restriction;
    return Container(
      key: ValueKey('overview-server-row-$id'),
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: context.workbenchColors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.dns_outlined, size: 17, color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$name · $position',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (replicas is num)
                      StatusPill(
                        text: '$replicas 副本',
                        color: context.workbenchColors.tertiary,
                      ),
                    if (empty) ...[
                      const SizedBox(width: 6),
                      StatusPill(
                        text: '空白部署',
                        color: context.workbenchColors.secondary,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '$id · ${roles.isEmpty ? '未绑定职责' : roles.join('、')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  exposure == ServerExposure.internal || exposure == null
                      ? '对外服务：仅内部'
                      : '对外服务：$exposure · ${protocol ?? '协议未声明'}:${port ?? '-'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
                if (restrictionText is String && restrictionText.isNotEmpty)
                  Text(
                    '访问限制：$restrictionText',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      color: context.workbenchColors.onSurfaceVariant,
                    ),
                  ),
                // 完整监听清单：对外服务只说明入口，内部/管理监听同样占用端口，
                // 必须能在总览里看到，而不是只在某条链路的端口上间接出现。
                if (listeners.isNotEmpty)
                  Text(
                    '监听：${listeners.map(serverListenerLabel).join(' · ')}',
                    style: TextStyle(
                      fontSize: 10,
                      color: context.workbenchColors.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                if (logicRoles.isNotEmpty)
                  Text(
                    '职能：${logicRoles.join('、')} · 热更：${hotUpdate ? '参与' : '不参与'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      color: context.workbenchColors.onSurfaceVariant,
                    ),
                  ),
                if (empty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '等待选择业务职责：该部署不承担目录、匹配、协调或全局信息职责。',
                    style: TextStyle(
                      fontSize: 9.5,
                      color: context.workbenchColors.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 2),
                Text(
                  '传输：${transport ?? '未声明'} · 验证：${security ?? '未声明'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  final BlueprintObject link;
  final String source;
  final String target;
  final String owner;
  final String protocol;
  final String? transport;
  final String? security;
  final Object? targetPort;

  const _LinkRow({
    required this.link,
    required this.source,
    required this.target,
    required this.owner,
    required this.protocol,
    this.transport,
    this.security,
    this.targetPort,
  });

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 7),
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: context.workbenchColors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: context.workbenchColors.outlineVariant),
    ),
    child: Row(
      children: [
        Icon(
          Icons.swap_horiz_outlined,
          size: 16,
          color: context.workbenchColors.secondary,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${link.name}  ·  $source → $target',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'owner：$owner · $protocol',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  color: context.workbenchColors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '传输：${transport ?? '未声明'} · 验证：${security ?? '未声明'}'
                '${targetPort == null ? '' : ' · 端口：$targetPort'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  color: context.workbenchColors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        StatusPill(
          text: owner == '未声明' ? '待声明 owner' : '已声明 owner',
          color: owner == '未声明'
              ? context.workbenchWarning
              : context.workbenchColors.primary,
        ),
      ],
    ),
  );
}

class _PlacementRow extends StatelessWidget {
  final BlueprintObject placement;
  final String roleName;
  final String deploymentName;

  const _PlacementRow({
    required this.placement,
    required this.roleName,
    required this.deploymentName,
  });

  String _value(String key) {
    final value = placement.attributes[key];
    if (value is String && value.trim().isNotEmpty) return value;
    if (value is num) return '$value';
    return '未声明';
  }

  @override
  Widget build(BuildContext context) {
    final active = placement.attributes['active'] != false;
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: context.workbenchColors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.place_outlined,
            size: 15,
            color: active
                ? context.workbenchColors.primary
                : context.workbenchColors.outline,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$roleName → $deploymentName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '作用域 ${_value('scopeRef')} · ${_value('replicas')} 副本 · '
                  '${_value('stateOwnerMode')} · epoch ${_value('epoch')}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          StatusPill(
            text: active ? '活跃' : '停用',
            color: active
                ? context.workbenchColors.primary
                : context.workbenchColors.secondary,
          ),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool compact;

  const _SectionHeading({
    required this.title,
    required this.subtitle,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: TextStyle(
          fontSize: compact ? 13 : 15,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        subtitle,
        style: TextStyle(
          fontSize: 10.5,
          color: context.workbenchColors.onSurfaceVariant,
          height: 1.35,
        ),
      ),
    ],
  );
}
