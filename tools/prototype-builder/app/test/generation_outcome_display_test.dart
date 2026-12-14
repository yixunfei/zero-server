import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/blueprint_file_actions.dart';
import 'package:prototype_builder_app/blueprint_requirement_summary.dart';
import 'package:prototype_builder_app/generation_outcome.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/overview_panel.dart';
import 'package:prototype_builder_app/workflow_chrome.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

// 本文件模拟写入结果以验证UI接线，不宣称真实文件写入、构建或运行验收。
class _Store implements BlueprintStorePort {
  BlueprintDocument? saved;
  @override
  Future<BlueprintDocument?> load(String id) async => saved;
  @override
  Future<void> save(BlueprintDocument blueprint) async => saved = blueprint;
}

class _Picker implements BlueprintFilePickerPort {
  String? repository = 'K:/chosen-source';
  String? output = 'K:/chosen-output';
  Object? outputFailure;
  int repositorySelections = 0;
  int outputSelections = 0;
  @override
  Future<String?> chooseBlueprintToOpen() async => 'design.json';
  @override
  Future<String?> chooseJsonToSave(String suggestedName) async => null;
  @override
  Future<String?> chooseOutputDirectory() async {
    outputSelections++;
    if (outputFailure != null) throw outputFailure!;
    return output;
  }

  @override
  Future<String?> chooseRepositoryDirectory() async {
    repositorySelections++;
    return repository;
  }
}

class _DelayedPicker extends _Picker {
  Completer<String?>? pendingImport;
  Completer<String?>? pendingExport;
  int imports = 0;
  int exports = 0;

  @override
  Future<String?> chooseBlueprintToOpen() {
    imports++;
    return pendingImport?.future ?? super.chooseBlueprintToOpen();
  }

  @override
  Future<String?> chooseJsonToSave(String suggestedName) {
    exports++;
    return pendingExport?.future ?? super.chooseJsonToSave(suggestedName);
  }
}

class _Files implements JsonFileAccessPort {
  final BlueprintDocument blueprint;
  _Files(this.blueprint);
  @override
  Future<String> read(String path) async =>
      const BlueprintCodec().encode(blueprint);
  @override
  Future<void> write(String path, String contents) async =>
      throw StateError('UI display test does not write files');
}

class _Generator extends RepositoryGenerationService {
  @override
  Future<RepositorySourceReview> reviewServiceSource({
    required String repositoryRoot,
    required BlueprintDocument blueprint,
    required CatalogSnapshot catalog,
  }) async {
    final input = const ServiceSourceReviewPreparation().unbound(blueprint);
    final candidate = const RepositoryImplementationBinding().bind(
      input,
      ArtifactSource(
        kind: SourceKind.local,
        id: 'repository.working-tree',
        version: '0.1.2-SNAPSHOT',
        digest: 'a' * 64,
        license: 'MIT',
        relativeRoot: 'vendor',
        metadata: const {'manifest': 'reports/repository-source.json'},
      ),
    );
    return RepositorySourceReview(
      original: blueprint,
      candidate: candidate,
      modules: ['zero-core'],
    );
  }

  @override
  Future<ProjectWriteReport> preview({
    required String repositoryRoot,
    required String outputDirectory,
    required BlueprintDocument blueprint,
    required CatalogSnapshot catalog,
  }) async => ProjectWriteReport(
    outputDirectory: outputDirectory,
    previewId: 'reviewed-id',
    created: const ['README.md'],
    updated: [
      ServiceAssemblyPlan.resolve(
        blueprint,
      ).deliveries.first.binding.generatedFiles.first,
    ],
    removed: const ['old-file.java'],
    unchanged: const ['other.java'],
  );

  String? confirmation;
  @override
  RepositoryGenerationService forConfirmedPreview(String previewId) {
    confirmation = previewId;
    return this;
  }

  final calls = <BlueprintDocument>[];
  final directories = <GenerationDirectories>[];
  String actualOutput = 'K:/actual-output';
  Object? error;
  Completer<ProjectWriteReport>? pending;
  @override
  Future<ProjectWriteReport> generate({
    required String repositoryRoot,
    required String outputDirectory,
    required BlueprintDocument blueprint,
    required CatalogSnapshot catalog,
  }) async {
    calls.add(blueprint);
    directories.add((repository: repositoryRoot, output: outputDirectory));
    if (error != null) throw error!;
    if (pending != null) return pending!.future;
    return ProjectWriteReport(
      outputDirectory: actualOutput,
      created: const ['README.md', 'blueprint.json'],
      updated: const ['application.properties'],
      removed: const ['old-contribution.java'],
    );
  }
}

class _PlanWriter implements ProjectWriterPort {
  @override
  Future<ProjectWriteReport> write(
    String outputDirectory,
    GeneratedProject project,
  ) async => ProjectWriteReport(
    outputDirectory: outputDirectory,
    created: project.files.map((file) => file.path).toList(),
  );
}

BlueprintDocument _design() {
  const editing = ServiceDesignEditing();
  var blueprint = BlueprintDocument(
    project: const ProjectSpec(id: 'town-display', name: '城镇服务'),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
          .copyWith(
            onlineCapabilities: [
              OnlineCapability.userData,
              OnlineCapability.statePush,
            ],
          )
          .toJson(),
    },
  );
  blueprint = editing.save(
    blueprint,
    ServiceDesign(
      role: const BlueprintObject(
        id: 'service.town',
        kind: 'role',
        name: 'town',
        scope: ScopeKind.role,
      ),
      location: ServiceRuntimeLocation.server,
      features: [OnlineCapability.userData, OnlineCapability.statePush],
    ),
  );
  blueprint = editing.addDefaultDataDomain(blueprint, 'service.town');
  blueprint = editing.placeInProcess(
    blueprint,
    roleId: 'service.town',
    processId: 'town.main',
  );
  return editing.configureEndpoint(
    blueprint,
    roleId: 'service.town',
    transport: 'tcp',
    enabled: true,
  );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _stage(WidgetTester tester, String label) => _tap(
  tester,
  find.descendant(
    of: find.byType(WorkbenchSidebar),
    matching: find.text(label),
  ),
);

Future<void> _show(
  WidgetTester tester, {
  required _Generator generator,
  _Generator? regenerator,
  required _Picker picker,
  required _Store store,
}) async {
  tester.view.physicalSize = const Size(1500, 1150);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    PrototypeBuilderApp(
      fileActions: BlueprintFileActions(
        store: store,
        filePicker: picker,
        files: _Files(_design()),
      ),
      repositoryGenerator: generator,
      repositoryRegenerator: regenerator,
      planOnlyGenerator: GeneratePlanOnlyProjectUseCase(
        renderer: const PlanOnlyProjectRenderer(),
        writer: _PlanWriter(),
      ),
    ),
  );
  await _tap(tester, find.byTooltip('导入蓝图 JSON'));
  await _stage(tester, '审查与生成');
}

Future<void> _review(WidgetTester tester) async {
  await _tap(tester, find.byKey(const ValueKey('review-service-source')));
  final apply = find.byKey(const ValueKey('apply-service-source-review'));
  if (apply.evaluate().isNotEmpty) await _tap(tester, apply);
}

Future<void> _generate(WidgetTester tester) async {
  if (find.text('等待来源审查').evaluate().isNotEmpty) await _review(tester);
  if (find.text('生成工程').evaluate().isEmpty) return;
  await _tap(tester, find.byKey(const ValueKey('review-generate-project')));
  final confirm = find.byKey(const ValueKey('confirm-project-write'));
  if (confirm.evaluate().isNotEmpty) await _tap(tester, confirm);
}

Future<void> _exportBlueprintFromToolbar(WidgetTester tester) async {
  await _tap(tester, find.byTooltip('导出蓝图或目录'));
  await _tap(tester, find.text('蓝图与组合报告'));
}

BlueprintDocument _current(WidgetTester tester) =>
    tester.widget<WorkbenchSidebar>(find.byType(WorkbenchSidebar)).blueprint;

void main() {
  testWidgets('预览可按服务和变更检索，取消不写入，确认沿用原预览标识', (tester) async {
    final generator = _Generator();
    await _show(
      tester,
      generator: generator,
      picker: _Picker(),
      store: _Store(),
    );
    await _review(tester);
    final generate = find.byKey(const ValueKey('review-generate-project'));
    await _tap(tester, generate);
    final search = find.byKey(const ValueKey('write-search'));
    expect(find.text('old-file.java'), findsOneWidget);
    await tester.enterText(search, 'SERVICE.TOWN');
    await tester.pumpAndSettle();
    expect(find.text('显示 1 项'), findsOneWidget);
    expect(find.text('old-file.java'), findsNothing);
    await tester.enterText(search, 'other.java');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的文件'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('write-filter')));
    await _tap(tester, find.text('保留').last);
    expect(find.byKey(const ValueKey('write-file:other.java')), findsOneWidget);
    expect(find.textContaining('筛选隐藏了 1 项移除操作'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('reset-write-filters')));
    expect(find.text('old-file.java'), findsOneWidget);
    expect(find.textContaining('筛选隐藏了'), findsNothing);
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    await _tap(tester, find.byKey(const ValueKey('cancel-project-write')));
    expect(generator.calls, isEmpty);
    expect(generator.confirmation, isNull);
    expect(find.text('已取消本次预览，没有写入工程文件。'), findsOneWidget);
    await _generate(tester);
    expect(generator.confirmation, 'reviewed-id');
    expect(generator.calls, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('复用显示实际运行目录，跳过两个选择器并读取当前设计', (tester) async {
    final picker = _Picker()..output = 'K:/plan-output';
    final generator = _Generator();
    final regenerator = _Generator();
    final reuse = find.byKey(const ValueKey('review-regenerate-project'));
    await _show(
      tester,
      generator: generator,
      regenerator: regenerator,
      picker: picker,
      store: _Store(),
    );
    expect(reuse, findsNothing);
    await _tap(tester, find.text('导出计划资料包'));
    expect(reuse, findsNothing);
    picker.output = 'K:/chosen-output';
    await _generate(tester);

    await _stage(tester, '需求与运行边界');
    await tester.enterText(find.widgetWithText(TextField, '项目名称'), '改线后的设计');
    await _stage(tester, '审查与生成');
    picker.output = 'K:/plan-output';
    await _tap(tester, find.text('导出计划资料包'));
    expect(find.text('源码  K:/chosen-source'), findsOneWidget);
    expect(find.text('输出  K:/actual-output'), findsOneWidget);
    expect((picker.repositorySelections, picker.outputSelections), (1, 3));

    expect(tester.widget<FilledButton>(reuse).onPressed, isNull);
    await _review(tester);
    await _tap(tester, reuse);
    await _tap(tester, find.byKey(const ValueKey('confirm-project-write')));
    expect((picker.repositorySelections, picker.outputSelections), (2, 3));
    expect(generator.calls, hasLength(1));
    expect(regenerator.confirmation, 'reviewed-id');
    expect(regenerator.calls.single.project.name, '改线后的设计');
    expect(regenerator.directories.single, (
      repository: 'K:/chosen-source',
      output: 'K:/actual-output',
    ));
    expect(tester.takeException(), isNull);
  });

  testWidgets('复用失败保留成功结果和目标，重选成功更新路径，重新导入清除目标', (tester) async {
    const missing = ProjectGenerationFailureKind.managedOutputMissing;
    final picker = _Picker();
    final generator = _Generator();
    final regenerator = _Generator()
      ..error = const ProjectGenerationException(
        'private detail',
        failureKind: missing,
      );
    final reuse = find.byKey(const ValueKey('review-regenerate-project'));
    await _show(
      tester,
      generator: generator,
      regenerator: regenerator,
      picker: picker,
      store: _Store(),
    );
    await _generate(tester);
    await _tap(tester, reuse);
    await _tap(tester, find.byKey(const ValueKey('confirm-project-write')));
    expect((picker.repositorySelections, picker.outputSelections), (1, 1));
    await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
    expect(find.text('诊断：${missing.summary}。'), findsOneWidget);
    expect(find.text('发生阶段：生成与写入'), findsOneWidget);
    expect(find.text('所选源码目录：K:/chosen-source'), findsWidgets);
    expect(find.text('所选输出目录：K:/actual-output'), findsOneWidget);
    expect(find.textContaining('private detail'), findsNothing);
    expect(find.text('运行工程源码已写入'), findsWidgets);
    await _tap(tester, find.text('关闭'));
    expect(reuse, findsOneWidget);

    picker.repository = 'K:/alternate-source';
    picker.output = 'K:/alternate-output';
    generator.actualOutput = 'K:/canonical-alternate-output';
    await _review(tester);
    await _generate(tester);
    expect((picker.repositorySelections, picker.outputSelections), (2, 2));
    expect(find.text('源码  K:/alternate-source'), findsOneWidget);
    expect(find.text('输出  K:/canonical-alternate-output'), findsOneWidget);
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, find.text('替换当前设计'));
    await _stage(tester, '审查与生成');
    expect(reuse, findsNothing);
    expect(find.byTooltip('最近生成结果（本次会话）'), findsOneWidget);
  });

  test('三个统计口径独立，文字确认、本地多模块分配与未知导入不互相冒充', () {
    final base = _design();
    final blueprint = BlueprintDocument.fromJson({
      ...base.toJson(),
      'requirements': const RequirementGraph(
        nodes: [
          RequirementNode(
            id: 'text.confirmed',
            description: '一个文字需求',
            decision: DecisionState.confirmed,
          ),
          RequirementNode(id: 'text.pending', description: '另一个文字需求'),
        ],
      ).toJson(),
      'architecture': {
        ...base.architecture.toJson(),
        'roles': [
          ...base.architecture.roles.map((role) => role.toJson()),
          for (final id in ['local.first', 'local.second'])
            ServiceDesign(
              role: BlueprintObject(
                id: id,
                kind: 'role',
                name: id,
                scope: ScopeKind.role,
              ),
              location: ServiceRuntimeLocation.local,
              features: [OnlineCapability.userData],
            ).toRole().toJson(),
        ],
      },
    });
    final counts = BlueprintRequirementSummary.fromBlueprint(blueprint);
    expect(counts.online, '2 项');
    expect(counts.text, '2 条 · 1 条已确认');
    expect(counts.local, '1 种');
    expect(counts.localAssignments, 2);
    final unknown = BlueprintDocument.fromJson({
      ...blueprint.toJson(),
      'extensions': {
        RuntimeBoundary.extensionKey: {'unknown': 'untrusted'},
      },
      'architecture': {
        ...blueprint.architecture.toJson(),
        'roles': [
          {
            ...blueprint.architecture.roles.first.toJson(),
            'attributes': {
              'runtimeLocation': 'unknown',
              'serviceFeatures': ['unknown'],
            },
          },
        ],
      },
    });
    final invalid = BlueprintRequirementSummary.fromBlueprint(unknown);
    expect(invalid.online, '待修正');
    expect(invalid.local, contains('有待修正服务'));
    expect(invalid.explanation, isNot(contains('untrusted')));
    expect(
      BlueprintRequirementSummary.fromBlueprint(
        const BlueprintDocument(
          project: ProjectSpec(id: 'legacy', name: '旧设计'),
        ),
      ).online,
      '未声明',
    );
  });

  testWidgets('页头与右侧分别显示在线和文字需求，不把两在线需求显示成零需求', (tester) async {
    await _show(
      tester,
      generator: _Generator(),
      picker: _Picker(),
      store: _Store(),
    );
    final header = find.byType(WorkbenchHeader);
    expect(
      find.descendant(of: header, matching: find.text('在线需求 2 项')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: header, matching: find.text('文字需求 0 条 · 0 条已确认')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: header, matching: find.text('本地能力 0 种')),
      findsOneWidget,
    );
    final overview = find.byType(OverviewPanel);
    expect(
      find.descendant(of: overview, matching: find.text('在线需求')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: overview, matching: find.text('2 项')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: overview, matching: find.text('文字需求')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: overview, matching: find.text('0 条 · 0 条已确认')),
      findsOneWidget,
    );
    expect(find.text('0 条 · 0 已确认'), findsNothing);
    expect(find.text('计划资料包文件预览'), findsOneWidget);
    expect(find.text('生成文件预览'), findsNothing);
    expect(find.textContaining('不是运行工程的完整文件清单'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('成功模拟写入后通知消失仍可查结果，返回改设计标旧且草稿无暗中来源绑定', (tester) async {
    final generator = _Generator();
    final store = _Store();
    await _show(tester, generator: generator, picker: _Picker(), store: store);
    expect(_current(tester).artifacts, isEmpty);
    await _review(tester);
    final before = const BlueprintCodec().encode(_current(tester));
    await _generate(tester);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(GenerationOutcomeSummary), findsOneWidget);
    expect(find.text('新建 2 个 · 更新 1 个 · 移除 1 个'), findsOneWidget);
    tester.view.physicalSize = const Size(800, 900);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
    expect(find.text('所选源码目录：K:/chosen-source'), findsOneWidget);
    expect(find.text('输出目录：K:/actual-output'), findsWidgets);
    expect(
      find.text('实际来源报告：K:/actual-output/reports/repository-source.json'),
      findsOneWidget,
    );
    expect(find.textContaining('构建与运行尚未验证'), findsWidgets);
    expect(find.textContaining('保留 0'), findsNothing);
    await _tap(tester, find.text('文件变更详情'));
    expect(find.text('移除：old-contribution.java'), findsOneWidget);
    await _tap(tester, find.text('关闭'));
    tester.view.physicalSize = const Size(1500, 1150);
    await tester.pumpAndSettle();
    expect(const BlueprintCodec().encode(_current(tester)), before);
    expect(_current(tester).artifacts.single.digest, 'a' * 64);
    await _tap(tester, find.widgetWithText(FilledButton, '保存草稿'));
    expect(const BlueprintCodec().encode(store.saved!), before);
    await _stage(tester, '需求与运行边界');
    await tester.enterText(find.widgetWithText(TextField, '项目名称'), '修改后的城镇');
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
    expect(find.text('旧结果：当前设计已变化，请重新审查并生成。'), findsOneWidget);
    expect(find.text('对应设计：城镇服务'), findsOneWidget);
    expect(find.text('对应当前设计；未重新核验输出目录。'), findsNothing);
    expect(generator.calls, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('无变更回执报告保留数量，随后能定位保留文件的冲突', (tester) async {
    const kept = 'src/main/java/Existing.java';
    final generator = _Generator()
      ..pending = (Completer<ProjectWriteReport>()
        ..complete(
          const ProjectWriteReport(
            outputDirectory: 'K:/actual-output',
            unchanged: ['blueprint.json', kept],
          ),
        ));
    await _show(
      tester,
      generator: generator,
      picker: _Picker(),
      store: _Store(),
    );
    await _generate(tester);
    final outcome = tester
        .widget<GenerationOutcomeSummary>(find.byType(GenerationOutcomeSummary))
        .outcome;
    expect(outcome.writeStatus, '运行工程已核对，无文件变更');
    expect(outcome.counts, '新建 0 个 · 更新 0 个 · 移除 0 个 · 保留 2 个');
    expect(outcome.blueprintPath, 'K:/actual-output/blueprint.json');
    expect(find.textContaining('运行工程已核对，无文件变更'), findsWidgets);
    generator.error = ProjectGenerationException.fileConflict(
      kind: ProjectGenerationFailureKind.managedFileModified,
      relativeFile: kept,
    );
    await _generate(tester);
    final attempt = tester
        .widget<GenerationAttemptSummary>(find.byType(GenerationAttemptSummary))
        .attempt;
    expect(attempt.message, contains('相关文件：$kept'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('取消或失败不伪造成功结果，后续失败保留此前成功写入记录', (tester) async {
    final generator = _Generator();
    final picker = _Picker()..repository = null;
    await _show(tester, generator: generator, picker: picker, store: _Store());
    await _generate(tester);
    expect(generator.calls, isEmpty);
    expect(find.byType(GenerationOutcomeSummary), findsNothing);
    expect(find.byType(GenerationAttemptSummary), findsOneWidget);
    expect(find.textContaining('已取消目录选择，尚未开始生成或写入'), findsWidgets);
    picker.repository = 'K:/chosen-source';
    generator.error = const ProjectGenerationException('输出目录已属于另一个项目，拒绝接管。');
    await _generate(tester);
    expect(find.textContaining('生成操作未能完成，请核对当前设计'), findsWidgets);
    expect(find.byType(GenerationOutcomeSummary), findsNothing);
    generator.error = null;
    await _generate(tester);
    final success = tester
        .widget<GenerationOutcomeSummary>(find.byType(GenerationOutcomeSummary))
        .outcome;
    expect(find.byType(GenerationAttemptSummary), findsNothing);
    generator.error = ProjectGenerationException.fileConflict(
      kind: ProjectGenerationFailureKind.managedFileRemovalConflict,
      relativeFile: 'README.md',
    );
    await _generate(tester);
    expect(find.text('生成失败：用户修改了生成文件，拒绝删除。相关文件：README.md'), findsOneWidget);
    expect(find.text('最近成功写入（历史记录）'), findsOneWidget);
    expect(
      tester
          .widget<GenerationOutcomeSummary>(
            find.byType(GenerationOutcomeSummary),
          )
          .outcome,
      same(success),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('受管拒绝通知消失仍可复核，历史成功与设计变更分开，修复成功才清除失败', (tester) async {
    final generator = _Generator();
    await _show(
      tester,
      generator: generator,
      picker: _Picker(),
      store: _Store(),
    );
    await _generate(tester);
    final success = tester
        .widget<GenerationOutcomeSummary>(find.byType(GenerationOutcomeSummary))
        .outcome;
    generator.error = ProjectGenerationException.fileConflict(
      kind: ProjectGenerationFailureKind.managedFileRemovalConflict,
      relativeFile: 'README.md',
    );
    final beforeFailure = DateTime.now();
    await _generate(tester);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    final attempt = tester
        .widget<GenerationAttemptSummary>(find.byType(GenerationAttemptSummary))
        .attempt;
    expect(attempt.cancelled, isFalse);
    expect(attempt.phase, GenerationAttemptPhase.generation);
    expect(attempt.diagnostics, [
      (
        code: ProjectGenerationFailureKind.managedFileRemovalConflict.code,
        path: 'README.md',
      ),
    ]);
    expect(attempt.occurredAt.isBefore(beforeFailure), isFalse);
    expect(attempt.occurredAt.isAfter(DateTime.now()), isFalse);
    await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
    expect(find.text('诊断：用户修改了生成文件，拒绝删除。相关文件：README.md'), findsOneWidget);
    expect(find.text('所选输出目录：K:/chosen-output'), findsOneWidget);
    expect(find.text('输出目录：K:/actual-output'), findsWidgets);
    expect(find.textContaining('不能由这条失败判断文件是否已改变'), findsWidgets);
    expect(find.text('最近成功写入（历史记录）'), findsWidgets);
    await _tap(tester, find.text('关闭'));
    await _stage(tester, '需求与运行边界');
    await tester.enterText(find.widgetWithText(TextField, '项目名称'), '拒绝之后的新设计');
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
    expect(find.text('旧记录：当前设计已变化，以下诊断对应发生时的设计。'), findsOneWidget);
    expect(find.text('发生时设计：城镇服务'), findsOneWidget);
    expect(find.text('旧结果：当前设计已变化，请重新审查并生成。'), findsOneWidget);
    await _tap(tester, find.text('关闭'));
    generator.error = null;
    await _stage(tester, '审查与生成');
    await _generate(tester);
    expect(find.byType(GenerationAttemptSummary), findsNothing);
    final repaired = tester.widget<GenerationOutcomeSummary>(
      find.byType(GenerationOutcomeSummary),
    );
    expect(repaired.historical, isFalse);
    expect(repaired.outcome, isNot(same(success)));
    expect(repaired.outcome.projectName, '拒绝之后的新设计');
    expect(_current(tester).artifacts.single.digest, 'a' * 64);
    expect(tester.takeException(), isNull);
  });

  testWidgets('最近生成诊断显示 writer 确认的回滚结果和处理步骤', (tester) async {
    final generator = _Generator();
    await _show(
      tester,
      generator: generator,
      picker: _Picker(),
      store: _Store(),
    );
    for (final recovery in ProjectWriteRecovery.values) {
      generator.error = ProjectGenerationException(
        'token=never-store-recovery-detail',
        writeRecovery: recovery,
      );
      await _generate(tester);
      expect(find.text(recovery.summary), findsWidgets);
      await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
      expect(find.text(recovery.summary), findsWidgets);
      expect(find.textContaining('never-store-recovery-detail'), findsNothing);
      expect(find.textContaining('不能由这条失败判断文件是否已改变'), findsNothing);
      await _tap(tester, find.text('关闭'));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('普通异常及任意共享message不保留秘密，未知受管路径不回显载荷', (tester) async {
    final generator = _Generator()
      ..error = StateError('Authorization: Bearer never-store-this-payload');
    await _show(
      tester,
      generator: generator,
      picker: _Picker(),
      store: _Store(),
    );
    await _generate(tester);
    await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
    expect(find.textContaining('never-store-this-payload'), findsNothing);
    expect(find.textContaining('Bad state'), findsNothing);
    expect(find.textContaining('生成操作未能完成，请核对当前设计'), findsWidgets);
    expect(find.text('本次会话尚无成功写入记录。'), findsOneWidget);
    await _tap(tester, find.text('关闭'));
    generator.error = const ProjectGenerationException(
      'password=never-store-typed-message',
    );
    await _generate(tester);
    expect(find.textContaining('never-store-typed-message'), findsNothing);
    generator.error = const ProjectGenerationException(
      '用户修改了生成文件，拒绝覆盖：token=never-store-path',
    );
    await _generate(tester);
    expect(find.textContaining('never-store-path'), findsNothing);
    final attempt = tester
        .widget<GenerationAttemptSummary>(find.byType(GenerationAttemptSummary))
        .attempt;
    expect(attempt.message, '生成操作未能完成，请核对当前设计、所选目录、访问权限和文件占用。');
    expect(attempt.diagnostics, isEmpty);
    generator.error = const ProjectGenerationException(
      'token=never-store-typed-payload',
      failureKind: ProjectGenerationFailureKind.managedFileModified,
      relatedFile: 'token=never-store-related-file',
    );
    await _generate(tester);
    expect(find.textContaining('never-store'), findsNothing);
    final typed = tester
        .widget<GenerationAttemptSummary>(find.byType(GenerationAttemptSummary))
        .attempt;
    expect(
      typed.message,
      '${ProjectGenerationFailureKind.managedFileModified.summary}。请根据输出目录的文件归属清单核对。',
    );
    expect(typed.diagnostics, [
      (
        code: ProjectGenerationFailureKind.managedFileModified.code,
        path: '未提供可安全展示的文件位置',
      ),
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('源码或输出选择取消保留已知路径，资料包选择器异常也进入安全持久诊断', (tester) async {
    final picker = _Picker()..repository = null;
    final generator = _Generator();
    await _show(tester, generator: generator, picker: picker, store: _Store());
    await _generate(tester);
    await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
    expect(find.text('所选源码目录：尚未选择'), findsOneWidget);
    expect(find.text('所选输出目录：尚未选择'), findsOneWidget);
    expect(find.text('发生阶段：选择源码目录'), findsOneWidget);
    await _tap(tester, find.text('关闭'));
    picker.repository = 'K:/chosen-source';
    picker.output = null;
    await _generate(tester);
    await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
    expect(find.text('所选源码目录：K:/chosen-source'), findsOneWidget);
    expect(find.text('所选输出目录：尚未选择'), findsOneWidget);
    expect(find.text('发生阶段：选择输出目录'), findsOneWidget);
    await _tap(tester, find.text('关闭'));
    picker.outputFailure = const FormatException('untrusted-picker-payload');
    await _tap(tester, find.text('导出计划资料包'));
    await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
    expect(find.text('最近失败或取消：资料包导出失败'), findsOneWidget);
    expect(find.textContaining('untrusted-picker-payload'), findsNothing);
    expect(find.textContaining('本次尚未进入生成与写入阶段'), findsWidgets);
    expect(find.textContaining('所选源码目录：'), findsNothing);
    expect(generator.calls, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('文件选择等待期间导出取消保持原设计并恢复导入', (tester) async {
    final picker = _DelayedPicker()..repository = null;
    final generator = _Generator();
    await _show(tester, generator: generator, picker: picker, store: _Store());
    final original = _current(tester);
    final export = picker.pendingExport = Completer<String?>();
    final pendingImport = picker.pendingImport = Completer<String?>();
    await _exportBlueprintFromToolbar(tester);
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _generate(tester);
    final requestsWhileExporting = (
      picker.imports,
      picker.exports,
      picker.repositorySelections,
    );
    export.complete(null);
    pendingImport.complete(null);
    picker.pendingImport = null;
    await tester.pumpAndSettle();

    expect(requestsWhileExporting, (1, 1, 0));
    expect(_current(tester), same(original));
    expect(generator.calls, isEmpty);
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    expect(picker.imports, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('文件选择等待期间导入异常后恢复重审与资料包选择', (tester) async {
    final picker = _DelayedPicker()
      ..repository = null
      ..output = null;
    final generator = _Generator();
    await _show(tester, generator: generator, picker: picker, store: _Store());
    final original = _current(tester);
    final pendingImport = picker.pendingImport = Completer<String?>();
    final review = find.byKey(const ValueKey('review-service-source'));
    final plan = find.text('导出计划资料包');
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, review);
    await _tap(tester, plan);
    await _exportBlueprintFromToolbar(tester);
    final requestsWhileImporting = (
      picker.exports,
      picker.repositorySelections,
      picker.outputSelections,
    );
    pendingImport.completeError(const FormatException('picker failure'));
    await tester.pumpAndSettle();

    expect(requestsWhileImporting, (0, 0, 0));
    expect(_current(tester), same(original));
    expect(find.textContaining('导入失败'), findsOneWidget);
    await _tap(tester, review);
    await _tap(tester, plan);
    expect((picker.repositorySelections, picker.outputSelections), (1, 1));
    expect(generator.calls, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('失败的技术定位只复制共享准入code和path，不保存任意解释或请求载荷', (tester) async {
    final invalid = const ServiceDesignEditing().configureEndpoint(
      _design(),
      roleId: 'service.town',
      transport: 'tcp',
      enabled: true,
      port: -1,
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: invalid, catalog: builtInCatalog()),
    );
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: invalid,
      plan: plan,
    );
    final diagnostic = readiness.blockers
        .map((issue) => issue.diagnostic)
        .whereType<Diagnostic>()
        .first;
    final generator = _Generator()
      ..error = ProjectGenerationException(
        'never-store-request-payload',
        readiness: readiness,
      );
    await _show(
      tester,
      generator: generator,
      picker: _Picker(),
      store: _Store(),
    );
    await _generate(tester);
    await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
    expect(find.textContaining('never-store-request-payload'), findsNothing);
    expect(find.text('诊断：当前设计未满足生成条件，请到“审查与生成”处理阻断项。'), findsOneWidget);
    await _tap(tester, find.text('技术诊断定位'));
    expect(find.text('${diagnostic.code}：${diagnostic.path}'), findsWidgets);
    final attempt = tester
        .widget<GenerationAttemptSummary>(find.byType(GenerationAttemptSummary))
        .attempt;
    expect(
      attempt.diagnostics,
      contains((code: diagnostic.code, path: diagnostic.path)),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('仓库来源漂移展示固定诊断和蓝图位置', (tester) async {
    const kind = ProjectGenerationFailureKind.repositorySourceChanged;
    final generator = _Generator()
      ..error = const ProjectGenerationException(
        'untrusted-repository-path',
        failureKind: kind,
      );
    await _show(
      tester,
      generator: generator,
      picker: _Picker(),
      store: _Store(),
    );
    await _generate(tester);
    await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
    expect(find.text('诊断：${kind.summary}。'), findsOneWidget);
    expect(find.textContaining('untrusted-repository-path'), findsNothing);
    await _tap(tester, find.text('技术诊断定位'));
    expect(find.text('${kind.code}：/artifacts'), findsWidgets);
  });

  testWidgets('异步写入期间修改设计，结果仍对应调用时快照并标旧', (tester) async {
    final generator = _Generator()..pending = Completer<ProjectWriteReport>();
    await _show(
      tester,
      generator: generator,
      picker: _Picker(),
      store: _Store(),
    );
    await _generate(tester);
    await _stage(tester, '需求与运行边界');
    await tester.enterText(find.widgetWithText(TextField, '项目名称'), '写入期间修改');
    generator.pending!.complete(
      const ProjectWriteReport(outputDirectory: 'K:/initial-design-result'),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
    expect(find.text('旧结果：当前设计已变化，请重新审查并生成。'), findsOneWidget);
    expect(find.text('对应设计：城镇服务'), findsOneWidget);
    expect(_current(tester).project.name, '写入期间修改');
    expect(_current(tester).artifacts.single.digest, 'a' * 64);
    expect(tester.takeException(), isNull);
  });

  test('房间工程生成及再生成均使用实际写入的蓝图路径', () {
    for (final report in const [
      ProjectWriteReport(
        outputDirectory: 'K:/room',
        created: ['plans/blueprint.json'],
      ),
      ProjectWriteReport(
        outputDirectory: 'K:/room',
        updated: ['plans/blueprint.json'],
      ),
    ]) {
      final outcome = GenerationOutcome(
        blueprint: _design(),
        report: report,
        repositoryDirectory: 'K:/source',
        planOnly: false,
        completedAt: DateTime.utc(2026, 11, 8),
      );
      expect(outcome.blueprintPath, 'K:/room/plans/blueprint.json');
    }
  });

  testWidgets('资料包结果明确不含运行源码且复核路径指向真实计划蓝图位置', (tester) async {
    final generator = _Generator();
    await _show(
      tester,
      generator: generator,
      picker: _Picker(),
      store: _Store(),
    );
    await _tap(tester, find.text('导出计划资料包'));
    await _tap(tester, find.byTooltip('最近生成结果（本次会话）'));
    expect(find.text('计划资料包已导出'), findsWidgets);
    expect(find.text('资料包用于设计审阅，构建与运行需生成独立工程。'), findsWidgets);
    expect(
      find.text('对应蓝图：K:/chosen-output/plans/blueprint.json'),
      findsOneWidget,
    );
    expect(find.textContaining('所选源码目录：'), findsNothing);
    expect(find.textContaining('实际来源报告：'), findsNothing);
    expect(find.text('运行工程源码已写入'), findsNothing);
    expect(generator.calls, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
