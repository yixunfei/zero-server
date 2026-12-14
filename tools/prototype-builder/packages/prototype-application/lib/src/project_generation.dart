import 'dart:convert';

import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'generation_readiness.dart';
import 'composition.dart';
import 'planning_files.dart';

class GeneratedProjectFile {
  final String path;
  final String contents;
  final FileOwner owner;
  final String sourceRef;
  final List<String> requirementRefs;

  const GeneratedProjectFile({
    required this.path,
    required this.contents,
    this.owner = FileOwner.generated,
    required this.sourceRef,
    this.requirementRefs = const [],
  });
}

class GeneratedProject {
  final String projectId;
  final String profileId;
  final List<GeneratedProjectFile> files;

  const GeneratedProject({
    required this.projectId,
    required this.profileId,
    required this.files,
  });
}

class ProjectWriteReport {
  final String outputDirectory;

  /// 本次新增的受管路径。
  final List<String> created;

  /// 本次改写内容或恢复缺失文件的既有受管路径。
  final List<String> updated;

  /// 本次移出清单的旧路径。仍存在的旧文件随事务移除。
  final List<String> removed;

  /// 已核对内容并原位保留的受管文件。
  final List<String> unchanged;

  /// 本次是否创建或更新了内部所有权清单。
  final bool ownershipChanged;

  /// 只读预览的内容标识。确认时由写入端重新计算，不能替代来源和归属检查。
  final String? previewId;

  const ProjectWriteReport({
    required this.outputDirectory,
    this.created = const [],
    this.updated = const [],
    this.removed = const [],
    this.unchanged = const [],
    this.ownershipChanged = false,
    this.previewId,
  });

  /// 本次核对的受管文件与归属均保持原样。
  bool get noChanges =>
      unchanged.isNotEmpty &&
      created.isEmpty &&
      updated.isEmpty &&
      removed.isEmpty &&
      !ownershipChanged;
}

abstract interface class ProjectRendererPort {
  GeneratedProject render(
    BlueprintDocument blueprint,
    CompositionPlan plan,
    CatalogSnapshot catalog,
  );
}

abstract interface class ProjectWriterPort {
  Future<ProjectWriteReport> write(
    String outputDirectory,
    GeneratedProject project,
  );
}

/// Writes a reviewable plan bundle without claiming that a runnable server
/// implementation exists for every contract in the blueprint.
class GeneratePlanOnlyProjectUseCase {
  /// 纯 Dart renderer；不负责写盘或执行外部命令。
  final ProjectRendererPort renderer;

  /// 统一的安全文件写入边界。
  final ProjectWriterPort writer;

  /// 每次导出重新计算，避免使用过期审阅结果。
  final PrototypeComposer composer;

  const GeneratePlanOnlyProjectUseCase({
    required this.renderer,
    required this.writer,
    this.composer = const PrototypeComposer(),
  });

  /// 生成并写入任意蓝图的 plan-only 资料包；不声称服务端可运行。
  /// 输入不变，诊断保留在资料包内；文件、并发和回滚由 writer 管理。
  Future<ProjectWriteReport> generate({
    required BlueprintDocument blueprint,
    required CatalogSnapshot catalog,
    required String outputDirectory,
  }) async {
    final plan = composer.compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    final project = renderer.render(blueprint, plan, catalog);
    if (project.profileId != planOnlyProfileId ||
        project.projectId != blueprint.project.id) {
      throw const ProjectGenerationException(
        'plan-only renderer 返回了错误的 profile。',
      );
    }
    if (project.files.isEmpty ||
        project.files.any((file) => file.owner != FileOwner.generated)) {
      throw const ProjectGenerationException(
        'plan-only 计划只能写入明确归生成器所有的文件。',
      );
    }
    _validateDelivery(plan, project);
    return writer.write(outputDirectory, project);
  }

  /// 逐项核对已有计划资料清单；保持缺口报告可导出，但拒绝残缺或失去追踪的资料。
  /// 纯计算，不修改输入；内容/来源/需求归属不一致时抛出生成异常。
  void _validateDelivery(CompositionPlan plan, GeneratedProject project) {
    final files = {for (final file in project.files) file.path: file};
    if (files.length != project.files.length ||
        files.length != plan.generation.files.length) {
      throw const ProjectGenerationException('plan-only 交付文件数量不符或存在重复路径。');
    }
    for (final expected in plan.generation.files) {
      final actual = files[expected.path];
      if (actual == null || actual.contents.trim().isEmpty) {
        throw ProjectGenerationException(
            'plan-only 承诺的资料未生成或为空：' + expected.path);
      }
      final requirements = actual.requirementRefs.toSet();
      final expectedRequirements = expected.requirementRefs.toSet();
      if (actual.owner != expected.owner ||
          actual.sourceRef != expected.sourceRef ||
          requirements.length != actual.requirementRefs.length ||
          requirements.length != expectedRequirements.length ||
          !requirements.containsAll(expectedRequirements)) {
        throw ProjectGenerationException(
            'plan-only 资料来源或需求归属与计划不符：' + expected.path);
      }
    }
  }
}

/// 来源与文件保护失败的共享语义；入口使用稳定代码与固定说明。
/// 只表达拒绝原因，不据此推断完整事务状态、回滚结果或目录是否仍未变化。
enum ProjectGenerationFailureKind {
  targetNotRegular('GENERATION-TARGET-NOT-REGULAR', '目标不是普通文件'),
  unownedTarget('GENERATION-TARGET-NOT-OWNED', '目标文件不归生成器所有，拒绝覆盖'),
  managedFileModified('GENERATION-MANAGED-FILE-MODIFIED', '用户修改了生成文件，拒绝覆盖'),
  ownedTargetNotRegular('GENERATION-OWNED-TARGET-NOT-REGULAR', '已登记文件变成非普通文件'),
  managedFileRemovalConflict(
      'GENERATION-MANAGED-FILE-REMOVAL-CONFLICT', '用户修改了生成文件，拒绝删除'),
  repositorySourceChanged('GENERATION-REPOSITORY-SOURCE-CHANGED',
      '已保存的仓库来源与当前源码不一致，请重新审查实现来源；不能自动更新快照', '/artifacts'),
  repositoryBindingsChanged('GENERATION-REPOSITORY-BINDINGS-CHANGED',
      '已保存的实现绑定与当前生成规则不一致，请重新审查实现来源；不能自动替换或补全', '/bindings'),
  previewChanged(
      'GENERATION-PREVIEW-CHANGED', '预览已过期，输出目录、受管文件或生成内容有变化。请重新预览并确认'),
  outputLockUnavailable(
      'GENERATION-OUTPUT-LOCK-UNAVAILABLE', '无法独占输出目录。若有生成正在进行，请稍后重试'),
  managedOutputMissing(
      'GENERATION-MANAGED-OUTPUT-MISSING', '上次输出目录已无受管工程。请重新选择源码与输出目录');

  const ProjectGenerationFailureKind(this.code, this.summary,
      [this.blueprintPath]);

  final String code;
  final String summary;
  final String? blueprintPath;
}

/// 本次 writer 已确认的文件变更恢复结果，独立于生成失败的原因。
enum ProjectWriteRecovery {
  rolledBack('已回滚本次生成的文件变更。排除写入失败原因后可重试。'),
  manualRecoveryRequired(
      '回滚未完成。请先备份整个输出目录，再核对 .prototype-builder 下保留的 .backup.* 和 .staging.*。');

  const ProjectWriteRecovery(this.summary);

  final String summary;
}

class ProjectGenerationException implements Exception {
  final String message;

  /// 准入失败时保留共享检查结果，技术定位读取原诊断；其他阶段不伪造准入结果。
  final GenerationReadiness? readiness;

  /// 仅在明确的保护抛出点赋值；未分类错误保留为空，不能由 message 推导。
  final ProjectGenerationFailureKind? failureKind;

  /// writer 验证后的工程相对路径。入口应按自身可信路径边界决定是否显示。
  final String? relatedFile;

  /// 未进入已知回滚分支时为空。
  final ProjectWriteRecovery? writeRecovery;

  const ProjectGenerationException(this.message,
      {this.readiness, this.failureKind, this.relatedFile, this.writeRecovery});

  /// 保留旧 message 供现有调用方读取；新入口通过共享类型获取安全展示语义。
  factory ProjectGenerationException.fileConflict({
    required ProjectGenerationFailureKind kind,
    required String relativeFile,
  }) =>
      ProjectGenerationException('${kind.summary}：$relativeFile',
          failureKind: kind, relatedFile: relativeFile);

  /// 不接受任意调用方传入的摘要；只有共享类型的固定元数据可作为安全说明。
  String? get safeSummary => failureKind?.summary;

  @override
  String toString() => 'ProjectGenerationException: $message';
}

/// Generates only explicitly confirmed capability profiles with complete
/// requirement, contract, owner, and acceptance evidence.
class GeneratePrototypeProjectUseCase {
  /// 已注册 profile 到实现渲染器的绑定，未知 profile 必须拒绝。
  final Map<String, ProjectRendererPort> renderers;
  final ProjectWriterPort writer;

  const GeneratePrototypeProjectUseCase({
    required this.renderers,
    required this.writer,
  });

  Future<ProjectWriteReport> generate({
    required BlueprintDocument blueprint,
    required CompositionPlan plan,
    required CatalogSnapshot catalog,
    required String outputDirectory,
  }) async {
    // 运行生成与 plan-only 一样重新计算，调用方不能用旧计划授权新蓝图。
    final evaluation = const PrototypeComposer().evaluate(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    final currentPlan = evaluation.plan;
    if (jsonEncode(currentPlan.toJson()) != jsonEncode(plan.toJson())) {
      throw const ProjectGenerationException('蓝图或目录已变化，请重新审查生成计划。');
    }
    final readiness =
        const GenerationReadinessUseCase().checkEvaluation(evaluation);
    if (!readiness.ready) {
      throw ProjectGenerationException(readiness.blockers.first.message,
          readiness: readiness);
    }
    final selectedRenderer = renderers[readiness.profileId];
    final expectedProfile = readiness.profileId!;
    if (selectedRenderer == null) {
      throw const ProjectGenerationException(
        '当前环境尚未提供所选功能的代码生成器。',
      );
    }
    final project = selectedRenderer.render(blueprint, plan, catalog);
    if (project.profileId != expectedProfile) {
      throw const ProjectGenerationException(
        '代码生成器返回的工程类型与已确认的业务功能不一致。',
      );
    }
    _validateDelivery(blueprint, currentPlan, project);
    if (project.files.isEmpty ||
        project.files.any((file) => file.owner != FileOwner.generated)) {
      throw const ProjectGenerationException(
        '生成器只允许写入明确归生成器所有的文件。',
      );
    }
    return writer.write(outputDirectory, project);
  }

  /// 写盘前核对项目身份与已审查绑定；缺失实现不能靠报告宣称交付。
  /// 纯计算，不修改输入；失败包含契约和路径并抛出生成异常。
  void _validateDelivery(BlueprintDocument blueprint, CompositionPlan plan,
      GeneratedProject project) {
    if (project.projectId != blueprint.project.id) {
      throw const ProjectGenerationException('代码生成器返回的项目标识与当前蓝图不一致。');
    }
    final files = {for (final file in project.files) file.path: file};
    if (files.length != project.files.length) {
      throw const ProjectGenerationException('代码生成器返回了重复的文件路径。');
    }
    for (final binding in plan.bindings) {
      for (final path in binding.generatedFiles) {
        final file = files[path];
        if (file == null || file.contents.trim().isEmpty) {
          throw ProjectGenerationException(
              '实现绑定 ${binding.contractRef}（${binding.providerId}）承诺的文件未生成或为空：$path');
        }
      }
    }
  }
}
