import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/blueprint_file_actions.dart';
import 'package:prototype_builder_app/catalog_step.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/runtime_boundary_editor.dart';
import 'package:prototype_builder_app/service_configuration_editor.dart';
import 'package:prototype_builder_app/service_design_editor.dart';
import 'package:prototype_builder_app/service_workflow_stage.dart';
import 'package:prototype_builder_app/step_progress.dart';
import 'package:prototype_builder_app/workflow_chrome.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

class _Store implements BlueprintStorePort {
  BlueprintDocument? saved;
  @override
  Future<BlueprintDocument?> load(String id) async => saved;
  @override
  Future<void> save(BlueprintDocument blueprint) async => saved = blueprint;
}

class _Picker implements BlueprintFilePickerPort {
  @override
  Future<String?> chooseBlueprintToOpen() async => 'design.json';
  @override
  Future<String?> chooseJsonToSave(String suggestedName) async => null;
  @override
  Future<String?> chooseOutputDirectory() async => null;
  @override
  Future<String?> chooseRepositoryDirectory() async => null;
}

class _Files implements JsonFileAccessPort {
  final String contents;
  _Files(BlueprintDocument blueprint)
    : contents = const BlueprintCodec().encode(blueprint);
  @override
  Future<String> read(String path) async => contents;
  @override
  Future<void> write(String path, String contents) async =>
      throw StateError('not an export test');
}

Future<void> _show(
  WidgetTester tester,
  _Store store, {
  BlueprintDocument? imported,
}) async {
  tester.view.physicalSize = const Size(1450, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    PrototypeBuilderApp(
      fileActions: BlueprintFileActions(
        store: store,
        filePicker: _Picker(),
        files: imported == null ? const IoJsonFileAccess() : _Files(imported),
      ),
    ),
  );
  if (imported != null) await _tap(tester, find.byTooltip('导入蓝图 JSON'));
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _stage(WidgetTester tester, String title) => _tap(
  tester,
  find.descendant(
    of: find.byType(WorkbenchSidebar),
    matching: find.text(title),
  ),
);

Future<void> _save(WidgetTester tester) => _tap(
  tester,
  find.descendant(
    of: find.byType(WorkbenchHeader),
    matching: find.text('保存草稿'),
  ),
);

StepProgress _progress(BlueprintDocument blueprint, String id) {
  final catalog = builtInCatalog();
  final plan = const PrototypeComposer().compose(
    CompositionInput(blueprint: blueprint, catalog: catalog),
  );
  return stepProgress(
    step: workflowStepById(id),
    blueprint: blueprint,
    catalog: catalog,
    plan: plan,
    readiness: const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: plan,
    ),
  );
}

BlueprintDocument _localData() {
  const editing = ServiceDesignEditing();
  var blueprint = BlueprintDocument(
    project: const ProjectSpec(id: 'local', name: '本地数据'),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
    },
  );
  blueprint = editing.save(
    blueprint,
    ServiceDesign(
      role: const BlueprintObject(
        id: 'service.local',
        kind: 'role',
        name: '本地存档',
        scope: ScopeKind.role,
      ),
      location: ServiceRuntimeLocation.local,
      features: [OnlineCapability.userData],
    ),
  );
  return editing.addDefaultDataDomain(blueprint, 'service.local');
}

void main() {
  test('自定义服务未选附加能力仍可完成步骤，本地不凭空要求参数', () {
    const editing = ServiceDesignEditing();
    for (final remote in [false, true]) {
      var blueprint = BlueprintDocument(
        project: const ProjectSpec(id: 'custom', name: '自定义服务'),
        extensions: {
          RuntimeBoundary.extensionKey:
              (remote
                      ? RuntimeBoundary.localOnline().copyWith(
                          gameplay: GameplayLocation.none,
                          state: StateBoundary.remote,
                          onlineCapabilities: [],
                        )
                      : RuntimeBoundary.offline())
                  .toJson(),
        },
      );
      expect(_progress(blueprint, 'review').state, WorkbenchStepState.blocked);
      blueprint = editing.save(
        blueprint,
        ServiceDesign(
          role: const BlueprintObject(
            id: 'service.custom',
            kind: 'role',
            name: '自定义服务',
            scope: ScopeKind.role,
          ),
          location: remote
              ? ServiceRuntimeLocation.server
              : ServiceRuntimeLocation.local,
          features: [],
        ),
      );
      if (remote) {
        expect(
          _progress(blueprint, 'review').state,
          WorkbenchStepState.blocked,
        );
        blueprint = editing.configureEndpoint(
          blueprint,
          roleId: 'service.custom',
          transport: 'tcp',
          enabled: true,
        );
        blueprint = editing.placeInProcess(
          blueprint,
          roleId: 'service.custom',
          processId: 'process.main',
        );
      }
      expect(ServiceAssemblyPlan.resolve(blueprint).valid, isTrue);
      expect(
        _progress(blueprint, 'capabilities').state,
        WorkbenchStepState.started,
      );
      expect(
        _progress(blueprint, 'capabilities').label,
        remote ? '自定义业务 · 1 个接入' : '自定义业务',
      );
      expect(
        _progress(blueprint, 'configuration').label,
        remote ? '14 项默认值可审查' : '无附加运行参数',
      );
      expect(_progress(blueprint, 'review').label, '可生成');
    }
  });

  testWidgets('空白主路径在02建职责、03分配能力连接、04审查默认值，返回保留同一设计', (tester) async {
    final store = _Store();
    await _show(tester, store);
    await _tap(tester, find.text('在线服务'));
    await _tap(tester, find.text('已有蓝图需求与兼容选项'));
    for (final label in ['用户数据', '状态推送']) {
      await _tap(
        tester,
        find.descendant(
          of: find.byType(RuntimeBoundaryEditor),
          matching: find.widgetWithText(CheckboxListTile, label),
        ),
      );
    }
    final boundaryDraft = tester
        .widget<WorkbenchSidebar>(find.byType(WorkbenchSidebar))
        .blueprint;
    expect(RuntimeBoundary.read(boundaryDraft.extensions), isNotNull);
    expect(
      _progress(boundaryDraft, 'requirements').label,
      isNot('待编写'),
      reason: '未分配服务可以阻断，但已填写边界不能显示尚未编写',
    );
    await _stage(tester, '服务职责与状态归属');
    expect(
      tester
          .widget<ServiceDesignEditor>(find.byType(ServiceDesignEditor))
          .section,
      ServiceEditorSection.responsibilities,
    );
    expect(find.byType(CatalogStep), findsNothing);
    await _tap(tester, find.byKey(const ValueKey('service-add-server')));
    await tester.enterText(find.byKey(const ValueKey('service-name')), '玩家资料');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('service-feature:userData')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('service-transport:tcp')), findsNothing);
    await _tap(tester, find.byKey(const ValueKey('service-open-capabilities')));
    expect(find.byType(CatalogStep), findsNothing);
    expect(find.byKey(const ValueKey('service-name')), findsNothing);
    expect(
      tester
          .widget<ServiceDesignEditor>(find.byType(ServiceDesignEditor))
          .section,
      ServiceEditorSection.capabilities,
    );
    await _tap(tester, find.byKey(const ValueKey('service-feature:userData')));
    await _tap(tester, find.byKey(const ValueKey('service-feature:statePush')));
    await _tap(tester, find.byKey(const ValueKey('service-derive-data')));
    await _tap(tester, find.byKey(const ValueKey('service-transport:tcp')));
    await _tap(tester, find.byKey(const ValueKey('service-default-process')));
    await _save(tester);
    final initial = store.saved!;
    final roleId = initial.architecture.roles.single.id;
    expect(initial.selections, isEmpty, reason: '普通路径不能添加未消费的旧目录选择');
    expect(ServiceAssemblyPlan.resolve(initial).valid, isTrue);
    expect(initial.configuration, isEmpty);
    // 用户数据 2 + 网络 14（完整请求期限及有界入站、出站）+ 主题订阅 5。
    expect(_progress(initial, 'configuration').label, '21 项默认值可审查');
    final networkConfiguration = ServiceAssemblyPlan.resolve(
      initial,
    ).configurations[roleId]!;
    expect(networkConfiguration['runtime.network.writeTimeoutMillis'], 10000);
    expect(
      networkConfiguration['runtime.network.totalRequestTimeoutMillis'],
      10000,
    );
    expect(
      networkConfiguration['runtime.network.maxInboundFramesPerConnection'],
      16,
    );
    expect(
      networkConfiguration['runtime.network.maxInboundBytesPerConnection'],
      262208,
    );
    expect(
      networkConfiguration['runtime.network.maxPendingBytesPerConnection'],
      524416,
    );
    expect(
      networkConfiguration['runtime.network.maxPendingBytesTotal'],
      8390656,
    );
    expect(
      ServiceAssemblyPlan.resolve(initial)
          .configurations[roleId]!
          .values['runtime.network.partialReadTimeoutMillis']!
          .value,
      10000,
    );
    expect(
      initial.architecture.dataDomains.single.attributes['provider'],
      'bounded-memory',
    );
    expect(
      initial.architecture.dataDomains.single.attributes['ownerRef'],
      roleId,
    );
    expect(initial.architecture.endpoints, hasLength(1));
    expect(initial.architecture.deployments, hasLength(1));
    await _tap(
      tester,
      find.byKey(const ValueKey('service-open-responsibilities')),
    );
    expect(find.text('由此服务负责的数据'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('service-feature:userData')),
      findsNothing,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('service-name')));
    await tester.enterText(
      find.byKey(const ValueKey('service-name')),
      '玩家资料与通知',
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('service-name')), '');
    await tester.pumpAndSettle();
    expect(find.text('服务需要稳定标识和显示名称。'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('service-open-capabilities')));
    expect(find.text('玩家资料与通知 · 服务器'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('service-feature:statePush')));
    await _tap(tester, find.byKey(const ValueKey('service-feature:statePush')));
    await _save(tester);
    final after = store.saved!;
    expect(after.architecture.roles.single.id, roleId);
    expect(
      after.architecture.endpoints.single.toJson(),
      initial.architecture.endpoints.single.toJson(),
    );
    expect(
      after.architecture.dataDomains.single.toJson(),
      initial.architecture.dataDomains.single.toJson(),
    );
    expect(ServiceDesign.read(after.architecture.roles.single)!.features, {
      OnlineCapability.userData,
      OnlineCapability.statePush,
    });
    await _stage(tester, '配置与策略');
    expect(find.byType(ServiceConfigurationEditor), findsOneWidget);
    expect(find.byType(CatalogStep), findsNothing);
    expect(
      find.descendant(
        of: find.byType(WorkbenchSidebar),
        matching: find.text('21 项默认值可审查'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('已接通Boss可选择待源码绑定，高级目录返回主编辑后保留失效数据域诊断', (tester) async {
    final store = _Store();
    await _show(tester, store, imported: _localData());
    await _stage(tester, '能力与连接');
    await _tap(tester, find.byKey(const ValueKey('service-feature:worldBoss')));
    expect(
      find.descendant(
        of: find.byType(ServiceDesignEditor),
        matching: find.textContaining('世界 Boss 验证属于本轮必做功能'),
      ),
      findsNothing,
    );
    await _save(tester);
    expect(
      ServiceDesign.read(store.saved!.architecture.roles.single)!.features,
      contains(OnlineCapability.worldBoss),
    );
    expect(ServiceAssemblyPlan.resolve(store.saved!).valid, isTrue);
    expect(store.saved!.selections, isEmpty);
    expect(store.saved!.bindings, isEmpty);
    await _stage(tester, '审查与生成');
    expect(find.text('本地能力：世界 Boss 验证'), findsOneWidget);
    expect(find.text('本地存档 · 世界 Boss 验证：待源码绑定'), findsNothing);
    expect(find.textContaining('契约存在不代表实现已接通或完成验收。'), findsOneWidget);
    expect(find.textContaining('核验通过'), findsNothing);
    expect(find.textContaining('运行验收通过'), findsNothing);
    await _tap(tester, find.byKey(const ValueKey('review-source-details')));
    expect(find.text('本地存档 · 世界 Boss 验证：待源码绑定'), findsOneWidget);
    await _stage(tester, '能力与连接');
    await _tap(
      tester,
      find.byKey(const ValueKey('service-workflow-advanced:capabilities')),
    );
    expect(find.textContaining('目录选择只记录设计决定'), findsWidgets);
    expect(find.byType(CatalogStep), findsOneWidget);
    expect(find.byType(ServiceDesignEditor), findsOneWidget);
    await _stage(tester, '服务职责与状态归属');
    await _stage(tester, '能力与连接');
    expect(find.byType(CatalogStep), findsNothing);
    expect(
      find.byKey(const ValueKey('service-feature:worldBoss')),
      findsOneWidget,
    );
    await _tap(tester, find.byKey(const ValueKey('service-feature:userData')));
    expect(
      find.descendant(
        of: find.byType(ServiceDesignEditor),
        matching: find.textContaining('尚未纳入本次职责装配'),
      ),
      findsWidgets,
    );
    await _save(tester);
    expect(ServiceAssemblyPlan.resolve(store.saved!).valid, isFalse);
    expect(store.saved!.architecture.dataDomains, hasLength(1));
    expect(
      ServiceDesign.read(store.saved!.architecture.roles.single)!.features,
      {OnlineCapability.worldBoss},
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('六能力进入实际工作台审查首屏即可选择来源，不需要先滚过逐能力记录', (tester) async {
    const editing = ServiceDesignEditing();
    final local = _localData();
    var blueprint = BlueprintDocument.fromJson({
      ...local.toJson(),
      'extensions': {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
            .copyWith(onlineCapabilities: OnlineCapability.values)
            .toJson(),
      },
    });
    blueprint = editing.save(
      blueprint,
      ServiceDesign(
        role: blueprint.architecture.roles.single,
        location: ServiceRuntimeLocation.server,
        features: OnlineCapability.values,
      ),
    );
    blueprint = editing.placeInProcess(
      blueprint,
      roleId: 'service.local',
      processId: 'process.online',
    );
    blueprint = editing.configureEndpoint(
      blueprint,
      roleId: 'service.local',
      transport: 'tcp',
      enabled: true,
    );
    expect(ServiceAssemblyPlan.resolve(blueprint).valid, isTrue);
    await _show(tester, _Store(), imported: blueprint);
    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpAndSettle();
    await _stage(tester, '审查与生成');
    final generate = find.byKey(const ValueKey('review-generate-project'));
    expect(generate, findsOneWidget);
    expect(generate.hitTestable(), findsOneWidget);
    expect(tester.getRect(generate).top, greaterThanOrEqualTo(0));
    expect(tester.getRect(generate).bottom, lessThanOrEqualTo(900));
    expect(tester.widget<FilledButton>(generate).onPressed, isNull);
    expect(find.text('等待来源审查'), findsOneWidget);
    expect(find.text('可以生成运行工程'), findsNothing);
    expect(find.byKey(const ValueKey('review-service-source')), findsOneWidget);
    expect(find.text('本地存档 · 世界 Boss 验证：待源码绑定'), findsNothing);
    expect(find.byKey(const ValueKey('review-source-details')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('既有房间profile仍使用原目录详情，不因展示分段转换设计', (tester) async {
    final original = const RoomLifecycleRequirementUseCase().addTo(
      const BlueprintDocument(
        project: ProjectSpec(id: 'room', name: '既有房间'),
      ),
    );
    final store = _Store();
    await _show(tester, store, imported: original);
    await _stage(tester, '能力与连接');
    expect(find.byType(ServiceWorkflowStage), findsNothing);
    expect(find.byType(ServiceDesignEditor), findsNothing);
    expect(find.byType(CatalogStep), findsOneWidget);
    await _tap(
      tester,
      find.byKey(const ValueKey('workflow-detail-communication')),
    );
    expect(
      tester.widget<CatalogStep>(find.byType(CatalogStep)).step.id,
      'communication',
    );
    await _save(tester);
    expect(
      const BlueprintCodec().encode(store.saved!),
      const BlueprintCodec().encode(original),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('明确定位高级详情可打开原编辑器，阶段变化恢复主编辑器', (tester) async {
    Widget view(String stage, String? detail) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ServiceWorkflowStage(
            stage: workflowStepById(stage),
            selectedDetailId: detail,
            blueprint: _localData(),
            onChanged: (_) {},
            onServiceSelected: (_) {},
            onOpenStep: (_) {},
            advancedDetailBuilder: (item) => Text('高级审查:${item.id}'),
          ),
        ),
      ),
    );
    await tester.pumpWidget(view('roles', 'data'));
    expect(find.text('高级审查:data'), findsOneWidget);
    await tester.pumpWidget(view('capabilities', 'endpoints'));
    expect(find.textContaining('高级审查:'), findsNothing);
    expect(
      tester
          .widget<ServiceDesignEditor>(find.byType(ServiceDesignEditor))
          .section,
      ServiceEditorSection.capabilities,
    );
    expect(tester.takeException(), isNull);
  });

  test('运行边界和参数进度读取共享模型，非法输入不能显示默认值已就绪', () {
    final blueprint = _localData();
    expect(_progress(blueprint, 'requirements').label, '已设置运行边界');
    expect(_progress(blueprint, 'configuration').label, '2 项默认值可审查');
    final malformed = blueprint.toJson();
    malformed['extensions'] = {
      ...blueprint.extensions,
      RuntimeBoundary.extensionKey: {'gameplay': 'unknown'},
    };
    expect(
      _progress(BlueprintDocument.fromJson(malformed), 'requirements').state,
      WorkbenchStepState.blocked,
    );
    final invalid = BlueprintDocument.fromJson({
      ...blueprint.toJson(),
      'configuration': [
        const ConfigValue(
          path: 'runtime.memory.records',
          scope: ScopeKind.project,
          type: 'int',
          value: 'invalid',
          unit: '条',
          source: 'user',
          changeMode: 'startup',
        ).toJson(),
      ],
    });
    expect(
      _progress(invalid, 'configuration').state,
      WorkbenchStepState.blocked,
    );
  });
  for (final discovery in [false, true]) {
    testWidgets('${discovery ? 'Nacos' : 'RPC'}蓝图的配置主阶段直接显示共享参数而不要求目录字段', (
      tester,
    ) async {
      const empty = BlueprintDocument(
        project: ProjectSpec(id: 'framework-stage', name: '框架参数'),
      );
      final blueprint = discovery
          ? const OwnerStateRequirementUseCase().apply(empty, nacos: true)
          : const RpcQueryRequirementUseCase().apply(empty);
      final store = _Store();
      await _show(tester, store, imported: blueprint);
      await _stage(tester, '配置与策略');
      expect(find.byType(ServiceConfigurationEditor), findsOneWidget);
      expect(
        find.byKey(
          ValueKey(
            'parameter:runtime.${discovery ? 'discovery' : 'rpc'}.requestTimeoutMillis',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('高级配置与策略详情'), findsOneWidget);
      await _save(tester);
      expect(
        discovery
            ? OwnerStatePlan.resolve(store.saved!).blockers
            : RpcQueryPlan.resolve(store.saved!).blockers,
        isEmpty,
      );
    });
  }
}
