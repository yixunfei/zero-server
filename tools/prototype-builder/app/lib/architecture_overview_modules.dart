part of 'architecture_overview.dart';

/// 服务器模块组件与服务器间关系的只读区段。
///
/// 两块内容共享同一份蓝图投影：组件回答“这台服务器上有什么”，关系回答
/// “跨服务器靠什么连”。这里不创建新事实，也不把逻辑依赖画成网络边。
class _ServerModuleSection extends StatelessWidget {
  final ArchitectureOverviewDialog view;

  const _ServerModuleSection({required this.view});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _moduleComponents(context),
        const SizedBox(height: 18),
        _serverRelations(context),
      ],
    );
  }

  Widget _moduleComponents(BuildContext context) {
    final groups = serverModuleGroups(view.blueprint.architecture);
    if (groups.isEmpty) {
      return const EmptyState(
        icon: Icons.category_outlined,
        title: '还没有可归属的模块组件',
        body: '数据域、任务、配置集和消息契约建立部署归属后，这里按服务器汇总。',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeading(
          title: '服务器模块组件',
          subtitle:
              '按部署汇总角色/放置、数据域、任务、配置集和消息契约；'
              '模块是蓝图里的归属对象，不是运行时进程。',
        ),
        const SizedBox(height: 8),
        for (final group in groups) _moduleGroup(context, group),
      ],
    );
  }

  Widget _moduleGroup(BuildContext context, ServerModuleGroup group) {
    final unassigned = !group.isAssigned;
    final color = unassigned
        ? context.workbenchWarning
        : context.workbenchColors.secondary;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: unassigned
              ? color.withValues(alpha: .45)
              : context.workbenchColors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                unassigned ? Icons.warning_amber_outlined : Icons.dns_outlined,
                size: 15,
                color: color,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '${group.components.length} 个组件',
                style: TextStyle(
                  fontSize: 10,
                  color: context.workbenchColors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          if (group.components.isEmpty)
            Text(
              '暂无归属模块；组件归属由数据域、任务、配置集和消息契约的部署引用决定。',
              style: TextStyle(
                fontSize: 10,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final component in group.components)
                  _moduleChip(context, component),
              ],
            ),
          if (unassigned)
            Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                '未解析到已知部署；悬空引用由 SERVER-04 报告，不在这里静默回落到其它服务器。',
                style: TextStyle(
                  fontSize: 10,
                  color: context.workbenchColors.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _moduleChip(BuildContext context, ServerModuleComponent component) {
    final color = _moduleColor(context, component.kind);
    final direction = component.directionLabel;
    final label = direction == null
        ? '${component.kind.label} · ${component.name}'
        : '${component.kind.label} · ${component.name} · $direction';
    return Tooltip(
      message: '${component.detail}\n来源对象：${component.objectRef}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: color.withValues(alpha: .28)),
        ),
        child: Text(label, style: TextStyle(fontSize: 10.5, color: color)),
      ),
    );
  }

  Color _moduleColor(BuildContext context, ServerModuleKind kind) =>
      switch (kind) {
        ServerModuleKind.role => context.workbenchColors.secondary,
        ServerModuleKind.dataDomain => context.workbenchColors.primary,
        ServerModuleKind.task => context.workbenchWarning,
        ServerModuleKind.configSet => context.workbenchColors.tertiary,
        ServerModuleKind.message => context.workbenchColors.secondary,
      };

  Widget _serverRelations(BuildContext context) {
    final relations = serverModuleRelations(view.blueprint.architecture);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeading(
          title: '服务器间关系',
          subtitle:
              '只列跨服务器事实：调用、消息路由、数据依赖和热更分发；'
              '消息路由可能复用调用链路，不是额外物理连接。',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final kind in ServerRelationKind.values)
              Tooltip(
                message: kind.description,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: _relationColor(context, kind).withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: _relationColor(
                        context,
                        kind,
                      ).withValues(alpha: .26),
                    ),
                  ),
                  child: Text(
                    '${kind.label} · ${kind.isNetwork ? '网络' : '逻辑'}',
                    style: TextStyle(
                      fontSize: 10,
                      color: _relationColor(context, kind),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (relations.isEmpty)
          const EmptyState(
            icon: Icons.device_hub_outlined,
            title: '还没有跨服务器关系',
            body: '建立跨部署链路、跨部署消息、数据访问或热更目标后，这里按来源和目标列出。',
          )
        else
          for (final relation in relations)
            _serverRelationRow(context, relation),
      ],
    );
  }

  Widget _serverRelationRow(BuildContext context, ServerRelation relation) {
    final color = _relationColor(context, relation.kind);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: context.workbenchColors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(_relationIcon(relation.kind), size: 15, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${view._objectName(relation.sourceDeploymentRef)} → '
                  '${view._objectName(relation.targetDeploymentRef)} · '
                  '${relation.kind.label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _relationSummary(relation),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color:
                        relation.kind == ServerRelationKind.message &&
                            relation.linkRefs.isEmpty
                        ? context.workbenchWarning
                        : context.workbenchColors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: relation.kind.description,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Text(
                relation.isNetwork ? '网络' : '逻辑',
                style: TextStyle(fontSize: 9.5, color: color),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _relationSummary(ServerRelation relation) {
    switch (relation.kind) {
      case ServerRelationKind.call:
        return '${relation.transport ?? '传输未声明'} · '
            '${relation.security ?? '验证未声明'} · '
            '端口 ${relation.targetPort ?? '-'} · '
            '消息 ${relation.messageRefs.length}';
      case ServerRelationKind.message:
        final message = relation.messageRefs.isEmpty
            ? '消息契约'
            : view._objectName(relation.messageRefs.first);
        return '$message · ${relation.detail}';
      case ServerRelationKind.dataDependency:
      case ServerRelationKind.hotUpdate:
        return relation.detail;
    }
  }

  IconData _relationIcon(ServerRelationKind kind) => switch (kind) {
    ServerRelationKind.call => Icons.call_made,
    ServerRelationKind.message => Icons.forum_outlined,
    ServerRelationKind.dataDependency => Icons.storage_outlined,
    ServerRelationKind.hotUpdate => Icons.system_update_alt,
  };

  Color _relationColor(BuildContext context, ServerRelationKind kind) =>
      switch (kind) {
        ServerRelationKind.call => context.workbenchColors.secondary,
        ServerRelationKind.message => context.workbenchColors.primary,
        ServerRelationKind.dataDependency => context.workbenchWarning,
        ServerRelationKind.hotUpdate => context.workbenchColors.tertiary,
      };
}
