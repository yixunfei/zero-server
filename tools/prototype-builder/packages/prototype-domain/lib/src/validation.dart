import 'architecture_port_validation.dart';
import 'data_scope.dart';
import 'message_vocabulary.dart';
import 'models.dart';
import 'owner_validation.dart';
import 'placement_validation.dart';
import 'placement_owners.dart';
import 'server_topology.dart';
import 'runtime_boundary_validation.dart';
import 'runtime_boundary.dart';
import 'service_design.dart';
import 'service_state_domain.dart';

part 'validation_messages.dart';
part 'validation_topology.dart';

class BlueprintValidator {
  const BlueprintValidator();

  List<Diagnostic> validate(BlueprintDocument blueprint) {
    final diagnostics = <Diagnostic>[];
    diagnostics.addAll(validateArchitecturePorts(blueprint));
    diagnostics.addAll(validateRuntimeBoundary(blueprint));
    _validateUniqueIds(blueprint.architecture.allObjects, diagnostics);
    _validateRequirementIds(blueprint.requirements, diagnostics);
    _validateReferences(blueprint, diagnostics);
    _validateEndpoints(blueprint.architecture.endpoints, diagnostics);
    diagnostics
        .addAll(const PlacementValidator().validate(blueprint.architecture));
    _validateExecutionDomains(blueprint.architecture, diagnostics);
    _validateRolePlacementCoverage(blueprint.architecture, diagnostics);
    _validateInlinePlacements(blueprint.architecture, diagnostics);
    _validateMessageContracts(blueprint.architecture, diagnostics);
    _validateLinkMessageRefs(blueprint.architecture, diagnostics);
    diagnostics.addAll(validateDataScopes(blueprint.architecture));
    diagnostics.addAll(validateStateOwners(blueprint.architecture));
    _validateDataRegionScopes(blueprint.architecture, diagnostics);
    _validateDataAccessBoundary(blueprint.architecture, diagnostics);
    _validateComponents(blueprint.architecture, diagnostics);
    _validateServerTopology(blueprint, diagnostics);
    _validateModuleDeployments(blueprint.architecture, diagnostics);
    _validateServerLinks(blueprint.architecture, diagnostics);
    _validateConfigurationScopes(blueprint, diagnostics);
    _validateRequirements(blueprint.requirements, diagnostics);
    _validateContracts(blueprint, diagnostics);
    _validateSources(blueprint, diagnostics);
    diagnostics.sort(
      (a, b) => '${a.path}:${a.code}'.compareTo('${b.path}:${b.code}'),
    );
    return diagnostics;
  }

  void _validateRequirementIds(RequirementGraph graph, List<Diagnostic> out) {
    final seen = <String>{};
    for (final node in graph.nodes) {
      if (!seen.add(node.id)) {
        out.add(
          Diagnostic(
            code: 'RULE-01',
            severity: DiagnosticSeverity.error,
            path: 'requirements.nodes.${node.id}',
            relatedIds: [node.id],
            explanation: '需求节点 ID 重复，流程和契约引用无法确定。',
            suggestions: const ['为每个需求节点分配唯一稳定 ID。'],
            blocking: true,
          ),
        );
      }
    }
    for (final acceptance in graph.acceptanceCases) {
      if (!seen.add(acceptance.id)) {
        out.add(
          Diagnostic(
            code: 'RULE-01',
            severity: DiagnosticSeverity.error,
            path: 'requirements.acceptanceCases.${acceptance.id}',
            relatedIds: [acceptance.id],
            explanation: '需求节点和验收案例不能共享 ID。',
            suggestions: const ['为验收案例分配独立稳定 ID。'],
            blocking: true,
          ),
        );
      }
    }
  }

  void _validateUniqueIds(List<BlueprintObject> objects, List<Diagnostic> out) {
    final seen = <String, String>{};
    for (final object in objects) {
      final previous = seen[object.id];
      if (previous != null) {
        out.add(
          Diagnostic(
            code: 'RULE-01',
            severity: DiagnosticSeverity.error,
            path: 'architecture.${object.kind}.${object.id}',
            relatedIds: [previous, object.id],
            explanation: '蓝图对象 ID 重复，引用无法确定。',
            suggestions: const ['为对象分配稳定且唯一的 ID。'],
            blocking: true,
          ),
        );
      } else {
        seen[object.id] = object.kind;
      }
    }
  }

  void _validateReferences(BlueprintDocument blueprint, List<Diagnostic> out) {
    final ids = <String>{
      ...blueprint.architecture.allObjects.map((e) => e.id),
      ...blueprint.architecture.ports.map((e) => e.id),
      ...blueprint.requirements.nodes.map((e) => e.id),
      ...blueprint.requirements.acceptanceCases.map((e) => e.id),
    };
    _validateArchitectureReferences(blueprint, ids, out);
    _validateRequirementReferences(blueprint, out);
    _validateSelectionScopes(blueprint, out);
  }

  void _validateArchitectureReferences(
    BlueprintDocument blueprint,
    Set<String> ids,
    List<Diagnostic> out,
  ) {
    for (final object in blueprint.architecture.allObjects) {
      for (final ref in [
        ...object.refs,
        if (object.scopeRef != null) object.scopeRef!,
      ]) {
        if (!ids.contains(ref))
          out.add(
            Diagnostic(
              code: 'RULE-01',
              severity: DiagnosticSeverity.error,
              path: 'architecture.${object.id}',
              relatedIds: [object.id, ref],
              explanation: '对象引用不存在：$ref。',
              suggestions: const ['创建被引用对象或修正引用。'],
              blocking: true,
            ),
          );
      }
    }
  }

  void _validateRequirementReferences(
    BlueprintDocument blueprint,
    List<Diagnostic> out,
  ) {
    final ids = <String>{
      ...blueprint.architecture.allObjects.map((e) => e.id),
      ...blueprint.requirements.nodes.map((e) => e.id),
      ...blueprint.requirements.acceptanceCases.map((e) => e.id),
    };
    for (final edge in blueprint.requirements.edges) {
      if (!ids.contains(edge.from) || !ids.contains(edge.to))
        out.add(
          Diagnostic(
            code: 'RULE-01',
            severity: DiagnosticSeverity.error,
            path: 'requirements.edges',
            relatedIds: [edge.from, edge.to],
            explanation: '需求流程边引用不存在的节点。',
            blocking: true,
          ),
        );
    }
    final architectureIds =
        blueprint.architecture.allObjects.map((e) => e.id).toSet();
    final requirementIds =
        blueprint.requirements.nodes.map((e) => e.id).toSet();
    final acceptanceIds =
        blueprint.requirements.acceptanceCases.map((e) => e.id).toSet();
    for (final node in blueprint.requirements.nodes) {
      final refs = <String>[
        if (node.ownerRef != null) node.ownerRef!,
        ...node.stateRefs,
        ...node.constraintRefs,
        ...node.acceptanceRefs,
      ];
      for (final ref in refs) {
        final valid = architectureIds.contains(ref) ||
            requirementIds.contains(ref) ||
            acceptanceIds.contains(ref) ||
            ref.startsWith('state.') ||
            ref.startsWith('constraint.');
        if (!valid) {
          out.add(
            Diagnostic(
              code: 'RULE-01',
              severity: DiagnosticSeverity.error,
              path: 'requirements.nodes.${node.id}',
              relatedIds: [node.id, ref],
              explanation: '需求引用不存在的状态、约束、owner 或验收对象：$ref。',
              suggestions: const ['创建引用对象或移除悬空引用。'],
              blocking: true,
            ),
          );
        }
      }
    }
    for (final acceptance in blueprint.requirements.acceptanceCases) {
      if (!requirementIds.contains(acceptance.requirementRef)) {
        out.add(
          Diagnostic(
            code: 'RULE-01',
            severity: DiagnosticSeverity.error,
            path: 'requirements.acceptanceCases.${acceptance.id}',
            relatedIds: [acceptance.id, acceptance.requirementRef],
            explanation: '验收案例引用不存在的需求节点。',
            suggestions: const ['绑定现有需求节点或删除该验收案例。'],
            blocking: true,
          ),
        );
      }
    }
  }

  void _validateSelectionScopes(
      BlueprintDocument blueprint, List<Diagnostic> out) {
    final architectureIds =
        blueprint.architecture.allObjects.map((e) => e.id).toSet();
    for (final selection in blueprint.selections) {
      final scopeIsValid = selection.scope == ScopeKind.project
          ? selection.scopeRef == blueprint.project.id
          : architectureIds.contains(selection.scopeRef);
      if (!scopeIsValid) {
        out.add(
          Diagnostic(
            code: 'RULE-01',
            severity: DiagnosticSeverity.error,
            path: 'selections.${selection.id}.scopeRef',
            relatedIds: [selection.id, selection.scopeRef],
            explanation: '选择作用域引用不存在的架构对象。',
            suggestions: const ['创建作用域对象或修正 scopeRef。'],
            blocking: true,
          ),
        );
      }
    }
  }

  void _validateEndpoints(
    List<BlueprintObject> endpoints,
    List<Diagnostic> out,
  ) {
    final occupied = <String, String>{};
    for (final endpoint in endpoints) {
      final bind = endpoint.attributes['bind'];
      if (bind is! Map) continue;
      final address = bind['address'] ?? '127.0.0.1';
      final port = bind['port'];
      final transport =
          bind['transport'] ?? endpoint.attributes['transport'] ?? 'unknown';
      if (port is! int || port <= 0) continue;
      final key = '$address:$port:$transport';
      final previous = occupied[key];
      if (previous != null)
        out.add(
          Diagnostic(
            code: 'RULE-02',
            severity: DiagnosticSeverity.error,
            path: 'architecture.endpoints.${endpoint.id}.bind',
            relatedIds: [previous, endpoint.id],
            explanation: '端点占用冲突：$key。',
            suggestions: const ['调整地址/端口或明确共享监听的路由所有者。'],
            blocking: true,
          ),
        );
      occupied[key] = endpoint.id;
    }
  }

  /// 校验执行域的所有权与关键组合。
  ///
  /// 执行域是模块之间的并发/隔离边界；`singleThreadMailbox` 没有分片键、
  /// `persistent` mailbox 没有状态后端、`lease+epoch` fencing 没有租约能力，
  /// 都会让“有序/可恢复/旧写拦截”只剩声明。
  void _validateExecutionDomains(
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    final roleIds = architecture.roles.map((role) => role.id).toSet();
    final hasLease = architecture.roles.any(
          (role) => role.id == 'role.lease',
        ) ||
        architecture.dataDomains.any((domain) => domain.id == 'data.lease');
    const models = {
      'singleThreadMailbox',
      'workerPool',
      'eventLoop',
      'scheduler',
      'virtualThread',
    };
    for (final domain in architecture.executionDomains) {
      final ownerRef = domain.attributes['ownerRef']?.toString();
      final model = domain.attributes['model']?.toString();
      if (ownerRef == null || !roleIds.contains(ownerRef)) {
        out.add(
          Diagnostic(
            code: 'EXEC-01',
            severity: DiagnosticSeverity.error,
            path: 'architecture.executionDomains.${domain.id}.ownerRef',
            relatedIds: [domain.id, if (ownerRef != null) ownerRef],
            explanation: '执行域的 ownerRef 不是已声明的角色：$ownerRef。',
            suggestions: const ['把执行域绑定到实际角色，或删除孤立执行域。'],
            blocking: true,
          ),
        );
      }
      if (model == null || !models.contains(model)) {
        out.add(
          Diagnostic(
            code: 'EXEC-02',
            severity: DiagnosticSeverity.error,
            path: 'architecture.executionDomains.${domain.id}.model',
            relatedIds: [domain.id],
            explanation: '执行模型缺失或不在允许集合内：$model。',
            suggestions: const [
              '使用 singleThreadMailbox/workerPool/eventLoop/scheduler/virtualThread。'
            ],
            blocking: true,
          ),
        );
        continue;
      }
      if (model == 'singleThreadMailbox') {
        final shardKey = domain.attributes['shardKey']?.toString();
        if (shardKey == null || shardKey.trim().isEmpty) {
          out.add(
            Diagnostic(
              code: 'EXEC-03',
              severity: DiagnosticSeverity.gap,
              path: 'architecture.executionDomains.${domain.id}.shardKey',
              relatedIds: [domain.id],
              explanation: '单线程 mailbox 没有分片键；多个实例无法确定同一 key 串行。',
              suggestions: const ['声明 userId/roomId/worldId 等分片键。'],
              blocking: false,
            ),
          );
        }
      }
      final mailbox = domain.attributes['mailbox']?.toString();
      if (mailbox == 'persistent') {
        final backing = domain.attributes['stateBacking']?.toString();
        if (backing == null || backing.trim().isEmpty) {
          out.add(
            Diagnostic(
              code: 'EXEC-03',
              severity: DiagnosticSeverity.gap,
              path: 'architecture.executionDomains.${domain.id}.stateBacking',
              relatedIds: [domain.id],
              explanation: '持久 mailbox 没有状态后端；重启后无法重放未确认命令。',
              suggestions: const ['声明 snapshotLog/eventLog/database 等后端。'],
              blocking: false,
            ),
          );
        }
      }
      final fencing = domain.attributes['fencing']?.toString() ?? '';
      if (fencing.contains('lease') && !hasLease) {
        out.add(
          Diagnostic(
            code: 'EXEC-03',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.executionDomains.${domain.id}.fencing',
            relatedIds: [domain.id],
            explanation: '执行域使用租约隔离旧实例，但蓝图没有租约管理功能或对应数据域；'
                '旧 epoch 拦截没有可核对的授予者。',
            suggestions: const [
              '加入租约管理功能，或选择不依赖租约的实例隔离方案。',
            ],
            blocking: false,
          ),
        );
      }
    }
  }

  /// 校验角色放置覆盖：每个角色都必须能解析到至少一个放置。
  ///
  /// 放置可以由顶层 `rolePlacement`、角色兼容字段 `deploymentRef`，或部署侧
  /// 的 `roleRefs`/`refs` 表达。三者都没有时角色没有部署位置，容量、故障域、
  /// 资源和生命周期都无从判断。这里按缺口报告：草稿可以保留未放置的角色，
  /// 但不能声称部署闭合。
  void _validateRolePlacementCoverage(
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    final placedRoles = <String>{};
    for (final placement in architecture.placements) {
      if (placement.kind != 'rolePlacement') continue;
      final roleRef = placement.attributes['roleRef']?.toString();
      if (roleRef != null && roleRef.isNotEmpty) placedRoles.add(roleRef);
    }
    final deploymentRoles = <String>{};
    for (final deployment in architecture.deployments) {
      final raw = deployment.attributes['roleRefs'];
      if (raw is List) deploymentRoles.addAll(raw.whereType<String>());
      deploymentRoles.addAll(deployment.refs);
    }
    for (final role in architecture.roles) {
      // 显式本地模块随调用方运行，不要求伪造远端进程放置；非法声明保留原诊断。
      try {
        final service = ServiceDesign.read(role);
        if (service != null && !service.remote) continue;
      } on FormatException {
        // 不能从部分或未知声明推断为本地模块。
      }
      final legacy = role.attributes['deploymentRef'];
      final hasLegacyRef = legacy is String && legacy.trim().isNotEmpty;
      if (placedRoles.contains(role.id) ||
          deploymentRoles.contains(role.id) ||
          hasLegacyRef) {
        continue;
      }
      out.add(
        Diagnostic(
          code: 'PLACEMENT-06',
          severity: DiagnosticSeverity.gap,
          path: 'architecture.roles.${role.id}',
          relatedIds: [role.id],
          explanation: '角色没有可解析的放置：没有顶层 rolePlacement，部署的 '
              'roleRefs 也没有列出它，兼容字段 deploymentRef 为空。'
              '角色保留在蓝图里，但容量、故障域和生命周期无法判断。',
          suggestions: const [
            '为角色生成顶层 rolePlacement（角色、部署、作用域、副本、状态所有权）。',
            '不要用部署定位推断职责；没有放置的角色不能声称部署闭合。',
          ],
          blocking: false,
        ),
      );
    }
  }

  /// 校验角色内联的 `placements` 属性。
  ///
  /// 内联列表只是顶层放置的视图：它必须指向同一角色的顶层 `rolePlacement`。
  /// 编辑或重构后如果它仍指向已删除的放置，或指向别的角色的放置，UI 与生成器
  /// 会读到两个互相矛盾的真相。
  void _validateInlinePlacements(
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    final placementsById = {
      for (final placement in architecture.placements)
        if (placement.kind == 'rolePlacement') placement.id: placement,
    };
    for (final role in architecture.roles) {
      final raw = role.attributes['placements'];
      if (raw is! List) continue;
      for (final value in raw) {
        final id = value.toString();
        final placement = placementsById[id];
        if (placement == null) {
          out.add(
            Diagnostic(
              code: 'PLACEMENT-07',
              severity: DiagnosticSeverity.error,
              path: 'architecture.roles.${role.id}.placements',
              relatedIds: [role.id, id],
              explanation: '角色内联的放置不存在：$id。',
              suggestions: const [
                '以顶层 placements 为准重建内联引用，或删除过期引用。',
              ],
              blocking: true,
            ),
          );
          continue;
        }
        final placementRole = placement.attributes['roleRef']?.toString();
        if (placementRole == role.id) continue;
        out.add(
          Diagnostic(
            code: 'PLACEMENT-07',
            severity: DiagnosticSeverity.error,
            path: 'architecture.roles.${role.id}.placements',
            relatedIds: [role.id, id, if (placementRole != null) placementRole],
            explanation: '角色内联的放置属于另一个角色：$id → $placementRole。',
            suggestions: const [
              '一个放置只能属于一个角色；不要用内联引用偷换状态 owner。',
            ],
            blocking: true,
          ),
        );
      }
    }
  }

  /// 校验数据域的区域作用域。
  ///
  /// 区域数据每区自写、全局数据只有一个写区域；两者都必须把区域写出来。
  /// 多区域部署下，区域数据未覆盖全部区域是分区缺口，全局数据没有复制
  /// 策略则无法判断跨区读取行为。
  void _validateDataRegionScopes(
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    final realmIds = architecture.regions.map((region) => region.id).toSet();
    final multiRegion = architecture.environments.any((environment) {
      final count = environment.attributes['regionCount'];
      return count is int && count > 1;
    });
    for (final domain in architecture.dataDomains) {
      if (domain.attributes['purpose'] == ServiceStateDomain.purpose) {
        try {
          final state = ServiceStateDomain.read(domain)!;
          state.requireBinding(architecture);
        } on FormatException catch (failure) {
          out.add(Diagnostic(
            code: ServiceStateDomain.diagnosticCode,
            severity: DiagnosticSeverity.error,
            path: 'architecture.dataDomains.${domain.id}',
            relatedIds: [domain.id],
            explanation: failure.message,
            blocking: true,
          ));
        }
        // 服务权威状态使用明确的服务归属；严格契约已经拒绝区域/复制字段。
        continue;
      }
      final scope = domain.attributes['regionScope']?.toString() ?? 'global';
      // 单进程私有状态不需要虚构区服。显式声明并核对负责服务，不能把
      // 多区域元数据塞进此作用域来绕过原有区域/写区域检查。
      if (scope == 'process') {
        final owner = domain.attributes['ownerRef'];
        final role = architecture.roles.where((r) => r.id == owner);
        if (role.length != 1 ||
            !{'local', 'server'}
                .contains(role.single.attributes['runtimeLocation']) ||
            domain.attributes.containsKey('regions') ||
            domain.attributes.containsKey('writeRegion') ||
            domain.attributes.containsKey('replication')) {
          out.add(Diagnostic(
            code: 'REGION-04',
            severity: DiagnosticSeverity.error,
            path: 'architecture.dataDomains.${domain.id}',
            relatedIds: [domain.id],
            explanation: '进程私有数据需要明确的负责服务，不能同时声明区域覆盖、写区域或复制。',
            blocking: true,
          ));
        }
        continue;
      }
      final rawRegions = domain.attributes['regions'];
      final regions = rawRegions is List
          ? rawRegions.map((value) => value.toString()).toList(growable: false)
          : const <String>[];
      final writeRegion = domain.attributes['writeRegion']?.toString();
      final writeRegionExists =
          writeRegion != null && realmIds.contains(writeRegion);
      final problems = <String>[
        if (scope != 'global' && scope != 'regional') 'regionScope=$scope',
        if (regions.isEmpty) 'regions 为空',
        for (final region in regions)
          if (!realmIds.contains(region)) '未知区域：$region',
        if (scope == 'global' && !writeRegionExists) 'writeRegion=$writeRegion',
        // 写区域必须真的被这条数据覆盖：否则“主区写入”指向一个对象自己都
        // 没声明存在的区域，跨区读取只能靠假设。
        if (scope == 'global' &&
            writeRegionExists &&
            regions.isNotEmpty &&
            !regions.contains(writeRegion))
          '写区域 $writeRegion 不在覆盖区域 ${regions.join('、')} 内',
      ];
      if (problems.isNotEmpty) {
        out.add(
          Diagnostic(
            code: 'REGION-01',
            severity: DiagnosticSeverity.error,
            path: 'architecture.dataDomains.${domain.id}',
            relatedIds: [domain.id, ...regions],
            explanation: '数据域的区域作用域不完整或引用了不存在的区域：'
                '${problems.join('，')}。',
            suggestions: const [
              '把 regionScope 写成 regional 或 global，并列出真实区域。',
              '全局数据必须声明唯一写区域；区域数据必须列出覆盖区域。',
            ],
            blocking: true,
          ),
        );
        continue;
      }
      if (!multiRegion) continue;
      if (scope == 'regional' &&
          realmIds.difference(regions.toSet()).isNotEmpty) {
        final uncovered = realmIds.difference(regions.toSet()).toList()..sort();
        out.add(
          Diagnostic(
            code: 'REGION-02',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.dataDomains.${domain.id}.regions',
            relatedIds: [domain.id, ...uncovered],
            explanation: '区域数据域没有覆盖全部区域：${uncovered.join('，')}；'
                '这些区域的玩家该数据没有写 owner。',
            suggestions: const [
              '补齐区域覆盖，或把该数据域改为 global 并声明复制策略。',
            ],
            blocking: false,
          ),
        );
      }
      if (scope == 'global' && domain.attributes['replication'] == null) {
        out.add(
          Diagnostic(
            code: 'REGION-03',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.dataDomains.${domain.id}',
            relatedIds: [domain.id],
            explanation: '多区域部署下的全局数据域没有声明复制/读取策略：'
                '跨区读取只能靠部署假设。',
            suggestions: const ['声明主区写入与只读副本策略，或把数据域改为 regional。'],
            blocking: false,
          ),
        );
      }
    }
    _validateGlobalWritePlacements(architecture, out);
  }

  /// 校验跨服务器数据访问边界是否被显式建模。
  ///
  /// 数据域当前只有存储策略和部署引用，没有数据服务端点、凭据引用、传输
  /// 安全与故障域。多服务器蓝图若直接声称“服务器边界闭合”，会把数据访问
  /// 藏进角色属性；这里保留一个可见缺口，等待独立 dataService 建模。
  void _validateDataAccessBoundary(
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    if (architecture.deployments.length <= 1) return;
    final persistent = [
      for (final domain in architecture.dataDomains)
        if (domain.attributes['store'] != null &&
            domain.attributes['store'].toString() != '内存' &&
            (domain.attributes['componentRef'] == null ||
                domain.attributes['componentRef'].toString().isEmpty))
          domain,
    ];
    if (persistent.isEmpty) return;
    out.add(
      Diagnostic(
        code: 'DATA-01',
        severity: DiagnosticSeverity.gap,
        path: 'architecture.dataDomains',
        relatedIds: [for (final domain in persistent) domain.id],
        explanation: '${persistent.length} 个数据域声明了持久化存储，但蓝图没有'
            '数据服务端点、凭据引用、传输安全与故障域；跨服务器数据访问边界'
            '仍未建模。',
        suggestions: const [
          '为数据访问建立独立 dataService 部署与链路，或明确声明本轮不覆盖。',
          '不要把存储名称当作服务器边界已经闭合。',
        ],
        blocking: false,
      ),
    );
  }

  /// 校验通用组件、数据绑定、消息代理和外部集成的边界。
  ///
  /// 组件是设计对象，不要求真实 provider；但自托管组件必须有归属服务器和
  /// 健康检查，持久数据必须指向一个组件，可靠事件必须指向消息代理，外部
  /// 集成必须声明组件边界。缺失统一报 gap，避免把旧蓝图直接阻断。
  void _validateComponents(
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    final components = {
      for (final component in architecture.components)
        if (component.kind == 'component') component.id: component,
    };
    final stateComponents = <String>{};
    for (final object in architecture.dataDomains) {
      try {
        final state = ServiceStateDomain.read(object);
        if (state == null) continue;
        state.requireBinding(architecture);
        stateComponents.add(state.component);
      } on FormatException {
        // 此处只识别可推导的健康契约；原错误由数据域校验报告，不能抑制缺口。
      }
    }
    for (final component in components.values) {
      final runtime = component.attributes['runtime']?.toString();
      final deploymentRef = component.attributes['deploymentRef']?.toString();
      final health = stateComponents.contains(component.id)
          ? ServiceStateDomain.healthDescription
          : component.attributes['health']?.toString();
      if (health == null || health.isEmpty || runtime == null) {
        out.add(
          Diagnostic(
            code: 'COMPONENT-04',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.components.${component.id}',
            relatedIds: [component.id],
            explanation: '组件没有声明运行方式和健康检查；无法判断它是自托管、'
                '托管还是外部 provider，也无法纳入就绪检查。',
            suggestions: const ['补 runtime 与 health；外部组件也需声明 provider 健康语义。'],
            blocking: false,
          ),
        );
      }
      if (runtime == 'selfHosted' &&
          (deploymentRef == null || deploymentRef.isEmpty)) {
        out.add(
          Diagnostic(
            code: 'COMPONENT-05',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.components.${component.id}.deploymentRef',
            relatedIds: [component.id],
            explanation: '自托管组件没有归属服务器；无法确定端口、资源、故障域和启动顺序。',
            suggestions: const ['绑定一个真实 deployment，或改为 managed/external 组件。'],
            blocking: false,
          ),
        );
      }
      if (runtime != null &&
          runtime != 'selfHosted' &&
          deploymentRef != null &&
          deploymentRef.isNotEmpty) {
        out.add(
          Diagnostic(
            code: 'COMPONENT-05',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.components.${component.id}.deploymentRef',
            relatedIds: [component.id, deploymentRef],
            explanation: '外部/托管组件不应伪造项目内部部署；请用 provider 引用表达归属。',
            suggestions: const ['移除 deploymentRef，改用 runtime/provider 元数据。'],
            blocking: false,
          ),
        );
      }
      final dependencies =
          (component.attributes['dependencies'] as List<dynamic>? ?? const [])
              .map((value) => value.toString())
              .toList(growable: false);
      for (final dependency in dependencies) {
        if (components.containsKey(dependency)) continue;
        out.add(
          Diagnostic(
            code: 'COMPONENT-06',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.components.${component.id}.dependencies',
            relatedIds: [component.id, dependency],
            explanation: '组件依赖 $dependency，但蓝图没有该组件；依赖关系保留为缺口。',
            suggestions: const ['补充依赖组件，或修正依赖声明。'],
            blocking: false,
          ),
        );
      }
    }

    for (final domain in architecture.dataDomains) {
      final store = domain.attributes['store']?.toString();
      if (store == null || store == '内存') continue;
      final componentRef = domain.attributes['componentRef']?.toString();
      if (componentRef == null ||
          componentRef.isEmpty ||
          !components.containsKey(componentRef)) {
        out.add(
          Diagnostic(
            code: 'COMPONENT-01',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.dataDomains.${domain.id}.componentRef',
            relatedIds: [domain.id, if (componentRef != null) componentRef],
            explanation: '持久化数据域没有绑定可解析的存储组件；存储名称不能代替'
                '部署、端口、凭据和故障域。',
            suggestions: const ['绑定 component.postgres/redis/mongodb 等组件。'],
            blocking: false,
          ),
        );
      }
    }

    for (final message in architecture.messageContracts) {
      if (message.kind != 'messageContract') continue;
      final semantic = message.attributes['semantic']?.toString();
      final dlq = message.attributes['dlq'] == true;
      if (semantic != 'event' || !dlq) continue;
      final brokerRef = message.attributes['brokerComponentRef']?.toString();
      if (brokerRef == null ||
          brokerRef.isEmpty ||
          !components.containsKey(brokerRef)) {
        out.add(
          Diagnostic(
            code: 'COMPONENT-02',
            severity: DiagnosticSeverity.gap,
            path:
                'architecture.messageContracts.${message.id}.brokerComponentRef',
            relatedIds: [message.id, if (brokerRef != null) brokerRef],
            explanation: '可靠事件声明了死信，但没有绑定可解析的消息代理组件；'
                '死信、重放和消费组没有承载边界。',
            suggestions: const [
              '绑定 component.kafka 等消息组件，或声明 direct delivery。'
            ],
            blocking: false,
          ),
        );
      }
    }

    for (final integration in architecture.integrations) {
      final required = integration.attributes['requiresComponent'] == true ||
          integration.id == 'integration.payment';
      if (!required) continue;
      final componentRef = integration.attributes['componentRef']?.toString();
      if (componentRef == null ||
          componentRef.isEmpty ||
          !components.containsKey(componentRef)) {
        out.add(
          Diagnostic(
            code: 'COMPONENT-03',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.integrations.${integration.id}.componentRef',
            relatedIds: [
              integration.id,
              if (componentRef != null) componentRef
            ],
            explanation: '外部集成没有绑定支付/身份/推送等组件；出口、密钥、'
                '回调验签和故障域没有承载对象。',
            suggestions: const ['绑定外部组件，或声明 managed external 与 provider。'],
            blocking: false,
          ),
        );
      }
    }
  }

  /// 校验全局数据域的活跃写放置是否落在唯一写区域。
  ///
  /// 放置是角色级的，一个角色可能同时拥有区域数据和全局数据；这种混合
  /// 所有权无法用一个 `active` 标志表达，必须显式报告，不能默认“每个区域
  /// 的放置都是写 owner”。只有声明了 `writeOwner` 的数据域参与检查；
  /// 读模型和派生数据不在此列。
  void _validateGlobalWritePlacements(
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    final placementsByRole = <String, List<BlueprintObject>>{};
    for (final placement in architecture.placements) {
      if (placement.kind != 'rolePlacement') continue;
      final roleRef = placement.attributes['roleRef']?.toString();
      if (roleRef == null || roleRef.isEmpty) continue;
      placementsByRole.putIfAbsent(roleRef, () => <BlueprintObject>[]).add(
            placement,
          );
    }
    const writerModes = {'active', 'shard', 'lease'};
    for (final domain in architecture.dataDomains) {
      final writeOwner = domain.attributes['writeOwner']?.toString();
      if (writeOwner == null || writeOwner.isEmpty) continue;
      if (domain.attributes['regionScope']?.toString() != 'global') continue;
      final writeRegion = domain.attributes['writeRegion']?.toString();
      if (writeRegion == null || writeRegion == 'per-region') continue;
      final placements =
          placementsByRole[writeOwner] ?? const <BlueprintObject>[];
      final hasExplicitWriteScope = placements.any(
        (placement) => placementWriteDataRefs(placement) != null,
      );
      final activeWriters = [
        for (final placement in placements)
          if (placement.attributes['active'] != false &&
              writerModes.contains(
                placement.attributes['stateOwnerMode']?.toString(),
              ) &&
              (!hasExplicitWriteScope ||
                  (placementWriteDataRefs(placement)?.contains(domain.id) ??
                      false)))
            placement,
      ];
      final inWriteRegion = [
        for (final placement in activeWriters)
          if (placement.attributes['scopeRef']?.toString() == writeRegion)
            placement,
      ];
      final outside = [
        for (final placement in activeWriters)
          if (placement.attributes['scopeRef']?.toString() != writeRegion)
            placement,
      ];
      if (inWriteRegion.length > 1) {
        out.add(
          Diagnostic(
            code: 'OWNER-06',
            severity: DiagnosticSeverity.error,
            path: 'architecture.dataDomains.${domain.id}',
            relatedIds: [
              domain.id,
              writeOwner,
              ...inWriteRegion.map((placement) => placement.id),
            ],
            explanation: '全局数据域 ${domain.id} 在写区域 $writeRegion 内有 '
                '${inWriteRegion.length} 个活跃写放置；同一时刻只能有一个写 owner。',
            suggestions: const [
              '只保留一个活跃放置，其余改为 passive/读副本。',
              '或按数据域拆分角色，避免一个放置同时代表多个写作用域。',
            ],
            blocking: true,
          ),
        );
      } else if (activeWriters.isEmpty) {
        out.add(
          Diagnostic(
            code: 'OWNER-06',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.dataDomains.${domain.id}',
            relatedIds: [domain.id, writeOwner],
            explanation: '全局数据域 ${domain.id} 声明写 owner $writeOwner，'
                '但没有任何活跃写放置；写事实没有可定位的服务器/区域。',
            suggestions: const [
              '为 owner 角色生成活跃放置，并放在声明的写区域。',
            ],
            blocking: false,
          ),
        );
      } else if (outside.isNotEmpty) {
        out.add(
          Diagnostic(
            code: 'OWNER-06',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.dataDomains.${domain.id}',
            relatedIds: [
              domain.id,
              writeOwner,
              ...outside.map((placement) => placement.id),
            ],
            explanation: '全局数据域 ${domain.id} 的写区域是 $writeRegion，但 '
                '${outside.length} 个其他区域的放置仍标记为活跃写者；'
                '当前放置与全局单一区域写入的设置不一致。',
            suggestions: const [
              '把非写区域的放置改为 passive/读副本。',
              '或把该数据域改为 regional，并接受每区独立写入。',
            ],
            blocking: false,
          ),
        );
      }
    }
  }

  /// 校验配置值的作用域引用与覆盖歧义。
  ///
  /// `scopeRef` 为空表示该作用域全部对象共用的默认值；非空时必须指向蓝图里存在
  /// 且作用域种类一致的对象，否则覆盖会落到错误的区域或部署上。同一位置出现两个
  /// 不同值属于覆盖歧义，必须阻断，不能按定义顺序静默取一个。
  /// 项目是独立于架构对象的上下文；未指定引用和当前项目ID表示同一配置位置。
  void _validateConfigurationScopes(
    BlueprintDocument blueprint,
    List<Diagnostic> out,
  ) {
    final objects = <String, BlueprintObject>{
      for (final object in blueprint.architecture.allObjects) object.id: object,
    };
    final countByScope = <ScopeKind, int>{};
    for (final object in objects.values) {
      countByScope.update(
        object.scope,
        (value) => value + 1,
        ifAbsent: () => 1,
      );
    }
    final seen = <String, ConfigValue>{};
    for (final value in blueprint.configuration) {
      final scopeRef = value.scopeRef;
      final canonicalRef = value.scope == ScopeKind.project &&
              (scopeRef == null || scopeRef == blueprint.project.id)
          ? blueprint.project.id
          : scopeRef;
      final key = '${value.scope.name}:${canonicalRef ?? ''}:${value.path}';
      final previous = seen[key];
      if (previous == null) {
        seen[key] = value;
      } else if (!_sameConfigValue(previous, value)) {
        out.add(
          Diagnostic(
            code: 'CONFIG-02',
            severity: DiagnosticSeverity.error,
            path: 'configuration.${value.path}',
            relatedIds: [
              value.path,
              if (scopeRef != null && scopeRef.isNotEmpty) scopeRef,
            ],
            explanation: '同一覆盖位置存在两个不同值：'
                '${value.scope.name} ${scopeRef ?? '全部对象'} 的 ${value.path}。'
                '工具不会按定义顺序挑选，运行时行为无法确定。',
            suggestions: const [
              '保留一个值，或把其中一个值改为不同作用域对象的显式覆盖。',
            ],
            blocking: true,
          ),
        );
      }
      if (value.scope == ScopeKind.project) {
        _validateProjectConfigurationReference(blueprint, value, out);
        continue;
      }
      if (scopeRef == null || scopeRef.isEmpty) {
        final count = countByScope[value.scope] ?? 0;
        if (_scopeNeedsReference(value.scope) && count > 1) {
          out.add(
            Diagnostic(
              code: 'CONFIG-04',
              severity: DiagnosticSeverity.gap,
              path: 'configuration.${value.path}',
              relatedIds: [value.path],
              explanation: '${value.scope.name} 作用域有 $count 个对象，'
                  '该配置没有写明覆盖对象，无法判断它作用于哪一个。',
              suggestions: const [
                '补上用 scopeRef 指向的具体对象，或把它保留为全部对象共用的默认值并接受这一语义。',
              ],
              blocking: false,
            ),
          );
        }
        continue;
      }
      final target = objects[scopeRef];
      if (target == null) {
        out.add(
          Diagnostic(
            code: 'CONFIG-01',
            severity: DiagnosticSeverity.error,
            path: 'configuration.${value.path}',
            relatedIds: [value.path, scopeRef],
            explanation: '配置值的作用域对象不存在：$scopeRef。',
            suggestions: const ['创建被覆盖的区域/部署，或去掉 scopeRef 使用全局值。'],
            blocking: true,
          ),
        );
        continue;
      }
      if (target.scope != value.scope) {
        out.add(
          Diagnostic(
            code: 'CONFIG-03',
            severity: DiagnosticSeverity.error,
            path: 'configuration.${value.path}',
            relatedIds: [value.path, scopeRef],
            explanation: '配置声明的作用域 ${value.scope.name} 与覆盖对象 '
                '$scopeRef（${target.scope.name}）不一致，覆盖不会命中预期对象。',
            suggestions: const [
              '把 scope 改为覆盖对象的实际作用域，或把 scopeRef 指向同作用域的对象。',
            ],
            blocking: true,
          ),
        );
      }
    }
  }

  /// 项目引用只与当前项目匹配，不允许恰好存在的架构对象充当项目。
  void _validateProjectConfigurationReference(
      BlueprintDocument blueprint, ConfigValue value, List<Diagnostic> out) {
    final reference = value.scopeRef;
    if (reference == null || reference == blueprint.project.id) return;
    out.add(Diagnostic(
      code: 'CONFIG-01',
      severity: DiagnosticSeverity.error,
      path: 'configuration.${value.path}',
      relatedIds: [value.path, reference],
      explanation: '项目配置引用不属于当前项目。',
      suggestions: const ['选择当前项目作为配置位置，或移除指定引用以使用项目默认。'],
      blocking: true,
    ));
  }

  /// 对象级作用域是否要求写明覆盖对象。
  ///
  /// 工程与环境是单例上下文，天生只有一份；其余作用域都可能有多份实例，
  /// 不写 `scopeRef` 就只能解释为“全部对象共用的默认值”。
  bool _scopeNeedsReference(ScopeKind scope) =>
      scope != ScopeKind.project && scope != ScopeKind.environment;

  bool _sameConfigValue(ConfigValue a, ConfigValue b) =>
      a.type == b.type && a.unit == b.unit && a.value == b.value;

  void _validateRequirements(RequirementGraph graph, List<Diagnostic> out) {
    final nodes = {for (final node in graph.nodes) node.id: node};
    for (final node in graph.nodes) {
      if (node.ownerRef == null || node.ownerRef!.isEmpty)
        out.add(
          Diagnostic(
            code: 'RULE-03',
            severity: DiagnosticSeverity.question,
            path: 'requirements.nodes.${node.id}.ownerRef',
            relatedIds: [node.id],
            explanation: '需求尚未指定状态 owner。',
            suggestions: const ['指定逻辑职责、房间、玩家或显式并发模型。'],
            blocking: true,
          ),
        );
    }
    final indegree = {for (final id in nodes.keys) id: 0};
    final next = {for (final id in nodes.keys) id: <String>[]};
    for (final edge in graph.edges.where(
      (edge) => edge.relation == 'sequence' || edge.relation == 'requires',
    )) {
      if (!nodes.containsKey(edge.from) || !nodes.containsKey(edge.to))
        continue;
      next[edge.from]!.add(edge.to);
      indegree[edge.to] = indegree[edge.to]! + 1;
    }
    final queue = nodes.keys.where((id) => indegree[id] == 0).toList()..sort();
    var visited = 0;
    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      visited++;
      for (final target in next[current]!..sort()) {
        indegree[target] = indegree[target]! - 1;
        if (indegree[target] == 0) queue.add(target);
      }
    }
    if (visited != nodes.length)
      out.add(
        const Diagnostic(
          code: 'RULE-16',
          severity: DiagnosticSeverity.error,
          path: 'requirements.edges',
          explanation: '需求流程存在 sequence/requires 循环。',
          suggestions: ['拆分循环为状态事件或补充明确的终止条件。'],
          blocking: true,
        ),
      );
  }

  void _validateContracts(BlueprintDocument blueprint, List<Diagnostic> out) {
    final bindingContracts =
        blueprint.bindings.map((binding) => binding.contractRef).toSet();
    for (final contract in blueprint.contracts) {
      if (!bindingContracts.contains(contract.id))
        out.add(
          Diagnostic(
            code: 'RULE-04',
            severity: DiagnosticSeverity.gap,
            path: 'contracts.${contract.id}',
            relatedIds: [contract.id, contract.requirementRef],
            explanation: '业务契约尚未绑定实现，需求会保留在计划中，但目前无法运行。',
            suggestions: const ['登记 provider/module/artifact，或保留补全任务。'],
            blocking: false,
          ),
        );
    }
  }

  void _validateSources(BlueprintDocument blueprint, List<Diagnostic> out) {
    final repositoryIds = blueprint.repositories.map((item) => item.id).toSet();
    for (final repository in blueprint.repositories) {
      if (!repository.url.startsWith('https://')) {
        out.add(
          Diagnostic(
            code: 'RULE-13',
            severity: DiagnosticSeverity.error,
            path: 'repositories.${repository.id}.url',
            relatedIds: [repository.id],
            explanation: '依赖仓库必须使用可审阅的 HTTPS 地址。',
            suggestions: const ['使用 HTTPS 仓库地址并记录许可与凭据引用。'],
            blocking: true,
          ),
        );
      }
    }
    for (final source in blueprint.artifacts) {
      if (source.digest.isEmpty)
        out.add(
          Diagnostic(
            code: 'RULE-13',
            severity: DiagnosticSeverity.warning,
            path: 'artifacts.${source.id}.digest',
            relatedIds: [source.id],
            explanation: '来源缺少内容摘要，无法核对再次获取的内容是否一致。',
            suggestions: const ['记录 SHA-256 或等价不可变摘要。'],
            blocking: true,
          ),
        );
      if (source.kind == SourceKind.github &&
          (source.ref == null || source.ref!.isEmpty))
        out.add(
          Diagnostic(
            code: 'RULE-13',
            severity: DiagnosticSeverity.error,
            path: 'artifacts.${source.id}.ref',
            relatedIds: [source.id],
            explanation: 'GitHub 来源必须锁定 ref/commit。',
            suggestions: const ['使用不可变 commit digest。'],
            blocking: true,
          ),
        );
      if (source.kind == SourceKind.maven &&
          (source.repositoryId == null || source.repositoryId!.isEmpty))
        out.add(
          Diagnostic(
            code: 'RULE-13',
            severity: DiagnosticSeverity.error,
            path: 'artifacts.${source.id}.repositoryId',
            relatedIds: [source.id],
            explanation: 'Maven 来源必须声明仓库。',
            suggestions: const ['绑定已审阅的 Maven repository。'],
            blocking: true,
          ),
        );
      if (source.kind == SourceKind.maven &&
          source.repositoryId != null &&
          !repositoryIds.contains(source.repositoryId))
        out.add(
          Diagnostic(
            code: 'RULE-13',
            severity: DiagnosticSeverity.error,
            path: 'artifacts.${source.id}.repositoryId',
            relatedIds: [source.id, source.repositoryId!],
            explanation: 'Maven artifact 引用了未声明的 repository。',
            suggestions: const ['先声明仓库再绑定 artifact。'],
            blocking: true,
          ),
        );
      if (source.kind == SourceKind.local &&
          (source.relativeRoot == null || source.relativeRoot!.isEmpty))
        out.add(
          Diagnostic(
            code: 'RULE-13',
            severity: DiagnosticSeverity.error,
            path: 'artifacts.${source.id}.relativeRoot',
            relatedIds: [source.id],
            explanation: 'local 来源必须使用可迁移相对根。',
            suggestions: const ['不要保存本机绝对路径。'],
            blocking: true,
          ),
        );
      if (source.kind == SourceKind.local &&
          source.relativeRoot != null &&
          RegExp(r'^(?:[A-Za-z]:[\\/]|[\\/])').hasMatch(source.relativeRoot!))
        out.add(
          Diagnostic(
            code: 'RULE-13',
            severity: DiagnosticSeverity.error,
            path: 'artifacts.${source.id}.relativeRoot',
            relatedIds: [source.id],
            explanation: 'local 来源不能保存本机绝对路径。',
            suggestions: const ['使用相对于来源清单的可迁移根目录。'],
            blocking: true,
          ),
        );
    }
  }
}
