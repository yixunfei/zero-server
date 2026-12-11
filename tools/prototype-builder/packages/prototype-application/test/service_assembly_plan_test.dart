import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

const editing = ServiceDesignEditing();

BlueprintDocument design(
    {bool online = true,
    String name = '玩家数据',
    String id = 'service.players',
    Set<OnlineCapability> features = const {
      OnlineCapability.userData,
      OnlineCapability.statePush
    }}) {
  var b = BlueprintDocument(
      project: const ProjectSpec(id: 'custom', name: '自定义'),
      extensions: {
        RuntimeBoundary.extensionKey: (online
                ? RuntimeBoundary.localOnline()
                    .copyWith(onlineCapabilities: features)
                : RuntimeBoundary.offline())
            .toJson()
      });
  b = editing.save(
      b,
      ServiceDesign(
          role: BlueprintObject(
              id: id, kind: 'role', name: name, scope: ScopeKind.role),
          location: online
              ? ServiceRuntimeLocation.server
              : ServiceRuntimeLocation.local,
          features: features));
  if (features.contains(OnlineCapability.userData))
    b = editing.addDefaultDataDomain(b, id);
  if (online) {
    b = editing.placeInProcess(b, roleId: id, processId: 'process.main');
    b = editing.configureEndpoint(b,
        roleId: id, transport: 'tcp', enabled: true);
  }
  return b;
}

BlueprintDocument withConfiguration(
        BlueprintDocument b, List<ConfigValue> values) =>
    BlueprintDocument.fromJson({
      ...b.toJson(),
      'configuration': values.map((v) => v.toJson()).toList()
    });

ConfigValue records(Object? value, {String? role, bool allow = false}) =>
    ConfigValue(
        path: 'runtime.memory.records',
        type: 'int',
        value: value,
        unit: '条',
        source: 'user',
        scope: role == null ? ScopeKind.project : ScopeKind.role,
        scopeRef: role,
        allowOverride: allow);

void main() {
  test('移除职责保护所选 HTTP 端口引用，并回收已解除引用的监听', () {
    const role = 'service.players';
    const endpoint = 'endpoint.service.players.http';
    final upgraded = const ModuleEditing().previewMigration(design(features: {})).upgraded!;
    final online = editing.configureEndpoint(upgraded,
        roleId: role, transport: 'http', enabled: true);
    final port = ArchitecturePort(
        id: 'port.web', name: 'Web', ownerRef: role,
        direction: PortDirection.provide, transportBindingRef: endpoint);
    final linked = const ArchitecturePortEditing()
        .apply(online, AddArchitecturePort(port), base: online);
    expect(() => editing.remove(linked, role), throwsA(isA<ProjectGenerationException>()));
    expect(linked.architecture.endpoints.any((item) => item.id == endpoint), isTrue);
    final removed = editing.remove(online, role);
    expect(removed.architecture.roles, isEmpty);
    expect(removed.architecture.endpoints, isEmpty);
  });

  test('v2 显式网络预算必须有同作用域的网络职责', () {
    const path = 'runtime.network.maxInflight';
    const localId = 'service.local';
    const onlineId = 'service.online';
    ConfigValue limit({String? role}) => ConfigValue(
          path: path,
          type: 'int',
          unit: '个',
          value: 2,
          source: 'test',
          scope: role == null ? ScopeKind.project : ScopeKind.role,
          scopeRef: role,
        );
    BlueprintDocument v2(BlueprintDocument input) => BlueprintDocument.fromJson({
          ...input.toJson(),
          'schemaVersion': ModuleInstanceSpec.schemaVersion,
        });
    final legacy = design(online: false, id: localId, features: {});
    expect(ServiceAssemblyPlan.resolve(withConfiguration(legacy, [limit()])).valid,
        isTrue);
    final local = v2(legacy);
    for (final value in [limit(), limit(role: localId)]) {
      final input = withConfiguration(local, [value]);
      final plan = ServiceAssemblyPlan.resolve(input);
      final problem = plan.diagnostics.singleWhere(
          (item) => item.code == 'SERVICE-CONFIG-01' &&
              item.path == 'configuration.$path');
      expect(problem.blocking, isTrue);
      expect(problem.relatedIds, [value.scopeRef ?? local.project.id]);
      expect(input.configuration.single.toJson(), value.toJson());
    }
    final mixed = editing.save(
        v2(design(id: onlineId, features: {})),
        ServiceDesign.read(local.architecture.roles.single)!);
    for (final value in [limit(), limit(role: onlineId)]) {
      final plan = ServiceAssemblyPlan.resolve(withConfiguration(mixed, [value]));
      expect(plan.valid, isTrue);
      expect(plan.configurations[onlineId]!.values[path]!.value, 2);
      expect(plan.configurations[localId]!.values, isNot(contains(path)));
    }
    final invalid = ServiceAssemblyPlan.resolve(
        withConfiguration(mixed, [limit(role: localId)]));
    expect(invalid.diagnostics.singleWhere(
        (item) => item.path == 'configuration.$path').relatedIds, [localId]);
  });

  test('私有用户数据域缺失只定位所属服务，重复数据域保留原 ID 并分别诊断', () {
    final complete =
        design(online: false, features: {OnlineCapability.userData});
    final domain = complete.architecture.dataDomains.single;
    ServiceAssemblyPlan withDomains(List<Map<String, dynamic>> domains) =>
        ServiceAssemblyPlan.resolve(BlueprintDocument.fromJson({
          ...complete.toJson(),
          'architecture': {
            ...complete.architecture.toJson(),
            'dataDomains': domains,
          },
        }));

    final missing = withDomains([]).diagnostics.singleWhere((diagnostic) =>
        diagnostic.code ==
        ServiceAssemblyPlan.missingUserDataDomainDiagnosticCode);
    expect(missing.path, 'architecture.roles.service.players');
    expect(missing.relatedIds, ['service.players']);
    expect(missing.blocking, isTrue);

    final duplicate = withDomains([
      domain.toJson(),
      {...domain.toJson(), 'id': 'data.extra'},
    ]);
    expect(duplicate.valid, isFalse);
    expect(
        duplicate.diagnostics.map((diagnostic) => diagnostic.code),
        isNot(
            contains(ServiceAssemblyPlan.missingUserDataDomainDiagnosticCode)));
    final conflict = duplicate.diagnostics.singleWhere(
        (diagnostic) => diagnostic.path == 'architecture.dataDomains');
    expect(conflict.relatedIds, [domain.id, 'data.extra']);
    expect(conflict.blocking, isTrue);
  });

  test('服务器主要业务复用自定义Service入口，不要求脚手架实现玩法或引入房间', () {
    final original = design(features: {});
    final blueprint = BlueprintDocument.fromJson({
      ...original.toJson(),
      'extensions': {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
            .copyWith(
              gameplay: GameplayLocation.server,
              state: StateBoundary.remote,
            )
            .toJson(),
      },
    });
    final assembly = ServiceAssemblyPlan.resolve(blueprint);
    expect(assembly.diagnostics, isEmpty);
    expect(assembly.requiredModules,
        {'zero-core', 'zero-net', 'zero-runtime-bootstrap'});
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
    expect(plan.diagnostics.where((d) => d.code == 'SERVER-07'), isEmpty);
    expect(
        const GenerationReadinessUseCase()
            .check(blueprint: blueprint, plan: plan)
            .ready,
        isTrue);
    expect(plan.contracts.single.failurePolicy['businessRules'],
        'developer-owned');
    expect(plan.contracts.single.stateOwnerRef, 'service.players');
  });

  test('纯自定义服务具有框架契约和来源，不强选样例能力；本地不取得网络配置', () {
    for (final online in [true, false]) {
      final blueprint = design(online: online, features: {});
      final assembly = ServiceAssemblyPlan.resolve(blueprint);
      expect(assembly.diagnostics, isEmpty);
      expect(assembly.services.single.features, isEmpty);
      expect(assembly.contracts.single.id,
          'contract.service.service.players.customBusiness');
      expect(
          assembly.bindings.single.contractRef, assembly.contracts.single.id);
      expect(assembly.bindings.single.moduleId,
          online ? 'zero-runtime-bootstrap' : 'zero-core');
      expect(
          assembly.requiredModules,
          online
              ? containsAll(['zero-core', 'zero-net', 'zero-runtime-bootstrap'])
              : {'zero-core'});
      expect(assembly.configurations.values.single.values.isNotEmpty, online);
      final plan = const PrototypeComposer().compose(
          CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
      expect(
          const GenerationReadinessUseCase()
              .check(blueprint: blueprint, plan: plan)
              .ready,
          isTrue);
      expect(plan.contracts.single.id, assembly.contracts.single.id);
      expect(plan.contracts.single.failurePolicy['businessRules'],
          'developer-owned');
    }
  });

  test('自定义框架不替代未分配的在线需求，也不绕过进程和入口要求', () {
    final original = design(features: {});
    final missingEndpoint = BlueprintDocument.fromJson({
      ...original.toJson(),
      'architecture': {...original.architecture.toJson(), 'endpoints': []},
    });
    expect(
        ServiceAssemblyPlan.resolve(missingEndpoint)
            .diagnostics
            .any((d) => d.explanation.contains('业务入口')),
        isTrue);
    final unmet = BlueprintDocument.fromJson({
      ...original.toJson(),
      'extensions': {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
            .copyWith(onlineCapabilities: {OnlineCapability.chat}).toJson()
      },
    });
    expect(ServiceAssemblyPlan.resolve(unmet).unassignedOnlineCapabilities,
        {OnlineCapability.chat});
    expect(ServiceAssemblyPlan.resolve(unmet).valid, isFalse);
  });

  test('已接通独立在线职责按真实契约与来源准入，不要求完整场景配方', () {
    const expectedModules = {
      OnlineCapability.chat: 'zero-social',
      OnlineCapability.friends: 'zero-social',
      OnlineCapability.ranking: 'zero-ranking',
      OnlineCapability.worldBoss: 'zero-boss',
    };
    for (final entry in expectedModules.entries) {
      final blueprint = design(features: {entry.key});
      final assembly = ServiceAssemblyPlan.resolve(blueprint);
      expect(assembly.bindings.single.moduleId, entry.value);
      expect(assembly.requiredModules, contains(entry.value));
      expect(assembly.contracts.single.stateOwnerRef, 'service.players');
      expect(assembly.contracts.single.inputs,
          isNot(contains('authenticated-private-topic-subscription')));
      expect(assembly.contracts.single.failurePolicy['duplicate'],
          isNot('last-document-operation-only'));
      expect(assembly.diagnostics, isEmpty);
      expect(assembly.valid, isTrue);
      final composed = const PrototypeComposer().compose(
          CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
      expect(
          const GenerationReadinessUseCase()
              .check(blueprint: blueprint, plan: composed)
              .ready,
          isTrue);
    }
  });

  test('推送只读与文档写入分别描述超时、重复和恢复责任', () {
    final assembly = ServiceAssemblyPlan.resolve(design());
    final policies = {
      for (final entry in assembly.serviceContracts)
        entry.feature: entry.contract.failurePolicy,
    };
    expect(policies[OnlineCapability.userData]!['duplicate'],
        'last-document-operation-only');
    expect(policies[OnlineCapability.userData]!['timeout'],
        contains('write-unknown-no-automatic-retry'));
    expect(policies[OnlineCapability.statePush]!['duplicate'],
        'snapshot-version-not-business-write-idempotency');
    expect(policies[OnlineCapability.statePush]!['timeout'],
        'subscription-delivery-unconfirmed-resnapshot');
    expect(policies[OnlineCapability.statePush]!['recovery'],
        'reauthenticate-and-resnapshot');
  });

  test('混合设计按实际服务位置分别派生本地与在线能力契约', () {
    final features = OnlineCapability.values.toSet();
    const localId = 'service.local';
    final mixed = editing.addDefaultDataDomain(
        editing.save(
            design(features: features),
            ServiceDesign(
                role: const BlueprintObject(
                    id: localId,
                    kind: 'role',
                    name: '本地模块',
                    scope: ScopeKind.role),
                location: ServiceRuntimeLocation.local,
                features: features)),
        localId);
    final assembly = ServiceAssemblyPlan.resolve(mixed);
    expect(assembly.diagnostics, isEmpty);
    expect(assembly.serviceContracts, hasLength(12));
    final local = <OnlineCapability, CapabilityContract>{};
    for (final entry in assembly.serviceContracts) {
      final online = onlineCapabilityContribution(entry.feature);
      final contract = entry.contract;
      if (entry.service.remote) {
        expect(contract.inputs, online.inputs);
        expect(contract.outputs, online.outputs);
        expect(contract.failurePolicy, online.failurePolicy);
      } else {
        expect(contract.inputs.single, startsWith('local-'));
        expect(contract.executionDomainRef, 'caller.$localId');
        expect(contract.failurePolicy['timeout'],
            'caller-owned;no-background-timeout');
        local[entry.feature] = contract;
      }
      expect(
          assembly.bindings
              .singleWhere((b) => b.contractRef == contract.id)
              .moduleId,
          online.module);
    }
    expect(local[OnlineCapability.statePush]!.outputs,
        ['versioned-local-snapshot-or-stable-error']);
    expect(local[OnlineCapability.statePush]!.failurePolicy['recovery'],
        'read-current-local-snapshot');
    expect(local[OnlineCapability.friends]!.failurePolicy['normal'],
        'local-read-pair-change-needs-two-known-subjects');
    expect(local[OnlineCapability.userData]!.failurePolicy['duplicate'],
        'last-document-operation-only');
  });

  test('组合独立在线职责不会暗中改成私人推送或引入房间依赖', () {
    final assembly = ServiceAssemblyPlan.resolve(design(features: {
      OnlineCapability.chat,
      OnlineCapability.friends,
      OnlineCapability.ranking,
      OnlineCapability.worldBoss,
    }));
    expect(assembly.requiredModules, {
      'zero-net',
      'zero-runtime-bootstrap',
      'zero-social',
      'zero-ranking',
      'zero-boss',
      'zero-state-sync',
    });
    expect(assembly.bindings.map((binding) => binding.moduleId),
        ['zero-social', 'zero-social', 'zero-ranking', 'zero-boss']);
    expect(assembly.contracts.map((contract) => contract.inputs.single).toSet(),
        hasLength(4));
    expect(assembly.valid, isTrue);
    expect(assembly.services.single.features,
        isNot(contains(OnlineCapability.statePush)));
  });

  test('职责契约保留服务与能力的只读关联，不从显示名解析稳定标识', () {
    final assembly = ServiceAssemblyPlan.resolve(
        design(id: 'custom.push.data', name: '小镇通知与档案'));
    final entries = assembly.serviceContracts;
    expect(entries.map((entry) => entry.feature),
        {OnlineCapability.userData, OnlineCapability.statePush});
    for (final entry in entries) {
      expect(entry.service.id, 'custom.push.data');
      expect(entry.service.name, '小镇通知与档案');
      expect(entry.contract.stateOwnerRef, entry.service.id);
    }
    expect(entries.map((entry) => entry.contract.toJson()).toList(),
        assembly.contracts.map((contract) => contract.toJson()).toList());
    expect(() => entries.clear(), throwsUnsupportedError);
  });

  test('项目默认的省略或显式项目引用均通过组合准入，冲突和错误对象仍阻断', () {
    final initial =
        design(online: false, features: {OnlineCapability.userData});
    ConfigValue projectValue(String? reference, int value) => ConfigValue(
        path: 'runtime.memory.records',
        type: 'int',
        value: value,
        unit: '条',
        source: 'workbench.service-configuration',
        scope: ScopeKind.project,
        scopeRef: reference);
    GenerationReadiness readiness(BlueprintDocument blueprint) =>
        const GenerationReadinessUseCase().check(
            blueprint: blueprint,
            plan: const PrototypeComposer().compose(CompositionInput(
                blueprint: blueprint, catalog: builtInCatalog())));
    for (final reference in [null, initial.project.id]) {
      final configured =
          withConfiguration(initial, [projectValue(reference, 100)]);
      expect(readiness(configured).ready, isTrue);
      expect(
          ServiceAssemblyPlan.resolve(configured)
              .configurations['service.players']!['runtime.memory.records'],
          100);
    }
    final conflicting = withConfiguration(initial,
        [projectValue(null, 100), projectValue(initial.project.id, 200)]);
    expect(readiness(conflicting).ready, isFalse);
    expect(
        readiness(conflicting)
            .blockers
            .any((item) => item.diagnostic?.code == 'CONFIG-02'),
        isTrue);
    for (final reference in ['project.wrong', 'service.players']) {
      expect(
          readiness(withConfiguration(initial, [projectValue(reference, 100)]))
              .ready,
          isFalse);
    }
  });

  test('空白任意名称和ID按职责闭包装配，不匹配固定profile快照', () {
    for (final id in ['service.players', 'custom.data']) {
      final b = design(id: id, name: '自定义服务 $id');
      final plan = ServiceAssemblyPlan.resolve(b);
      expect(plan.diagnostics, isEmpty);
      expect(plan.requiredModules, {
        'zero-net',
        'zero-runtime-bootstrap',
        'zero-data-json',
        'zero-state-sync'
      });
      expect(plan.dataDomains[id]!.attributes['ownerRef'], id);
      expect(plan.contracts.map((c) => c.stateOwnerRef).toSet(), {id});
      expect(plan.services.single.name, '自定义服务 $id');
      final composed = const PrototypeComposer()
          .compose(CompositionInput(blueprint: b, catalog: builtInCatalog()));
      expect(
          composed.diagnostics
              .where((d) => d.blocking)
              .map((d) => '${d.code}: ${d.explanation}'),
          isEmpty);
    }
  });

  test('离线同一数据/快照职责没有网络监听与网络依赖', () {
    final b = design(online: false);
    final plan = ServiceAssemblyPlan.resolve(b);
    expect(plan.valid, isTrue);
    expect(plan.requiredModules, {'zero-data-json', 'zero-state-sync'});
    expect(b.architecture.endpoints, isEmpty);
    expect(b.architecture.deployments, isEmpty);
    expect(plan.network, isFalse);
  });

  test('删除职责保留数据并诊断，不悄悄生成多余资源', () {
    var b = design();
    final old = ServiceDesign.read(b.architecture.roles.single)!;
    b = editing.save(
        b,
        ServiceDesign(
            role: old.role,
            location: old.location,
            features: [OnlineCapability.statePush]));
    final plan = ServiceAssemblyPlan.resolve(b);
    expect(b.architecture.dataDomains, hasLength(1));
    expect(plan.requiredModules, isNot(contains('zero-data-json')));
    expect(plan.valid, isFalse);
    expect(plan.diagnostics.any((d) => d.path.contains('data.')), isTrue);
  });

  test('未知需求、外部provider与无归属对象不被新装配忽略', () {
    final unknown = design(features: {OnlineCapability.chat}).toJson();
    final role =
        ((unknown['architecture'] as Map)['roles'] as List).single as Map;
    role['attributes'] = {
      ...role['attributes'] as Map,
      'serviceFeatures': ['future-online']
    };
    expect(
        ServiceAssemblyPlan.resolve(BlueprintDocument.fromJson(unknown))
            .diagnostics
            .any((d) =>
                d.blocking && d.path == 'architecture.roles.service.players'),
        isTrue);
    final data = design();
    final json = data.toJson();
    final domain =
        ((json['architecture'] as Map)['dataDomains'] as List).first as Map;
    domain['attributes'] = {
      ...domain['attributes'] as Map,
      'provider': 'postgresql'
    };
    expect(
        ServiceAssemblyPlan.resolve(BlueprintDocument.fromJson(json))
            .diagnostics
            .any((d) => d.explanation.contains('不会自动切换到内存')),
        isTrue);
  });

  test('非法端口原样保留，TCP 和 WebSocket 按监听地址判定占用', () {
    var b = design();
    b = editing.configureEndpoint(b,
        roleId: 'service.players',
        transport: 'tcp',
        enabled: true,
        port: 'abc');
    expect((b.architecture.endpoints.single.attributes['bind'] as Map)['port'],
        'abc');
    expect(ServiceAssemblyPlan.resolve(b).valid, isFalse);
    b = editing.configureEndpoint(b,
        roleId: 'service.players',
        transport: 'tcp',
        enabled: true,
        port: 18080);
    b = editing.configureEndpoint(b,
        roleId: 'service.players',
        transport: 'websocket',
        enabled: true,
        port: 18080);
    final conflict = ServiceAssemblyPlan.resolve(b)
        .diagnostics
        .singleWhere((d) => d.explanation.contains('监听地址重叠'));
    expect(conflict.blocking, isTrue);
    expect(conflict.code, 'SERVICE-ASSEMBLY-01');
    expect(
        conflict.explanation, allOf(contains('127.0.0.1'), contains('18080')));
    expect(conflict.relatedIds, b.architecture.endpoints.map((e) => e.id));
    final separate = editing.configureEndpoint(b,
        roleId: 'service.players',
        transport: 'websocket',
        enabled: true,
        host: '::1',
        port: 18080);
    expect(ServiceAssemblyPlan.resolve(separate).diagnostics, isEmpty);
  });

  test('默认、项目和服务值有确定来源与覆盖授权', () {
    var b = design();
    final service = ServiceDesign.read(b.architecture.roles.single)!;
    final defaults = const ServiceConfigurationResolver().resolve(b, service);
    expect(defaults['runtime.memory.records'], 1000);
    b = withConfiguration(
        b, [records(100, allow: true), records(20, role: service.id)]);
    final resolved = const ServiceConfigurationResolver().resolve(b, service);
    expect(resolved.diagnostics, isEmpty);
    expect(resolved['runtime.memory.records'], 20);
    expect(resolved.values['runtime.memory.records']!.sourceChain, [
      'catalog.default',
      'project:custom:user',
      'role:service.players:user'
    ]);
    final denied =
        withConfiguration(b, [records(100), records(20, role: service.id)]);
    expect(
        const ServiceConfigurationResolver()
            .resolve(denied, service)
            .diagnostics
            .single
            .explanation,
        contains('禁止覆盖'));
  });

  test('非法值/重复层/跨字段冲突在规划前阻断', () {
    final b = design();
    final service = ServiceDesign.read(b.architecture.roles.single)!;
    for (final value in [0, -1, '', '100', 1000001, null]) {
      expect(
          const ServiceConfigurationResolver()
              .resolve(withConfiguration(b, [records(value)]), service)
              .diagnostics,
          isNotEmpty);
    }
    expect(
        const ServiceConfigurationResolver()
            .resolve(
                withConfiguration(b, [records(100), records(100)]), service)
            .diagnostics
            .single
            .explanation,
        contains('重复声明'));
    final conflicting = withConfiguration(b, [
      const ConfigValue(
          path: 'runtime.topics.maxSubscriptions',
          type: 'int',
          value: 2,
          unit: '个',
          source: 'user',
          scope: ScopeKind.project)
    ]);
    expect(
        const ServiceConfigurationResolver()
            .resolve(conflicting, service)
            .diagnostics
            .single
            .explanation,
        contains('单主题订阅上限'));
  });

  test('不同服务同参数覆盖独立解析，不误报为一个位置冲突', () {
    var b = design(online: false);
    b = editing.save(
        b,
        ServiceDesign(
            role: const BlueprintObject(
                id: 'service.second',
                kind: 'role',
                name: '第二模块',
                scope: ScopeKind.role),
            location: ServiceRuntimeLocation.local,
            features: [OnlineCapability.userData]));
    b = editing.addDefaultDataDomain(b, 'service.second');
    b = withConfiguration(b, [
      records(10, role: 'service.players'),
      records(20, role: 'service.second')
    ]);
    expect(const ConfigurationScopeResolver().resolve(b).diagnostics, isEmpty);
    final plan = ServiceAssemblyPlan.resolve(b);
    expect(plan.diagnostics, isEmpty);
    expect(
        plan.configurations['service.players']!['runtime.memory.records'], 10);
    expect(
        plan.configurations['service.second']!['runtime.memory.records'], 20);
  });
}
