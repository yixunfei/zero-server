import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';
import 'service_assembly_plan_test.dart' as fixture;

const owner = 'service.town.runtime.online';
BlueprintDocument design(
        {Set<OnlineCapability> features = const {OnlineCapability.chat},
        bool online = true}) =>
    fixture.design(id: owner, features: features, online: online);

RequirementNode node(
        {String id = 'requirement.chat',
        String? service = owner,
        OnlineCapability feature = OnlineCapability.chat,
        ServiceRequirementMode mode =
            ServiceRequirementMode.capabilityAcceptance}) =>
    RequirementNode(
        id: id,
        description: '业务需求与验收计划',
        decision: DecisionState.confirmed,
        ownerRef: service,
        acceptanceRefs: [
          '$id.acceptance'
        ],
        attributes: {
          'serviceRequirement':
              ServiceRequirementIntent(mode: mode, capability: feature).toJson()
        });

AcceptanceCase acceptance(RequirementNode node) => AcceptanceCase(
    id: '${node.id}.acceptance',
    requirementRef: node.id,
    title: '业务可观察的结果',
    steps: const ['使用有效身份查询当前业务状态'],
    assertions: const ['权限范围内返回当前状态'],
    kind: 'positive');

RequirementNode changed(RequirementNode value, Map<String, Object?> fields) =>
    RequirementNode.fromJson({...value.toJson(), ...fields});

BlueprintDocument withGraph(
        BlueprintDocument value, List<RequirementNode> nodes,
        {List<AcceptanceCase>? cases,
        List<RequirementEdge> edges = const [],
        List<String> questions = const []}) =>
    BlueprintDocument.fromJson({
      ...value.toJson(),
      'requirements': RequirementGraph(
              nodes: nodes,
              acceptanceCases: cases ?? nodes.map(acceptance).toList(),
              edges: edges,
              openQuestionRefs: questions)
          .toJson()
    });

List<String> blockingPaths(ServiceAssemblyPlan plan) => plan.diagnostics
    .where((issue) => issue.blocking)
    .map((issue) => issue.path)
    .toList();

void main() {
  test('真实蓝图codec往返保留关联和案例，不改变输入或执行状态', () {
    final blueprint = withGraph(design(), [node()]);
    const codec = BlueprintCodec();
    final before = codec.encode(blueprint);
    final restored = codec.decode(before);
    final result = ServiceAssemblyPlan.resolve(restored).requirementResolution;
    expect(result.valid, isTrue);
    expect(codec.encode(blueprint), before);
    expect(codec.encode(restored), before);
    expect(result.entries.single.requirement.toJson(),
        blueprint.requirements.nodes.single.toJson());
    expect(result.toJson()['acceptanceExecution'], 'notRun');
    expect(result.toJson()['requirementSatisfied'], isFalse);
  });

  test('每项真实能力可关联一个完整案例，不引入其他能力或复制契约', () {
    for (final feature in OnlineCapability.values) {
      final initial = design(features: {feature});
      final baseline = ServiceAssemblyPlan.resolve(initial);
      final requirement = node(feature: feature);
      final blueprint = withGraph(initial, [requirement]);
      final plan = ServiceAssemblyPlan.resolve(blueprint);
      expect(plan.diagnostics, isEmpty, reason: feature.name);
      expect(plan.valid, isTrue);
      expect(plan.requiredModules, baseline.requiredModules);
      expect(plan.bindings.map((b) => b.toJson()),
          baseline.bindings.map((b) => b.toJson()));
      expect(plan.contracts.map((c) => c.toJson()),
          baseline.contracts.map((c) => c.toJson()));
      final entry = plan.requirementResolution.byRequirementId[requirement.id]!;
      expect(
          identical(entry.declaration, plan.serviceContracts.single), isTrue);
      expect(identical(entry.declaration!.contract, plan.contracts.single),
          isTrue);
      expect(entry.missingAcceptanceKinds,
          {'invalid', 'duplicate', 'recovery', 'unknownResult'});
      final composition = const PrototypeComposer().compose(
          CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
      expect(
          const GenerationReadinessUseCase()
              .check(blueprint: blueprint, plan: composition)
              .ready,
          isTrue);
    }
  });

  test('自由文字与确认不提升实现或运行验收状态；报告保留完整案例', () {
    final requirement = changed(node(), {'description': '任意尚未验证的业务断言'});
    final entry =
        ServiceAssemblyPlan.resolve(withGraph(design(), [requirement]))
            .requirementResolution
            .entries
            .single;
    final json = entry.toJson();
    expect(entry.valid, isTrue);
    expect(entry.textImplementationClaim, 'notEvaluated');
    expect(entry.acceptanceExecution, 'notRun');
    expect(entry.requirementSatisfied, isFalse);
    expect(json['requirementSatisfied'], isFalse);
    expect((json['acceptanceCases'] as List).single,
        {...acceptance(requirement).toJson(), 'execution': 'notRun'});
  });

  test('同一服务能力接多条需求仍只有一个声明且没有新owner', () {
    final first = node(id: 'requirement.one');
    final second = node(id: 'requirement.two');
    final plan =
        ServiceAssemblyPlan.resolve(withGraph(design(), [first, second]));
    expect(plan.valid, isTrue);
    expect(plan.contracts, hasLength(1));
    expect(plan.requirementResolution.entries, hasLength(2));
    expect(
        plan.requirementResolution.entries.every(
            (e) => identical(e.declaration, plan.serviceContracts.single)),
        isTrue);
    expect(plan.contracts.single.requirementRef, 'service.$owner.chat');
    expect(plan.contracts.single.acceptanceRefs, isEmpty);
  });

  test('两服务同能力按精确owner关联，包括含点的服务ID', () {
    var blueprint = design();
    const other = 'service.another.chat';
    blueprint = fixture.editing.save(
        blueprint,
        ServiceDesign(
            role: const BlueprintObject(
                id: other, kind: 'role', name: '另一个服务', scope: ScopeKind.role),
            location: ServiceRuntimeLocation.server,
            features: [OnlineCapability.chat]));
    blueprint = fixture.editing
        .placeInProcess(blueprint, roleId: other, processId: 'process.main');
    blueprint = fixture.editing.configureEndpoint(blueprint,
        roleId: other, transport: 'tcp', enabled: true);
    final plan = ServiceAssemblyPlan.resolve(
        withGraph(blueprint, [node(service: other)]));
    expect(plan.valid, isTrue);
    expect(plan.requirementResolution.entries.single.declaration!.service.id,
        other);
    expect(
        plan.requirementResolution.entries.single.declaration!.contract
            .stateOwnerRef,
        other);
  });

  test('本地关联复用同一解析且不增加网络依赖或监听', () {
    final blueprint = withGraph(
        design(features: {OnlineCapability.userData}, online: false),
        [node(feature: OnlineCapability.userData)]);
    final plan = ServiceAssemblyPlan.resolve(blueprint);
    expect(plan.valid, isTrue);
    expect(plan.network, isFalse);
    expect(plan.requiredModules, {'zero-data-json'});
    expect(plan.endpoints.values.expand((e) => e), isEmpty);
  });

  test('pending/deferred/excluded和缺少或非法owner不能绕过', () {
    for (final state in [
      DecisionState.pending,
      DecisionState.deferred,
      DecisionState.excluded
    ]) {
      final plan = ServiceAssemblyPlan.resolve(withGraph(design(), [
        changed(node(), {'decision': state.name})
      ]));
      expect(blockingPaths(plan),
          contains('requirements.nodes.requirement.chat.decision'));
    }
    for (final service in [null, '', 'process.main', 'missing.service']) {
      final plan = ServiceAssemblyPlan.resolve(
          withGraph(design(), [node(service: service)]));
      expect(blockingPaths(plan),
          contains('requirements.nodes.requirement.chat.ownerRef'));
    }
  });

  test('未选或移除能力保留失效节点而拒绝，runtimeRule不因确认变实现', () {
    final requirement = node(feature: OnlineCapability.ranking);
    final blueprint = withGraph(design(), [requirement]);
    expect(
        blockingPaths(ServiceAssemblyPlan.resolve(blueprint)),
        contains(
            'requirements.nodes.requirement.chat.attributes.serviceRequirement.capability'));
    expect(blueprint.requirements.nodes.single.toJson(), requirement.toJson());
    final plan = ServiceAssemblyPlan.resolve(
        withGraph(design(), [node(mode: ServiceRequirementMode.runtimeRule)]));
    expect(plan.diagnostics.map((d) => d.code),
        contains('REQUIREMENT-BINDING-RUNTIME-GAP'));
    expect(plan.requirementResolution.entries.single.requirementSatisfied,
        isFalse);
  });

  test('旧垂直、未知属性与每个非法关联子键都有精确路径且保留', () {
    final requirement = changed(node(), {
      'attributes': {
        'verticalCapabilityRef': 'CAP.ROOM_LIFECYCLE',
        'futurePolicy': true,
        'serviceRequirement': {
          'mode': 'unknown',
          'capability': 'missing',
          'passed': true
        }
      }
    });
    final blueprint = withGraph(design(), [requirement]);
    final paths = blockingPaths(ServiceAssemblyPlan.resolve(blueprint));
    for (final key in [
      'verticalCapabilityRef',
      'futurePolicy',
      'serviceRequirement.mode',
      'serviceRequirement.capability',
      'serviceRequirement.passed'
    ]) {
      expect(paths,
          contains('requirements.nodes.requirement.chat.attributes.$key'));
    }
    expect(
        blueprint.requirements.nodes.single.attributes, requirement.attributes);
    expect(
        blockingPaths(ServiceAssemblyPlan.resolve(withGraph(design(), [
          changed(node(), {'attributes': {}})
        ]))),
        contains(
            'requirements.nodes.requirement.chat.attributes.serviceRequirement'));
  });

  test('合同声明只核对实际值，不覆盖预算、策略或执行域', () {
    final initial = design();
    final contract = ServiceAssemblyPlan.resolve(initial).contracts.single;
    final original = node();
    RequirementNode claim(Map<String, dynamic> fields) => changed(original, {
          'attributes': {...original.attributes, 'contract': fields}
        });
    final valid = claim({
      'inputs': contract.inputs,
      'outputs': contract.outputs,
      'executionDomainRef': contract.executionDomainRef,
      'failurePolicy': {'duplicate': contract.failurePolicy['duplicate']},
      'resourceBudget': {
        'runtime.network.maxConnections':
            contract.resourceBudget['runtime.network.maxConnections']
      }
    });
    expect(
        ServiceAssemblyPlan.resolve(withGraph(initial, [valid])).valid, isTrue);
    for (final (field, value, suffix) in <(String, Object?, String)>[
      ('inputs', ['another-input'], ''),
      ('outputs', [], ''),
      ('executionDomainRef', 'not-the-owner', ''),
      ('failurePolicy', {'duplicate': 'retry-unlimited'}, '.duplicate'),
      (
        'resourceBudget',
        {'runtime.network.maxConnections': 0},
        '.runtime.network.maxConnections'
      ),
      ('unknown', true, '')
    ]) {
      expect(
          blockingPaths(ServiceAssemblyPlan.resolve(withGraph(initial, [
            claim({field: value})
          ]))),
          contains(
              'requirements.nodes.requirement.chat.attributes.contract.$field$suffix'));
    }
  });

  test('真实owner数据域可引用，前缀状态/约束/流程/问题不静默消费', () {
    final initial = design(features: {OnlineCapability.userData});
    final domain = ServiceAssemblyPlan.resolve(initial).dataDomains[owner]!.id;
    final valid = changed(node(feature: OnlineCapability.userData), {
      'stateRefs': [owner, domain]
    });
    expect(
        ServiceAssemblyPlan.resolve(withGraph(initial, [valid])).valid, isTrue);
    final invalid = changed(valid, {
      'stateRefs': ['state.fake'],
      'constraintRefs': ['constraint.fake=1']
    });
    final plan = ServiceAssemblyPlan.resolve(withGraph(initial, [
      invalid
    ], edges: [
      RequirementEdge(from: invalid.id, to: 'missing', relation: 'then')
    ], questions: [
      'question.1'
    ]));
    expect(
        blockingPaths(plan),
        containsAll([
          'requirements.nodes.requirement.chat.stateRefs[0]',
          'requirements.nodes.requirement.chat.constraintRefs[0]',
          'requirements.edges[0]',
          'requirements.openQuestionRefs[0]'
        ]));
  });

  test('案例双向关联精确，重复/错属/孤儿/缺步骤/未知类型均拒绝', () {
    final first = node();
    final second = node(id: 'requirement.other');
    final original = acceptance(first);
    final invalidCases = <AcceptanceCase>[
      AcceptanceCase(
          id: original.id,
          requirementRef: first.id,
          title: '缺步骤',
          assertions: ['断言']),
      AcceptanceCase(
          id: original.id,
          requirementRef: first.id,
          title: '空断言',
          steps: ['步骤'],
          assertions: [' ']),
      AcceptanceCase(
          id: original.id,
          requirementRef: first.id,
          title: '未知类型',
          steps: ['步骤'],
          assertions: ['断言'],
          kind: 'passed')
    ];
    for (final item in invalidCases) {
      expect(
          ServiceAssemblyPlan.resolve(
              withGraph(design(), [first], cases: [item])).valid,
          isFalse);
    }
    for (final refs in <List<String>>[
      [],
      ['missing'],
      [original.id, original.id],
      ['${second.id}.acceptance']
    ]) {
      expect(
          ServiceAssemblyPlan.resolve(withGraph(design(), [
            changed(first, {'acceptanceRefs': refs}),
            second
          ], cases: [
            original,
            acceptance(second)
          ])).valid,
          isFalse);
    }
    expect(
        ServiceAssemblyPlan.resolve(
            withGraph(design(), [first], cases: [original, original])).valid,
        isFalse);
    final orphan =
        ServiceAssemblyPlan.resolve(withGraph(design(), [], cases: [original]));
    expect(orphan.valid, isFalse);
    expect(orphan.requirementResolution.diagnostics, isNotEmpty);
  });

  test('关联结果集合不可变；重复节点不在便捷索引中任选一个', () {
    final plan = ServiceAssemblyPlan.resolve(withGraph(design(), [node()]));
    final result = plan.requirementResolution;
    expect(() => result.entries.clear(), throwsUnsupportedError);
    expect(() => result.byRequirementId.clear(), throwsUnsupportedError);
    expect(() => result.entries.single.acceptanceCases.clear(),
        throwsUnsupportedError);
    expect(() => result.entries.single.requirement.acceptanceRefs.clear(),
        throwsUnsupportedError);
    expect(
        () => (result.entries.single.requirement
                .attributes['serviceRequirement'] as Map)
            .clear(),
        throwsUnsupportedError);
    expect(() => plan.contracts.single.resourceBudget.clear(),
        throwsUnsupportedError);
    final repeated =
        ServiceAssemblyPlan.resolve(withGraph(design(), [node(), node()]));
    expect(repeated.valid, isFalse);
    expect(repeated.requirementResolution.byRequirementId, isEmpty);
    expect(
        repeated.requirementResolution.entries
            .every((entry) => entry.declaration == null),
        isTrue);
  });

  test('没有节点的旧职责设计不变，其他未消费字段仍在其真实路径阻断', () {
    expect(ServiceAssemblyPlan.resolve(design()).requirementResolution.entries,
        isEmpty);
    final baseline = design().toJson();
    final blueprint = BlueprintDocument.fromJson({
      ...baseline,
      'openQuestions': ['真实未决问题']
    });
    expect(blockingPaths(ServiceAssemblyPlan.resolve(blueprint)),
        contains('openQuestions'));
  });
}
