import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/blueprint_requirement_summary.dart';
import 'package:prototype_builder_app/requirement_editor_step.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

BlueprintDocument _design() {
  const editing = ServiceDesignEditing();
  var blueprint = BlueprintDocument(
    project: const ProjectSpec(id: 'requirement-ui', name: '城镇服务'),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
          .copyWith(
            onlineCapabilities: [
              OnlineCapability.chat,
              OnlineCapability.friends,
            ],
          )
          .toJson(),
    },
  );
  blueprint = editing.save(
    blueprint,
    ServiceDesign(
      role: const BlueprintObject(
        id: 'town',
        name: '镇民服务',
        kind: 'role',
        scope: ScopeKind.role,
      ),
      location: ServiceRuntimeLocation.server,
      features: [OnlineCapability.chat, OnlineCapability.friends],
    ),
  );
  blueprint = editing.placeInProcess(
    blueprint,
    roleId: 'town',
    processId: 'process.town',
  );
  return editing.configureEndpoint(
    blueprint,
    roleId: 'town',
    transport: 'tcp',
    enabled: true,
  );
}

BlueprintDocument _withGraph(
  BlueprintDocument blueprint,
  RequirementGraph graph,
) => BlueprintDocument.fromJson({
  ...blueprint.toJson(),
  'requirements': graph.toJson(),
});

class _Harness {
  BlueprintDocument blueprint;
  _Harness(this.blueprint);
}

Future<_Harness> _show(WidgetTester tester, BlueprintDocument blueprint) async {
  tester.view.physicalSize = const Size(1400, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = _Harness(blueprint);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: StatefulBuilder(
            builder: (context, setState) => RequirementGraphEditor(
              summary: BlueprintRequirementSummary.fromBlueprint(
                harness.blueprint,
              ),
              graph: harness.blueprint.requirements,
              owners: harness.blueprint.architecture.allObjects,
              serviceAssembly: ServiceAssemblyPlan.resolve(harness.blueprint),
              onChanged: (graph) => setState(
                () => harness.blueprint = _withGraph(harness.blueprint, graph),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String key, String label) async {
  await _tap(tester, find.byKey(ValueKey(key)));
  await _tap(tester, find.text(label).last);
}

void main() {
  testWidgets('用途不猜测，服务和已选能力关联一项完整验收后共享准入通过', (tester) async {
    final harness = await _show(tester, _design());
    await _tap(tester, find.text('添加需求'));
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const ValueKey('requirement-purpose')),
          )
          .initialValue,
      isNull,
    );
    final owners = tester.widget<DropdownButton<String?>>(
      find.descendant(
        of: find.byKey(const ValueKey('requirement-owner')),
        matching: find.byType(DropdownButton<String?>),
      ),
    );
    expect(owners.items!.map((item) => item.value).whereType<String>(), [
      'town',
    ]);
    await tester.enterText(_field('需求描述'), '重连后查询频道历史并识别缺口');
    await _choose(tester, 'requirement-purpose', '记录已选能力与验收计划');
    await _choose(tester, 'requirement-owner', '镇民服务');
    final capabilities = tester.widget<DropdownButton<String>>(
      find.descendant(
        of: find.byKey(const ValueKey('requirement-capability-town')),
        matching: find.byType(DropdownButton<String>),
      ),
    );
    expect(capabilities.items!.map((item) => item.value), ['chat', 'friends']);
    await _choose(
      tester,
      'requirement-capability-town',
      OnlineCapability.chat.label,
    );
    await _choose(tester, 'requirement-decision', '已确认');
    await _tap(tester, find.text('添加验收'));
    await tester.enterText(_field('验收标题'), '频道历史重连');
    await _tap(tester, find.text('添加').last);
    expect(find.text('请填写至少一个驱动步骤和一个可观察断言。'), findsOneWidget);
    await tester.enterText(_field('驱动步骤，每行一个'), '重新连接并读取频道水位');
    await tester.enterText(_field('断言，每行一个'), '历史缺口明确返回');
    await _tap(tester, find.text('添加').last);
    await _tap(tester, find.text('保存需求'));
    final assembly = ServiceAssemblyPlan.resolve(harness.blueprint);
    expect(assembly.diagnostics, isEmpty);
    expect(assembly.requirementResolution.entries.single.valid, isTrue);
    expect(
      assembly.requirementResolution.entries.single.requirementSatisfied,
      isFalse,
    );
    expect(harness.blueprint.requirements.acceptanceCases, hasLength(1));
    expect(
      harness.blueprint.requirements.nodes.single.attributes.containsKey(
        'contract',
      ),
      isFalse,
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: harness.blueprint, catalog: builtInCatalog()),
    );
    expect(
      const GenerationReadinessUseCase()
          .check(blueprint: harness.blueprint, plan: plan)
          .ready,
      isTrue,
    );
    expect(find.text('计划案例 1 项 · 尚未执行'), findsOneWidget);
  });

  testWidgets('待关联草稿保留空用途，确认与运行规则均不伪装已实现', (tester) async {
    final harness = await _show(tester, _design());
    await _tap(tester, find.text('添加需求'));
    await tester.enterText(_field('需求描述'), '需要额外的聊天审核规则');
    await _tap(tester, find.text('保存需求'));
    expect(
      harness.blueprint.requirements.nodes.single.attributes.containsKey(
        'serviceRequirement',
      ),
      isFalse,
    );
    expect(
      ServiceAssemblyPlan.resolve(
        harness.blueprint,
      ).requirementResolution.valid,
      isFalse,
    );
    await _tap(tester, find.byTooltip('编辑需求与验收'));
    await _choose(tester, 'requirement-purpose', '新增或改变运行规则');
    await _choose(tester, 'requirement-owner', '镇民服务');
    await _choose(
      tester,
      'requirement-capability-town',
      OnlineCapability.chat.label,
    );
    await _choose(tester, 'requirement-decision', '已确认');
    await _tap(tester, find.text('保存需求'));
    final entry = ServiceAssemblyPlan.resolve(
      harness.blueprint,
    ).requirementResolution.entries.single;
    expect(entry.intent!.mode, ServiceRequirementMode.runtimeRule);
    expect(
      entry.diagnostics.map((item) => item.code),
      contains('REQUIREMENT-BINDING-RUNTIME-GAP'),
    );
    expect(entry.acceptanceExecution, 'notRun');
  });

  testWidgets('失效关联可见，编辑描述不删除旧边、验收或未知高级字段，已有ID只读', (tester) async {
    const node = RequirementNode(
      id: 'keep',
      description: '旧验收需求',
      ownerRef: 'removed.service',
      acceptanceRefs: ['kept.case', 'missing.case'],
      attributes: {
        'serviceRequirement': {
          'mode': 'future-mode',
          'capability': 'future-feature',
          'unknown': 'keep',
        },
        'contract': {
          'inputs': [3, 'retained'],
          'executionDomainRef': 123,
          'unknown': {'keep': true},
        },
      },
    );
    const graph = RequirementGraph(
      nodes: [node],
      edges: [
        RequirementEdge(from: 'keep', to: 'missing-node', relation: 'then'),
      ],
      acceptanceCases: [
        AcceptanceCase(
          id: 'kept.case',
          requirementRef: 'keep',
          title: '旧案例',
          steps: ['步骤'],
          assertions: ['断言'],
        ),
        AcceptanceCase(
          id: 'orphan.case',
          requirementRef: 'other',
          title: '无关联案例',
        ),
      ],
    );
    final harness = await _show(tester, _withGraph(_design(), graph));
    await _tap(tester, find.byTooltip('编辑需求与验收'));
    expect(find.text('原用途未知（保留待修正）'), findsWidgets);
    expect(find.text('原负责人已失效（保留待修正）'), findsWidgets);
    expect(find.text('原能力未在当前服务选择（保留待修正）'), findsWidgets);
    await tester.enterText(_field('需求描述'), '只改描述');
    await _tap(tester, find.text('高级：状态、约束与交互约定'));
    expect(tester.widget<TextField>(_field('稳定 ID')).readOnly, isTrue);
    await _tap(tester, find.text('保存需求'));
    expect(
      harness.blueprint.requirements.edges.map((item) => item.toJson()),
      graph.edges.map((item) => item.toJson()),
    );
    expect(
      harness.blueprint.requirements.acceptanceCases.map(
        (item) => item.toJson(),
      ),
      graph.acceptanceCases.map((item) => item.toJson()),
    );
    expect(
      harness.blueprint.requirements.nodes.single.acceptanceRefs,
      node.acceptanceRefs,
    );
    expect(
      harness.blueprint.requirements.nodes.single.attributes,
      node.attributes,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('上游移除能力后保留原引用，只有显式重新选择才改变关联', (tester) async {
    final blueprint = _design();
    final selected = ServiceDesign.read(blueprint.architecture.roles.single)!;
    final reduced = const ServiceDesignEditing().save(
      blueprint,
      ServiceDesign(
        role: selected.role,
        location: selected.location,
        features: [OnlineCapability.friends],
      ),
    );
    final graph = RequirementGraph(
      nodes: [
        RequirementNode(
          id: 'existing',
          description: '用户验收意图仍需复核',
          ownerRef: 'town',
          decision: DecisionState.confirmed,
          acceptanceRefs: const ['case.existing'],
          attributes: {
            ServiceRequirementIntent.attributeKey:
                const ServiceRequirementIntent(
                  mode: ServiceRequirementMode.capabilityAcceptance,
                  capability: OnlineCapability.chat,
                ).toJson(),
          },
        ),
      ],
      acceptanceCases: const [
        AcceptanceCase(
          id: 'case.existing',
          requirementRef: 'existing',
          title: '原计划保留',
          steps: ['执行查询'],
          assertions: ['审查结果'],
        ),
      ],
    );
    final harness = await _show(tester, _withGraph(reduced, graph));
    await _tap(tester, find.byTooltip('编辑需求与验收'));
    expect(find.text('原能力未在当前服务选择（保留待修正）'), findsWidgets);
    await _tap(tester, find.text('保存需求'));
    expect(
      ServiceRequirementIntent.read(
        harness.blueprint.requirements.nodes.single,
      )!.capability,
      OnlineCapability.chat,
    );
    expect(
      ServiceAssemblyPlan.resolve(
        harness.blueprint,
      ).requirementResolution.entries.single.valid,
      isFalse,
    );
    await _tap(tester, find.byTooltip('编辑需求与验收'));
    await _choose(
      tester,
      'requirement-capability-town',
      OnlineCapability.friends.label,
    );
    await _tap(tester, find.text('保存需求'));
    final entry = ServiceAssemblyPlan.resolve(
      harness.blueprint,
    ).requirementResolution.entries.single;
    expect(entry.intent!.capability, OnlineCapability.friends);
    expect(entry.valid, isTrue);
    expect(entry.textImplementationClaim, 'notEvaluated');
    expect(
      harness.blueprint.requirements.acceptanceCases.single.toJson(),
      graph.acceptanceCases.single.toJson(),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('重复服务ID导入不猜负责人或契约，打开编辑不崩且继续阻断', (tester) async {
    final original = _design();
    final json = original.toJson();
    final architecture = Map<String, dynamic>.from(json['architecture'] as Map);
    final roles = (architecture['roles'] as List).cast<Map<String, dynamic>>();
    architecture['roles'] = [
      ...roles,
      {...roles.single, 'name': '另一个同标识服务'},
    ];
    const node = RequirementNode(
      id: 'duplicate.owner',
      description: '重复服务关联待修正',
      ownerRef: 'town',
      decision: DecisionState.confirmed,
      acceptanceRefs: ['duplicate.case'],
      attributes: {
        'serviceRequirement': {
          'mode': 'capabilityAcceptance',
          'capability': 'chat',
        },
      },
    );
    final duplicate = BlueprintDocument.fromJson({
      ...json,
      'architecture': architecture,
      'requirements': const RequirementGraph(
        nodes: [node],
        acceptanceCases: [
          AcceptanceCase(
            id: 'duplicate.case',
            requirementRef: 'duplicate.owner',
            title: '原案例保留',
            steps: ['查询历史'],
            assertions: ['结果可见'],
          ),
        ],
      ).toJson(),
    });
    final harness = await _show(tester, duplicate);
    await _tap(tester, find.byTooltip('编辑需求与验收'));
    final owner = tester.widget<DropdownButton<String?>>(
      find.descendant(
        of: find.byKey(const ValueKey('requirement-owner')),
        matching: find.byType(DropdownButton<String?>),
      ),
    );
    expect(owner.items!.where((item) => item.value == 'town'), hasLength(1));
    expect(
      owner.items!.singleWhere((item) => item.value == 'town').enabled,
      isFalse,
    );
    expect(find.text('负责人引用有歧义（保留待修正）'), findsWidgets);
    final capabilities = tester.widget<DropdownButton<String>>(
      find.descendant(
        of: find.byKey(const ValueKey('requirement-capability-town')),
        matching: find.byType(DropdownButton<String>),
      ),
    );
    expect(capabilities.items!.map((item) => item.value), ['chat']);
    expect(find.text('原能力未在当前服务选择（保留待修正）'), findsWidgets);
    expect(find.text('查看实际契约、参数来源与失败责任（只读）'), findsNothing);
    await tester.enterText(_field('需求描述'), '修改描述仍不消除歧义');
    await _tap(tester, find.text('保存需求'));
    expect(harness.blueprint.architecture.roles, hasLength(2));
    expect(harness.blueprint.requirements.nodes.single.ownerRef, 'town');
    expect(
      harness.blueprint.requirements.nodes.single.attributes,
      node.attributes,
    );
    final assembly = ServiceAssemblyPlan.resolve(harness.blueprint);
    expect(assembly.requirementResolution.entries.single.declaration, isNull);
    expect(assembly.requirementResolution.valid, isFalse);
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: harness.blueprint, catalog: builtInCatalog()),
    );
    expect(
      const GenerationReadinessUseCase()
          .check(blueprint: harness.blueprint, plan: plan)
          .ready,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });
}
