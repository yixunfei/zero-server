import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'service_container_editor.dart';
import 'kafka_merge_dialog.dart';

import 'architecture_board_deployment.dart';
import 'architecture_board_model.dart';
import 'architecture_board_overview.dart';
import 'architecture_board_port_editor.dart';
import 'architecture_relationship_editor.dart';
import 'blueprint_editing.dart';
import 'connection_options.dart';
import 'preset_input.dart';
import 'local_cache_capacity_editor.dart';
import 'service_module_editor.dart';
import 'runtime_boundary_editor.dart';
import 'service_configuration_editor.dart';
import 'service_design_editor.dart';
import 'service_material_fields.dart';
import 'service_process_node_editor.dart';
import 'service_process_network_editor.dart';
import 'service_replica_network_editor.dart';
import 'service_state_editor.dart';

/// 属性栏复用表单字段和编辑用例，选中对象决定展示的作用域。
class ArchitectureBoardInspector extends StatelessWidget {
  final BlueprintDocument blueprint;
  final BoardGraph graph;
  final ServiceAssemblyPlan Function() serviceAssembly;
  final BoardTarget? selection;
  final BoardPendingLink? pendingLink;
  final GlobalKey<ArchitectureRelationshipEditorState> relationshipEditor;
  final GlobalKey<LocalCacheCapacityEditorState> cacheEditor;
  final GenerationReadiness readiness;
  final ValueChanged<BlueprintDocument> onChanged;
  final void Function(BlueprintDocument, PortEdit) onEditPort;
  final ValueChanged<BoardTarget?> onSelect;
  final ValueChanged<GenerationReadinessIssue> onIssue;
  final ValueChanged<String> onOpenForm;
  final VoidCallback onCancelLink;
  final ValueChanged<String> onNewOutgoing;
  final ValueChanged<BlueprintDocument> onSaveLink;
  final ValueChanged<BlueprintObject> onRemoveService;
  final ValueChanged<BlueprintObject> onRemoveLink;
  final ValueChanged<BlueprintObject> onRemoveDependency;
  final ValueChanged<BoardNode> onQuickEdit;
  final ValueChanged<BoardNode> onRelated;
  final ValueChanged<BoardNode> onIssues;
  final VoidCallback onLocate;

  const ArchitectureBoardInspector({
    super.key,
    required this.blueprint,
    required this.graph,
    required this.serviceAssembly,
    required this.selection,
    required this.pendingLink,
    required this.relationshipEditor,
    required this.cacheEditor,
    required this.readiness,
    required this.onChanged,
    required this.onEditPort,
    required this.onSelect,
    required this.onIssue,
    required this.onOpenForm,
    required this.onCancelLink,
    required this.onNewOutgoing,
    required this.onSaveLink,
    required this.onRemoveService,
    required this.onRemoveLink,
    required this.onRemoveDependency,
    required this.onQuickEdit,
    required this.onRelated,
    required this.onIssues,
    required this.onLocate,
  });

  ArchitectureBlueprint get _architecture => blueprint.architecture;
  BlueprintObject? _byId(Iterable<BlueprintObject> objects, String? id) =>
      objects.where((object) => object.id == id).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final target = selection;
    final pending = pendingLink;
    final focused = target?.issue;
    final diagnostics = graph.diagnostics;
    final issue = focused == null
        ? null
        : diagnostics
              .where(
                (current) =>
                    current.path == focused.path &&
                    current.code == focused.code &&
                    current.explanation == focused.explanation &&
                    listEquals(current.relatedIds, focused.relatedIds),
              )
              .firstOrNull;
    final link = target?.section == BoardSection.link
        ? _byId(_architecture.links, target?.id)
        : null;
    ServiceCallLink? call;
    if (link != null &&
        (link.attributes['kind'] == 'serviceCall' ||
            ServiceDirectRoute.isDeclared(link))) {
      try {
        call = ServiceCallLink.read(link);
      } on FormatException {
        // 无效输入继续进入只读审查，保留原声明。
      }
    }
    final relatedId = switch (target?.section) {
      BoardSection.link => link?.id,
      BoardSection.network => _byId(_architecture.endpoints, target?.id)?.id,
      BoardSection.module ||
      BoardSection.port ||
      BoardSection.process ||
      BoardSection.instanceGroup => target?.id,
      _ => null,
    };
    final issues = [
      ?issue,
      if (relatedId != null)
        ...diagnostics.where(
          (item) => item != issue && item.relatedIds.contains(relatedId),
        ),
    ];
    final notice = issues.isEmpty
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final diagnostic in issues) _issueNotice(theme, diagnostic),
            ],
          );
    final relation = graph.relationships[link?.id];
    final node = pending == null && link == null
        ? graph.nodeForTarget(target?.id)
        : null;
    final broker = relation == null
        ? null
        : graph.edges.where((e) => e.id == relation.id).firstOrNull?.kafka;
    return Material(
      color: theme.colorScheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (node != null)
            BoardInspectorHeader(
              graph: graph,
              node: node,
              issue: issue,
              onQuickEdit: () => onQuickEdit(node),
              onRelated: () => onRelated(node),
              onIssues: () => onIssues(node),
              onLocate: onLocate,
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 9),
              child: Text(
                relation == null
                    ? '属性'
                    : [
                        relation.sourceName,
                        if (broker != null) 'Kafka',
                        relation.targetName,
                      ].join(' → '),
                key: const ValueKey('board-inspector-title'),
                style: theme.textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child:
                pending != null ||
                    call != null ||
                    (link != null && ArchitectureInterface.read(link) != null)
                ? ArchitectureRelationshipEditor(
                    key: relationshipEditor,
                    blueprint: blueprint,
                    initialEnds: (
                      source: pending?.source ?? _endpoint(link, 'sourceRef'),
                      target: pending?.target ?? _endpoint(link, 'targetRef'),
                    ),
                    broker: pending?.broker,
                    initialType: pending?.interfaceType,
                    link: link,
                    savedCall: call,
                    focusBroker:
                        issue != null &&
                        call?.transport == ServiceCallTransport.kafka &&
                        !_architecture.components.any(
                          (item) =>
                              item.id == call?.brokerRef &&
                              ServiceKafkaBroker.isBroker(item),
                        ),
                    notice: notice,
                    savedSettings: call == null ? null : _linkSettings(call),
                    onSaved: onSaveLink,
                    onCancel: onCancelLink,
                    onRemove: link == null ? null : () => onRemoveLink(link),
                  )
                : SingleChildScrollView(
                    key: ValueKey((
                      target?.id,
                      target?.section,
                      pending,
                      target?.issue?.path,
                    )),
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [?notice, _content(context, target, issue)],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  static String? _endpoint(BlueprintObject? link, String field) =>
      switch (link?.attributes[field]) {
        final String id => id,
        _ => null,
      };

  Widget _issueNotice(ThemeData theme, Diagnostic issue) {
    final peers = _issuePeers(issue).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${boardIssueLabel(issue)} · ${issue.code}',
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
        Text(
          issue.explanation,
          style: TextStyle(color: theme.colorScheme.error),
        ),
        SelectableText(issue.path, style: theme.textTheme.bodySmall),
        for (final suggestion in issue.suggestions)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(suggestion, style: theme.textTheme.bodyMedium),
          ),
        if (peers.length > 1)
          ExpansionTile(
            key: ValueKey((issue.code, issue.path, issue.explanation)),
            tilePadding: EdgeInsets.zero,
            title: Text('对照关联配置（${peers.length}）'),
            children: [
              for (final (target, title, detail) in peers)
                ListTile(
                  key: ValueKey('board-issue-related:${target.id}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(title),
                  subtitle: Text(detail),
                  trailing: selection?.id == target.id
                      ? const Text('当前')
                      : const Icon(Icons.arrow_forward),
                  onTap: selection?.id == target.id
                      ? null
                      : () => onSelect(target),
                ),
            ],
          ),
        const SizedBox(height: 14),
      ],
    );
  }

  Iterable<(BoardTarget, String, String)> _issuePeers(Diagnostic issue) sync* {
    if (issue.relatedIds.length < 2) return;
    final endpoints = {
      for (final item in _architecture.endpoints) item.id: item,
    };
    for (final id in issue.relatedIds) {
      final relation = graph.relationships[id];
      if (relation != null) {
        ServiceDirectRoute? route;
        if (ServiceDirectRoute.isEnabled(relation.object)) {
          try {
            route = ServiceDirectRoute.read(relation.object);
          } on FormatException {
            // 仍可打开原关系，按原诊断修复无效字段。
          }
        }
        yield (
          boardTarget(BoardSection.link, id),
          relation.name,
          [
            relation.direction,
            [
              relation.protocol,
              if (relation.request.isNotEmpty) relation.request,
            ].join(' · '),
            if (route != null)
              '监听 ${route.listenAddress} · ${route.port}\n调用目标 ${route.destination}',
            id,
          ].join('\n'),
        );
      } else if (endpoints[id] case final endpoint?) {
        final owner = graph.nodeForTarget(id);
        final bind = endpoint.attributes['bind'];
        final protocol = switch (endpoint.attributes['transport']) {
          'tcp' => 'TCP',
          'websocket' => 'WebSocket',
          'kcp' => 'KCP',
          _ => '接入',
        };
        yield (
          boardTarget(BoardSection.network, id),
          endpoint.name,
          [
            if (owner != null) '${owner.name} · $protocol',
            if (bind case {
              'address': final String host,
              'port': final int port,
            })
              '监听 $host · $port',
            id,
          ].join('\n'),
        );
      }
    }
  }

  Widget _content(
    BuildContext context,
    BoardTarget? target,
    Diagnostic? issue,
  ) => switch (target?.section) {
    BoardSection.link => _link(context, target!.id),
    BoardSection.dependency => _dependency(context, target!.id),
    BoardSection.process => _process(context, target!.id),
    BoardSection.instanceGroup => _instanceGroup(context, target!.id),
    BoardSection.boundary => _boundary(),
    BoardSection.issues => _issues(context),
    BoardSection.module => _module(context, target!.id),
    BoardSection.port => _port(context, target!.id),
    BoardSection.service ||
    BoardSection.network ||
    BoardSection.state ||
    BoardSection.capabilities ||
    BoardSection.relationships ||
    BoardSection.parameters => _service(context, target!, issue),
    null => _instructions(context),
  };

  Widget _module(BuildContext context, String? id) {
    final owner = graph.nodeForTarget(id);
    final module = owner?.children
        .where(
          (child) => child.id == id && child.section == BoardSection.module,
        )
        .firstOrNull;
    if (owner == null || module == null) {
      return _formFallback('无法定位具有唯一标识和归属的模块实例。请核对模块和服务引用。', 'roles');
    }
    final process = _byId(
      _architecture.deployments,
      serviceAssembly().processFor(owner.id),
    );
    final isLocalCache = _architecture.moduleInstances.any(
      (spec) =>
          spec.id == id &&
          spec.definitionRef == LocalCacheModule.definitionRef &&
          spec.providerRef == LocalCacheModule.providerRef,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(context, '模块实例'),
        Text([?process?.name, owner.name, module.name].join(' / ')),
        if (isLocalCache) ...[
          const SizedBox(height: 12),
          LocalCacheCapacityEditor(
            key: cacheEditor,
            blueprint: blueprint,
            moduleId: module.id,
            onLocateSource: () => onSelect(
              boardTarget(BoardSection.parameters, owner.id),
            ),
            onChanged: onChanged,
          ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () =>
                onSelect(boardTarget(BoardSection.capabilities, owner.id)),
            child: Text('所属服务 · ${owner.name}'),
          ),
        ),
        ServiceModuleEditor(
          blueprint: blueprint,
          serviceId: owner.id,
          focusedModuleId: module.id,
          onChanged: onChanged,
        ),
        if (_architecture.moduleInstances.any(
          (spec) => spec.id == module.id && spec.isOtlpTrace,
        ))
          _parameters(owner.id, prefix: serviceTraceParameterPrefix)
        else if (_architecture.moduleInstances.any(
          (spec) => spec.id == module.id && spec.isNacosDiscovery,
        )) ...[
          _roleMaterials(owner.id,
              (reference) => reference.field == ServiceMaterialReference.discoveryField),
          _parameters(owner.id, prefix: serviceDiscoveryParameterPrefix),
          _ownedPorts(context, module.id),
        ]
        else
          _ownedPorts(context, module.id),
      ],
    );
  }

  Widget _ownedPorts(BuildContext context, String owner) {
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final port in _architecture.ports.where(
          (port) => port.ownerRef == owner,
        ))
          ListTile(
            key: ValueKey('inspect-port:${port.id}'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.adjust),
            title: Text(port.name),
            subtitle: Text(
              '${portDirectionLabel(port.direction)} · ${port.id}',
            ),
            onTap: () => onSelect(boardTarget(BoardSection.port, port.id)),
          ),
        OutlinedButton.icon(
          key: ValueKey('add-board-port:$owner'),
          onPressed: () => editBoardPort(
            context,
            ownerRef: owner,
            listeners: _listenersOf(owner),
            protocols: _architecture.protocols,
            onSave: (command) => onEditPort(blueprint, command),
          ),
          icon: const Icon(Icons.add_circle_outline),
          label: const Text('添加设计端口'),
        ),
      ],
    );
  }

  Widget _port(BuildContext context, String? id) {
    final matches = _architecture.ports.where((port) => port.id == id);
    if (matches.length != 1) return const Text('请核对设计端口的唯一 ID。');
    final port = matches.single;
    final owner = graph.nodeForTarget(port.ownerRef);
    final section = owner?.id == port.ownerRef
        ? owner?.dependency == true
              ? BoardSection.dependency
              : BoardSection.service
        : BoardSection.module;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(context, port.name),
        SelectableText('${portDirectionLabel(port.direction)} · ${port.id}'),
        TextButton(
          onPressed: owner == null
              ? null
              : () => onSelect(boardTarget(section, port.ownerRef)),
          child: Text('归属 · ${port.ownerRef}'),
        ),
        if (port.contractRef != null) Text('契约 · ${port.contractRef}'),
        if (port.transportBindingRef != null)
          Text('监听端点 · ${port.transportBindingRef}'),
        OutlinedButton(
          key: ValueKey('configure-board-port:${port.id}'),
          onPressed: () => editBoardPort(
            context,
            ownerRef: port.ownerRef,
            listeners: _listenersOf(port.ownerRef),
            protocols: _architecture.protocols,
            port: port,
            onSave: (command) => onEditPort(blueprint, command),
          ),
          child: const Text('配置端口'),
        ),
        if (graph.ports.containsKey(port.id))
          OutlinedButton(
            key: ValueKey('connect-board-port:${port.id}'),
            onPressed: () => editBoardPortLink(
              context,
              ports: graph.ports.values,
              externalComponents: graph.externalComponents,
              source: port.direction == PortDirection.consume ? port.id : null,
              target: port.direction == PortDirection.provide ? port.id : null,
              onSave: (command) => onEditPort(blueprint, command),
            ),
            child: const Text('添加端口关系'),
          ),
        for (final edge in graph.relationsOf(port.id))
          ListTile(
            title: Text(edge.label),
            subtitle: Text(graph.relationships[edge.id]?.direction ?? edge.id),
            onTap: () => onSelect(edge.selection),
          ),
        TextButton(
          key: ValueKey('remove-board-port:${port.id}'),
          onPressed: () =>
              _removePortEdit(context, RemoveArchitecturePort(port.id)),
          child: const Text('移除端口'),
        ),
      ],
    );
  }

  void _removePortEdit(BuildContext context, PortEdit command) {
    try {
      onEditPort(blueprint, command);
    } on FormatException catch (failure) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Widget _instructions(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _title(context, '选择服务器或连线'),
      const Text('点击卡片查看属性，点击卡片内的模块直接配置。拖动卡面移动节点，拖动画布空白处平移，滚轮缩放。'),
      const SizedBox(height: 12),
      const Text('从卡片的连接点拖向接收方，或使用“添加关系”。右键连线可配置方向与协议；Kafka 两段共用同一条关系。'),
      const SizedBox(height: 16),
      OutlinedButton(
        onPressed: () => onSelect(boardTarget(BoardSection.boundary)),
        child: const Text('查看项目运行边界'),
      ),
      TextButton(
        onPressed: () => onSelect(boardTarget(BoardSection.issues)),
        child: const Text('查看设计问题与未定位的连线'),
      ),
    ],
  );

  Widget _service(BuildContext context, BoardTarget target, Diagnostic? issue) {
    final domain = _byId(_architecture.dataDomains, target.id);
    final endpoint = _byId(_architecture.endpoints, target.id);
    final node = graph.nodeForTarget(target.id);
    if (node == null || node.dependency) {
      if (domain != null &&
          domain.attributes['purpose'] == ServiceStateDomain.purpose) {
        return _state(null, domain.id);
      }
      return _formFallback(
        '原服务引用已失效，请修复关联对象。',
        endpoint != null ? 'endpoints' : 'roles',
      );
    }
    if (!node.unique) return _formFallback('对象标识重复，请先核对架构中的稳定引用。', 'roles');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(node.contextLabel),
        const SizedBox(height: 10),
        _serviceTabs(node, target.section),
        const Divider(height: 24),
        _serviceFields(node, target, domain, endpoint, issue),
        if (target.section == BoardSection.service) ...[
          _ownedPorts(context, node.id),
          if (node.design?.remote == true)
            ExpansionTile(
              title: const Text('本服务的部署材料键'),
              initiallyExpanded: target.issue?.code == 'SERVICE-MATERIAL-01',
              children: [_roleMaterials(node.id, (_) => true)],
            ),
          const Divider(height: 26),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('board-remove-service'),
              onPressed: () => onRemoveService(node.object),
              icon: const Icon(Icons.delete_outline),
              label: const Text('删除服务器'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _serviceTabs(BoardNode node, BoardSection section) => Wrap(
    spacing: 6,
    runSpacing: 5,
    children: [
      for (final (value, label) in const [
        (BoardSection.service, '职责'),
        (BoardSection.network, '接入与进程'),
        (BoardSection.state, '状态与存储'),
        (BoardSection.capabilities, '模块'),
        (BoardSection.relationships, '出入口与关系'),
        (BoardSection.parameters, '参数'),
      ])
        ChoiceChip(
          key: ValueKey('board-section:${value.name}'),
          label: Text(label),
          selected: value == section,
          onSelected: (_) => onSelect(boardTarget(value, node.id)),
        ),
    ],
  );

  Widget _serviceFields(
    BoardNode node,
    BoardTarget target,
    BlueprintObject? domain,
    BlueprintObject? endpoint,
    Diagnostic? issue,
  ) {
    final section = target.section;
    if (section == BoardSection.relationships) return _relations(node.id);
    if (section == BoardSection.state) {
      if (domain == null && node.design != null) {
        return _serviceData(node);
      }
      if (domain != null &&
          domain.attributes['purpose'] != ServiceStateDomain.purpose) {
        return _formFallback(
          '“${domain.name}”使用已有数据域契约。可在数据详情修改其 provider 和引用。',
          'data',
        );
      }
      return _state(node.id, domain?.id);
    }
    if (section == BoardSection.parameters) {
      return _parameters(node.id, issue: target.issue);
    }
    if (section == BoardSection.network && node.design != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (endpoint != null) Text('正在定位：${endpoint.name}'),
          ServiceConnections(
            blueprint: blueprint,
            service: node.design!,
            focusedEndpointId: endpoint?.id,
            onChanged: onChanged,
          ),
          _roleMaterials(
            node.id,
            (reference) =>
                reference.field == ServiceMaterialReference.identityField ||
                reference.tls,
          ),
        ],
      );
    }
    if (section == BoardSection.network) {
      return _formFallback(
        '已有入口按原架构声明保留。可在接入详情检查，或先在“职责”声明该服务的运行位置。',
        'endpoints',
      );
    }
    final capabilities = section == BoardSection.capabilities;
    final assignment =
        capabilities && blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion
        ? const ServiceDesignEditing()
              .previewUnassignedOnlineCapabilities(blueprint, roleId: node.id)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ServiceFields(
          role: node.object,
          blueprint: blueprint,
          onChanged: onChanged,
          section: capabilities
              ? ServiceEditorSection.capabilities
              : ServiceEditorSection.responsibilities,
          assignment: assignment,
          showConnections: false,
          revealUserDataRepair:
              issue?.code ==
              ServiceAssemblyPlan.missingUserDataDomainDiagnosticCode,
          frameworkModuleSettings: capabilities
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (node.design?.localCache == true)
                      ExpansionTile(
                        title: const Text('本地缓存预算'),
                        children: [
                          _parameters(
                            node.id,
                            prefix: serviceLocalCacheParameterPrefix,
                          ),
                        ],
                      ),
                    if (node.design?.nacosDiscovery == true ||
                        _architecture.moduleInstances.any((spec) =>
                            spec.isNacosDiscovery && spec.ownerRef == node.id))
                      ExpansionTile(
                        title: const Text('外部 Nacos 与发现预算'),
                        children: [
                          const Text('此服务拥有发现客户端，Nacos 单独部署。'),
                          _roleMaterials(
                            node.id,
                            (reference) =>
                                reference.field ==
                                ServiceMaterialReference.discoveryField,
                          ),
                          _parameters(
                            node.id,
                            prefix: serviceDiscoveryParameterPrefix,
                          ),
                        ],
                      ),
                    if (serviceAssembly().nacosDirectDirectories[node.id]
                        case final directory?)
                      ExpansionTile(
                        key: ValueKey('board-direct-discovery-parameters:${node.id}'),
                        title: const Text('Nacos 直连目录与发现预算'),
                        children: [
                          Text('${directory.target.serverAddr} · ${directory.target.namespace}'),
                          SelectableText(NacosDirectDirectoryPlan.materialKey(node.id)),
                          _parameters(
                            node.id,
                            prefix: serviceDiscoveryParameterPrefix,
                          ),
                        ],
                      ),
                  ],
                )
              : null,
        ),
        if (capabilities)
          ExpansionTile(
            title: const Text('其他缓存、发现与观测'),
            children: [
              const Text('这些目录能力需要显式装配。当前设计能否使用，由同一生成审查说明。'),
              TextButton(
                onPressed: () => onOpenForm('data'),
                child: const Text('查看数据与缓存目录'),
              ),
              TextButton(
                onPressed: () => onOpenForm('communication'),
                child: const Text('查看通信与发现目录'),
              ),
              TextButton(
                onPressed: () => onOpenForm('observability'),
                child: const Text('查看观测目录'),
              ),
            ],
          ),
      ],
    );
  }

  Widget _serviceData(BoardNode node) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ServiceFields(
        role: node.object,
        blueprint: blueprint,
        onChanged: onChanged,
        section: ServiceEditorSection.userData,
        showConnections: false,
      ),
      if (node.design!.remote || _hasPersistentState(node.id))
        _state(node.id, null),
    ],
  );

  bool _hasPersistentState(String roleId) => _architecture.dataDomains.any(
    (domain) =>
        domain.attributes['ownerRef'] == roleId &&
        domain.attributes['purpose'] == ServiceStateDomain.purpose,
  );

  Widget _state(String? roleId, String? domainId) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ServiceStateEditor(
        blueprint: blueprint,
        selectedService: roleId,
        onChanged: onChanged,
        onlySelected: true,
        focusedStateId: domainId,
      ),
      if (roleId != null && _hasPersistentState(roleId)) ...[
        const SizedBox(height: 12),
        const Text('服务内：PostgreSQL 客户端、连接池与租约由该服务进程管理。'),
        const Text('服务外：数据库单独运行，连接地址和凭据随外部材料提供。'),
        _roleMaterials(
          roleId,
          (reference) => reference.field == ServiceMaterialReference.stateField,
        ),
        ExpansionTile(
          title: const Text('数据库连接与状态预算'),
          children: [_parameters(roleId, prefix: 'runtime.state.')],
        ),
      ],
    ],
  );

  Widget _link(BuildContext context, String? id) {
    final object = _byId(_architecture.links, id);
    if (object == null) return _instructions(context);
    if (ArchitecturePortLink.isDeclared(object)) {
      return _portLink(context, object);
    }
    if (object.attributes['kind'] == ArchitectureDependency.linkKind) {
      final names = {for (final node in graph.nodes) node.id: node.name};
      final source = names[object.attributes['sourceRef']] ?? '原起点';
      final target = names[object.attributes['targetRef']] ?? '原终点';
      return _draftFields(context, object, '$source → $target');
    }
    if (object.attributes['kind'] != 'serviceCall') {
      return _formFallback('“${object.name}”沿用原通信与协议声明。', 'communication');
    }
    String? error;
    try {
      ServiceCallLink.read(object);
    } on FormatException catch (failure) {
      error = failure.message;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(context, object.name),
        SelectableText(object.id, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        _formFallback(error ?? '调用声明无法解析，原输入仍保留。', 'communication'),
        const Divider(height: 24),
        TextButton.icon(
          key: const ValueKey('board-remove-link'),
          onPressed: () => onRemoveLink(object),
          icon: const Icon(Icons.link_off),
          label: const Text('删除连线'),
        ),
      ],
    );
  }

  Iterable<BlueprintObject> _listenersOf(String owner) {
    final module = _architecture.moduleInstances
        .where((module) => module.id == owner)
        .firstOrNull;
    final service = module?.ownerRef ?? owner;
    return _architecture.endpoints.where(
      (endpoint) => (endpoint.attributes['ownerRef'] ?? endpoint.scopeRef) == service,
    );
  }

  Widget _portLink(BuildContext context, BlueprintObject object) {
    final link = ArchitecturePortLink.read(object);
    final sourceOwner = graph.ports[link?.sourcePortRef]?.ownerRef;
    final source = graph
        .nodeForTarget(sourceOwner)
        ?.object;
    final targetOwner = graph.ports[link?.targetPortRef]?.ownerRef;
    final target = graph.nodeForTarget(targetOwner)?.object;
    final collector = _architecture.moduleInstances.any(
      (module) => module.id == sourceOwner && module.isLogCollector,
    );
    final kafkaCollection = link?.logCollectionBinding != null ||
        (collector && target != null && ServiceKafkaBroker.isBroker(target));
    final clickhouseStorage = link?.logStorageBinding != null ||
        (collector && target != null &&
            ArchitectureDependency.read(target) == ArchitectureDependency.clickhouse);
    final hadoopArchive = link?.logArchiveBinding != null ||
        (collector && target != null &&
            ArchitectureDependency.read(target) == ArchitectureDependency.hadoop);
    final logExporter = target != null && ServiceKafkaBroker.isBroker(target) &&
        _architecture.moduleInstances.any((module) =>
            module.id == sourceOwner &&
            LocalLogModule.matches(module.definitionRef, module.providerRef));
    final externalClient =
        source != null &&
        ArchitectureDependency.read(source) ==
            ArchitectureDependency.externalClient;
    final logQuery = link?.logQueryBinding != null || (externalClient &&
        _architecture.moduleInstances.any((module) => module.id == targetOwner && module.isLogCollector));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(context, object.name),
        SelectableText(object.id),
        if (link == null)
          const Text('端口关系声明不完整，请核对设计引用。')
        else ...[
          Text(
            link.messageBinding != null
                ? '${link.interaction.label} · ${link.messageBinding!.label} · ${link.messageBinding!.deadlineMillis} ms'
                : link.requestBinding == null
                ? '${link.interaction.label} · ${link.ingressBinding?.label ?? link.resourceBinding?.label ?? link.observationBinding?.label ?? link.logExportBinding?.label ?? link.logCollectionBinding?.label ?? link.logStorageBinding?.label ?? link.logArchiveBinding?.label ?? link.logQueryBinding?.label ?? '规划关系'}'
                : '${link.interaction.label} · ${link.requestBinding!.label} · ${link.requestBinding!.deadlineMillis} ms',
          ),
          if (link.requestBinding?.http case final route?)
            if (route.transport.encrypted) ...[
              Text(
                Uri(
                  scheme: 'https',
                  host: route.destination,
                  port: route.port,
                  path: route.path,
                ).toString(),
              ),
              Text('监听 · ${route.listenAddress}'),
            ] else
              Text('${route.destination}:${route.port}${route.path}'),
          if (link.requestBinding?.grpc case final route?) ...[
            Text(
              Uri(
                scheme: route.transport.encrypted ? 'grpcs' : 'grpc',
                host: route.destination,
                port: route.port,
                path: route.path,
              ).toString(),
            ),
            if (route.transport.encrypted) Text('监听 · ${route.listenAddress}'),
          ],
          if (link.requestBinding?.routing == PortRequestRouting.staticDirectory)
            const Text('调用目标 · 静态目录'),
          if (link.requestBinding?.discoveryRef case final node?)
            TextButton(
              key: ValueKey('inspect-link-discovery:$node'),
              onPressed: () => onSelect(boardTarget(BoardSection.dependency, node)),
              child: Text('${link.requestBinding!.routing == PortRequestRouting.nacosDirectory ? 'Nacos 目录' : '租约目录'} · ${graph.nodeForTarget(node)?.name ?? node}'),
            ),
          if (link.requestBinding?.frame case final route?)
            Text('${route.destination}:${route.port} · 帧通道 ${route.channel}'),
          if (link.observationBinding case final binding?)
            Text(
              binding.port == 0
                  ? '${ServiceMetricObservationPlan.address} · 运行时分配端口 · /metrics'
                  : '${ServiceMetricObservationPlan.address}:${binding.port}/metrics',
            ),
          if (link.logExportBinding case final binding?)
            Text('Kafka 主题 · ${binding.topic}'),
          if (link.logCollectionBinding case final binding?) ...[
            Text('Kafka 主题 · ${binding.topic}'),
            Text('消费组 · ${binding.group} · 每批 ${binding.batchSize} 条'),
          ],
          if (link.logStorageBinding case final binding?) ...[
            Text('${binding.endpoint} · ${binding.database}.${binding.table}'),
            Text('写入期限 ${binding.writeTimeoutMillis} ms · 确认写入后提交偏移'),
          ],
          if (link.logArchiveBinding case final binding?) ...[
            Text('${binding.nameNode} · ${binding.directory}'),
            Text('DataNode ${binding.dataNodes.length} 个 · 确认期限 ${binding.writeTimeoutMillis} ms'),
          ],
          if (link.logQueryBinding case final binding?) ...[
            Text('授权主体 · ${binding.subjects.join('、')}'),
            Text('每页 ${binding.maxPageSize} 条 · ${binding.deadlineMillis} ms · 在途 ${binding.maxInFlight}'),
          ],
          if (link.requestBinding?.governance case final policy?) ...[
            if (policy.maxInFlight case final count?)
              Text('关系实际在途上限 $count'),
            if (policy.rate case final rate?)
              Text('限流 ${rate.perSecond}/秒 · 突发 ${rate.burst}'),
            if (policy.circuit case final circuit?)
              Text('熔断 ${circuit.failureThreshold} 次 · 开放 ${circuit.openMillis} ms'),
          ],
          if (link.requestBinding?.readRetry case final policy?)
            Text('只读重试 · 总尝试 ${policy.maxAttempts} 次'),
          if (link.requestBinding?.stateOwner case final state?)
            Text('${state.operation.label} · ${state.domainRef}'),
          if (graph.ports[link.sourcePortRef]?.contractRef case final id?)
            Text('契约 · $id'),
          for (final (label, id) in [
            ('起点', link.sourcePortRef),
            ('终点', link.targetPortRef),
          ])
            TextButton(
              onPressed: () => onSelect(boardTarget(BoardSection.port, id)),
              child: Text('$label · $id'),
            ),
          if (link.viaRef case final via?)
            TextButton(
              key: ValueKey('inspect-link-via:$via'),
              onPressed: () =>
                  onSelect(boardTarget(BoardSection.dependency, via)),
              child: Text('外部中介 · ${graph.nodeForTarget(via)?.name ?? via}'),
            ),
          if (link.requestBinding?.transport == ServiceCallTransport.kafka &&
              !_architecture.components.any(
                (item) =>
                    item.id == link.viaRef && ServiceKafkaBroker.isBroker(item),
              ))
            _chooseKafkaIntermediary(link, selection?.issue != null),
          OutlinedButton(
            key: ValueKey('configure-board-port-link:${object.id}'),
            onPressed: () => editBoardPortLink(
              context,
              ports: graph.ports.values,
              externalComponents: graph.externalComponents,
              link: link,
              onSave: (command) => onEditPort(blueprint, command),
            ),
            child: const Text('配置端口关系'),
          ),
          if (link.interaction == PortInteraction.requestResponse &&
              (!externalClient || link.requestBinding != null) &&
              link.ingressBinding == null)
            OutlinedButton(
              key: ValueKey('configure-board-request:${object.id}'),
              onPressed: () {
                final owner =
                    ServiceCallPlan.requestPortServiceOwners(_architecture)
                        [link.targetPortRef];
                editBoardPortRequest(
                  context,
                  link,
                  (command) => onEditPort(blueprint, command),
                  nacosNodes: _architecture.components.where(
                    (item) => ArchitectureDependency.read(item) == ArchitectureDependency.nacos,
                  ),
                  leaseNodes: _architecture.components.where(
                    (item) => ArchitectureDependency.read(item) == ArchitectureDependency.leaseRegistry,
                  ),
                  stateDomains: _architecture.dataDomains.where((domain) =>
                      domain.attributes['purpose'] == ServiceStateDomain.purpose &&
                      domain.attributes['ownerRef'] == owner),
                );
              },
              child: const Text('配置请求绑定'),
            ),
          if (link.interaction == PortInteraction.requestResponse &&
              (externalClient || link.ingressBinding != null) && !logQuery &&
              link.requestBinding == null &&
              link.viaRef == null)
            OutlinedButton(
              key: ValueKey('configure-board-ingress:${object.id}'),
              onPressed: () => editBoardPortIngress(
                context,
                link,
                (command) => onEditPort(blueprint, command),
              ),
              child: const Text('配置客户端入口'),
            ),
          if (link.interaction == PortInteraction.requestResponse && logQuery)
            OutlinedButton(
              key: ValueKey('configure-board-log-query:${object.id}'),
              onPressed: () => editBoardPortLogQuery(context, link,
                (command) => onEditPort(blueprint, command)),
              child: const Text('配置日志读取'),
            ),
          if ((link.interaction == PortInteraction.oneWay && !logExporter &&
                  link.logExportBinding == null) ||
              link.interaction == PortInteraction.publishSubscribe)
            OutlinedButton(
              key: ValueKey('configure-board-message:${object.id}'),
              onPressed: () => editBoardPortMessage(
                context,
                blueprint,
                link,
                (command) => onEditPort(blueprint, command),
              ),
              child: Text(
                link.interaction == PortInteraction.publishSubscribe
                    ? '配置发布订阅'
                    : '配置单向消息',
              ),
            ),
          if (link.interaction == PortInteraction.oneWay &&
              (logExporter || link.logExportBinding != null) &&
              link.viaRef == null && link.messageBinding == null)
            OutlinedButton(
              key: ValueKey('configure-board-log-export:${object.id}'),
              onPressed: () => editBoardPortLogExport(
                context,
                link,
                (command) => onEditPort(blueprint, command),
              ),
              child: const Text('配置 Kafka 日志出口'),
            ),
          if (link.interaction == PortInteraction.pollWatch &&
              (externalClient || link.observationBinding != null) && !kafkaCollection &&
              link.viaRef == null)
            OutlinedButton(
              key: ValueKey('configure-board-observation:${object.id}'),
              onPressed: () => editBoardPortObservation(
                context,
                link,
                (command) => onEditPort(blueprint, command),
              ),
              child: const Text('配置指标观察'),
            ),
          if (link.interaction == PortInteraction.pollWatch && kafkaCollection)
            OutlinedButton(
              key: ValueKey('configure-board-log-collection:${object.id}'),
              onPressed: () => editBoardPortLogCollection(context, link,
                (command) => onEditPort(blueprint, command)),
              child: const Text('配置 Kafka 日志采集'),
            ),
          if (link.interaction == PortInteraction.resourceAccess && clickhouseStorage)
            OutlinedButton(
              key: ValueKey('configure-board-log-storage:${object.id}'),
              onPressed: () => editBoardPortLogStorage(context, link,
                (command) => onEditPort(blueprint, command)),
              child: const Text('配置 ClickHouse 日志存储'),
            ),
          if (link.interaction == PortInteraction.resourceAccess && hadoopArchive)
            OutlinedButton(
              key: ValueKey('configure-board-log-archive:${object.id}'),
              onPressed: () => editBoardPortLogArchive(context, link,
                (command) => onEditPort(blueprint, command)),
              child: const Text('配置 Hadoop 日志归档'),
            ),
          if (link.interaction == PortInteraction.resourceAccess && !clickhouseStorage && !hadoopArchive &&
              link.viaRef == null)
            OutlinedButton(
              key: ValueKey('configure-board-resource:${object.id}'),
              onPressed: () => editBoardPortResource(
                context,
                blueprint,
                link,
                (command) => onEditPort(blueprint, command),
              ),
              child: const Text('配置资源绑定'),
            ),
        ],
        TextButton(
          key: ValueKey('remove-board-port-link:${object.id}'),
          onPressed: () =>
              _removePortEdit(context, RemoveArchitecturePortLink(object.id)),
          child: const Text('删除端口关系'),
        ),
      ],
    );
  }

  Widget _chooseKafkaIntermediary(ArchitecturePortLink link, bool focus) {
    final brokers = _architecture.components.where(ServiceKafkaBroker.isBroker);
    if (brokers.isEmpty) {
      return const Text('先在画板添加外部 Kafka 节点，再绑定到该关系。');
    }
    return DropdownButtonFormField<String>(
      key: ValueKey('board-kafka-intermediary:${link.object.id}'),
      autofocus: focus,
      decoration: const InputDecoration(labelText: 'Kafka 中介'),
      isExpanded: true,
      items: [
        for (final broker in brokers)
          DropdownMenuItem(value: broker.id, child: Text(broker.name)),
      ],
      onChanged: (id) {
        if (id == null) return;
        onEditPort(
          blueprint,
          SaveArchitecturePortLink(
            link.object.id,
            name: link.object.name,
            sourcePortRef: link.sourcePortRef,
            targetPortRef: link.targetPortRef,
            interaction: link.interaction,
            viaRef: id,
            replace: true,
          ),
        );
      },
    );
  }

  Widget _linkSettings(ServiceCallLink call) => ExpansionTile(
    title: const Text('出入口、协议、身份与调用预算'),
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(call.routingLabel),
        subtitle: Text(call.responsibility),
      ),
      if ((
            serviceAssembly().nodeFor(call.source),
            serviceAssembly().nodeFor(call.target),
          )
          case (final String source, final String target))
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(source == target ? '同节点调用' : '跨节点调用'),
          subtitle: Text('$source → $target'),
        ),
      if (call.returnsDirectly)
        const ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(ServiceCallLink.returnDirectlyLabel),
          subtitle: Text(ServiceCallLink.returnDirectlyDescription),
        ),
      if (call.transport == ServiceCallTransport.kafka) ...[
        Text('出站 · ${call.source} → Kafka · 入站 → ${call.target}'),
        const Text(
          '协议 · Zero RPC 签名信封与有界 JSON。请求主题按目标服务共享，回复主题按调用方进程实例持有，关系 ID 区分操作路由。',
        ),
        if (call.brokerRef case final broker?)
          TextButton(
            onPressed: () =>
                onSelect(boardTarget(BoardSection.dependency, broker)),
            child: const Text('查看 Kafka 组件与连接约束'),
          ),
        _callMaterials(call),
        if (call.discoverTarget)
          const Text(ServiceCallLink.discoveryRoutingDescription),
        Text(
          call.retryReadOnly
              ? '已选择安全查询重试。尝试、退避、总期限和在途预算由调用方共享。'
              : '按单次调用运行。超时和在途预算由服务共享。',
        ),
        ExpansionTile(
          title: const Text('调用方 RPC 预算'),
          children: [_parameters(call.source, prefix: 'runtime.rpc.')],
        ),
        ExpansionTile(
          title: const Text('目标服务 RPC 预算'),
          children: [_parameters(call.target, prefix: 'runtime.rpc.')],
        ),
      ] else if (call.direct case final route?) ...[
        Text(
          '${call.transport.label} · ${route.method} ${route.path} · ${route.operation}',
        ),
        Text(
          '监听 ${route.listenAddress} · 端口 ${route.port} · 关系期限 ${route.timeoutMillis} 毫秒',
        ),
        const Text('启动监听覆盖键'),
        SelectableText('${call.target}.${call.transport.name}.port'),
        if (call.transport.encrypted) ...[
          SelectableText('${call.target}.${call.transport.name}.listenAddress'),
          Text('调用目标 ${route.destination}'),
          if (serviceAssembly().requiresNonLoopback(call))
            const Text('该接收端用于跨节点通信。启动覆盖的监听地址和调用目标须使用非回环地址。'),
          const Text('调用端验证目标证书及名称，接收端使用外部证书库。'),
          _callMaterials(call, roleOnly: true),
        ],
        const Text('两端分别提供签名密钥文件。别名在本关系上方编辑。'),
        for (final key in ServiceMaterialReference.directSigningKeys(call))
          SelectableText(serviceAssembly().materialKey(key)),
      ] else ...[
        const Text('使用当前进程的调用执行器、原请求期限和目标服务在途预算；无需远程端点材料。'),
        TextButton(
          onPressed: () =>
              onSelect(boardTarget(BoardSection.parameters, call.target)),
          child: const Text('查看目标服务参数'),
        ),
      ],
    ],
  );

  Widget _callMaterials(ServiceCallLink call, {bool roleOnly = false}) {
    final references = serviceAssembly().materialReferences;
    return ServiceMaterialFields(
      blueprint: blueprint,
      references: ServiceMaterialReference.callKeys(call)
          .map((key) => references[key])
          .whereType<ServiceMaterialReference>()
          .where((reference) => !roleOnly || reference.linkId == null),
      onChanged: onChanged,
    );
  }

  Widget _roleMaterials(
    String role,
    bool Function(ServiceMaterialReference) visible,
  ) => ServiceMaterialFields(
    blueprint: blueprint,
    references: serviceAssembly().materialReferences.values.where(
      (reference) =>
          reference.roleId == role &&
          reference.linkId == null &&
          visible(reference),
    ),
    onChanged: onChanged,
  );

  Widget _parameters(String id, {String? prefix, Diagnostic? issue}) =>
      ServiceConfigurationEditor(
        key: ValueKey((id, prefix, issue?.path)),
        blueprint: blueprint,
        serviceId: id,
        parameterPrefix: prefix,
        focusedIssue: issue,
        onChanged: onChanged,
      );

  Widget _dependency(BuildContext context, String? id) {
    final component = _byId(_architecture.components, id);
    if (component == null) return _instructions(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (serviceAssembly().externalClients(component.id) case final clients
            when clients.isNotEmpty) ...[
          Text('已绑定 ${clients.length} 个客户端 · 外部服务由你部署，连接与材料待验证'),
          for (final client in clients) SelectableText(client),
          const Divider(),
        ],
        _dependencyDetails(context, component),
        _ownedPorts(context, component.id),
      ],
    );
  }

  Widget _dependencyDetails(BuildContext context, BlueprintObject component) {
    if (ServiceKafkaBroker.isBroker(component)) {
      return _broker(context, component);
    }
    if (ArchitectureDependency.isDraft(component)) {
      return _draftFields(context, component, component.name);
    }
    final domains = _architecture.dataDomains.where(
      (domain) => domain.attributes['componentRef'] == component.id,
    );
    final postgres =
        component.attributes['provider'] == ServiceStateDomain.provider;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(context, component.name),
        Text(postgres ? 'PostgreSQL 独立运行，由所选服务连接。' : '外部基础设施，按原设计绑定。'),
        SelectableText(component.id),
        for (final domain in domains) ...[
          const Divider(height: 20),
          Text('绑定到：${domain.name}'),
          if (postgres)
            if (domain.attributes['ownerRef'] case final String owner)
              SelectableText(
                serviceAssembly().materialKey('$owner.state.credentialsFile'),
              ),
          OutlinedButton(
            onPressed: () =>
                onSelect(boardTarget(BoardSection.state, domain.id)),
            child: const Text('配置服务侧存储绑定'),
          ),
        ],
        if (domains.isEmpty) _formFallback('没有数据域绑定到这个外部组件。', 'data'),
      ],
    );
  }

  Widget _broker(BuildContext context, BlueprintObject object) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _title(context, object.name),
      const Text('Kafka 集群 · SASL_SSL'),
      if (object.attributes['expectedClusterId'] case final String id)
        SelectableText('启动时核对集群 ID · $id'),
      Text('连接约束 · ${object.attributes['bootstrap'] ?? '由服务两端的部署材料提供'}'),
      _kafkaProcessUsage(object.id),
      _deploymentButton(context, object),
      OutlinedButton.icon(
        onPressed: () => _editDraft(context, object, null),
        icon: const Icon(Icons.settings_outlined),
        label: const Text('配置 Kafka 连接'),
      ),
      const Divider(height: 24),
      _relations(object.id),
      if (_architecture.components.any(
        (other) => other.id != object.id && ServiceKafkaBroker.isBroker(other),
      ))
        TextButton(
          onPressed: () async {
            final preview = await previewKafkaMerge(context, blueprint, graph, object.id);
            if (preview != null && context.mounted) {
              onChanged(preview.apply(blueprint));
              onSelect(boardTarget(BoardSection.dependency, preview.retained.id));
            }
          },
          child: const Text('合并到已有 Kafka 集群'),
        ),
      TextButton(
        onPressed: () => onRemoveDependency(object),
        child: const Text('移除 Kafka 集群'),
      ),
    ],
  );

  Widget _kafkaProcessUsage(String brokerId) {
    final assembly = serviceAssembly();
    final participants = assembly.kafkaBrokers.entries
        .where((entry) => entry.value.id == brokerId);
    if (participants.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      title: const Text('进程和连接用途'),
      children: [
        for (final entry in participants)
          ListTile(
            dense: true,
            title: Text(_byId(_architecture.roles, entry.key)?.name ?? entry.key),
            subtitle: Text([
              assembly.processFor(entry.key) ?? '未分配进程',
              entry.value.environmentRef ?? '默认环境',
              if (assembly.calls.any((call) => call.brokerRef == brokerId &&
                  (call.source == entry.key || call.target == entry.key))) '请求与响应',
              if (assembly.messages.any((route) => route.broker?.id == brokerId &&
                  (route.source.id == entry.key || route.target.id == entry.key))) '单向消息与事件',
              entry.value.bootstrap ?? '由运行材料提供地址',
              assembly.materialKey('${entry.key}.rpc.credentialsFile'),
            ].join(' · ')),
          ),
      ],
    );
  }

  Widget _deploymentButton(BuildContext context, BlueprintObject object) =>
    OutlinedButton(key: ValueKey('configure-board-deployment:${object.id}'),
      onPressed: () async {
        final next = await editContainerDeployment(context, blueprint, serviceAssembly(), resourceId: object.id);
        if (next != null && context.mounted) onChanged(next);
      }, child: const Text('连接已有服务或生成 Compose'));

  Widget _relations(String id) {
    final edges = graph.relationsOf(id);
    final endpoints = _architecture.endpoints.where(
      (endpoint) =>
          endpoint.attributes['ownerRef'] == id || endpoint.scopeRef == id,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('出入口与关系'),
        if (graph.nodeForTarget(id)?.canConnect == true &&
            graph.nodes.any((node) => node.canConnect && node.id != id))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => onNewOutgoing(id),
              icon: const Icon(Icons.add_link),
              label: const Text('添加出站关系'),
            ),
          ),
        if (edges.isEmpty && endpoints.isEmpty)
          const Text('还没有接入或通信关系。拖动卡片连接点即可添加。'),
        for (final endpoint in endpoints)
          ListTile(
            title: Text(endpoint.name),
            subtitle: const Text('外部网络入口'),
            onTap: () =>
                onSelect(boardTarget(BoardSection.network, endpoint.id)),
          ),
        for (final edge in edges.where((edge) => edge.source == id))
          _relationRow(id, edge),
        for (final edge in edges.where((edge) => edge.source != id))
          _relationRow(id, edge),
      ],
    );
  }

  Widget _relationRow(String node, BoardEdge edge) {
    final relation = graph.relationships[edge.id];
    final peer = graph
        .nodeForTarget(edge.source == node ? edge.target : edge.source)
        ?.name;
    final direction = switch (relation) {
      final value? when value.source == node => '出站 · ${value.targetName}',
      final value? when value.target == node => '入站 · ${value.sourceName}',
      final value? => 'Kafka 转发 · ${value.direction}',
      _ => '${edge.source == node ? '出站' : '入站'} · $peer',
    };
    return ListTile(
      key: ValueKey('board-relation:$node:${edge.id}'),
      title: Text(relation?.name ?? edge.label),
      subtitle: Text(
        '$direction\n${relation?.detail ?? edge.label}\n${edge.id}',
      ),
      trailing: Icon(edge.blocked ? Icons.error_outline : Icons.chevron_right),
      onTap: () => onSelect(edge.selection),
    );
  }

  Widget _draftFields(
    BuildContext context,
    BlueprintObject object,
    String title,
  ) {
    final type = ArchitectureDependency.read(object);
    final isLink = object.kind == 'link';
    final postgresqlTarget = PostgresqlRepositoryTarget.read(
        object.attributes[PostgresqlRepositoryTarget.field]);
    final mongoTarget = MongoRepositoryTarget.read(object.attributes[MongoRepositoryTarget.field]);
    final nacosTarget = NacosDirectoryTarget.read(object.attributes[NacosDirectoryTarget.field]);
    final leaseTarget = LeaseRegistryTarget.read(object.attributes[LeaseRegistryTarget.field]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(context, title),
        Text(isLink ? '规划连线 · 协议与用途' : '${type?.label ?? '外部组件'} · 部署规划'),
        if (postgresqlTarget != null)
          Text('${postgresqlTarget.endpoint} · ${postgresqlTarget.database} · ${postgresqlTarget.table}'),
        if (mongoTarget != null)
          Text('${mongoTarget.endpoint} · ${mongoTarget.database}'),
        if (nacosTarget != null)
          Text('${nacosTarget.serverAddr} · ${nacosTarget.namespace}'),
        if (leaseTarget != null)
          Text('${leaseTarget.serverAddr} · 租期 ${leaseTarget.leaseMillis} ms'),
        if (leaseTarget?.watchCapacity case final capacity?)
          Text('快照等待上限 $capacity'),
        if (leaseTarget?.minRefreshMillis case final interval?)
          Text('显式刷新最小间隔 $interval ms'),
        const Text('规划对象需要实际装配才能参与工程生成。部署凭据通过运行材料提供。'),
        if (!isLink && (type == ArchitectureDependency.nacos || type == ArchitectureDependency.redis))
          _deploymentButton(context, object),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _editDraft(context, object, type),
          icon: const Icon(Icons.edit_outlined),
          label: Text(isLink ? '配置协议与用途' : '配置组件'),
        ),
        if (type == ArchitectureDependency.leaseRegistry &&
            blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion)
          OutlinedButton(
            key: ValueKey('configure-board-lease-directory:${object.id}'),
            onPressed: () => _editLeaseDirectory(context, object, leaseTarget),
            child: const Text('配置租约目录'),
          ),
        TextButton.icon(
          onPressed: () =>
              isLink ? onRemoveLink(object) : onRemoveDependency(object),
          icon: const Icon(Icons.delete_outline),
          label: Text(isLink ? '删除规划连线' : '移除规划组件'),
        ),
      ],
    );
  }

  Future<void> _editLeaseDirectory(
    BuildContext context, BlueprintObject node, LeaseRegistryTarget? target,
  ) {
    final values = {
      'serverAddr': target?.serverAddr ?? '',
      'leaseMillis': (target?.leaseMillis ?? 4500).toString(),
      'heartbeatMillis': (target?.heartbeatMillis ?? 1000).toString(),
      'requestTimeoutMillis': (target?.requestTimeoutMillis ?? 500).toString(),
      'watchCapacity': target?.watchCapacity?.toString() ?? '',
      'minRefreshMillis': target?.minRefreshMillis?.toString() ?? '',
    };
    return editBoardFields(
      context,
      '租约目录设置',
      (_) => [
        for (final (field, label) in [
          ('serverAddr', '回环地址'),
          ('leaseMillis', '租期（毫秒）'),
          ('heartbeatMillis', '心跳周期（毫秒）'),
          ('requestTimeoutMillis', '单次目录请求期限（毫秒）'),
          ('watchCapacity', '快照并发等待上限（可选）'),
          ('minRefreshMillis', '显式刷新最小间隔（毫秒，可选）'),
        ])
          TextFormField(
            key: ValueKey('lease-$field:${node.id}'),
            initialValue: values[field],
            decoration: InputDecoration(labelText: label),
            onChanged: (value) => values[field] = value.trim(),
          ),
        const Text('租期至少为三个心跳周期，单次请求期限短于心跳周期。'),
        const Text('快照等待上限为 1–32，启用时目录请求期限至少 250 毫秒。'
            '显式刷新间隔为 100–60000 毫秒。'),
      ],
      () {
        final configured = LeaseRegistryTarget.read({
          'serverAddr': values['serverAddr'],
          for (final key in values.keys.where((key) => key != 'serverAddr'))
            if ((key != 'watchCapacity' && key != 'minRefreshMillis') ||
                values[key]!.isNotEmpty)
              key: int.tryParse(values[key]!),
        });
        if (configured == null) {
          throw const FormatException('请检查回环地址、租期、心跳、请求期限与可选目录策略。');
        }
        onChanged(const ArchitectureDependencyEditing()
            .configureLeaseRegistryTarget(blueprint, node.id, configured));
      },
    );
  }

  Future<void> _editDraft(
    BuildContext context,
    BlueprintObject object,
    ArchitectureDependency? type,
  ) => editDependency(context, blueprint, object, type, onChanged);

  /// 属性栏和节点快捷操作共用同一套组件校验与编辑命令。
  static Future<void> editDependency(
    BuildContext context,
    BlueprintDocument blueprint,
    BlueprintObject object,
    ArchitectureDependency? type,
    ValueChanged<BlueprintDocument> onChanged,
  ) async {
    var name = object.name;
    final broker = ServiceKafkaBroker.isBroker(object);
    final redis = object.kind == 'component' && type == ArchitectureDependency.redis &&
        blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion;
    final postgresql = object.kind == 'component' && type == ArchitectureDependency.postgresql &&
        blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion;
    final mongo = object.kind == 'component' && type == ArchitectureDependency.mongo &&
        blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion;
    final nacos = object.kind == 'component' && type == ArchitectureDependency.nacos &&
        blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion;
    final stored = object.attributes[broker ? 'bootstrap' : 'setting'];
    var setting = stored is String ? stored : '';
    final storedClusterId = object.attributes['expectedClusterId'];
    var clusterId = storedClusterId is String ? storedClusterId : '';
    final brokerEnvironments = broker
        ? blueprint.architecture.environments.where((node) =>
            ServiceProcessEnvironment.target(blueprint.architecture, node.id) != null).toList()
        : <BlueprintObject>[];
    final overrides = object.attributes['environmentBootstrap'];
    final brokerAddresses = <String, String>{
      if (overrides is Map<String, dynamic>)
        for (final environment in brokerEnvironments)
          if (overrides[environment.id] case final String address) environment.id: address,
    };
    final redisStored = object.attributes[ArchitectureDependency.redisEndpointField];
    RedisConnectionTarget? redisTarget;
    if (object.attributes[RedisConnectionTarget.field] case final raw?) {
      try { redisTarget = RedisConnectionTarget.fromJson(raw); } on FormatException { /* 保留失效声明，等待编辑修复。 */ }
    }
    var redisEndpoint = redisTarget?.seeds.join(',') ?? (redisStored is String ? redisStored : '');
    var redisCluster = redisTarget?.cluster ?? false;
    var redisReplicas = redisTarget?.readReplicas ?? false;
    var redisTls = redisTarget?.tls ?? false;
    final repositoryValues = postgresql
        ? PostgresqlRepositoryTarget.read(object.attributes[PostgresqlRepositoryTarget.field])?.toJson() ??
            {'endpoint': '', 'database': '', 'table': ''}
        : MongoRepositoryTarget.read(object.attributes[MongoRepositoryTarget.field])?.toJson() ??
            {'endpoint': '', 'database': ''};
    final repositoryKey = postgresql ? 'postgresql' : 'mongo';
    final nacosValues = NacosDirectoryTarget.read(object.attributes[NacosDirectoryTarget.field])?.toJson() ??
        {'serverAddr': '', 'namespace': ''};
    NacosDirectoryTarget? directoryTarget() => NacosDirectoryTarget.read({
      'serverAddr': nacosValues['serverAddr'], 'namespace': nacosValues['namespace'],
      if (nacosValues['group'] case final group? when group.isNotEmpty) 'group': group,
      'transport': ?nacosValues['transport'],
    });
    final form = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, update) => AlertDialog(
        scrollable: true,
        title: Text(
          broker
              ? '配置 Kafka 集群'
              : object.kind == 'link'
              ? '配置规划连线'
              : '配置规划组件',
        ),
        content: Form(
          key: form,
          child: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  key: ValueKey('board-component-name:${object.id}'),
                  initialValue: name,
                  decoration: InputDecoration(
                    labelText: object.kind == 'link' ? '协议或通信方式' : '名称',
                  ),
                  onChanged: (value) => name = value,
                  validator: (value) =>
                      value == null || value.trim().isEmpty ? '请输入名称' : null,
                ),
                if (nacos)
                  for (final (field, label) in [
                    ('serverAddr', 'Nacos 运行地址'),
                    ('namespace', 'Nacos 命名空间 ID'),
                    ('group', '发现服务分组（可选）'),
                  ])
                    if (field == 'serverAddr')
                      PresetInput(
                        id: 'nacos-$field:${object.id}',
                        initial: nacosValues[field] ?? '',
                        options: localEndpoints(8848),
                        decoration: InputDecoration(labelText: label),
                        onChanged: (value) => nacosValues[field] = value.trim(),
                      )
                    else TextFormField(
                      key: ValueKey('nacos-$field:${object.id}'),
                      initialValue: nacosValues[field],
                      decoration: InputDecoration(labelText: label),
                      onChanged: (value) => nacosValues[field] = value.trim(),
                      validator: field == 'namespace'
                          ? (_) => nacosValues.values.every((value) => value.isEmpty) ||
                              directoryTarget() != null
                              ? null : '需要 host:port 地址、明确的命名空间 ID 和有效分组。'
                          : null,
                    ),
                if (nacos)
                  DropdownButtonFormField<String>(
                    key: ValueKey('nacos-transport:${object.id}'),
                    initialValue: nacosValues['transport'] ?? 'grpc',
                    decoration: const InputDecoration(labelText: 'Nacos 传输方式'),
                    items: const [
                      DropdownMenuItem(value: 'grpc', child: Text('gRPC / HTTP · 已隔离网络')),
                      DropdownMenuItem(value: 'tls', child: Text('gRPC TLS / HTTPS')),
                    ],
                    onChanged: (value) => update(() {
                      if (value == 'tls') {
                        nacosValues['transport'] = value!;
                      } else {
                        nacosValues.remove('transport');
                      }
                    }),
                  ),
                if (nacosValues['transport'] == 'tls')
                  const Text('发现材料需填写 PEM 信任证书的绝对路径。HTTPS 登录同时使用 Java 信任库。'),
                if (redis) ...[
                  DropdownButtonFormField<bool>(
                    key: ValueKey('redis-topology:${object.id}'), initialValue: redisCluster,
                    decoration: const InputDecoration(labelText: '连接拓扑'),
                    items: const [DropdownMenuItem(value: false, child: Text('单节点')),
                      DropdownMenuItem(value: true, child: Text('Redis Cluster'))],
                    onChanged: (value) => update(() {
                      redisCluster = value!;
                      if (!redisCluster) redisReplicas = false;
                    }),
                  ),
                  PresetInput(
                    id: 'redis-endpoint:${object.id}',
                    initial: redisEndpoint,
                    options: redisCluster
                        ? const [(label: '本机三节点示例', value: '127.0.0.1:7000,127.0.0.1:7001,127.0.0.1:7002')]
                        : localEndpoints(6379),
                    decoration: InputDecoration(
                      labelText: redisCluster ? 'Cluster 种子地址' : 'Redis 运行地址',
                      helperText: 'host:port，多个种子用逗号分隔，同一集群只使用 0 号库。',
                    ),
                    onChanged: (value) => redisEndpoint = value,
                    validator: (_) {
                      if (redisEndpoint.trim().isEmpty && !redisCluster && !redisTls) return null;
                      try {
                        RedisConnectionTarget(redisEndpoint.split(',').map((value) => value.trim()),
                          cluster: redisCluster, readReplicas: redisReplicas, tls: redisTls);
                        return null;
                      } on FormatException catch (failure) { return failure.message; }
                    },
                  ),
                  if (redisCluster) SwitchListTile(
                    title: const Text('允许读取副本'),
                    subtitle: const Text('副本可能返回尚未同步的旧值。写入仍发送给主分片。'),
                    value: redisReplicas, onChanged: (value) => update(() => redisReplicas = value)),
                  SwitchListTile(title: const Text('TLS 连接'), subtitle: const Text('使用 rediss 和受信任的证书。'),
                    value: redisTls, onChanged: (value) => update(() => redisTls = value)),
                ],
                if (postgresql || mongo)
                  for (final (field, label) in [
                    ('endpoint', '${type!.label} 运行地址'),
                    ('database', '数据库'),
                    if (postgresql) ('table', '预建表'),
                  ])
                    if (field == 'endpoint')
                      PresetInput(
                        id: '$repositoryKey-$field:${object.id}',
                        initial: repositoryValues[field] ?? '',
                        options: localEndpoints(postgresql ? 5432 : 27017),
                        decoration: InputDecoration(labelText: label),
                        onChanged: (value) => repositoryValues[field] = value.trim(),
                      )
                    else TextFormField(
                      key: ValueKey('$repositoryKey-$field:${object.id}'),
                      initialValue: repositoryValues[field],
                      decoration: InputDecoration(labelText: label),
                      onChanged: (value) => repositoryValues[field] = value.trim(),
                      validator: field == (postgresql ? 'table' : 'database')
                          ? (value) {
                              if (repositoryValues.values.every((value) => value.isEmpty)) return null;
                              return postgresql
                                  ? PostgresqlRepositoryTarget.read(repositoryValues) == null ? '需要回环地址、数据库名和表名。' : null
                                  : MongoRepositoryTarget.read(repositoryValues) == null ? '需要回环地址和业务数据库名。' : null;
                            }
                          : null,
                    ),
                const SizedBox(height: 12),
                if (broker)
                  PresetInput(
                    id: 'kafka-bootstrap:${object.id}',
                    initial: setting,
                    options: localEndpoints(9092),
                    decoration: const InputDecoration(
                      labelText: 'Broker 地址约束',
                      helperText: 'host:port，多个以逗号分隔；留空时由部署材料提供。',
                    ),
                    onChanged: (value) => setting = value,
                    validator: (_) => setting.trim().isNotEmpty &&
                            !ServiceKafkaBroker.acceptsBootstrap(setting.trim())
                        ? '请填写有效的 host:port 地址列表'
                        : null,
                  )
                else TextFormField(
                  initialValue: setting,
                  decoration: InputDecoration(
                    labelText: type?.settingLabel ?? '调用用途或备注',
                    helperText: '请输入公开的逻辑名称或材料别名。',
                  ),
                  onChanged: (value) => setting = value,
                ),
                if (broker)
                  TextFormField(
                    key: const ValueKey('kafka-expected-cluster-id'),
                    initialValue: clusterId,
                    decoration: const InputDecoration(
                      labelText: 'Kafka 集群 ID',
                      helperText: '关系两端使用不同地址时，填写两端 Kafka 实际报告的同一集群 ID。',
                      helperMaxLines: 2,
                    ),
                    onChanged: (value) => clusterId = value,
                    validator: (value) => value == null || value.trim().isEmpty ||
                            ServiceKafkaBroker.acceptsClusterId(value.trim())
                        ? null : '请输入 Kafka 报告的 22 位集群 ID',
                  ),
                if (brokerEnvironments.isNotEmpty)
                  ExpansionTile(
                    title: const Text('按运行环境覆盖地址'),
                    subtitle: const Text('通过进程的运行环境选择，同一关系两端继续引用这个集群。留空恢复继承。'),
                    children: [
                      for (final environment in brokerEnvironments)
                        TextFormField(
                          key: ValueKey('kafka-environment-address:${environment.id}'),
                          initialValue: brokerAddresses[environment.id],
                          decoration: InputDecoration(labelText: '${environment.name} · ${environment.id}'),
                          onChanged: (value) => brokerAddresses[environment.id] = value.trim(),
                          validator: (value) => value == null || value.trim().isEmpty ||
                              ServiceKafkaBroker.acceptsBootstrap(value.trim())
                              ? null : '请输入有效的 host:port 地址列表',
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
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, true);
            },
            child: const Text('保存配置'),
          ),
        ],
      )),
    );
    if (!context.mounted || confirmed != true) return;
    try {
      const dependencyEditing = ArchitectureDependencyEditing();
      final updated = broker
            ? const ServiceKafkaEditing().update(
                blueprint,
                object.id,
                name: name,
                bootstrap: setting,
                expectedClusterId: clusterId,
                environments: {...brokerAddresses}..removeWhere((_, address) => address.isEmpty),
              )
            : dependencyEditing.update(
                blueprint,
                object.id,
                name,
                setting,
              );
      if (redis) {
        onChanged(redisCluster || redisTls
            ? dependencyEditing.configureRedisConnection(updated, object.id,
                RedisConnectionTarget(redisEndpoint.split(',').map((value) => value.trim()),
                  cluster: redisCluster, readReplicas: redisReplicas, tls: redisTls))
            : dependencyEditing.configureRedisEndpoint(updated, object.id, redisEndpoint));
      } else if (postgresql) {
        onChanged(dependencyEditing.configurePostgresqlRepositoryTarget(
            updated, object.id, PostgresqlRepositoryTarget.read(repositoryValues)));
      } else if (mongo) {
        onChanged(dependencyEditing.configureMongoRepositoryTarget(
            updated, object.id, MongoRepositoryTarget.read(repositoryValues)));
      } else if (nacos) {
        onChanged(dependencyEditing.configureNacosDirectoryTarget(
            updated, object.id, directoryTarget()));
      } else {
        onChanged(updated);
      }
    } on ProjectGenerationException catch (failure) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure.message)));
    } on FormatException catch (failure) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Widget _process(BuildContext context, String? id) {
    final process = _byId(_architecture.deployments, id);
    if (process == null) return _instructions(context);
    if (!isSimpleServiceProcess(process)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title(context, process.name),
          SelectableText(process.id),
          _formFallback('部署单元的实例、放置和资源预算可在“部署与资源”查看。', 'deployment'),
        ],
      );
    }
    final roleRefs = process.attributes['roleRefs'];
    final assigned = roleRefs is List
        ? roleRefs.whereType<String>().toList()
        : <String>[];
    final replicas = _architecture.instanceGroups.where(
      (group) => StatelessReplicaGroup.isDeclared(group) &&
          group.attributes['deploymentRef'] == process.id,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(context, process.name),
        const Text('一个进程可以承载多个逻辑服务。部署节点决定该进程的监听范围。'),
        SelectableText(process.id),
        const SizedBox(height: 10),
        ServiceProcessNodeEditor(
          blueprint: blueprint,
          process: process,
          onChanged: onChanged,
        ),
        if (blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion)
          ServiceProcessNetworkEditor(
            blueprint: blueprint,
            process: process,
            onChanged: onChanged,
          ),
        if (blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion)
          ServiceProcessEnvironmentEditor(
            blueprint: blueprint,
            process: process,
            onChanged: onChanged,
          ),
        for (final role in assigned)
          TextButton(
            onPressed: () => onSelect(boardTarget(BoardSection.network, role)),
            child: Text(_byId(_architecture.roles, role)?.name ?? '失效服务：$role'),
          ),
        if (blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion &&
            assigned.length == 1 && replicas.isEmpty)
          OutlinedButton(
            key: ValueKey('add-board-replica-group:${process.id}'),
            onPressed: () => editBoardReplicaGroup(
              context,
              process: process.id,
              onSave: (group) => onChanged(
                const StatelessReplicaGroupEditing().apply(
                  blueprint, group.id, group, base: blueprint,
                ),
              ),
            ),
            child: const Text('添加无状态副本组'),
          ),
        for (final replica in replicas)
          TextButton(
            onPressed: () => onSelect(boardTarget(BoardSection.instanceGroup, replica.id)),
            child: Text('${StatelessReplicaRouting.fromWire(replica.attributes['policy']).groupLabel} · ${replica.name}'),
          ),
        if (roleRefs is List && roleRefs.isEmpty)
          OutlinedButton(
            onPressed: () {
              try {
                onChanged(
                  const ServiceDesignEditing().removeEmptyProcess(
                    blueprint,
                    processId: process.id,
                  ),
                );
              } on ProjectGenerationException catch (failure) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(failure.message)));
              }
            },
            child: const Text('移除空进程'),
          ),
        TextButton(
          onPressed: () => onOpenForm('deployment'),
          child: const Text('查看详细放置'),
        ),
      ],
    );
  }

  Widget _instanceGroup(BuildContext context, String? id) {
    final group = _byId(_architecture.instanceGroups, id);
    if (group == null) return _instructions(context);
    final processId = boardGroupProcessRef(group);
    final processes = _architecture.deployments.where(
      (item) => item.id == processId,
    );
    final process = processes.length == 1 ? processes.single : null;
    final isReplica = StatelessReplicaGroup.isDeclared(group);
    StatelessReplicaGroup? replica;
    if (isReplica) {
      try {
        replica = StatelessReplicaGroup.read(group);
      } on FormatException {
        // The declaration remains visible and can be explicitly removed.
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(context, group.name),
        SelectableText(group.id),
        Text(boardGroupCount(group)),
        if (replica != null)
          Text('${replica.routing.shortLabel} · ${replica.members.join('、')}'),
        if (replica != null && replica.memberWeights.isNotEmpty)
          Text('成员权重 · ${replica.memberWeights.entries.map((entry) => '${entry.key}=${entry.value}').join('、')}'),
        if (process == null)
          const Text('部署归属待核对')
        else
          TextButton(
            onPressed: () =>
                onSelect(boardTarget(BoardSection.process, process.id)),
            child: Text('部署单元 · ${process.name}'),
          ),
        if (isReplica) ...[
          if (replica != null)
            OutlinedButton(
              key: ValueKey('configure-board-replica-group:${group.id}'),
              onPressed: () => editBoardReplicaGroup(
                context,
                process: replica!.deploymentRef,
                previous: replica,
                onSave: (next) => onChanged(
                  const StatelessReplicaGroupEditing().apply(
                    blueprint, next.id, next, base: blueprint,
                  ),
                ),
              ),
              child: const Text('配置无状态副本组'),
            ),
          if (replica != null)
            ServiceReplicaNetworkEditor(
              key: ValueKey(('replica-network-editor', group.id)),
              blueprint: blueprint,
              group: replica,
              serviceAssembly: serviceAssembly,
              onChanged: onChanged,
            ),
          TextButton(
            key: ValueKey('remove-board-replica-group:${group.id}'),
            onPressed: () {
              try {
                onChanged(const StatelessReplicaGroupEditing().apply(
                  blueprint, group.id, null, base: blueprint,
                ));
              } on FormatException catch (failure) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(failure.message)));
              }
            },
            child: const Text('移除无状态副本组'),
          ),
        ] else
          _formFallback('实例组用于查看副本规划。', 'deployment'),
      ],
    );
  }

  Widget _issues(BuildContext context) {
    final visible = graph.edges.map((edge) => edge.id).toSet();
    final orphaned = _architecture.links.where(
      (link) => !visible.contains(link.id),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(context, '生成条件'),
        if (readiness.ready) const Text('当前设计已准入。生成与独立运行仍需各自验收。'),
        for (final (index, issue) in readiness.blockers.indexed)
          ListTile(
            key: ValueKey('board-blocker:$index'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.error_outline,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(issue.message),
            subtitle: Text(boardIssueHint(issue)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => onIssue(issue),
          ),
        if (orphaned.isNotEmpty) ...[
          const Divider(height: 22),
          const Text('图中无法定位两端的连线'),
          for (final link in orphaned)
            TextButton(
              onPressed: () =>
                  onSelect(boardTarget(BoardSection.link, link.id)),
              child: Text(link.name),
            ),
        ],
      ],
    );
  }

  Widget _boundary() {
    final processes = _architecture.deployments
        .where(isSimpleServiceProcess)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RuntimeBoundaryEditor(
          blueprint: blueprint,
          onChanged: (value) => onChanged(
            BlueprintEditing.copy(
              blueprint,
              extensions: {
                ...blueprint.extensions,
                RuntimeBoundary.extensionKey: value.toJson(),
              },
            ),
          ),
        ),
        if (processes.isNotEmpty)
          ExpansionTile(
            title: const Text('进程的部署节点'),
            initiallyExpanded: true,
            children: [
              for (final process in processes)
                ListTile(
                  key: ValueKey('board-deployment-process:${process.id}'),
                  title: Text(process.name),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () =>
                      onSelect(boardTarget(BoardSection.process, process.id)),
                ),
            ],
          ),
      ],
    );
  }

  Widget _formFallback(String explanation, String step) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(explanation),
      TextButton(
        onPressed: () => onOpenForm(step),
        child: const Text('打开对应表单详情'),
      ),
    ],
  );

  Widget _title(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
}
