import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'workbench_appearance.dart';

/// 只编辑独立能力选择；组合、准入和绑定变更由共享应用用例负责。
class AccountRoomAssemblyEditor extends StatefulWidget {
  /// 当前已应用的蓝图；导入时恢复能力开关。
  final BlueprintDocument blueprint;

  /// 用户明确应用选择；界面不自行改写蓝图。
  final ValueChanged<AccountRoomFeatures> onApply;

  const AccountRoomAssemblyEditor({
    super.key,
    required this.blueprint,
    required this.onApply,
  });

  @override
  State<AccountRoomAssemblyEditor> createState() =>
      _AccountRoomAssemblyEditorState();
}

/// 未应用的选择保留在页面，普通项目名称编辑不会重置开关。
class _AccountRoomAssemblyEditorState extends State<AccountRoomAssemblyEditor> {
  /// 启动配置草稿。
  bool _config = true;

  /// JVM监控草稿。
  bool _monitoring = true;

  @override
  void initState() {
    super.initState();
    _readBlueprint();
  }

  @override
  void didUpdateWidget(covariant AccountRoomAssemblyEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selection(oldWidget.blueprint) != _selection(widget.blueprint)) {
      _readBlueprint();
    }
  }

  /// 只比较本编辑器拥有的选择，避免其他设计变更覆盖尚未应用的草稿。
  (bool, bool, bool) _selection(BlueprintDocument b) => (
    usesAccountRoomComposition(b),
    b.architecture.configSets.isNotEmpty,
    b.architecture.components.isNotEmpty,
  );

  void _readBlueprint() {
    if (usesAccountRoomComposition(widget.blueprint)) {
      _config = widget.blueprint.architecture.configSets.isNotEmpty;
      _monitoring = widget.blueprint.architecture.components.isNotEmpty;
    } else {
      _config = true;
      _monitoring = true;
    }
  }

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const Text('账号/房间能力装配', style: TextStyle(fontWeight: FontWeight.w700)),
        const Text('基础包含独立登录服、Redis token、游戏房间与持久结算。按需选择附加能力。'),
        CheckboxListTile(
          key: const Key('account-room-config'),
          contentPadding: EdgeInsets.zero,
          title: const Text('启动 CSV 房间配置'),
          subtitle: const Text('开启后读取房间容量与重连窗口；关闭时固定为双人、30秒。'),
          value: _config,
          onChanged: (v) => setState(() => _config = v!),
        ),
        CheckboxListTile(
          key: const Key('account-room-monitor'),
          contentPadding: EdgeInsets.zero,
          title: const Text('本机 JVM 监控与接入计数'),
          subtitle: const Text('开启后需要独立 Bearer 凭据；关闭时不创建监控监听或采样线程。'),
          value: _monitoring,
          onChanged: (v) => setState(() => _monitoring = v!),
        ),
        OutlinedButton.icon(
          onPressed: () => widget.onApply(
            AccountRoomFeatures(config: _config, monitoring: _monitoring),
          ),
          icon: const Icon(Icons.account_tree_outlined, size: 17),
          label: const Text('应用账号/房间组合'),
        ),
        Text(
          '修改已应用能力会使旧来源绑定失效；生成时重新核对源码与文件归属。',
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 12,
          ),
        ),
      ],
    ),
  );
}
