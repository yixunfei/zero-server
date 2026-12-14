import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart'
    show WriteReceipt;

import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

typedef GenerationDirectories = ({String repository, String output});

/// 本次会话中一次成功写入的只读记录，不回写草稿，不作为运行验收结果。
/// 固定调用时设计的规范化内容；只比较设计，不宣称输出之后未被外部修改。
class GenerationOutcome {
  final String projectId;
  final String projectName;
  final String _designSignature;
  final String? repositoryDirectory;
  final String outputDirectory;
  final ServiceLaunchGuide? guide;
  final bool planOnly;
  final DateTime completedAt;
  final List<String> created;
  final List<String> updated;
  final List<String> removed;
  final List<String> unchanged;
  final bool noChanges;
  final bool ownershipOnly;

  GenerationOutcome({
    required BlueprintDocument blueprint,
    required ProjectWriteReport report,
    required this.repositoryDirectory,
    required this.planOnly,
    required this.completedAt,
  }) : guide = !planOnly && ServiceAssemblyPlan.applies(blueprint)
           ? ServiceLaunchGuide(ServiceAssemblyPlan.resolve(blueprint))
           : null,
       projectId = blueprint.project.id,
       projectName = blueprint.project.name,
       _designSignature = _signature(blueprint),
       outputDirectory = report.outputDirectory,
       created = List.unmodifiable(report.created),
       updated = List.unmodifiable(report.updated),
       removed = List.unmodifiable(report.removed),
       unchanged = List.unmodifiable(report.unchanged),
       noChanges = report.noChanges,
       ownershipOnly =
           report.ownershipChanged &&
           report.created.isEmpty &&
           report.updated.isEmpty &&
           report.removed.isEmpty;

  bool matches(BlueprintDocument blueprint) =>
      _designSignature == _signature(blueprint);

  static String _signature(BlueprintDocument blueprint) =>
      jsonEncode(const BlueprintCodec().normalize(blueprint));

  String get writeStatus {
    if (noChanges) return '${planOnly ? '计划资料包' : '运行工程'}已核对，无文件变更';
    if (ownershipOnly) return '文件归属清单已更新';
    return planOnly ? '计划资料包已导出' : '运行工程源码已写入';
  }

  String get verificationStatus =>
      planOnly ? '资料包用于设计审阅，构建与运行需生成独立工程。' : '构建与运行尚未验证。';
  String get counts =>
      '新建 ${created.length} 个 · 更新 ${updated.length} 个 · 移除 ${removed.length} 个'
      '${unchanged.isEmpty ? '' : ' · 保留 ${unchanged.length} 个'}';
  String get blueprintPath {
    const planned = 'plans/blueprint.json';
    return reportPath(
      planOnly ||
              created.contains(planned) ||
              updated.contains(planned) ||
              unchanged.contains(planned)
          ? planned
          : 'blueprint.json',
    );
  }

  String reportPath(String relative) =>
      '${outputDirectory.replaceFirst(RegExp(r'[/\\]+$'), '')}/$relative';
}

/// 阶段由调用位置记录，不从异常文案猜测是否执行过写盘。
enum GenerationAttemptPhase {
  review('审查生成条件'),
  sourceSelection('选择源码目录'),
  outputSelection('选择输出目录'),
  generation('生成与写入');

  const GenerationAttemptPhase(this.label);
  final String label;
}

/// 仅保存当前会话最近一次失败或取消的安全展示数据，不持有异常、堆栈或载荷。
/// 恢复结果只能来自 writer，成功记录与失败记录分别保留。
class GenerationAttempt {
  final bool cancelled;
  final bool planOnly;
  final GenerationAttemptPhase phase;
  final String message;
  final DateTime occurredAt;
  final String projectId;
  final String projectName;
  final String? _designSignature;
  final String? repositoryDirectory;
  final String? outputDirectory;
  final ProjectWriteRecovery? writeRecovery;
  final List<({String code, String path})> diagnostics;

  GenerationAttempt({
    required BlueprintDocument blueprint,
    required this.cancelled,
    required this.planOnly,
    required this.phase,
    required this.occurredAt,
    this.repositoryDirectory,
    this.outputDirectory,
    Object? error,
    Iterable<String> knownGeneratedFiles = const [],
  }) : projectId = blueprint.project.id,
       projectName = blueprint.project.name,
       _designSignature = _safeDesignSignature(blueprint),
       message = cancelled
           ? '已取消目录选择，尚未开始生成或写入。'
           : _safeGenerationMessage(error, knownGeneratedFiles),
       writeRecovery =
           !cancelled &&
               phase == GenerationAttemptPhase.generation &&
               error is ProjectGenerationException
           ? error.writeRecovery
           : null,
       diagnostics = List.unmodifiable([
         if (error is ProjectGenerationException && error.failureKind != null)
           (
             code: error.failureKind!.code,
             path:
                 error.failureKind!.blueprintPath ??
                 _safeRelatedFile(error, knownGeneratedFiles) ??
                 '未提供可安全展示的文件位置',
           ),
         if (error is ProjectGenerationException)
           for (final issue
               in error.readiness?.blockers ??
                   const <GenerationReadinessIssue>[])
             if (issue.diagnostic case final diagnostic?)
               (code: diagnostic.code, path: diagnostic.path),
       ]);

  String get title => '${planOnly ? '资料包导出' : '生成'}${cancelled ? '已取消' : '失败'}';
  String get association =>
      _designSignature == null ? '发生时的设计未能安全记录内容关联；请先修正设计。' : '对应发生时的设计';
  String associationWith(BlueprintDocument blueprint) =>
      _designSignature == null
      ? association
      : _designSignature == _safeDesignSignature(blueprint)
      ? '对应当前设计；未重新核验输出目录。'
      : '旧记录：当前设计已变化，以下诊断对应发生时的设计。';
  String get writeBoundary => phase == GenerationAttemptPhase.generation
      ? writeRecovery?.summary ?? '本次未取得成功写入报告；尚未重新核验目录，不能由这条失败判断文件是否已改变。'
      : '本次尚未进入生成与写入阶段。';
}

String? _safeDesignSignature(BlueprintDocument blueprint) {
  try {
    // 先过既有秘密与持久化边界检查；被拒绝的设计不复制进结果记录。
    return const BlueprintCodec().encode(blueprint);
  } on Object {
    return null;
  }
}

String _safeGenerationMessage(Object? error, Iterable<String> knownFiles) {
  if (error is ProjectGenerationException) {
    if (error.readiness != null) {
      return '当前设计未满足生成条件，请到“审查与生成”处理阻断项。';
    }
    // 原因只读取共享结构化元数据，不解析中文或任意 exception.message。
    final summary = error.safeSummary;
    if (summary != null) {
      if (error.failureKind ==
              ProjectGenerationFailureKind.outputLockUnavailable ||
          error.failureKind ==
              ProjectGenerationFailureKind.managedOutputMissing ||
          error.failureKind?.blueprintPath != null) {
        return '$summary。';
      }
      final file = _safeRelatedFile(error, knownFiles);
      return file == null
          ? '$summary。请根据输出目录的文件归属清单核对。'
          : '$summary。相关文件：$file';
    }
  }
  return '生成操作未能完成，请核对当前设计、所选目录、访问权限和文件占用。';
}

String? _safeRelatedFile(
  ProjectGenerationException error,
  Iterable<String> knownFiles,
) {
  final file = error.relatedFile;
  if (file == null) return null;
  // 只展示固定基础产物或本次会话真实写入报告内的路径。
  return const {
            'README.md',
            'blueprint.json',
            'plans/blueprint.json',
            '.prototype-builder/ownership.json',
          }.contains(file) ||
          knownFiles.contains(file)
      ? file
      : null;
}

/// 失败/取消常驻展示，与最近成功写入分开；通知消失后仍可复核。
class GenerationAttemptSummary extends StatelessWidget {
  final GenerationAttempt attempt;
  final BlueprintDocument blueprint;
  final VoidCallback onOpen;
  const GenerationAttemptSummary({
    super.key,
    required this.attempt,
    required this.blueprint,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '最近失败或取消（本次会话）：${attempt.title}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(attempt.message),
          Text(attempt.associationWith(blueprint)),
          Text(attempt.writeBoundary),
          TextButton(onPressed: onOpen, child: const Text('查看失败或取消诊断')),
        ],
      ),
    ),
  );
}

/// 审查页的常驻摘要；完整结果也可从页头重复打开，独立于短暂通知。
class GenerationOutcomeSummary extends StatelessWidget {
  final GenerationOutcome outcome;
  final BlueprintDocument blueprint;
  final VoidCallback onOpen;
  final bool historical;

  const GenerationOutcomeSummary({
    super.key,
    required this.outcome,
    required this.blueprint,
    required this.onOpen,
    this.historical = false,
  });

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 24),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            historical ? '最近成功写入（历史记录）' : '最近生成结果（本次会话）',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text('${outcome.writeStatus} · ${outcome.projectName}'),
          Text(
            outcome.matches(blueprint)
                ? '对应当前设计；未重新核验输出目录。'
                : '旧结果：当前设计已变化，请重新审查并生成。',
          ),
          Text(outcome.verificationStatus),
          Text(outcome.counts),
          SelectableText('输出目录：${outcome.outputDirectory}'),
          TextButton(onPressed: onOpen, child: const Text('查看生成结果与复核路径')),
        ],
      ),
    ),
  );
}

/// 显示写入报告的真实字段；不推断未返回的摘要、保留数量或运行状态。
class GenerationOutcomeDialog extends StatelessWidget {
  final GenerationOutcome? outcome;
  final GenerationAttempt? attempt;
  final BlueprintDocument blueprint;

  const GenerationOutcomeDialog({
    super.key,
    this.outcome,
    this.attempt,
    required this.blueprint,
  });

  @override
  Widget build(BuildContext context) {
    final success = outcome;
    return AlertDialog(
      title: const Text('最近生成结果（本次会话）'),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (attempt != null) ..._attemptDetails(attempt!),
              if (success == null)
                const Text('本次会话尚无成功写入记录。')
              else ...[
                if (attempt != null) ...[
                  const Divider(height: 28),
                  const Text(
                    '最近成功写入（历史记录）',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
                Text(
                  success.writeStatus,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  success.matches(blueprint)
                      ? '对应当前设计；未重新核验输出目录。'
                      : '旧结果：当前设计已变化，请重新审查并生成。',
                ),
                Text(success.verificationStatus),
                const SizedBox(height: 12),
                _field('对应设计', success.projectName),
                _field('完成时间', success.completedAt.toLocal().toString()),
                if (!success.planOnly)
                  _field('所选源码目录', success.repositoryDirectory!),
                _field('输出目录', success.outputDirectory),
                if (Platform.isWindows)
                  TextButton.icon(
                    key: const ValueKey('open-output-directory'),
                    onPressed: () =>
                        _openOutput(context, success.outputDirectory),
                    icon: const Icon(Icons.folder_open),
                    label: const Text('打开工程目录'),
                  ),
                Text(success.counts),
                const SizedBox(height: 12),
                const Text(
                  '复核路径',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                _field('对应蓝图', success.blueprintPath),
                if (!success.planOnly)
                  _field(
                    '实际来源报告',
                    success.reportPath('reports/repository-source.json'),
                  ),
                _field(
                  '文件归属',
                  success.reportPath('.prototype-builder/ownership.json'),
                ),
                _field('使用说明', success.reportPath('README.md')),
                if (success.guide case final launch?) ...[
                  const Text('未构建 · 未启动 · 未执行探针'),
                  SelectableText(launch.summary),
                  _copyCommand(context, '构建命令', launch.build),
                  for (final command in launch.commands)
                    _copyCommand(context, '运行命令', command),
                ],
                const Text(
                  '用户扩展文件按原保护规则保留，本次不列保留文件计数。'
                  '详细路径仅在本次会话可见。重开草稿后可在审查页核对最近的写入摘要。'
                  '生成使用的来源绑定没有覆盖当前草稿。',
                  style: TextStyle(fontSize: 12, height: 1.5),
                ),
                ExpansionTile(
                  title: const Text('文件变更详情'),
                  children: [
                    _field('设计稳定标识', success.projectId),
                    for (final file in success.created) _field('新建', file),
                    for (final file in success.updated) _field('更新', file),
                    for (final file in success.removed) _field('移除', file),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }

  Future<void> _openOutput(BuildContext context, String location) async {
    try {
      final directory = Directory(location);
      if (!await directory.exists()) throw const FileSystemException();
      await Process.start('explorer.exe', [
        directory.absolute.path,
      ], mode: ProcessStartMode.detached);
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法打开工程目录，请检查输出路径。')));
      }
    }
  }

  Widget _copyCommand(BuildContext context, String label, String value) => Row(
    children: [
      Expanded(child: _field(label, value)),
      IconButton(
        tooltip: '复制$label',
        icon: const Icon(Icons.copy_outlined),
        onPressed: () async {
          try {
            await Clipboard.setData(ClipboardData(text: value));
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text('已复制$label')));
            }
          } on PlatformException {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('剪贴板不可用，请选中命令手动复制。')),
              );
            }
          }
        },
      ),
    ],
  );

  List<Widget> _attemptDetails(GenerationAttempt value) => [
    Text(
      '最近失败或取消：${value.title}',
      style: const TextStyle(fontWeight: FontWeight.w600),
    ),
    const SizedBox(height: 8),
    SelectableText('诊断：${value.message}'),
    Text(value.associationWith(blueprint)),
    Text(value.writeBoundary),
    const SizedBox(height: 12),
    _field('发生时设计', value.projectName),
    _field('发生时间', value.occurredAt.toLocal().toString()),
    _field('发生阶段', value.phase.label),
    if (!value.planOnly) _field('所选源码目录', value.repositoryDirectory ?? '尚未选择'),
    _field('所选输出目录', value.outputDirectory ?? '尚未选择'),
    if (value.diagnostics.isNotEmpty)
      ExpansionTile(
        title: const Text('技术诊断定位'),
        children: [
          for (final diagnostic in value.diagnostics)
            _field(diagnostic.code, diagnostic.path),
        ],
      ),
    const Text(
      '以上记录仅保留在本次会话；不会改写当前草稿的来源绑定。',
      style: TextStyle(fontSize: 12, height: 1.5),
    ),
  ];

  Widget _field(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: SelectableText(
      '$label：$value',
      style: const TextStyle(fontSize: 12),
    ),
  );
}

/// 单次只读比较，用户确认后再走正式生成和事务校验。
Future<bool> confirmProjectWrite(
  BuildContext context,
  ProjectWriteReport report,
) async {
  final rows = [
    for (final path in report.created) '新增  $path',
    for (final path in report.updated) '更新  $path',
    for (final path in report.removed) '移除  $path',
  ];
  return await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('确认工程文件变更'),
          content: SizedBox(
            width: 600,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(report.outputDirectory),
                Text(
                  '新增 ${report.created.length} · 更新 ${report.updated.length} · 移除 ${report.removed.length} · 保留 ${report.unchanged.length}',
                ),
                if (report.ownershipChanged) const Text('将同步更新文件归属清单。'),
                if (rows.isNotEmpty)
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: rows.length,
                      itemBuilder: (_, index) => Text(rows[index]),
                    ),
                  ),
                const Text('当前仅为预览。写入时会重新核对来源和受管文件。'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const ValueKey('confirm-project-write'),
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(report.noChanges ? '重新核对' : '确认写入'),
            ),
          ],
        ),
      ) ??
      false;
}

/// 跨会话仅展示写入事实，不提供自动重用目录或来源的操作。
class ArchivedReceiptCard extends StatelessWidget {
  final WriteReceipt receipt;
  final BlueprintDocument blueprint;

  const ArchivedReceiptCard({
    super.key,
    required this.receipt,
    required this.blueprint,
  });

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '上次写入 · ${receipt.planOnly ? "计划资料包" : "运行工程"} · 蓝图 ${receipt.schemaVersion}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            '${receipt.completedAt.toLocal().toString().split(".").first} · 新建 ${receipt.created} · 更新 ${receipt.updated} · 移除 ${receipt.removed} · 保留 ${receipt.unchanged}',
          ),
          Text(
            receipt.matches(blueprint)
                ? '对应当前设计。尚未复核文件、构建与运行。'
                : '当前设计已变化。此回执只对应之前写入的版本。',
          ),
        ],
      ),
    ),
  );
}
