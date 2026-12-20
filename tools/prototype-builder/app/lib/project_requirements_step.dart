import 'network_rpc_monitor_editor.dart';
import 'network_config_monitor_editor.dart';
import 'config_monitor_editor.dart';
import 'monitor_editor.dart';
import 'gm_editor.dart';
import 'operations_editor.dart';
import 'config_operations_editor.dart';
import 'config_csv_editor.dart';
import 'network_probe_editor.dart';
import 'network_config_editor.dart';
import 'rpc_query_editor.dart';
import 'owner_state_editor.dart';
import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'blueprint_requirement_summary.dart';
import 'quick_start_panel.dart';
import 'requirement_editor_step.dart';
import 'shared_widgets.dart';
import 'workflow.dart';
import 'account_room_assembly_editor.dart';
import 'runtime_boundary_editor.dart';
import 'runtime_starter_picker.dart';
import 'workbench_appearance.dart';

/// 第一页：运行边界、项目信息和可选文字需求；既有样例按需展开。
class ProjectRequirementsStep extends StatelessWidget {
  final WorkflowStep step;
  final int stepIndex;
  final BlueprintDocument blueprint;
  final TextEditingController nameController;
  final TextEditingController descriptionController;
  final ValueChanged<String> onNameChanged;
  final ValueChanged<String> onDescriptionChanged;
  final ValueChanged<RequirementGraph> onRequirementsChanged;
  final ValueChanged<ArchitectureBlueprint> onArchitectureChanged;
  final ValueChanged<RuntimeBoundary>? onRuntimeBoundaryChanged;
  final VoidCallback onAddRoomLifecycle;
  final VoidCallback onAddIdentityAccess;
  final VoidCallback? onAddAccountAccess;

  /// 显式追加账号/房间组合（账号 + 房间 + 启动配置 + 本机监控）。
  final ValueChanged<AccountRoomFeatures>? onAddAccountRoomComposition;
  final ValueChanged<List<String>>? onNetworkProbe;
  final ValueChanged<List<String>>? onNetworkMonitor;
  final ValueChanged<List<String>>? onNetworkMemoryData;
  final ValueChanged<List<String>>? onNetworkRpcQuery;
  final void Function(List<String>, MonitorSchema)? onNetworkRpcMonitor;
  final ValueChanged<List<String>>? onNetworkPostgresqlData;
  final ValueChanged<List<String>>? onNetworkMongoData;
  final ValueChanged<List<String>>? onNetworkPostgresqlMonitor;
  final void Function(List<String>, ConfigCsvSchema, MonitorSchema)?
  onNetworkRpcConfigMonitor;
  final void Function(List<String>, ConfigCsvSchema)? onNetworkRpcConfig;
  final void Function(List<String>, ConfigCsvSchema)? onNetworkConfig;
  final void Function(List<String>, ConfigCsvSchema)? onNetworkPostgresqlConfig;
  final void Function(List<String>, ConfigCsvSchema, MonitorSchema)?
  onNetworkPostgresqlConfigMonitor;

  /// 显式添加只读 RPC 需求，不隐式替换已有设计。
  final VoidCallback? onRpcQuery;

  /// 显式选择认证查询与默认 JVM 监控组合。
  final VoidCallback? onRpcMonitor;

  /// 显式选择静态或 Nacos 的有主资源独立原型。
  final ValueChanged<bool>? onOwnerState;

  /// 显式应用配置 schema。
  final ValueChanged<ConfigCsvSchema>? onConfigCsv;

  /// 显式应用独立监控配置。
  final ValueChanged<MonitorSchema>? onMonitor;

  /// 显式应用独立维护开关配置。
  final ValueChanged<GmMaintenanceSchema>? onGmMaintenance;
  final ValueChanged<LocalOperationsSchema>? onLocalOperations;
  final void Function(ConfigCsvSchema, LocalOperationsSchema)?
  onConfigOperations;
  final void Function(String, ConfigCsvSchema, MonitorSchema)? onConfigMonitor;
  final QuickStartRequest quickStartDraft;
  final ValueChanged<QuickStartRequest> onQuickStart;
  final ValueChanged<QuickStartRequest> onQuickStartChanged;
  final void Function(BlueprintDocument draft, {required bool replace})?
  onRuntimeStarter;
  final bool hasExistingDesign;
  final VoidCallback? onDescribe;
  final VoidCallback? onStartBlank;
  final VoidCallback? onResumeBoard;
  final VoidCallback? onOpenBlueprint;
  final VoidCallback? onContinueDraft;
  final bool showQuickStart;
  final Key? requirementSectionKey;
  final String? focusedRequirementId;
  final Key? focusedRequirementKey;
  final String? requirementFocusNotice;
  final VoidCallback? onReturnToReview;

  const ProjectRequirementsStep({
    super.key,
    required this.step,
    required this.stepIndex,
    required this.blueprint,
    required this.nameController,
    required this.descriptionController,
    required this.onNameChanged,
    required this.onDescriptionChanged,
    required this.onRequirementsChanged,
    required this.onArchitectureChanged,
    this.onRuntimeBoundaryChanged,
    required this.onAddRoomLifecycle,
    required this.onAddIdentityAccess,
    this.onAddAccountAccess,
    this.onAddAccountRoomComposition,
    this.onNetworkProbe,
    this.onNetworkMonitor,
    this.onNetworkMemoryData,
    this.onNetworkRpcQuery,
    this.onNetworkRpcMonitor,
    this.onNetworkPostgresqlData,
    this.onNetworkMongoData,
    this.onNetworkPostgresqlMonitor,
    this.onNetworkRpcConfigMonitor,
    this.onNetworkRpcConfig,
    this.onNetworkConfig,
    this.onNetworkPostgresqlConfig,
    this.onNetworkPostgresqlConfigMonitor,
    this.onRpcQuery,
    this.onRpcMonitor,
    this.onOwnerState,
    this.onConfigCsv,
    this.onMonitor,
    this.onGmMaintenance,
    this.onLocalOperations,
    this.onConfigOperations,
    this.onConfigMonitor,
    required this.quickStartDraft,
    required this.onQuickStart,
    required this.onQuickStartChanged,
    this.onRuntimeStarter,
    this.hasExistingDesign = false,
    this.onDescribe,
    this.onStartBlank,
    this.onResumeBoard,
    this.onOpenBlueprint,
    this.onContinueDraft,
    this.showQuickStart = false,
    this.requirementSectionKey,
    this.focusedRequirementId,
    this.focusedRequirementKey,
    this.requirementFocusNotice,
    this.onReturnToReview,
  });

  @override
  Widget build(BuildContext context) {
    final summary = BlueprintRequirementSummary.fromBlueprint(blueprint);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showQuickStart && !hasExistingDesign)
          Text('开始设计服务器架构', style: Theme.of(context).textTheme.headlineSmall)
        else
          StepIntro(step: step, stepIndex: stepIndex),
        if (onStartBlank != null) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onResumeBoard != null)
                FilledButton.icon(
                  key: const ValueKey('resume-architecture-board'),
                  onPressed: onResumeBoard,
                  icon: const Icon(Icons.schema_outlined),
                  label: const Text('继续编辑画板'),
                ),
              Tooltip(
                message: '新建空白架构画板',
                child: FilledButton.tonalIcon(
                  key: const ValueKey('start-blank-board'),
                  onPressed: onStartBlank,
                  icon: const Icon(Icons.add_box_outlined),
                  label: const Text('从空白开始'),
                ),
              ),
              TextFieldTapRegion(
                child: OutlinedButton.icon(
                  onPressed: onOpenBlueprint,
                  icon: const Icon(Icons.file_open_outlined),
                  label: const Text('打开蓝图'),
                ),
              ),
              if (onDescribe != null)
                OutlinedButton.icon(
                  onPressed: onDescribe,
                  icon: const Icon(Icons.notes_outlined),
                  label: const Text('描述架构'),
                ),
              if (onContinueDraft != null)
                OutlinedButton.icon(
                  onPressed: onContinueDraft,
                  icon: const Icon(Icons.history),
                  label: const Text('继续草稿'),
                ),
            ],
          ),
        ],
        if (showQuickStart && onRuntimeStarter != null) ...[
          const SizedBox(height: 16),
          RuntimeStarterPicker(
            source: blueprint,
            hasExistingDesign: hasExistingDesign,
            onApply: onRuntimeStarter!,
          ),
        ],
        if (onRuntimeBoundaryChanged != null) ...[
          const SizedBox(height: 16),
          RuntimeBoundaryEditor(
            blueprint: blueprint,
            onChanged: onRuntimeBoundaryChanged!,
          ),
        ],
        const SizedBox(height: 26),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            children: [
              TextField(
                controller: nameController,
                onChanged: onNameChanged,
                decoration: const InputDecoration(
                  labelText: '项目名称',
                  helperText: '用于生成工程的工程名和目录名；之后仍可修改。',
                  prefixIcon: Icon(Icons.drive_file_rename_outline),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: descriptionController,
                onChanged: onDescriptionChanged,
                minLines: 4,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: '原始需求描述（可选）',
                  hintText: '例如：哪些数据需要保存、谁可以读取、失败后应如何恢复。',
                  helperText: '可补充业务规则和验收；运行边界中的在线需求不必重复填写。',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Text(
              '文字需求 ${summary.text}',
              style: TextStyle(
                fontSize: 12,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(key: requirementSectionKey, height: 1),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (requirementFocusNotice != null &&
                focusedRequirementId == null) ...[
              Text(
                requirementFocusNotice!,
                key: const ValueKey('requirement-navigation-notice'),
              ),
              if (onReturnToReview != null)
                TextButton(
                  onPressed: onReturnToReview,
                  child: const Text('返回审查'),
                ),
              const SizedBox(height: 8),
            ],
            RequirementGraphEditor(
              summary: summary,
              graph: blueprint.requirements,
              owners: blueprint.architecture.allObjects,
              serviceAssembly: ServiceAssemblyPlan.applies(blueprint)
                  ? ServiceAssemblyPlan.resolve(blueprint)
                  : null,
              onChanged: onRequirementsChanged,
              focusedRequirementId: focusedRequirementId,
              focusedRequirementKey: focusedRequirementKey,
              focusedRequirementNotice: requirementFocusNotice,
              onReturnToReview: onReturnToReview,
            ),
          ],
        ),
        const SizedBox(height: 22),
        _architectureHint(context),
        if (showQuickStart) ...[
          const SizedBox(height: 22),
          if (onRuntimeStarter == null)
            _planningStarter()
          else
            ExpansionTile(
              // 展开状态与内部编辑字段的滚动偏移分开存放。
              title: const Text('高级拓扑规划'),
              subtitle: const Text('选配商业拓扑、容量和区域，生成待审阅的规划草案'),
              maintainState: true,
              children: [_planningStarter()],
            ),
        ],
        const SizedBox(height: 26),
        _prototypeExamples(context),
      ],
    );
  }

  Widget _planningStarter() => QuickStartPanel(
    initialRequest: quickStartDraft,
    onChanged: onQuickStartChanged,
    onApply: onQuickStart,
  );

  /// 折叠只影响呈现；旧样例导入主动展开便于继续配置，不修改当前设计。
  Widget _prototypeExamples(BuildContext context) => Material(
    color: context.workbenchColors.surfaceContainerLow,
    borderRadius: BorderRadius.circular(6),
    child: ExpansionTile(
      // 子编辑器含独立滚动字段；不用外层 PageStorageKey 让展开状态与滚动偏移共用键。
      key: ValueKey('prototype-examples-${blueprint.project.id}'),
      maintainState: true,
      initiallyExpanded:
          !ServiceAssemblyPlan.applies(blueprint) &&
          blueprint.requirements.nodes.isNotEmpty,
      title: const Text('已有原型样例（按需展开）'),
      subtitle: const Text(
        '网络与数据、RPC、配置与监控、运维、账号与房间。仅展开不会改变当前设计。',
        style: TextStyle(fontSize: 12, height: 1.5),
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      // 旧编辑器已有各自内边距，外层不再缩窄其紧凑窗口的可用宽度。
      childrenPadding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '这些是已有组合的编辑入口，不是能力边界。仅点击具体应用按钮才执行其原有编辑动作；'
            '选择聊天、推送或用户数据不要求添加房间样例。已有文字需求保留在上方，'
            '应用样例后的组合约束与缺口仍需在审查页核对。',
            style: TextStyle(
              color: context.workbenchColors.onSurfaceVariant,
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (onNetworkRpcMonitor != null)
          NetworkRpcMonitorEditor(
            blueprint: blueprint,
            onApply: onNetworkRpcMonitor!,
          ),
        if (onNetworkProbe != null)
          NetworkProbeEditor(
            blueprint: blueprint,
            onApply: onNetworkProbe!,
            onMonitor: onNetworkMonitor,
            onMemoryData: onNetworkMemoryData,
            onRpcQuery: onNetworkRpcQuery,
            onPostgresqlData: onNetworkPostgresqlData,
            onMongoData: onNetworkMongoData,
            onPostgresqlMonitor: onNetworkPostgresqlMonitor,
          ),
        if (onNetworkPostgresqlConfigMonitor != null)
          NetworkConfigMonitorEditor(
            blueprint: blueprint,
            onApply: onNetworkPostgresqlConfigMonitor!,
          ),
        if (onNetworkPostgresqlConfig != null)
          NetworkConfigEditor(
            blueprint: blueprint,
            onApply: onNetworkPostgresqlConfig!,
            target: NetworkConfigTarget.postgresql,
          ),
        if (onNetworkRpcConfigMonitor != null)
          NetworkConfigMonitorEditor(
            blueprint: blueprint,
            onApply: onNetworkRpcConfigMonitor!,
            target: NetworkConfigMonitorTarget.rpcQuery,
          ),
        if (onNetworkRpcConfig != null)
          NetworkConfigEditor(
            blueprint: blueprint,
            onApply: onNetworkRpcConfig!,
            target: NetworkConfigTarget.rpcQuery,
          ),
        if (onNetworkConfig != null)
          NetworkConfigEditor(blueprint: blueprint, onApply: onNetworkConfig!),
        if (onRpcQuery != null) RpcQueryEditor(onApply: onRpcQuery!),
        if (onRpcMonitor != null) ...[
          const Text(
            '认证 Kafka 查询与本机 JVM 监控：双端需各自配置外部认证材料和监控凭据；监控就绪不表示 Kafka 可用。',
          ),
          OutlinedButton(
            onPressed: onRpcMonitor,
            child: const Text('添加认证 Kafka 查询与 JVM 监控组合'),
          ),
        ],
        if (onOwnerState != null) OwnerStateEditor(onApply: onOwnerState!),
        if (onConfigMonitor != null)
          ConfigMonitorEditor(blueprint: blueprint, onApply: onConfigMonitor!),
        if (onConfigCsv != null)
          ConfigCsvEditor(blueprint: blueprint, onApply: onConfigCsv!),
        if (onMonitor != null)
          MonitorEditor(blueprint: blueprint, onApply: onMonitor!),
        if (onGmMaintenance != null)
          GmMaintenanceEditor(blueprint: blueprint, onApply: onGmMaintenance!),
        if (onLocalOperations != null)
          LocalOperationsEditor(
            blueprint: blueprint,
            onApply: onLocalOperations!,
          ),
        if (onConfigOperations != null)
          ConfigOperationsEditor(
            blueprint: blueprint,
            onApply: onConfigOperations!,
          ),
        const SizedBox(height: 16),
        _examples(context),
      ],
    ),
  );

  Widget _examples(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: context.workbenchColors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: context.workbenchColors.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.lightbulb_outline,
              size: 18,
              color: context.workbenchColors.primary,
            ),
            const SizedBox(width: 8),
            const Text(
              '账号与房间样例（可选）',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '点击具体按钮会写入该样例的文字需求、状态负责人和验收场景。'
          '房间类样例会明确添加房间；它们不是在线辅助能力的默认前置。',
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 12,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            OutlinedButton.icon(
              onPressed: onAddRoomLifecycle,
              icon: const Icon(Icons.meeting_room_outlined, size: 17),
              label: const Text('双玩家房间生命周期'),
            ),
            OutlinedButton.icon(
              onPressed: onAddIdentityAccess,
              icon: const Icon(Icons.badge_outlined, size: 17),
              label: const Text('本地 guest/session + 房间'),
            ),
            if (onAddAccountAccess != null)
              OutlinedButton.icon(
                onPressed: onAddAccountAccess,
                icon: const Icon(Icons.lock_outline, size: 17),
                label: const Text('账号登录 + Redis token + 房间'),
              ),
          ],
        ),
        if (onAddAccountRoomComposition != null)
          AccountRoomAssemblyEditor(
            blueprint: blueprint,
            onApply: onAddAccountRoomComposition!,
          ),
        const SizedBox(height: 8),
        Text(
          '身份示例会同时添加房间需求。账号示例生成独立登录服和游戏服，账号可恢复；房间状态仍在游戏进程内存中。',
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 11,
          ),
        ),
      ],
    ),
  );

  Widget _architectureHint(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: context.workbenchColors.primaryContainer,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: context.workbenchColors.outlineVariant),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.account_tree_outlined,
          size: 17,
          color: context.workbenchColors.primary,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            ServiceAssemblyPlan.applies(blueprint)
                ? '在线需求在“服务职责与状态归属”建立服务，再在“能力与连接”分配职责。'
                      '文字需求用于补充业务约束和验收，不必重复记录已选择的在线能力；'
                      '已有文字需求的契约和缺口仍保留供审查。'
                : '文字需求可以先记录业务规则，再明确服务职责、状态归属和验收。'
                      '可在“服务职责与状态归属”建立对象；生成条件请在“审查与生成”核对。',
            style: TextStyle(
              color: context.workbenchColors.onSurfaceVariant,
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ),
      ],
    ),
  );
}
