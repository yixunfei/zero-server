import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

const _limit = 'runtime.network.maxInflight';
const _drain = 'runtime.network.drainMillis';
const _connections = ServiceProcessNetworkBudget.maxConnections;

BlueprintDocument _fixture(List<ConfigValue> values) {
  const editing = ServiceDesignEditing();
  var blueprint = BlueprintDocument(
    schemaVersion: ModuleInstanceSpec.schemaVersion,
    project: const ProjectSpec(id: 'budget', name: '部署预算'),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.serverOnly()
          .copyWith(deployment: ServerDeployment.singleMachine)
          .toJson(),
    },
    configuration: values,
  );
  for (final (id, process) in [('a', 'one'), ('b', 'one'), ('c', 'two')]) {
    blueprint = editing.save(
      blueprint,
      ServiceDesign(
        role: BlueprintObject(
          id: id,
          name: id,
          kind: 'role',
          scope: ScopeKind.role,
        ),
        location: ServiceRuntimeLocation.server,
        features: const {},
      ),
    );
    blueprint =
        editing.placeInProcess(blueprint, roleId: id, processId: process);
    blueprint = editing.configureEndpoint(
      blueprint,
      roleId: id,
      transport: 'tcp',
      enabled: true,
      security: ServiceEndpointSecurity.plaintext,
    );
  }
  return blueprint;
}

ConfigValue _value(ScopeKind scope, int value,
        {String? ref, bool allow = true}) =>
    ConfigValue(
      path: _limit,
      type: 'int',
      value: value,
      unit: '个',
      source: 'fixture',
      scope: scope,
      scopeRef: ref,
      allowOverride: allow,
    );

BlueprintDocument _budget(BlueprintDocument base, String process, int limit,
        {bool allow = true}) =>
    ServiceProcessNetworkBudget.apply(
      base,
      process,
      {
        _limit: (value: limit, allowOverride: allow),
        _drain: (value: 170, allowOverride: true),
      },
      base: base,
    );

BlueprintDocument _environments(BlueprintDocument base) {
  final json = base.toJson();
  (json['architecture'] as Map)['environments'] = [
    for (final id in ['env.a', 'env.b'])
      BlueprintObject(
              id: id,
              name: id,
              kind: 'environment',
              scope: ScopeKind.environment)
          .toJson(),
  ];
  return BlueprintDocument.fromJson(json);
}

BlueprintDocument _assign(BlueprintDocument base, String process, String? id) =>
    ServiceProcessEnvironment.assign(base, process, id, base: base);

BlueprintDocument _environmentBudget(
        BlueprintDocument base, String id, int? value) =>
    ServiceProcessNetworkBudget.apply(
      base,
      id,
      {if (value != null) _limit: (value: value, allowOverride: true)},
      base: base,
      scope: ScopeKind.environment,
    );

void main() {
  test('连接准入上限具有独立进程、环境及成员来源', () {
    final original = _assign(_environments(_fixture([])), 'one', 'env.a');
    final process = ServiceProcessNetworkBudget.apply(
      original, 'one', {_connections: (value: 8, allowOverride: true)},
      base: original,
    );
    final environment = ServiceProcessNetworkBudget.apply(
      process, 'env.a', {_connections: (value: 4, allowOverride: false)},
      base: process, scope: ScopeKind.environment,
    );
    final plan = ServiceAssemblyPlan.resolve(environment);
    expect(plan.diagnostics, isEmpty);
    expect([
      for (final id in ['a', 'b', 'c']) plan.configurations[id]![_connections],
    ], [4, 4, 256]);
    final budget = plan.configurations['a']!.values[_connections]!;
    expect(budget.sourceChain, [
      'catalog.default',
      'deployment:one:service.process-network-budget',
      'environment:env.a:service.environment-network-budget',
    ]);
    final group = StatelessReplicaGroup('group', 'group', 'one', ['left', 'right']);
    final replica = StatelessReplicaAssembly(group, 'a',
        networkBudget: {_connections: budget});
    expect(() => replica.effectiveMemberBudget('left', {_connections: 2}),
        throwsFormatException);

    final cleared = ServiceProcessNetworkBudget.apply(environment, 'env.a', {},
        base: environment, scope: ScopeKind.environment);
    final inherited = ServiceAssemblyPlan.resolve(cleared)
        .configurations['a']!.values[_connections]!;
    expect(inherited.value, 8);
    expect(StatelessReplicaAssembly(group, 'a',
        networkBudget: {_connections: inherited})
        .effectiveMemberBudget('left', {_connections: 2})[_connections]!.value, 2);
    expect(original.configuration, isEmpty);
  });

  test('没有接收监听的进程无法生成连接准入覆盖', () {
    final original = const ServiceDesignEditing().configureEndpoint(
      _fixture([]), roleId: 'c', transport: 'tcp', enabled: false,
    );
    final configured = ServiceProcessNetworkBudget.apply(
      original, 'two', {_connections: (value: 2, allowOverride: false)},
      base: original,
    );
    final plan = ServiceAssemblyPlan.resolve(configured);
    expect(plan.diagnostics, contains(isA<Diagnostic>()
        .having((item) => item.path, 'path', 'configuration.$_connections')
        .having((item) => item.relatedIds, 'scope', ['two'])
        .having((item) => item.blocking, 'blocking', true)
        .having((item) => item.explanation, 'reason', contains('实际接收监听'))));
  });

  test('副本成员编辑独立，改名保留，删除已配置成员需要先清除', () {
    final base = _fixture([]);
    const editing = StatelessReplicaGroupEditing();
    final group = StatelessReplicaGroup('group', 'group', 'two', ['left', 'right']);
    final grouped = editing.apply(base, group.id, group, base: base);
    final configured = editing.configureMemberNetwork(
      grouped, group.id, 'left', {_limit: 3}, base: grouped,
    );
    final updated = editing.apply(
      configured, group.id,
      StatelessReplicaGroup(group.id, 'renamed', 'two', group.members),
      base: configured,
    );
    expect(StatelessReplicaGroup.read(updated.architecture.instanceGroups.single)
      .memberNetworkBudgets, {'left': {_limit: 3}});
    expect(
      () => editing.apply(updated, group.id,
        StatelessReplicaGroup(group.id, group.name, 'two', ['right', 'new']),
        base: updated),
      throwsFormatException,
    );
    expect(() => editing.apply(updated, group.id, null, base: updated), throwsFormatException);
    expect(() => editing.configureMemberNetwork(updated, group.id, 'missing', {_limit: 4}, base: updated),
      throwsFormatException);
    final cleared = editing.configureMemberNetwork(updated, group.id, 'left', {}, base: updated);
    expect(cleared.architecture.instanceGroups.single.attributes,
      isNot(contains(StatelessReplicaGroup.memberNetworkBudgetField)));
  });

  test('副本成员预算附加实例来源且尊重环境覆盖锁', () {
    final base = _environments(_fixture([_value(ScopeKind.project, 12)]));
    final assigned = _assign(base, 'two', 'env.a');
    final configured = _environmentBudget(assigned, 'env.a', 6);
    final group = StatelessReplicaGroup('group', 'group', 'two', ['left', 'right']);
    StatelessReplicaAssembly replica(BlueprintDocument design) {
      final service = ServiceDesign.read(design.architecture.roles.last)!;
      final budget = const ServiceConfigurationResolver().resolve(design, service);
      return StatelessReplicaAssembly(group, service.id, networkBudget: {
        for (final path in ServiceProcessNetworkBudget.paths) path: budget.values[path]!,
      });
    }
    final effective = replica(configured).effectiveMemberBudget('left', {_limit: 2});
    expect(effective[_limit]!.value, 2);
    expect(effective[_limit]!.sourceChain, [
      'catalog.default', 'project:budget:fixture',
      'environment:env.a:service.environment-network-budget', 'replica:group:left',
    ]);
    expect(replica(configured).effectiveMemberBudget('right', {})[_limit]!.value, 6);
    final locked = ServiceProcessNetworkBudget.apply(
      assigned, 'env.a', {_limit: (value: 6, allowOverride: false)},
      base: assigned, scope: ScopeKind.environment,
    );
    expect(() => replica(locked).effectiveMemberBudget('left', {_limit: 2}), throwsFormatException);
  });

  test('环境覆盖应用到所属进程的全部职责，清除回退职责及进程值', () {
    final base = _environments(_budget(
        _fixture([
          _value(ScopeKind.project, 12),
          _value(ScopeKind.role, 3, ref: 'b'),
        ]),
        'one',
        2));
    final assigned = _assign(_assign(base, 'one', 'env.a'), 'two', 'env.b');
    final scoped = _environmentBudget(
      _environmentBudget(assigned, 'env.a', 4),
      'env.b',
      6,
    );
    final plan = ServiceAssemblyPlan.resolve(scoped);
    expect(plan.diagnostics, isEmpty);
    expect(const ConfigurationScopeResolver().resolve(scoped).diagnostics,
        isEmpty);
    expect([
      for (final id in ['a', 'b', 'c']) plan.configurations[id]![_limit]
    ], [
      4,
      4,
      6
    ]);
    expect(plan.configurations['b']!.values[_limit]!.sourceChain, [
      'catalog.default',
      'project:budget:fixture',
      'deployment:one:service.process-network-budget',
      'role:b:fixture',
      'environment:env.a:service.environment-network-budget',
    ]);
    final cleared = _environmentBudget(scoped, 'env.a', null);
    final after = ServiceAssemblyPlan.resolve(cleared);
    expect([
      for (final id in ['a', 'b', 'c']) after.configurations[id]![_limit]
    ], [
      2,
      3,
      6
    ]);
    final moved = _assign(cleared, 'one', 'env.b');
    expect(
        ServiceProcessNetworkBudget.consumers(moved, 'env.b',
                scope: ScopeKind.environment)
            .map((role) => role.id),
        ['a', 'b', 'c']);
    expect(_assign(assigned, 'one', 'env.a'), same(assigned));
    expect(() => _assign(assigned, 'one', 'unknown'), throwsFormatException);
    expect(
        () => ServiceProcessEnvironment.assign(scoped, 'one', null, base: base),
        throwsFormatException);
  });

  test('无消费环境、三层覆盖锁及同环境重复值都阻断生成', () {
    final base = _environments(_fixture([
      _value(ScopeKind.project, 12, allow: false),
      _value(ScopeKind.role, 3, ref: 'b', allow: false),
    ]));
    final assigned =
        _assign(_budget(base, 'one', 2, allow: false), 'one', 'env.a');
    final scoped = _environmentBudget(assigned, 'env.a', 4);
    final locked = ServiceAssemblyPlan.resolve(scoped).diagnostics;
    expect(
        locked.any((item) => item.explanation.contains('项目值禁止进程覆盖')), isTrue);
    expect(
        locked.any((item) => item.explanation.contains('进程值禁止环境覆盖')), isTrue);
    expect(
        locked.any((item) => item.explanation.contains('职责值禁止环境覆盖')), isTrue);
    final orphan = _assign(scoped, 'one', null);
    expect(
        ServiceAssemblyPlan.resolve(orphan).diagnostics.any((item) =>
            item.blocking &&
            item.relatedIds.contains('env.a') &&
            item.explanation.contains('环境预算需要作用于')),
        isTrue);
    expect(() => _environmentBudget(orphan, 'env.a', 5), throwsFormatException);
    final repeated = BlueprintDocument.fromJson({
      ...scoped.toJson(),
      'configuration': [
        for (final value in scoped.configuration) value.toJson(),
        _value(ScopeKind.environment, 4, ref: 'env.a').toJson(),
      ],
    });
    expect(
        ServiceAssemblyPlan.resolve(repeated).diagnostics.any(
            (item) => item.blocking && item.explanation.contains('同一配置位置重复')),
        isTrue);
  });

  test('导入的失效环境引用保留并定位，修复时保留原进程与节点', () {
    final base = _environments(const ServiceDesignEditing().setProcessNode(
      _fixture([]),
      processId: 'one',
      nodeId: 'edge-a',
    ));
    final assigned = _assign(base, 'one', 'env.a');
    final json = assigned.toJson();
    (json['architecture'] as Map)['environments'] = [];
    final dangling = BlueprintDocument.fromJson(json);
    expect(
      ServiceAssemblyPlan.resolve(dangling).diagnostics.any((item) =>
          item.blocking &&
          item.path == 'architecture.deployments.one.environmentRef'),
      isTrue,
    );
    expect(
        dangling.architecture.deployments.first
            .attributes[serviceProcessEnvironmentField],
        'env.a');
    final cleared = _assign(dangling, 'one', null);
    final process = cleared.architecture.deployments.first;
    expect(process.id, 'one');
    expect(serviceProcessNodeId(process), 'edge-a');
    expect(process.refs, ['a', 'b']);
    expect(ServiceAssemblyPlan.resolve(cleared).diagnostics, isEmpty);
  });

  test('进程默认只影响所属职责，职责可覆盖，清除回退项目', () {
    final base = _fixture([
      _value(ScopeKind.project, 12),
      _value(ScopeKind.role, 3, ref: 'b'),
    ]);
    final first = _budget(base, 'one', 2);
    final both = _budget(first, 'two', 6);
    expect(_budget(both, 'two', 6), same(both));
    final plan = ServiceAssemblyPlan.resolve(both);
    expect(plan.diagnostics, isEmpty);
    final composition = const PrototypeComposer().compose(
      CompositionInput(blueprint: both, catalog: builtInCatalog()),
    );
    expect(composition.diagnostics.where((issue) => issue.code == 'CONFIG-05'),
        isEmpty);
    final configs = plan.configurations;
    expect([
      for (final id in ['a', 'b', 'c']) configs[id]![_limit]
    ], [
      2,
      3,
      6
    ]);
    expect([
      for (final id in ['a', 'b', 'c']) configs[id]![_drain]
    ], [
      170,
      170,
      170
    ]);
    expect(configs['b']!.values[_limit]!.sourceChain, [
      'catalog.default',
      'project:budget:fixture',
      'deployment:one:service.process-network-budget',
      'role:b:fixture',
    ]);
    final cleared =
        ServiceProcessNetworkBudget.apply(both, 'one', {}, base: both);
    final after = ServiceAssemblyPlan.resolve(cleared);
    expect([
      for (final id in ['a', 'b', 'c']) after.configurations[id]![_limit]
    ], [
      12,
      3,
      6
    ]);
    expect(base.configuration, hasLength(2));
  });

  test('两层覆盖锁、重复声明和失效进程分别阻断', () {
    final projectLocked = _budget(
        _fixture([_value(ScopeKind.project, 12, allow: false)]), 'one', 2);
    expect(
        ServiceAssemblyPlan.resolve(projectLocked)
            .diagnostics
            .any((item) => item.explanation.contains('项目值禁止进程覆盖')),
        isTrue);
    final roleLocked = _budget(
        _fixture([_value(ScopeKind.role, 3, ref: 'b')]), 'one', 2,
        allow: false);
    expect(
        ServiceAssemblyPlan.resolve(roleLocked).diagnostics.any((item) =>
            item.explanation.contains('进程值禁止职责覆盖') &&
            item.relatedIds.contains('b')),
        isTrue);
    for (final ref in [null, 'missing']) {
      final dangling = _fixture([_value(ScopeKind.deployment, 2, ref: ref)]);
      expect(
          ServiceAssemblyPlan.resolve(dangling).diagnostics.any((item) =>
              item.blocking && item.explanation.contains('进程预算需要指向唯一')),
          isTrue);
      expect(dangling.configuration.single.scopeRef, ref);
    }
    final repeated = _fixture([
      _value(ScopeKind.deployment, 2, ref: 'one'),
      _value(ScopeKind.deployment, 2, ref: 'one'),
    ]);
    expect(
        ServiceAssemblyPlan.resolve(repeated).diagnostics.any(
            (item) => item.blocking && item.explanation.contains('同一配置位置重复')),
        isTrue);
    expect(() => _budget(repeated, 'one', 0), throwsFormatException);
    expect(() => _budget(repeated, 'missing', 2), throwsFormatException);
    expect(
        () => ServiceProcessNetworkBudget.apply(repeated, 'one', {},
            base: roleLocked),
        throwsFormatException);
  });
}
