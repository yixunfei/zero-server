import 'requirements_progressive_helpers.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_overview.dart';
import 'package:prototype_builder_app/blueprint_file_actions.dart';
import 'package:prototype_builder_app/composition_review_step.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/workflow_chrome.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

class _MemoryStore implements BlueprintStorePort {
  BlueprintDocument? saved;

  @override
  Future<BlueprintDocument?> load(String id) async => saved;

  @override
  Future<void> save(BlueprintDocument blueprint) async => saved = blueprint;
}

class _RecordingProjectWriter implements ProjectWriterPort {
  GeneratedProject? written;

  @override
  Future<ProjectWriteReport> write(
    String outputDirectory,
    GeneratedProject project,
  ) async {
    written = project;
    return ProjectWriteReport(
      outputDirectory: outputDirectory,
      created: project.files.map((file) => file.path).toList(),
    );
  }
}

class _FixedFilePicker implements BlueprintFilePickerPort {
  String? openPath;
  String? savePath;

  @override
  Future<String?> chooseBlueprintToOpen() async => openPath;

  @override
  Future<String?> chooseJsonToSave(String suggestedName) async => savePath;

  @override
  Future<String?> chooseOutputDirectory() async => savePath;
  @override
  Future<String?> chooseRepositoryDirectory() async => null;
}

class _MemoryJsonFiles implements JsonFileAccessPort {
  final Map<String, String> values;

  _MemoryJsonFiles([Map<String, String>? initial]) : values = {...?initial};

  @override
  Future<String> read(String path) async => values[path]!;

  @override
  Future<void> write(String path, String contents) async {
    values[path] = contents;
  }
}

void main() {
  testWidgets('opens the workbench with grouped workflow steps', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    expect(find.text('服务端原型工作台'), findsOneWidget);
    expect(find.text('需求 → 架构 → 可运行工程'), findsOneWidget);
    expect(workflowSteps, hasLength(5));
    expect(workflowDetails, hasLength(18));
    expect(find.text('需求与运行边界'), findsWidgets);
    expect(find.text('服务职责与状态归属'), findsOneWidget);
    expect(find.text('能力与连接'), findsOneWidget);
    expect(find.text('配置与策略'), findsOneWidget);
    expect(find.text('审查与生成'), findsOneWidget);
  });

  testWidgets('adds a requirement through a validated dialog', (tester) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _addRequirement(tester, 'match players into a room');

    expect(find.text('match players into a room'), findsOneWidget);
    expect(find.text('验收：0 个'), findsOneWidget);
    expect(find.text('文字需求 1 条 · 0 条已确认'), findsOneWidget);
  });

  testWidgets('requires a description before saving a requirement', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tapVisibleText(tester, '添加需求');
    await tester.tap(find.text('保存需求'));
    await tester.pumpAndSettle();

    expect(find.text('请填写需求描述。'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('文字需求 0 条 · 0 条已确认'), findsOneWidget);
  });

  testWidgets('saves a pending requirement as a draft', (tester) async {
    final store = _MemoryStore();
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
    );
    await _addRequirement(tester, 'draft requirement');
    await tester.tap(find.byTooltip('保存草稿'));
    await tester.pumpAndSettle();

    expect(store.saved?.requirements.nodes, hasLength(1));
    expect(store.saved?.requirements.nodes.single.ownerRef, isNull);
    expect(
      store.saved?.requirements.nodes.single.decision,
      DecisionState.pending,
    );
    expect(find.text('草稿已保存到用户配置目录。'), findsOneWidget);
  });

  testWidgets('edits a catalog option, policy and blueprint scope', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _selectStep(tester, '身份与登录');
    await _expandOption(tester, '身份来源');

    expect(find.text('guest'), findsOneWidget);
    await _tapVisibleText(tester, 'guest');
    expect(find.text('已选 1'), findsWidgets);

    await _tapVisibleText(tester, '凭据错误直接业务拒绝');
    await tester.tap(find.byTooltip('预览蓝图 JSON'));
    await tester.pumpAndSettle();
    expect(find.textContaining('"optionId": "AUTH.SOURCE"'), findsOneWidget);
    expect(find.textContaining('"guest"'), findsWidgets);
    expect(find.textContaining('AUTH-P01'), findsWidgets);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    await _selectStep(tester, '构建与来源');
    expect(find.text('未命名扩展槽'), findsNothing);
    expect(find.text('保留的目录扩展位'), findsNothing);
  });

  testWidgets(
    'keeps account structure in login and GM account operations in operations',
    (tester) async {
      await tester.pumpWidget(const PrototypeBuilderApp());
      await _selectStep(tester, '身份与登录');

      await _expandOption(tester, '账号结构');
      expect(find.text('单身份账户'), findsOneWidget);
      expect(find.text('多身份账户'), findsOneWidget);
      expect(find.textContaining('一个账号只绑定一个登录身份'), findsOneWidget);
      expect(find.textContaining('一个账号可绑定多个登录身份'), findsOneWidget);
      expect(find.text('GM 账号运营功能'), findsNothing);

      await _tapVisibleText(tester, '单身份账户');
      await _tapVisibleText(tester, '多身份账户');

      await _selectStep(tester, '第三方接口');
      await _expandOption(tester, 'GM 账号运营功能');
      expect(find.text('共享组'), findsOneWidget);
      expect(find.text('团队成员'), findsOneWidget);
      expect(find.text('封禁'), findsOneWidget);
      expect(find.text('申诉'), findsOneWidget);
      expect(find.text('账号注销'), findsOneWidget);
      expect(find.text('数据导出'), findsOneWidget);
      expect(find.textContaining('多个账号可以归入同一共享组'), findsOneWidget);
      expect(find.textContaining('账号可以加入团队'), findsOneWidget);
      expect(find.textContaining('对账号施加限期或永久访问限制'), findsOneWidget);
      await _tapVisibleText(tester, '共享组');
      await _tapVisibleText(tester, '封禁');

      await tester.tap(find.byTooltip('预览蓝图 JSON'));
      await tester.pumpAndSettle();
      expect(find.textContaining('"optionId": "AUTH.ACCOUNT"'), findsOneWidget);
      expect(
        find.textContaining('"optionId": "ADMIN.ACCOUNT.CAPABILITY"'),
        findsOneWidget,
      );
      expect(find.textContaining('"多身份账户"'), findsOneWidget);
      expect(find.textContaining('"单身份账户"'), findsNothing);
      expect(find.textContaining('"家庭组"'), findsOneWidget);
      expect(find.textContaining('"封禁"'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'labels choices by candidate kind instead of calling every value a candidate',
    (tester) async {
      await tester.pumpWidget(const PrototypeBuilderApp());

      await _selectStep(tester, '身份与登录');
      await _expandOption(tester, '登录步骤');
      expect(find.text('流程节点（8）'), findsOneWidget);
      expect(find.textContaining('按目录顺序保存'), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      expect(find.textContaining('适用边界：'), findsWidgets);

      await _selectStep(tester, '服务器职责');
      await _expandOption(tester, '逻辑职责');
      expect(find.text('职责（26）'), findsOneWidget);
      expect(find.byIcon(Icons.check_box_outline_blank), findsWidgets);

      await _selectStep(tester, '配置与热更');
      await _expandOption(tester, '工程建议默认');
      expect(find.text('建议默认值（3）'), findsOneWidget);
      expect(find.text('这些是建议默认值，不是实现候选；实际值在配置页确认。'), findsOneWidget);

      await _selectStep(tester, '异常与观测');
      await _expandOption(tester, '服务目标');
      expect(find.text('目标维度（5）'), findsOneWidget);
      expect(find.text('可同时定义多个服务目标；具体阈值需要负载证据。'), findsOneWidget);
      expect(find.byIcon(Icons.check_box_outline_blank), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('adds the confirmed identity and room example', (tester) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await openPrototypeExamples(tester);
    await _tapVisibleText(tester, '本地 guest/session + 房间');

    await tester.tap(find.byTooltip('预览蓝图 JSON'));
    await tester.pumpAndSettle();
    expect(find.textContaining('CAP.IDENTITY_ACCESS'), findsWidgets);
    expect(find.textContaining('CAP.ROOM_LIFECYCLE'), findsWidgets);
    expect(find.textContaining('identity.ttl=15min'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    await _selectStep(tester, '组合审查');
    expect(find.text('可以生成运行工程'), findsWidgets);
    expect(find.text('guest/session + 房间'), findsWidgets);
  });

  testWidgets('adds and removes a scenario reference', (tester) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _selectStep(tester, '场景参考');
    expect(find.text('还没有添加参考'), findsOneWidget);

    await _tapVisibleText(tester, '流程与场景模板 · 22');
    await _tapVisibleText(tester, 'RECIPE-03 · 实时回合卡牌、棋牌、战棋');
    await _tapVisibleText(tester, '添加为待审阅参考');

    expect(find.text('已添加的参考'), findsOneWidget);
    expect(find.text('1 条'), findsOneWidget);

    await tester.tap(find.byTooltip('预览蓝图 JSON'));
    await tester.pumpAndSettle();
    expect(find.textContaining('scenarioSuggestions'), findsOneWidget);
    expect(
      find.textContaining('catalog:${builtInCatalog().version}'),
      findsWidgets,
    );
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    final remove = find.byTooltip('移除这条参考');
    await tester.ensureVisible(remove);
    await tester.pumpAndSettle();
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.text('还没有添加参考'), findsOneWidget);
  });

  testWidgets('browses scenarios and vertical capabilities only', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _selectStep(tester, '场景参考');

    await _tapVisibleText(tester, '账号、认证与会话接入');
    expect(find.text('验收关注'), findsOneWidget);
    expect(find.textContaining('目标实现：尚无实现'), findsOneWidget);
    expect(find.textContaining('重复回调不创建重复账号'), findsOneWidget);

    await _tapVisibleText(tester, '流程与场景模板 · 22');
    await _tapVisibleText(tester, 'SCENARIO-01 · 单人联网与离线成长');
    expect(find.text('典型流程'), findsOneWidget);
    expect(find.text('失败场景'), findsOneWidget);
    expect(find.textContaining('幂等结算并保存'), findsOneWidget);
    expect(find.textContaining('技术目录'), findsNothing);
  });

  testWidgets('adds and edits an acceptance case without losing others', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _addRequirement(tester, 'match players into a room');
    await tester.tap(find.byTooltip('编辑需求与验收'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('添加验收'));
    await tester.pumpAndSettle();
    final fields = _dialogFields();
    await tester.enterText(fields.at(0), 'room is created');
    await tester.enterText(fields.at(1), 'submit match request');
    await tester.enterText(fields.at(2), 'exactly one room exists');
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();

    expect(find.text('room is created'), findsOneWidget);
    expect(find.text('正常流程'), findsOneWidget);
    await tester.tap(find.text('保存需求'));
    await tester.pumpAndSettle();

    expect(find.text('验收：1 个'), findsOneWidget);
    await tester.tap(find.byTooltip('预览蓝图 JSON'));
    await tester.pumpAndSettle();
    expect(find.textContaining('exactly one room exists'), findsOneWidget);
  });

  testWidgets('edits a custom capability contract and traces its gap', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _addRequirement(tester, 'Resolve a custom expedition reward');
    await tester.tap(find.byTooltip('编辑需求与验收'));
    await tester.pumpAndSettle();

    await _tapVisibleText(tester, '高级：状态、约束与交互约定');
    final fields = _dialogFields();
    Future<void> enter(int index, String value) async {
      final field = fields.at(index);
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }

    await enter(4, 'playerId\nexpeditionId');
    await enter(5, 'rewardItems\ncompletionVersion');
    await enter(6, 'execution.expedition');
    await enter(
      7,
      'normal=success\ntimeout=unknownResult\nduplicate=idempotencyRequired\n'
      'failure=stableError\noverload=boundedReject\nrestart=recoveryRequired\n'
      'drain=stopAdmission\nclose=boundedDrain\nrecovery=queryAndResume\n'
      'unknownResult=queryRequired',
    );
    await enter(8, 'maxExpeditionPlayers=4\ntimeoutMs=2500');
    await tester.tap(find.text('保存需求'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('预览蓝图 JSON'));
    await tester.pumpAndSettle();
    expect(find.textContaining('execution.expedition'), findsOneWidget);
    expect(find.textContaining('maxExpeditionPlayers'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    await _selectStep(tester, '组合审查');
    expect(find.text('需求与实现追踪'), findsOneWidget);
    final requirement = find.widgetWithText(
      ExpansionTile,
      'Resolve a custom expedition reward',
    );
    await tester.ensureVisible(requirement);
    await tester.tap(requirement);
    await tester.pumpAndSettle();
    await _tapVisibleText(tester, '技术标识与契约');
    expect(find.textContaining('contract.requirement.1'), findsWidgets);
    expect(find.textContaining('实现缺口'), findsWidgets);
  });

  testWidgets('creates an architecture object from its workflow page', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _selectStep(tester, '区服与区域');
    final add = find.byTooltip('添加区服与区域');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();

    final fields = _dialogFields();
    await tester.enterText(fields.at(0), 'Primary realm');
    await tester.enterText(fields.at(1), 'realm.primary');
    await tester.tap(find.text('保存对象'));
    await tester.pumpAndSettle();

    expect(find.text('Primary realm'), findsOneWidget);
    await tester.tap(find.byTooltip('预览蓝图 JSON'));
    await tester.pumpAndSettle();
    expect(find.textContaining('realm.primary'), findsWidgets);
  });

  testWidgets('scopes protocol choices to an explicit communication link', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _selectStep(tester, '服务器间通信');
    final add = find.byTooltip('添加通信链路');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final objectFields = _dialogFields();
    await tester.enterText(objectFields.at(0), 'Primary link');
    await tester.enterText(objectFields.at(1), 'link.primary');
    await tester.tap(find.text('保存对象'));
    await tester.pumpAndSettle();

    await _selectStep(tester, '协议与同步');
    await _expandOption(tester, '序列化格式');
    final scopePicker = find.byType(DropdownButton<String>).first;
    await tester.ensureVisible(scopePicker);
    await tester.tap(scopePicker);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('link.primary').last);
    await tester.pumpAndSettle();
    await _tapVisibleText(tester, 'JSON');

    await tester.tap(find.byTooltip('预览蓝图 JSON'));
    await tester.pumpAndSettle();
    expect(find.textContaining('"scopeRef": "link.primary"'), findsOneWidget);
  });

  testWidgets('stores typed configuration with readable labels', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _selectStep(tester, '配置与热更');
    await _tapVisibleText(tester, '添加字段');
    final dialogFields = _dialogFields();
    await tester.enterText(dialogFields.at(0), 'server.port');
    await tester.tap(find.text('文本').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('整数').last);
    await tester.pumpAndSettle();
    await tester.enterText(dialogFields.at(1), '8080');
    await tester.tap(find.text('保存字段'));
    await tester.pumpAndSettle();

    expect(find.text('server.port'), findsOneWidget);
    await tester.tap(find.byTooltip('预览蓝图 JSON'));
    await tester.pumpAndSettle();
    expect(find.textContaining('"value": 8080'), findsOneWidget);
  });

  testWidgets('browses catalog fields and records their source reference', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _selectStep(tester, '配置与热更');
    await _tapVisibleText(tester, '浏览字段目录');
    await tester.enterText(_dialogFields().first, 'auth.sessions[].ttl');
    await tester.pumpAndSettle();
    await tester.tap(find.text('auth.sessions[].ttl').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('目录类型：时长'), findsOneWidget);
    await tester.tap(find.text('保存字段'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('预览蓝图 JSON'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'catalog:docs/prototype/options/configuration-dictionary.zh-CN.md#L',
      ),
      findsWidgets,
    );
  });

  testWidgets('rejects an absolute local artifact root', (tester) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _selectStep(tester, '构建与来源');
    await _tapVisibleText(tester, '添加来源');
    final dialogFields = _dialogFields();
    await tester.enterText(dialogFields.at(0), 'local.core');
    await tester.enterText(dialogFields.at(1), '0.1.0');
    await tester.enterText(dialogFields.at(2), 'sha256:test');
    await tester.enterText(dialogFields.at(4), r'L:\private\module');
    await tester.tap(find.text('保存来源'));
    await tester.pumpAndSettle();

    expect(find.text('local 来源必须使用仓库内相对路径。'), findsOneWidget);
  });

  testWidgets('imports a blueprint and renders its composition conflict', (
    tester,
  ) async {
    const blueprint = BlueprintDocument(
      project: ProjectSpec(id: 'imported-game', name: 'Imported game'),
      architecture: ArchitectureBlueprint(
        endpoints: [
          BlueprintObject(
            id: 'endpoint.one',
            kind: 'endpoint',
            name: 'Endpoint one',
            scope: ScopeKind.endpoint,
            attributes: {
              'bind': {
                'address': '127.0.0.1',
                'port': 7777,
                'transport': 'tcp',
              },
            },
          ),
          BlueprintObject(
            id: 'endpoint.two',
            kind: 'endpoint',
            name: 'Endpoint two',
            scope: ScopeKind.endpoint,
            attributes: {
              'bind': {
                'address': '127.0.0.1',
                'port': 7777,
                'transport': 'tcp',
              },
            },
          ),
        ],
      ),
    );
    final encoded = BlueprintCodec().encode(blueprint);
    final files = _MemoryJsonFiles({'conflict.json': encoded});
    final picker = _FixedFilePicker()..openPath = 'conflict.json';
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: _MemoryStore(),
          filePicker: picker,
          files: files,
        ),
      ),
    );

    await tester.tap(find.byTooltip('导入蓝图 JSON'));
    await tester.pumpAndSettle();
    expect(find.text('已导入蓝图；组合诊断和生成条件已重新计算。'), findsOneWidget);

    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: plan,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CompositionReviewStep(
              step: workflowStepById('review'),
              stepIndex: 4,
              plan: plan,
              blueprint: blueprint,
              readiness: readiness,
              onGenerate: () {},
              onGeneratePlanOnly: () {},
              onOpenStep: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('端点占用冲突'), findsOneWidget);
    expect(find.textContaining('RULE-02'), findsNothing);
    await tester.ensureVisible(find.text('技术附录'));
    await tester.tap(find.text('技术附录'));
    await tester.pumpAndSettle();
    final conflict = plan.diagnostics.singleWhere((d) => d.code == 'RULE-02');
    expect(find.text('${conflict.code} · ${conflict.path}'), findsOneWidget);
    expect(find.text(conflict.explanation), findsWidgets);
  });

  testWidgets('exports a general plan-only bundle from composition review', (
    tester,
  ) async {
    final writer = _RecordingProjectWriter();
    final picker = _FixedFilePicker()..savePath = 'test-plan-output';
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: _MemoryStore(),
          filePicker: picker,
        ),
        planOnlyGenerator: GeneratePlanOnlyProjectUseCase(
          renderer: const PlanOnlyProjectRenderer(),
          writer: writer,
        ),
      ),
    );
    await _selectStep(tester, '组合审查');
    final exportButton = find.text('导出计划资料包');
    await tester.ensureVisible(exportButton);
    await tester.tap(exportButton);
    await tester.pumpAndSettle();

    expect(find.textContaining('已导出计划资料包（不含运行源码）'), findsOneWidget);
    expect(writer.written?.profileId, planOnlyProfileId);
    final files = {for (final file in writer.written!.files) file.path: file};
    final metadata = jsonDecode(files['bundle.json']!.contents) as Map;
    expect(metadata['mode'], 'plan-only');
    expect(metadata['runtimeGenerationAllowed'], isFalse);
    expect(files.keys.where((path) => path.endsWith('.java')), isEmpty);
  });

  testWidgets('exports the versioned blueprint and full catalog snapshot', (
    tester,
  ) async {
    const catalogPath = 'catalog.json';
    const blueprintPath = 'blueprint.json';
    final files = _MemoryJsonFiles();
    final picker = _FixedFilePicker()..savePath = catalogPath;
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: _MemoryStore(),
          filePicker: picker,
          files: files,
        ),
      ),
    );

    await tester.tap(find.byTooltip('导出蓝图或目录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完整选项目录快照'));
    await tester.pumpAndSettle();
    final catalog = CatalogCodec().decode(files.values[catalogPath]!);
    expect(catalog.categories, hasLength(22));
    expect(catalog.options, isNotEmpty);
    expect(catalog.options.first.title, isNot(contains('.')));
    expect(catalog.configurationFields, hasLength(242));

    picker.savePath = blueprintPath;
    await tester.tap(find.byTooltip('导出蓝图或目录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('蓝图与组合报告'));
    await tester.pumpAndSettle();
    final bundle = jsonDecode(files.values[blueprintPath]!) as Map;
    final composition = bundle['composition'] as Map;
    final generation = composition['generation'] as Map;
    final paths = (generation['files'] as List)
        .map((item) => (item as Map)['path'])
        .toList();
    expect(bundle['schemaVersion'], '1.2.0');
    expect(generation['generationAllowed'], isFalse);
    expect(paths, contains('catalog/catalog-snapshot.json'));
    expect(paths, contains('verification/minimal-protocol-client-plan.json'));
    expect(paths, contains('reports/file-ownership.json'));
  });

  testWidgets('separates strategy, implementation and dimension surfaces', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());

    await _selectStep(tester, '身份与登录');
    await _expandOption(tester, '登录负载均衡算法');
    expect(find.text('方案选择（5）'), findsOneWidget);
    await _expandOption(tester, '登录路由范围');
    expect(find.text('方案选择（4）'), findsOneWidget);

    await _selectStep(tester, '异常与观测');
    await _expandOption(tester, '指标实现');
    expect(find.text('候选实现（3）'), findsOneWidget);
    await _expandOption(tester, '指标覆盖');
    expect(find.text('预算 / 目标维度（3）'), findsOneWidget);
    expect(find.textContaining('适用边界：覆盖范围可以组合'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders at the compact desktop width without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const PrototypeBuilderApp());
    await _selectStep(tester, '身份与登录');
    expect(find.text('身份与登录'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'quick start creates a complete architecture and opens overview',
    (tester) async {
      await tester.pumpWidget(const PrototypeBuilderApp());
      expect(find.text('快速开局'), findsOneWidget);

      await _tapVisibleText(tester, '高级拓扑规划');
      await _tapVisibleText(tester, '回合制房间');
      await _tapVisibleText(tester, '单区商业');
      await _tapVisibleText(tester, '生成架构草案');
      await tester.pumpAndSettle();

      expect(find.textContaining('架构总览 · 回合制房间原型'), findsOneWidget);
      expect(find.text('分层拓扑'), findsOneWidget);
      expect(find.text('通信链路与协议'), findsOneWidget);
      expect(find.text('商业基线检查'), findsOneWidget);
      expect(find.text('服务器连接矩阵'), findsOneWidget);
      expect(find.textContaining('对外服务：'), findsWidgets);
      expect(find.textContaining('游戏逻辑'), findsWidgets);
      expect(find.text('房间状态'), findsWidgets);
      expect(find.textContaining('CAP.ROOM_LIFECYCLE'), findsNothing);

      await tester.tap(find.byTooltip('关闭架构总览'));
      await tester.pumpAndSettle();
      expect(find.text('快速开局'), findsNothing);
      expect(find.byTooltip('架构总览'), findsOneWidget);

      await tester.tap(find.byTooltip('架构总览'));
      await tester.pumpAndSettle();
      expect(find.text('分层拓扑'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭架构总览'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('quick start asks before replacing an existing draft', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _addRequirement(tester, 'custom requirement');

    await _tapVisibleText(tester, '高级拓扑规划');
    await _tapVisibleText(tester, '生成架构草案');
    await tester.pumpAndSettle();
    expect(find.text('替换当前架构草案？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('custom requirement'), findsOneWidget);

    await _tapVisibleText(tester, '生成架构草案');
    await tester.pumpAndSettle();
    await tester.tap(find.text('替换并生成'));
    await tester.pumpAndSettle();
    expect(find.textContaining('架构总览 · 回合制房间原型'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭架构总览'));
    await tester.pumpAndSettle();
    expect(find.text('custom requirement'), findsNothing);
  });

  testWidgets('quick start keeps choices across step navigation', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tapVisibleText(tester, '高级拓扑规划');
    await _tapVisibleText(tester, '实时对局');
    await _tapVisibleText(tester, '原型验证');

    await _selectStep(tester, '身份与登录');
    await tester.tap(find.byTooltip('上一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('上一步'));
    await tester.pumpAndSettle();
    if (find.text('生成架构草案').evaluate().isEmpty) {
      await _tapVisibleText(tester, '高级拓扑规划');
    }
    await _tapVisibleText(tester, '生成架构草案');
    await tester.pumpAndSettle();
    expect(find.textContaining('架构总览 · 实时对局原型'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭架构总览'));
    await tester.pumpAndSettle();
  });

  testWidgets('quick start can add a custom server node before generation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tapVisibleText(tester, '高级拓扑规划');
    await _tapVisibleText(tester, '自定义拆分');
    expect(find.text('自定义服务器节点'), findsOneWidget);
    await _tapVisibleText(tester, '增加服务器');
    expect(find.text('新服务器 1'), findsWidgets);

    await _tapVisibleText(tester, '生成架构草案');
    await tester.pumpAndSettle();
    expect(find.text('服务器定位与内部验证'), findsOneWidget);
    expect(find.textContaining('deployment.custom1'), findsWidgets);
    await tester.tap(find.byTooltip('关闭架构总览'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'overview reads a legacy quick start extension without capacity',
    (tester) async {
      const blueprint = BlueprintDocument(
        project: ProjectSpec(id: 'legacy', name: 'Legacy'),
        extensions: {
          'quickStart': {'version': '1.0.0', 'scale': 'prototype'},
        },
      );
      final catalog = builtInCatalog();
      final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: catalog),
      );
      final readiness = const GenerationReadinessUseCase().check(
        blueprint: blueprint,
        plan: plan,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArchitectureOverviewDialog(
              blueprint: blueprint,
              plan: plan,
              readiness: readiness,
              catalog: catalog,
              onOpenStep: (_) {},
              onOpenReview: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('原型基线'), findsOneWidget);
      expect(find.text('未声明容量目标'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('quick start captures capacity and deployment targets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tapVisibleText(tester, '高级拓扑规划');
    await _tapVisibleText(tester, '单区商业');
    final ccu = find.byKey(const ValueKey('quick-start-ccu'));
    await tester.ensureVisible(ccu);
    await tester.enterText(ccu, '12000');
    await tester.pumpAndSettle();
    expect(find.textContaining('12000 CCU'), findsOneWidget);

    await _tapVisibleText(tester, '跨可用区');
    await _tapVisibleText(tester, 'Kubernetes');
    await _tapVisibleText(tester, '生成架构草案');
    await tester.pumpAndSettle();

    expect(find.textContaining('架构总览 · 回合制房间原型'), findsOneWidget);
    expect(find.text('12000'), findsOneWidget);
    expect(find.textContaining('跨可用区'), findsWidgets);

    await tester.tap(find.byTooltip('关闭架构总览'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('quick start allows a commercial single-process topology', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tapVisibleText(tester, '高级拓扑规划');
    await _tapVisibleText(tester, '单区商业');
    await _tapVisibleText(tester, '单进程');
    await _tapVisibleText(tester, '生成架构草案');
    await tester.pumpAndSettle();

    expect(find.textContaining('架构总览 · 回合制房间原型'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭架构总览'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('预览蓝图 JSON'));
    await tester.pumpAndSettle();
    expect(find.textContaining('"单进程合并"'), findsOneWidget);
    expect(find.textContaining('"deployment.login"'), findsNothing);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('quick start keeps the chosen archetype and prototype baseline', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tapVisibleText(tester, '高级拓扑规划');
    await _tapVisibleText(tester, '实时对局');
    await _tapVisibleText(tester, '原型验证');
    await _tapVisibleText(tester, '生成架构草案');
    await tester.pumpAndSettle();

    expect(find.textContaining('架构总览 · 实时对局原型'), findsOneWidget);
    expect(find.text('原型基线'), findsOneWidget);
    expect(find.textContaining('KCP:9000'), findsWidgets);
    expect(find.text('对局实例'), findsWidgets);

    await tester.tap(find.byTooltip('关闭架构总览'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

Future<void> _addRequirement(WidgetTester tester, String description) async {
  await _tapVisibleText(tester, '添加需求');
  await tester.enterText(_dialogFields().first, description);
  await tester.tap(find.text('保存需求'));
  await tester.pumpAndSettle();
}

Finder _dialogFields() => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.byType(TextField),
);

Future<void> _selectStep(WidgetTester tester, String title) async {
  final detail = workflowDetails
      .where((step) => step.title == title)
      .firstOrNull;
  final index = detail == null
      ? workflowSteps.indexWhere((step) => step.title == title)
      : workflowStepIndex(detail.id);
  if (index < 0) fail('Workflow step not found: $title');
  final stage = workflowSteps[index];
  final sidebar = find.byType(WorkbenchSidebar);
  final target = find.descendant(of: sidebar, matching: find.text(stage.title));
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
  if (detail != null && stage.detailIds.contains(detail.id)) {
    final detailButton = find.byKey(ValueKey('workflow-detail-${detail.id}'));
    await tester.ensureVisible(detailButton);
    await tester.tap(detailButton);
    await tester.pumpAndSettle();
  }
}

Future<void> _expandOption(WidgetTester tester, String title) async {
  final target = find.text(title).first;
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _tapVisibleText(WidgetTester tester, String text) async {
  final target = find.text(text).first;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}
