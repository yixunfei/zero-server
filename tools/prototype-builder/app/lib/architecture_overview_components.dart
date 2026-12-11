part of 'architecture_overview.dart';

/// 通用组件清单：显示设计对象、运行方式、归属服务器和依赖，不声称已开通。
Widget _componentOverview(
  BuildContext context,
  ArchitectureOverviewDialog view,
) {
  final components = view.blueprint.architecture.components;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const _SectionHeading(
        title: '通用组件',
        subtitle:
            '数据库、缓存、消息、配置、观测和入口是独立于逻辑职责的设计对象；'
            '自托管组件显示归属服务器，外部组件显示 provider 边界。',
      ),
      const SizedBox(height: 10),
      if (components.isEmpty)
        const EmptyState(
          icon: Icons.widgets_outlined,
          title: '还没有通用组件',
          body: '快速开局可按持久化、观测、运营和消息基线推荐组件；也可以在“部署与资源”页手动添加。',
        )
      else
        for (final component in components)
          Container(
            margin: const EdgeInsets.only(bottom: 7),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            decoration: BoxDecoration(
              color: context.workbenchColors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: context.workbenchColors.outlineVariant),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.widgets_outlined,
                  size: 15,
                  color: context.workbenchColors.secondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${component.name}  ·  ${component.id}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${view._text(component, 'category') ?? '未分类'} · '
                        '${view._text(component, 'runtime') ?? '未声明运行方式'} · '
                        '端口 ${view._text(component, 'port') ?? '-'} · '
                        '归属 ${view._objectName(view._text(component, 'deploymentRef'))}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: context.workbenchColors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '健康 ${view._text(component, 'health') ?? '未声明'} · '
                        '依赖 ${view._stringList(component.attributes['dependencies']).isEmpty ? '无' : view._stringList(component.attributes['dependencies']).map(view._objectName).join('、')}',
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
                if (view._text(component, 'health') == null)
                  StatusPill(text: '缺健康检查', color: context.workbenchWarning)
                else
                  StatusPill(
                    text: '设计对象',
                    color: context.workbenchColors.secondary,
                  ),
              ],
            ),
          ),
    ],
  );
}
