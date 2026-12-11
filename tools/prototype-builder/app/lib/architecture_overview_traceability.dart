part of 'architecture_overview.dart';

/// 架构总览的可追溯性区段：设计覆盖、运行时缺口、需求验收与商业基线。
///
/// 只读取蓝图与组合计划，不推断运行时实现；四块内容共享同一份
/// 对象解析与文本读取，避免各自解释蓝图。
class _TraceabilitySection extends StatelessWidget {
  final ArchitectureOverviewDialog view;

  const _TraceabilitySection({required this.view});

  BlueprintDocument get blueprint => view.blueprint;
  CompositionPlan get plan => view.plan;
  ValueChanged<String> get onOpenStep => view.onOpenStep;

  String? _text(BlueprintObject object, String key) => view._text(object, key);
  List<String> _stringList(Object? value) => view._stringList(value);
  BlueprintObject? _object(String id) => view._object(id);
  String _objectName(String? id) => view._objectName(id);
  String _capabilityLabel(String value) => view._capabilityLabel(value);
  bool get _isPrototype => view._isPrototype;
  bool _hasSelection(String optionId) => view._hasSelection(optionId);
  bool _hasRole(String id) => view._hasRole(id);
  bool _hasEndpoint(String id) => view._hasEndpoint(id);
  int _dataDomainOwnerCount() => view._dataDomainOwnerCount();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _designCoverage(context),
      const SizedBox(height: 24),
      _runtimeGaps(context),
      const SizedBox(height: 24),
      _requirements(context),
      const SizedBox(height: 24),
      _baseline(context),
    ],
  );

  /// 设计级覆盖：只报告蓝图里是否存在可解析的对象和关系。
  ///
  /// 这里不再用 `serverPosition` 推断职责覆盖：中心节点是否有职责，取决于
  /// 它是否真的绑定了角色；空白中心必须显式报告为“等待选择业务职责”。
  Widget _designCoverage(BuildContext context) {
    final roles = blueprint.architecture.roles;
    final deployments = blueprint.architecture.deployments;
    final placements = blueprint.architecture.placements;
    final messages = blueprint.architecture.messageContracts;
    final components = blueprint.architecture.components;
    final componentsWithHealth = components
        .where((component) => (_text(component, 'health') ?? '').isNotEmpty)
        .length;
    final rolesWithCapabilities = roles
        .where(
          (role) => _stringList(role.attributes['capabilities']).isNotEmpty,
        )
        .length;
    final rolesWithActivePlacement = roles
        .where(
          (role) => placements.any(
            (placement) =>
                _text(placement, 'roleRef') == role.id &&
                placement.attributes['active'] != false,
          ),
        )
        .length;
    final rolesWithExecDomain = roles
        .where(
          (role) =>
              _stringList(role.attributes['executionDomainRefs']).isNotEmpty ||
              _text(role, 'executionModel') != null,
        )
        .length;
    final messagesWithRetry = messages
        .where((message) => _text(message, 'retryOwner') != null)
        .length;
    final acceptanceCovered = blueprint.requirements.nodes
        .where((node) => _acceptanceKinds(node.id).length >= 5)
        .length;
    final emptyDeployments = deployments
        .where((deployment) => deployment.attributes['emptyDeployment'] == true)
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeading(
          title: '设计对象覆盖',
          subtitle:
              '覆盖只看蓝图是否声明了角色职责、放置、执行域、数据 owner、组件、'
              '消息契约和验收；不推断“中心一定承担协调”，也不代表这些对象已经实现。',
        ),
        const SizedBox(height: 10),
        _CoverageRow(
          label: '角色与职责',
          value: '$rolesWithCapabilities/${roles.length}',
          detail: '个职责声明业务范围（业务范围不是部署位置）',
          state: roles.isEmpty
              ? '无职责'
              : (rolesWithCapabilities == roles.length ? '已声明' : '部分声明'),
          covered: roles.isNotEmpty && rolesWithCapabilities == roles.length,
        ),
        _CoverageRow(
          label: '角色放置',
          value: '${placements.length}',
          detail: '个放置 · $rolesWithActivePlacement/${roles.length} 个角色有活跃放置',
          state: placements.isEmpty
              ? '未声明'
              : (rolesWithActivePlacement == roles.length ? '已声明' : '部分声明'),
          covered: roles.isNotEmpty && rolesWithActivePlacement == roles.length,
        ),
        _CoverageRow(
          label: '执行域',
          value: '${blueprint.architecture.executionDomains.length}',
          detail: '个执行域 · $rolesWithExecDomain/${roles.length} 个角色声明执行模型或执行域',
          state: blueprint.architecture.executionDomains.isEmpty
              ? '未声明'
              : (rolesWithExecDomain == roles.length ? '已声明' : '部分声明'),
          covered:
              blueprint.architecture.executionDomains.isNotEmpty &&
              rolesWithExecDomain == roles.length,
        ),
        _CoverageRow(
          label: '数据 owner',
          value:
              '${_dataDomainOwnerCount()}/${blueprint.architecture.dataDomains.length}',
          detail: '个数据域有可解析 ownerRef',
          state: blueprint.architecture.dataDomains.isEmpty
              ? '无数据域'
              : (_dataDomainOwnerCount() ==
                        blueprint.architecture.dataDomains.length
                    ? '已声明'
                    : '部分声明'),
          covered:
              blueprint.architecture.dataDomains.isEmpty ||
              _dataDomainOwnerCount() ==
                  blueprint.architecture.dataDomains.length,
        ),
        _CoverageRow(
          label: '通用组件',
          value: '${components.length}',
          detail: '个组件 · $componentsWithHealth 个声明健康检查',
          state: components.isEmpty
              ? '未声明'
              : (componentsWithHealth == components.length ? '已声明' : '部分声明'),
          covered:
              components.isEmpty || componentsWithHealth == components.length,
        ),
        _CoverageRow(
          label: '消息契约',
          value: '${messages.length}',
          detail: '条 · $messagesWithRetry 条声明唯一重试 owner',
          state: messages.isEmpty
              ? '未声明'
              : (messagesWithRetry == messages.length ? '已声明' : '部分声明'),
          covered: messages.isNotEmpty && messagesWithRetry == messages.length,
        ),
        _CoverageRow(
          label: '需求验收',
          value: '${blueprint.requirements.nodes.length}',
          detail: '条需求 · $acceptanceCovered 条覆盖五类验收',
          state: blueprint.requirements.nodes.isEmpty
              ? '无需求'
              : (acceptanceCovered == blueprint.requirements.nodes.length
                    ? '已覆盖'
                    : '部分覆盖'),
          covered:
              blueprint.requirements.nodes.isNotEmpty &&
              acceptanceCovered == blueprint.requirements.nodes.length,
        ),
        for (final deployment in emptyDeployments)
          _CoverageRow(
            label: '空白部署 · ${deployment.name}',
            value: '0',
            detail:
                '个角色；该部署不承担目录、匹配、协调或全局信息职责，'
                '等待选择业务职责后再派生角色。',
            state: '等待选择业务职责',
            covered: false,
          ),
      ],
    );
  }

  Widget _runtimeGaps(BuildContext context) {
    final gaps = _runtimeGapList();
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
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
              Icon(
                Icons.construction_outlined,
                size: 18,
                color: colors.primary,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: _SectionHeading(
                  title: '运行时缺口',
                  subtitle:
                      '来自目录中尚未实现的部分；设计对象成立不等于运行时可用，'
                      '也不能据此宣称生产就绪。',
                  compact: true,
                ),
              ),
              StatusPill(
                text: gaps.isEmpty ? '未声明' : '${gaps.length} 项',
                color: gaps.isEmpty
                    ? context.workbenchColors.secondary
                    : context.workbenchWarning,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (gaps.isEmpty)
            Text(
              '未声明运行时缺口',
              style: TextStyle(
                fontSize: 10.5,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            )
          else
            for (final gap in gaps)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 13,
                      color: context.workbenchWarning,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        gap,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: context.workbenchColors.onSurfaceVariant,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  /// 角色业务项对应的运行时缺口，按目录顺序去重。
  List<String> _runtimeGapList() {
    final gaps = <String>[];
    for (final role in blueprint.architecture.roles) {
      for (final id in _stringList(role.attributes['capabilities'])) {
        final gap = serviceCapabilityById(id)?.runtimeGap.trim();
        if (gap == null || gap.isEmpty || gaps.contains(gap)) continue;
        gaps.add(gap);
      }
    }
    return gaps;
  }

  Set<String> _acceptanceKinds(String requirementId) => blueprint
      .requirements
      .acceptanceCases
      .where((item) => item.requirementRef == requirementId)
      .map((item) => item.kind)
      .toSet();

  Widget _requirements(BuildContext context) {
    final nodes = blueprint.requirements.nodes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeading(
          title: '需求与状态所有权',
          subtitle: '每条需求都应该落到唯一职责；验收数量只说明覆盖，不说明已经通过。',
        ),
        const SizedBox(height: 10),
        if (nodes.isEmpty)
          EmptyState(
            icon: Icons.alt_route_outlined,
            title: '还没有需求',
            body: '去“项目与需求”写第一条，或使用快速开局生成示例。',
          )
        else
          for (final node in nodes)
            _RequirementRow(
              requirement: node,
              ownerName: _objectName(node.ownerRef),
              acceptanceCount: blueprint.requirements.acceptanceCases
                  .where((item) => item.requirementRef == node.id)
                  .length,
              capability: node.attributes['verticalCapabilityRef'] is String
                  ? _capabilityLabel(
                      node.attributes['verticalCapabilityRef'] as String,
                    )
                  : '自定义业务项',
            ),
      ],
    );
  }

  Widget _baseline(BuildContext context) {
    final items = _baselineItems();
    final covered = items.where((item) => item.covered).length;
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 12),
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
              Icon(Icons.fact_check_outlined, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: _SectionHeading(
                  title: '商业基线检查',
                  subtitle: '设计级检查：只看蓝图是否覆盖这些要素，不代表实现、容量或验收通过。',
                  compact: true,
                ),
              ),
              StatusPill(
                text: '$covered/${items.length} 覆盖',
                color: covered == items.length
                    ? context.workbenchColors.primary
                    : context.workbenchWarning,
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final item in items)
            _BaselineRow(item: item, onOpenStep: () => onOpenStep(item.stepId)),
        ],
      ),
    );
  }

  List<_BaselineItem> _baselineItems() {
    final ownershipCovered =
        blueprint.requirements.nodes.isNotEmpty &&
        blueprint.requirements.nodes.every(
          (node) => node.ownerRef != null && _object(node.ownerRef!) != null,
        );
    final acceptanceCovered = blueprint.requirements.nodes.every((node) {
      final kinds = blueprint.requirements.acceptanceCases
          .where((item) => item.requirementRef == node.id)
          .map((item) => item.kind)
          .toSet();
      return const {
        'positive',
        'invalid',
        'duplicate',
        'recovery',
        'unknownResult',
      }.difference(kinds).isEmpty;
    });
    final deploymentIds = {
      for (final deployment in blueprint.architecture.deployments)
        deployment.id,
    };
    final hasDeploymentDependency = plan.dependencies.edges.any(
      (edge) =>
          edge.kind == DependencyKind.startBefore &&
          deploymentIds.contains(edge.from) &&
          deploymentIds.contains(edge.to),
    );
    final hasDeploymentOrder =
        blueprint.architecture.deployments.isNotEmpty &&
        plan.lifecycle.startOrder.length ==
            blueprint.architecture.deployments.length &&
        (blueprint.architecture.deployments.length == 1 ||
            hasDeploymentDependency);
    final hasDurableStore = blueprint.selections.any(
      (selection) =>
          selection.optionId == 'DATA.STORE' &&
          selection.values.any((value) => value != '内存'),
    );
    final hasObservation = blueprint.selections.any(
      (selection) => selection.optionId.startsWith('OBS.'),
    );
    final hasSecurity = blueprint.selections.any(
      (selection) =>
          selection.optionId == 'NET.SECURITY' ||
          selection.optionId == 'AUTH.ADMISSION',
    );
    final hasOperations = blueprint.selections.any(
      (selection) =>
          selection.optionId.startsWith('HOT.') ||
          selection.optionId.startsWith('EXT.GM'),
    );
    final hasServerPositions =
        blueprint.architecture.deployments.isNotEmpty &&
        blueprint.architecture.deployments.every(
          (deployment) => deployment.attributes['serverPosition'] != null,
        );
    final internalLinks = blueprint.architecture.links
        .where((link) => link.attributes['protocolRef'] == 'protocol.internal')
        .toList(growable: false);
    final sameProcessLinks = blueprint.selections
        .where(
          (selection) =>
              selection.optionId == 'COMM.CALL' &&
              selection.values.contains('同进程调用'),
        )
        .map((selection) => selection.scopeRef)
        .toSet();
    final networkedInternalLinks = internalLinks
        .where((link) => !sameProcessLinks.contains(link.id))
        .toList(growable: false);
    final internalSecurityCovered =
        networkedInternalLinks.isEmpty ||
        networkedInternalLinks.every(
          (link) => blueprint.selections.any(
            (selection) =>
                selection.optionId == 'COMM.SECURITY' &&
                selection.scopeRef == link.id,
          ),
        );
    final accountOperations = blueprint.selections.where(
      (selection) => selection.optionId == 'ADMIN.ACCOUNT.CAPABILITY',
    );
    final gmBoundaryCovered =
        accountOperations.isEmpty ||
        (blueprint.architecture.roles.any((role) => role.id == 'role.admin') &&
            accountOperations.every(
              (selection) => selection.scopeRef == blueprint.project.id,
            ));
    final hasCapacity =
        blueprint.configuration.any(
          (value) => value.path == 'budgets.sizing.ccu',
        ) ||
        blueprint.architecture.deployments.any(
          (deployment) => deployment.attributes['capacityPerReplica'] != null,
        );
    final hasAvailability = blueprint.architecture.deployments.any((
      deployment,
    ) {
      final replicas = deployment.attributes['replicas'];
      final tier = deployment.attributes['availabilityTier'];
      return (replicas is num && replicas > 1) ||
          (tier is String && tier != 'single');
    });
    final hasRecoveryTarget = blueprint.configuration.any(
      (value) => value.path == 'recovery.rpoMinutes',
    );
    final prototype = _isPrototype;
    return [
      _BaselineItem(
        title: '身份与会话',
        detail: '登录、会话、撤销与重复登录策略',
        covered: _hasSelection('AUTH.SESSION') && _hasRole('role.auth'),
        optional: false,
        stepId: 'identity',
      ),
      _BaselineItem(
        title: '接入与准入',
        detail: '客户端端点、网关形态与接入凭据',
        covered:
            _hasEndpoint('endpoint.client') && _hasSelection('AUTH.GATEWAY'),
        optional: false,
        stepId: 'endpoints',
      ),
      _BaselineItem(
        title: '状态所有权',
        detail: '每条需求有可解析的 owner，职责声明状态归属',
        covered: ownershipCovered,
        optional: false,
        stepId: 'roles',
      ),
      _BaselineItem(
        title: prototype ? '数据边界' : '持久化事实来源',
        detail: prototype ? '原型允许内存状态，但必须明确不可恢复' : '关键数据域使用持久化存储',
        covered: prototype || hasDurableStore,
        optional: prototype,
        stepId: 'data',
      ),
      _BaselineItem(
        title: '恢复与备份',
        detail: '备份、快照、重放或明确的不可恢复声明',
        covered: prototype || _hasSelection('DATA.RECOVERY'),
        optional: prototype,
        stepId: 'data',
      ),
      _BaselineItem(
        title: '观测与告警',
        detail: '指标、追踪、健康检查和告警信号',
        covered: hasObservation,
        optional: prototype,
        stepId: 'observability',
      ),
      _BaselineItem(
        title: '安全与限流',
        detail: 'TLS/握手、准入、限流或审计',
        covered: hasSecurity,
        optional: prototype,
        stepId: 'endpoints',
      ),
      _BaselineItem(
        title: '服务器定位',
        detail: '每个部署节点声明接入、登录、中心、业务或管理定位',
        covered: hasServerPositions,
        optional: prototype,
        stepId: 'roles',
      ),
      _BaselineItem(
        title: '服务间验证',
        detail: '每条内部服务器链路声明 mTLS、服务 Token 或网络隔离',
        covered: internalSecurityCovered,
        optional: prototype,
        stepId: 'communication',
      ),
      _BaselineItem(
        title: 'GM 与账号运营边界',
        detail: '账号运营由管理角色承接，不复用玩家登录角色',
        covered: gmBoundaryCovered,
        optional: true,
        stepId: 'thirdParty',
      ),
      _BaselineItem(
        title: '部署与生命周期',
        detail: '部署单元有显式或派生的启停依赖，资源预算不超过环境上限',
        covered: hasDeploymentOrder,
        optional: prototype,
        stepId: 'deployment',
      ),
      _BaselineItem(
        title: '容量与扩缩容',
        detail: '目标 CCU、副本依据、单实例容量与环境预算',
        covered: prototype || hasCapacity,
        optional: prototype,
        stepId: 'deployment',
      ),
      _BaselineItem(
        title: '可用性目标',
        detail: '副本下限、跨可用区故障域与设计级可用性档位',
        covered: prototype || hasAvailability,
        optional: prototype,
        stepId: 'deployment',
      ),
      _BaselineItem(
        title: '恢复目标',
        detail: 'RPO/RTO 与备份、重放或补偿手段',
        covered: prototype || hasRecoveryTarget,
        optional: prototype,
        stepId: 'data',
      ),
      _BaselineItem(
        title: '验收覆盖',
        detail: '每条需求覆盖正常、非法、重复、恢复和结果未知',
        covered: acceptanceCovered && blueprint.requirements.nodes.isNotEmpty,
        optional: false,
        stepId: 'requirements',
      ),
      _BaselineItem(
        title: '测试与协议客户端',
        detail: '测试层级与最小协议驱动计划',
        covered: blueprint.selections.any(
          (selection) => selection.optionId.startsWith('TEST.'),
        ),
        optional: false,
        stepId: 'testing',
      ),
      _BaselineItem(
        title: '运营与热更',
        detail: '管理入口、审计或热更策略',
        covered: hasOperations,
        optional: prototype,
        stepId: 'thirdParty',
      ),
    ];
  }
}

class _CoverageRow extends StatelessWidget {
  final String label;
  final String value;
  final String detail;
  final String state;
  final bool covered;

  const _CoverageRow({
    required this.label,
    required this.value,
    required this.detail,
    required this.state,
    required this.covered,
  });

  @override
  Widget build(BuildContext context) {
    final color = covered
        ? context.workbenchColors.primary
        : context.workbenchWarning;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: context.workbenchColors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            covered ? Icons.check_circle_outline : Icons.error_outline,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 7),
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Consolas',
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              detail,
              style: TextStyle(
                fontSize: 10,
                color: context.workbenchColors.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(width: 6),
          StatusPill(text: state, color: color),
        ],
      ),
    );
  }
}

class _RequirementRow extends StatelessWidget {
  final RequirementNode requirement;
  final String ownerName;
  final int acceptanceCount;
  final String capability;

  const _RequirementRow({
    required this.requirement,
    required this.ownerName,
    required this.acceptanceCount,
    required this.capability,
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
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.alt_route, size: 15, color: context.workbenchColors.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                requirement.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, height: 1.4),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 3,
                children: [
                  Text(
                    'owner：$ownerName',
                    style: TextStyle(
                      fontSize: 10,
                      color: ownerName == '未声明'
                          ? context.workbenchWarning
                          : context.workbenchColors.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    '验收 $acceptanceCount/5',
                    style: TextStyle(
                      fontSize: 10,
                      color: acceptanceCount >= 5
                          ? context.workbenchColors.onSurfaceVariant
                          : context.workbenchWarning,
                    ),
                  ),
                  Text(
                    capability,
                    style: TextStyle(
                      fontSize: 10,
                      color: context.workbenchColors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        StatusPill(
          text: decisionLabel(requirement.decision),
          color: requirement.decision == DecisionState.confirmed
              ? context.workbenchColors.primary
              : context.workbenchColors.secondary,
        ),
      ],
    ),
  );
}

class _BaselineItem {
  final String title;
  final String detail;
  final bool covered;
  final bool optional;
  final String stepId;

  const _BaselineItem({
    required this.title,
    required this.detail,
    required this.covered,
    required this.optional,
    required this.stepId,
  });
}

class _BaselineRow extends StatelessWidget {
  final _BaselineItem item;
  final VoidCallback onOpenStep;

  const _BaselineRow({required this.item, required this.onOpenStep});

  @override
  Widget build(BuildContext context) {
    final color = item.covered
        ? context.workbenchColors.primary
        : (item.optional
              ? context.workbenchColors.secondary
              : context.workbenchWarning);
    final state = item.covered ? '已覆盖' : (item.optional ? '原型可选' : '建议补齐');
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Icon(
            item.covered
                ? Icons.check_circle_outline
                : (item.optional
                      ? Icons.remove_circle_outline
                      : Icons.error_outline),
            size: 14,
            color: color,
          ),
          const SizedBox(width: 7),
          SizedBox(
            width: 112,
            child: Text(
              item.title,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              item.detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
          ),
          StatusPill(text: state, color: color),
          const SizedBox(width: 2),
          IconButton(
            tooltip: '前往${item.title}',
            visualDensity: VisualDensity.compact,
            onPressed: onOpenStep,
            icon: const Icon(Icons.arrow_forward, size: 14),
          ),
        ],
      ),
    );
  }
}
