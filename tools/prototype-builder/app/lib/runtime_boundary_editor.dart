import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 需求维度编辑器；只传回输入，不猜测房间、数据库或部署依赖。
class RuntimeBoundaryEditor extends StatelessWidget {
  final BlueprintDocument blueprint;
  final ValueChanged<RuntimeBoundary> onChanged;

  const RuntimeBoundaryEditor({
    super.key,
    required this.blueprint,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    RuntimeBoundary? boundary;
    String? formatError;
    try {
      boundary = RuntimeBoundary.read(blueprint.extensions);
    } on FormatException catch (error) {
      formatError = error.message;
    }
    final value = boundary;
    void applyStartingPoint(RuntimeBoundary next) => onChanged(
      next.copyWith(
        gameplay: value?.gameplay,
        roomRequired: value?.roomRequired,
        playersMutuallyVisible: value?.playersMutuallyVisible,
        onlineCapabilities: value?.onlineCapabilities ?? const [],
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('框架运行边界', style: TextStyle(fontSize: 18)),
            const SizedBox(height: 8),
            const Text('确定服务进程、网络接入和状态归属。框架提供受管资源与业务扩展入口，具体模块在服务节点上按需启用。'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () =>
                      applyStartingPoint(RuntimeBoundary.localOnline()),
                  child: const Text('本地与远端协同'),
                ),
                OutlinedButton(
                  onPressed: () =>
                      applyStartingPoint(RuntimeBoundary.offline()),
                  child: const Text('仅本地运行'),
                ),
                OutlinedButton(
                  onPressed: () =>
                      applyStartingPoint(RuntimeBoundary.serverOnly()),
                  child: const Text('在线服务'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (value == null)
              Text(formatError ?? '尚未指定。可选择一个起点再分别编辑；旧蓝图不会被自动改写。')
            else ...[
              _choice<ServerDeployment>(
                '服务进程与部署',
                value.deployment,
                ServerDeployment.values,
                (item) => item.label,
                (item) => onChanged(value.copyWith(deployment: item)),
              ),
              Text(value.deployment.description),
              _choice<StateBoundary>(
                '状态由哪里负责',
                value.state,
                StateBoundary.values,
                (item) => item.label,
                (item) => onChanged(value.copyWith(state: item)),
              ),
              Text(value.state.description),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('需要网络接入'),
                value: value.networkRequired,
                onChanged: (item) =>
                    onChanged(value.copyWith(networkRequired: item)),
              ),
              for (final diagnostic
                  in const BlueprintValidator()
                      .validate(blueprint)
                      .where((item) => item.code.startsWith('BOUNDARY-')))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    diagnostic.explanation,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              _existingRequirements(value),
            ],
          ],
        ),
      ),
    );
  }

  Widget _existingRequirements(RuntimeBoundary value) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: const Text('已有蓝图需求与兼容选项'),
    subtitle: value.roomRequired || value.playersMutuallyVisible
        ? const Text('已有房间或多人可见要求，仍参与生成审查')
        : null,
    children: [
      _choice<GameplayLocation>(
        '旧蓝图的玩法位置',
        value.gameplay,
        GameplayLocation.values,
        (item) => item.label,
        (item) => onChanged(value.copyWith(gameplay: item)),
      ),
      SwitchListTile(
        title: const Text('玩家需要实时彼此可见'),
        value: value.playersMutuallyVisible,
        onChanged: (item) =>
            onChanged(value.copyWith(playersMutuallyVisible: item)),
      ),
      SwitchListTile(
        title: const Text('需要游戏房间'),
        value: value.roomRequired,
        onChanged: (item) => onChanged(value.copyWith(roomRequired: item)),
      ),
      for (final capability in OnlineCapability.values)
        CheckboxListTile(
          title: Text(capability.label),
          subtitle: Text(capability.description),
          value: value.onlineCapabilities.contains(capability),
          onChanged: (selected) {
            final next = {...value.onlineCapabilities};
            if (selected == true) {
              next.add(capability);
            } else {
              next.remove(capability);
            }
            onChanged(value.copyWith(onlineCapabilities: next));
          },
        ),
    ],
  );

  Widget _choice<T>(
    String label,
    T value,
    List<T> values,
    String Function(T) display,
    ValueChanged<T> changed,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: DropdownButtonFormField<T>(
      key: ValueKey('$label:$value'),
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final item in values)
          DropdownMenuItem(value: item, child: Text(display(item))),
      ],
      onChanged: (item) {
        if (item != null) changed(item);
      },
    ),
  );
}
