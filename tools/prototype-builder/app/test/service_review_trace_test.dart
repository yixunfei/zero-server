import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/composition_review_step.dart';
import 'package:prototype_builder_app/service_review_trace.dart';
import 'package:prototype_builder_app/workflow.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

const _serviceId = 'town.players.v2.statePush.archive';
const _serviceName = '城镇用户资料';

BlueprintDocument _design({
  Iterable<OnlineCapability> features = const [
    OnlineCapability.userData,
    OnlineCapability.statePush,
  ],
  Iterable<OnlineCapability>? needs,
  bool remote = true,
  bool network = true,
}) {
  const editing = ServiceDesignEditing();
  var blueprint = BlueprintDocument(
    project: const ProjectSpec(id: 'town-review', name: '城镇资料审查'),
    extensions: {
      RuntimeBoundary.extensionKey:
          (network
                  ? RuntimeBoundary.localOnline().copyWith(
                      onlineCapabilities: needs ?? features,
                    )
                  : RuntimeBoundary.offline())
              .toJson(),
    },
  );
  blueprint = editing.save(
    blueprint,
    ServiceDesign(
      role: const BlueprintObject(
        id: _serviceId,
        kind: 'role',
        name: _serviceName,
        scope: ScopeKind.role,
      ),
      location: remote
          ? ServiceRuntimeLocation.server
          : ServiceRuntimeLocation.local,
      features: features,
    ),
  );
  if (features.contains(OnlineCapability.userData)) {
    blueprint = editing.addDefaultDataDomain(blueprint, _serviceId);
  }
  if (remote) {
    blueprint = editing.placeInProcess(
      blueprint,
      roleId: _serviceId,
      processId: 'town.main',
    );
    blueprint = editing.configureEndpoint(
      blueprint,
      roleId: _serviceId,
      transport: 'tcp',
      enabled: true,
    );
  }
  return blueprint;
}

CompositionPlan _compose(BlueprintDocument blueprint) =>
    const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );

Future<void> _show(
  WidgetTester tester,
  BlueprintDocument blueprint, {
  ValueChanged<String>? onOpenStep,
  VoidCallback? onGenerate,
  VoidCallback? onGeneratePlanOnly,
  bool generating = false,
  Size size = const Size(1400, 1700),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final plan = _compose(blueprint);
  final readiness = const GenerationReadinessUseCase().check(
    blueprint: blueprint,
    plan: plan,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: CompositionReviewStep(
            step: workflowStepById('review'),
            stepIndex: 4,
            blueprint: blueprint,
            plan: plan,
            readiness: readiness,
            onGenerate: onGenerate ?? () {},
            onGeneratePlanOnly: onGeneratePlanOnly ?? () {},
            onOpenStep: onOpenStep ?? (_) {},
            generating: generating,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _insideTrace(Finder finder) =>
    find.descendant(of: find.byType(ServiceReviewTracePanel), matching: finder);

void main() {
  testWidgets('纯自定义服务审查明确框架扩展与业务责任，不提示必须选择样例能力', (tester) async {
    final blueprint = _design(features: []);
    final before = const BlueprintCodec().encode(blueprint);
    final plan = _compose(blueprint);
    expect(
      const GenerationReadinessUseCase()
          .check(blueprint: blueprint, plan: plan)
          .ready,
      isTrue,
    );
    await _show(tester, blueprint);
    expect(_insideTrace(find.textContaining('自定义业务扩展入口。')), findsOneWidget);
    expect(_insideTrace(find.textContaining('具体业务由开发者实现')), findsOneWidget);
    expect(_insideTrace(find.textContaining('请继续确认需要运行的能力')), findsNothing);
    expect(const BlueprintCodec().encode(blueprint), before);
  });

  testWidgets('自定义职责的审查摘要列出已声明的 CSV 模块', (tester) async {
    const modules = ModuleEditing();
    final source = modules.previewMigration(
      _design(features: [], remote: false, network: false),
    ).upgraded!;
    final withModule = modules.apply(
      source,
      const AddCsvConfigModule('csv-review', ownerRef: _serviceId, name: 'CSV 验收'),
      base: source,
    );
    final schema = ConfigCsvSchema.parse(
      '{"tables":[{"name":"entry","file":"entry.csv","primary":"key","fields":[{"name":"key","type":"int32"}]}]}',
    );
    final blueprint = const ServiceCsvSchemaEditing().apply(
      withModule,
      schema,
      base: withModule,
    );
    await _show(tester, blueprint);
    expect(_insideTrace(find.textContaining('已声明模块 CSV 验收。')), findsOneWidget);
    expect(_insideTrace(find.textContaining('未选择附加能力')), findsNothing);
  });

  testWidgets('非默认服务名称与在线需求形成真实契约追踪，未绑定标题只显示中文和待源码绑定', (tester) async {
    final blueprint = _design();
    final before = const BlueprintCodec().encode(blueprint);
    final plan = _compose(blueprint);
    final planBefore = jsonEncode(plan.toJson());
    expect(
      const GenerationReadinessUseCase()
          .check(blueprint: blueprint, plan: plan)
          .ready,
      isTrue,
    );
    await _show(tester, blueprint);
    expect(find.text('还没有功能需求'), findsNothing);
    expect(find.textContaining('在“项目与需求”中添加需求后'), findsNothing);
    expect(_insideTrace(find.text('在线需求：用户数据')), findsOneWidget);
    expect(_insideTrace(find.text('在线需求：状态推送')), findsOneWidget);
    expect(find.text('$_serviceName · 状态推送：待源码绑定'), findsNothing);
    expect(find.text('$_serviceName · 用户数据：待源码绑定'), findsNothing);
    expect(find.text('下一步'), findsNothing);
    expect(
      _insideTrace(find.text('“$_serviceName”（服务器） → 已形成业务契约 → 待源码绑定')),
      findsNWidgets(2),
    );
    expect(find.textContaining('contract.service.'), findsNothing);
    expect(find.textContaining('为 contract.'), findsNothing);
    await _tap(tester, find.byKey(const ValueKey('review-source-details')));
    expect(find.text('$_serviceName · 状态推送：待源码绑定'), findsOneWidget);
    expect(find.text('$_serviceName · 用户数据：待源码绑定'), findsOneWidget);
    final declaration = ServiceAssemblyPlan.resolve(blueprint).serviceContracts
        .singleWhere((entry) => entry.feature == OnlineCapability.statePush);
    await _tap(
      tester,
      find.byKey(
        const ValueKey(
          'service-trace-details:onlineRequirement:$_serviceId:statePush',
        ),
      ),
    );
    expect(find.textContaining(declaration.contract.id), findsWidgets);
    expect(find.text('服务稳定标识：$_serviceId'), findsOneWidget);
    await _tap(tester, find.text('技术附录'));
    expect(
      find.textContaining('为 ${declaration.contract.id} 提供实现绑定'),
      findsWidgets,
    );
    expect(const BlueprintCodec().encode(blueprint), before);
    expect(jsonEncode(plan.toJson()), planBefore);
    expect(blueprint.requirements.nodes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('在线需求不能由本地同名能力冒充，未分配项与本地职责均保留', (tester) async {
    final blueprint = _design(
      remote: false,
      features: [OnlineCapability.userData],
      needs: [OnlineCapability.userData, OnlineCapability.statePush],
    );
    String? target;
    await _show(tester, blueprint, onOpenStep: (value) => target = value);
    expect(_insideTrace(find.text('在线需求：用户数据')), findsOneWidget);
    expect(_insideTrace(find.text('在线需求：状态推送')), findsOneWidget);
    expect(_insideTrace(find.text('本地能力：用户数据')), findsOneWidget);
    expect(
      _insideTrace(find.text('尚未分配给远端服务 → 尚无对应业务契约或来源绑定')),
      findsNWidgets(2),
    );
    await _tap(
      tester,
      find.byKey(
        const ValueKey(
          'service-trace-open:onlineRequirement:unassigned:statePush',
        ),
      ),
    );
    expect(target, 'capabilities');
    expect(
      blueprint.architecture.roles.single.attributes['runtimeLocation'],
      'local',
    );
    expect(blueprint.requirements.nodes, isEmpty);
    expect(find.textContaining('添加已确认的房间示例'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已接通世界Boss职责可装配，待源码绑定不冒充本次运行验收', (tester) async {
    final blueprint = _design(features: [OnlineCapability.worldBoss]);
    final plan = _compose(blueprint);
    expect(ServiceAssemblyPlan.resolve(blueprint).valid, isTrue);
    expect(
      const GenerationReadinessUseCase()
          .check(blueprint: blueprint, plan: plan)
          .ready,
      isTrue,
    );
    await _show(tester, blueprint);
    expect(_insideTrace(find.text('在线需求：世界 Boss 验证')), findsOneWidget);
    expect(find.textContaining('世界 Boss 验证属于本轮必做功能'), findsNothing);
    expect(find.text('$_serviceName · 世界 Boss 验证：待源码绑定'), findsNothing);
    expect(_insideTrace(find.textContaining('→ 待源码绑定')), findsOneWidget);
    expect(find.textContaining('契约存在不代表实现已接通或完成验收。'), findsOneWidget);
    expect(find.textContaining('核验通过'), findsNothing);
    expect(find.textContaining('运行验收通过'), findsNothing);
    expect(ServiceDesign.read(blueprint.architecture.roles.single)!.features, {
      OnlineCapability.worldBoss,
    });
    expect(blueprint.bindings, isEmpty);
    expect(find.textContaining('contract.service.'), findsNothing);
    await _tap(tester, find.byKey(const ValueKey('review-source-details')));
    expect(find.text('$_serviceName · 世界 Boss 验证：待源码绑定'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Boss已接通仍不能遮盖未配置入口的中文缺口和修正定位', (tester) async {
    final original = _design(features: [OnlineCapability.worldBoss]);
    final json = original.toJson();
    (json['architecture'] as Map)['endpoints'] = <Object>[];
    final blueprint = BlueprintDocument.fromJson(json);
    final plan = _compose(blueprint);
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: plan,
    );
    expect(readiness.ready, isFalse);
    expect(
      readiness.blockers.any(
        (issue) => issue.message.contains('需要一个外部业务入口或明确调用它的服务'),
      ),
      isTrue,
    );
    String? target;
    await _show(tester, blueprint, onOpenStep: (value) => target = value);
    expect(find.textContaining('需要一个外部业务入口或明确调用它的服务'), findsWidgets);
    expect(find.text('$_serviceName · 世界 Boss 验证：待完成实现或绑定'), findsOneWidget);
    expect(_insideTrace(find.textContaining('→ 待源码绑定')), findsNothing);
    expect(find.textContaining('已支持，待选择源码绑定/核验'), findsNothing);
    expect(find.textContaining('核验通过'), findsNothing);
    expect(find.textContaining('contract.service.'), findsNothing);
    await _tap(tester, find.byKey(const ValueKey('review-source-details')));
    expect(find.text('$_serviceName · 世界 Boss 验证：待完成实现或绑定'), findsNWidgets(2));
    await _tap(
      tester,
      find.byKey(
        const ValueKey(
          'service-trace-open:onlineRequirement:$_serviceId:worldBoss',
        ),
      ),
    );
    expect(target, 'capabilities');
    expect(blueprint.architecture.endpoints, isEmpty);
    expect(ServiceDesign.read(blueprint.architecture.roles.single)!.features, {
      OnlineCapability.worldBoss,
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('六能力主动作唯一且可直接触发，窄视口不横向溢出或重复待绑定', (tester) async {
    final blueprint = _design(features: OnlineCapability.values);
    var generated = 0;
    var exported = 0;
    await _show(
      tester,
      blueprint,
      size: const Size(600, 900),
      onGenerate: () => generated++,
      onGeneratePlanOnly: () => exported++,
    );
    final generate = find.byKey(const ValueKey('review-generate-project'));
    final export = find.byKey(const ValueKey('review-export-plan'));
    expect(generate, findsOneWidget);
    expect(export, findsOneWidget);
    expect(generate.hitTestable(), findsOneWidget);
    expect(tester.getRect(generate).bottom, lessThanOrEqualTo(900));
    await tester.tap(generate);
    await tester.tap(export);
    expect(generated, 1);
    expect(exported, 1);
    expect(find.text('下一步'), findsNothing);
    expect(_insideTrace(find.textContaining('→ 待源码绑定')), findsNWidgets(6));
    expect(find.textContaining('运行验收通过'), findsNothing);
    await _tap(tester, find.byKey(const ValueKey('review-source-details')));
    for (final feature in OnlineCapability.values) {
      expect(
        find.text('$_serviceName · ${feature.label}：待源码绑定'),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('主动作沿共享阻断和生成中状态禁用，计划资料包不冒充运行工程', (tester) async {
    var generated = 0;
    var exported = 0;
    final original = _design(features: [OnlineCapability.worldBoss]);
    final json = original.toJson();
    (json['architecture'] as Map)['endpoints'] = <Object>[];
    await _show(
      tester,
      BlueprintDocument.fromJson(json),
      onGenerate: () => generated++,
      onGeneratePlanOnly: () => exported++,
    );
    final generate = find.byKey(const ValueKey('review-generate-project'));
    final export = find.byKey(const ValueKey('review-export-plan'));
    expect(tester.widget<FilledButton>(generate).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(export).onPressed, isNotNull);
    expect(find.text('生成条件未就绪'), findsOneWidget);
    expect(find.textContaining('不包含可运行的 Java 服务端源码'), findsOneWidget);
    await tester.tap(export);
    expect(exported, 1);
    expect(generated, 0);
    await _show(
      tester,
      original,
      generating: true,
      onGenerate: () => generated++,
    );
    expect(tester.widget<FilledButton>(generate).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(export).onPressed, isNull);
    expect(find.text('正在生成…'), findsOneWidget);
    expect(find.text('正在写入…'), findsNothing);
    expect(generated, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('服务新增但需求未确认的能力保留提示并定位运行边界', (tester) async {
    final blueprint = _design(features: [OnlineCapability.userData], needs: []);
    String? target;
    await _show(tester, blueprint, onOpenStep: (value) => target = value);
    expect(_insideTrace(find.text('服务已选、在线需求待确认：用户数据')), findsOneWidget);
    expect(find.textContaining('服务选择了用户数据，请在需求阶段确认'), findsWidgets);
    await _tap(
      tester,
      find.byKey(
        const ValueKey(
          'service-trace-open:unconfirmedOnline:$_serviceId:userData',
        ),
      ),
    );
    expect(target, 'requirements');
    expect(
      RuntimeBoundary.read(blueprint.extensions)!.onlineCapabilities,
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('已声明来源仍显示待本次核验，provider与摘要仅在技术详情', (tester) async {
    final blueprint = const RepositoryImplementationBinding().bind(
      _design(),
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
    await _show(tester, blueprint);
    expect(_insideTrace(find.textContaining('已声明绑定，待本次核验')), findsNWidgets(2));
    expect(find.textContaining('核验通过'), findsNothing);
    expect(find.textContaining('repository.service.userData'), findsNothing);
    expect(find.textContaining('a' * 64), findsNothing);
    await _tap(
      tester,
      find.byKey(
        const ValueKey(
          'service-trace-details:onlineRequirement:$_serviceId:userData',
        ),
      ),
    );
    expect(find.textContaining('repository.service.userData'), findsOneWidget);
    expect(find.textContaining('a' * 64), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('不联网所选本地能力可追踪，混入的旧文字需求仍保留', (tester) async {
    final local = _design(
      remote: false,
      network: false,
      features: [OnlineCapability.userData],
    );
    final blueprint = BlueprintDocument.fromJson({
      ...local.toJson(),
      'requirements': const RequirementGraph(
        nodes: [
          RequirementNode(id: 'legacy.custom', description: '保留导入的旧文字需求'),
        ],
      ).toJson(),
    });
    await _show(tester, blueprint);
    expect(_insideTrace(find.text('本地能力：用户数据')), findsOneWidget);
    expect(_insideTrace(find.textContaining('0 项在线需求')), findsOneWidget);
    expect(find.text('文字需求关联与用户验收计划'), findsOneWidget);
    expect(find.widgetWithText(ExpansionTile, '保留导入的旧文字需求'), findsOneWidget);
    expect(find.text('还没有功能需求'), findsNothing);
    expect(blueprint.requirements.nodes, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('多条文字需求共享一个真实契约，来源与用户验收状态分别显示', (tester) async {
    final design = _design(features: [OnlineCapability.chat]);
    final graph = RequirementGraph(
      nodes: [
        for (final id in ['history', 'reconnect'])
          RequirementNode(
            id: id,
            description: '业务验收 $id',
            ownerRef: _serviceId,
            decision: DecisionState.confirmed,
            acceptanceRefs: ['$id.case'],
            attributes: {
              ServiceRequirementIntent.attributeKey:
                  const ServiceRequirementIntent(
                    mode: ServiceRequirementMode.capabilityAcceptance,
                    capability: OnlineCapability.chat,
                  ).toJson(),
            },
          ),
      ],
      acceptanceCases: [
        for (final id in ['history', 'reconnect'])
          AcceptanceCase(
            id: '$id.case',
            requirementRef: id,
            title: '$id 的案例',
            steps: const ['查询频道历史'],
            assertions: const ['返回有界历史与缺口标识'],
          ),
      ],
    );
    final blueprint = BlueprintDocument.fromJson({
      ...design.toJson(),
      'requirements': graph.toJson(),
    });
    final plan = _compose(blueprint);
    final resolution = ServiceAssemblyPlan.resolve(
      blueprint,
    ).requirementResolution;
    expect(resolution.valid, isTrue);
    expect(plan.contracts, hasLength(1));
    expect(
      resolution.entries.map((entry) => entry.declaration!.contract.id).toSet(),
      hasLength(1),
    );
    String? opened;
    await _show(tester, blueprint, onOpenStep: (step) => opened = step);
    for (final id in ['history', 'reconnect']) {
      final row = find.byKey(ValueKey('user-requirement-trace:$id'));
      expect(
        find.descendant(of: row, matching: find.textContaining('来源：待源码绑定')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.textContaining('用户验收：尚未执行')),
        findsOneWidget,
      );
      await _tap(
        tester,
        find.descendant(of: row, matching: find.text('业务验收 $id')),
      );
      expect(
        find.descendant(of: row, matching: find.textContaining('文字规则尚未核验实现')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.textContaining('需求是否满足尚未证实')),
        findsOneWidget,
      );
    }
    await _tap(tester, find.text('返回需求页修改此条目').last);
    expect(opened, 'requirements');
    expect(tester.takeException(), isNull);
  });
}
