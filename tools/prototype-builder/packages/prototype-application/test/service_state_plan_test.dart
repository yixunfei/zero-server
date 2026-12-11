import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:test/test.dart';

BlueprintDocument design(
    {String componentOwner = 'service.inventory',
    List<String> ownerDomains = const ['data.inventory']}) {
  const editing = ServiceDesignEditing();
  var blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'owned', name: '通用服务'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
            .copyWith(onlineCapabilities: {}).toJson(),
      });
  blueprint = editing.save(
      blueprint,
      ServiceDesign(
          role: BlueprintObject(
              id: 'service.inventory',
              kind: 'role',
              name: '自定义服务',
              scope: ScopeKind.role,
              attributes: {'stateOwnerFor': ownerDomains}),
          location: ServiceRuntimeLocation.server,
          features: const []));
  blueprint = editing.placeInProcess(blueprint,
      roleId: 'service.inventory', processId: 'process.main');
  blueprint = editing.configureEndpoint(blueprint,
      roleId: 'service.inventory', transport: 'tcp', enabled: true);
  final json = blueprint.toJson();
  final architecture = Map<String, dynamic>.from(json['architecture'] as Map);
  architecture['dataDomains'] = [
    BlueprintObject(
        id: 'data.inventory',
        kind: 'dataDomain',
        name: '自定义状态',
        scope: ScopeKind.role,
        scopeRef: 'service.inventory',
        refs: const [
          'service.inventory',
          'store.inventory'
        ],
        attributes: const {
          'purpose': ServiceStateDomain.purpose,
          'ownerRef': 'service.inventory',
          'componentRef': 'store.inventory',
          'generation': 0,
          'regionScope': 'service',
          'provider': ServiceStateDomain.provider,
          'implementationRef': ServiceStateDomain.implementation,
          'generationMode': 'runtime',
        }).toJson()
  ];
  architecture['components'] = [
    BlueprintObject(
        id: 'store.inventory',
        kind: 'component',
        name: '状态存储',
        scope: ScopeKind.role,
        scopeRef: componentOwner,
        refs: [
          componentOwner
        ],
        attributes: {
          'runtime': 'external',
          'provider': ServiceStateDomain.provider,
          'ownerRef': componentOwner
        }).toJson()
  ];
  json['architecture'] = architecture;
  return BlueprintDocument.fromJson(json);
}

void main() {
  test('总规划区分服务状态与区服/CRUD契约，非法归属和跨区字段仍阻断', () {
    final original = design();
    final composition = const PrototypeComposer().compose(
        CompositionInput(blueprint: original, catalog: builtInCatalog()));
    expect(composition.diagnostics.where((d) => d.blocking), isEmpty);
    expect(composition.diagnostics.where((d) => d.code == 'COMPONENT-04'),
        isEmpty);
    final details = generationProfileDetails(serviceAssemblyProfileId)!;
    expect(details.description, contains('内存能力的数据在进程退出后丢失'));
    expect(details.description, contains('持久服务状态由外部PostgreSQL保存'));
    final data = const DataDomainGenerationResolver().resolve(original);
    expect(data.bindings, isEmpty);
    expect(data.blockers, isEmpty);
    for (final mode in ['region', 'owner', 'provider', 'no-boundary']) {
      final json = original.toJson();
      if (mode == 'no-boundary') {
        json['extensions'] = <String, dynamic>{};
      } else {
        final architecture =
            Map<String, dynamic>.from(json['architecture'] as Map);
        final objects = List<dynamic>.from(architecture['dataDomains'] as List);
        final object = Map<String, dynamic>.from(objects.single as Map);
        object['attributes'] = {
          ...original.architecture.dataDomains.single.attributes,
          if (mode == 'region') 'regions': ['region.hidden'],
          if (mode == 'owner') 'ownerRef': 'service.missing',
          if (mode == 'provider') 'provider': 'memory'
        };
        architecture['dataDomains'] = [object];
        json['architecture'] = architecture;
      }
      final invalid = BlueprintDocument.fromJson(json);
      final before = invalid.toJson().toString();
      expect(const DataDomainGenerationResolver().resolve(invalid).blockers,
          isNotEmpty,
          reason: mode);
      expect(
          const PrototypeComposer()
              .compose(CompositionInput(
                  blueprint: invalid, catalog: builtInCatalog()))
              .diagnostics
              .any((d) => d.blocking),
          isTrue,
          reason: mode);
      expect(invalid.toJson().toString(), before);
    }
  });

  test('只为完整绑定的状态推导健康语义，孤儿、未知和歧义来源仍报告缺口', () {
    final original = design();
    final before = original.toJson().toString();
    for (final mode in [
      'orphan',
      'unknown',
      'source-owner',
      'unknown-source-field',
      'missing-owner',
      'local-owner',
      'missing-claim',
      'duplicate-id',
    ]) {
      final json = original.toJson();
      final architecture =
          Map<String, dynamic>.from(json['architecture'] as Map);
      final domains = List<dynamic>.from(architecture['dataDomains'] as List);
      final components = List<dynamic>.from(architecture['components'] as List);
      final roles = List<dynamic>.from(architecture['roles'] as List);
      if (mode == 'orphan') {
        domains.clear();
      } else if (mode == 'unknown') {
        domains[0] = {
          ...domains[0] as Map,
          'attributes': {
            ...original.architecture.dataDomains.single.attributes,
            'purpose': 'unknown',
          }
        };
      } else if (mode == 'source-owner' || mode == 'unknown-source-field') {
        components[0] = {
          ...components[0] as Map,
          'attributes': {
            ...original.architecture.components.single.attributes,
            if (mode == 'source-owner') 'ownerRef': 'service.other',
            if (mode == 'unknown-source-field') 'unwiredHealth': true,
          }
        };
      } else if (mode == 'missing-owner') {
        roles.clear();
      } else if (mode == 'duplicate-id') {
        components.add(components.single);
      } else {
        roles[0] = {
          ...roles[0] as Map,
          'attributes': {
            ...original.architecture.roles.single.attributes,
            if (mode == 'local-owner') 'runtimeLocation': 'local',
            if (mode == 'missing-claim') 'stateOwnerFor': <String>[],
          }
        };
      }
      architecture.addAll(
          {'dataDomains': domains, 'components': components, 'roles': roles});
      json['architecture'] = architecture;
      final invalid = BlueprintDocument.fromJson(json);
      final diagnostics = const BlueprintValidator().validate(invalid);
      expect(diagnostics.any((d) => d.code == 'COMPONENT-04'), isTrue,
          reason: mode);
      if (mode != 'orphan' && mode != 'unknown') {
        expect(
            diagnostics.any((d) =>
                d.code == ServiceStateDomain.diagnosticCode && d.blocking),
            isTrue,
            reason: mode);
        expect(ServiceAssemblyPlan.resolve(invalid).valid, isFalse,
            reason: mode);
      }
    }
    expect(original.toJson().toString(), before);
  });

  test('编辑产生的持久标识可正式准入，非法记录及未知扩展仍拒绝', () {
    const editor = ServiceStateEditing();
    final created =
        editor.add(design(), owner: 'service.inventory', name: '共享状态');
    expect(created.extensions[ServiceStateDomain.allocationExtension], 2);
    final restored = BlueprintDocument.fromJson(created.toJson());
    final plan = ServiceAssemblyPlan.resolve(restored);
    expect(plan.valid, isTrue, reason: plan.diagnostics.toString());
    expect(
        plan.stateDomains.map((d) => d.id), ['data.inventory', 'data.state1']);
    for (final value in [null, '2', 0, -1, 1000000001]) {
      final json = restored.toJson();
      json['extensions'] = {
        ...restored.extensions,
        ServiceStateDomain.allocationExtension: value
      };
      final invalid = BlueprintDocument.fromJson(json);
      final before = invalid.toJson().toString();
      final refused = ServiceAssemblyPlan.resolve(invalid);
      expect(refused.valid, isFalse);
      expect(
          refused.diagnostics.any((d) =>
              d.path == 'extensions.${ServiceStateDomain.allocationExtension}'),
          isTrue);
      expect(
          () => editor.add(invalid, owner: 'service.inventory', name: 'next'),
          throwsA(isA<ProjectGenerationException>()));
      expect(invalid.toJson().toString(), before);
    }
    final unknown = restored.toJson();
    unknown['extensions'] = {...restored.extensions, 'unwired': true};
    expect(
        ServiceAssemblyPlan.resolve(BlueprintDocument.fromJson(unknown))
            .diagnostics
            .any((d) => d.path == 'extensions.unwired'),
        isTrue);
    final exhausted = restored.toJson();
    exhausted['extensions'] = {
      ...restored.extensions,
      ServiceStateDomain.allocationExtension:
          ServiceStateDomain.maximumAllocationCursor
    };
    final saved = BlueprintDocument.fromJson(exhausted);
    expect(ServiceAssemblyPlan.resolve(saved).valid, isTrue);
    expect(() => editor.add(saved, owner: 'service.inventory', name: 'next'),
        throwsA(isA<ProjectGenerationException>()));
  });

  test('状态预算只在所选owner生效，覆盖来源和非法值可定位', () {
    final original = design();
    final plan = ServiceAssemblyPlan.resolve(original);
    final defaults = plan.configurations['service.inventory']!;
    final definitions =
        serviceRuntimeParameters.where((p) => p.appliesTo == 'state');
    expect(
        defaults.values.keys
            .where((key) => key.startsWith('runtime.state.'))
            .toSet(),
        definitions.map((definition) => definition.path).toSet());
    for (final definition in definitions) {
      final json = original.toJson();
      json['configuration'] = [
        ConfigValue(
                path: definition.path,
                type: 'int',
                value: definition.minimum,
                unit: definition.unit,
                source: 'user',
                scope: ScopeKind.project,
                allowOverride: true)
            .toJson(),
        ConfigValue(
                path: definition.path,
                type: 'int',
                value: definition.defaultValue,
                unit: definition.unit,
                source: 'user',
                scope: ScopeKind.role,
                scopeRef: 'service.inventory')
            .toJson(),
      ];
      final configured =
          ServiceAssemblyPlan.resolve(BlueprintDocument.fromJson(json));
      expect(
          configured.configurations['service.inventory']!
              .values[definition.path]!.sourceChain.last,
          'role:service.inventory:user');
      expect(configured.diagnostics.where((d) => d.code == 'SERVICE-CONFIG-01'),
          isEmpty);
      (json['configuration'] as List)[1]['value'] = 0;
      expect(
          ServiceAssemblyPlan.resolve(BlueprintDocument.fromJson(json))
              .diagnostics
              .any((d) =>
                  d.code == 'SERVICE-CONFIG-01' &&
                  d.path == 'configuration.${definition.path}'),
          isTrue);
    }
    final invalid = original.toJson();
    invalid['configuration'] = [
      for (final path in [
        'runtime.state.leaseMillis',
        'runtime.state.databaseTimeoutMillis'
      ])
        ConfigValue(
                path: path,
                type: 'int',
                value: 5000,
                unit: '毫秒',
                source: 'user',
                scope: ScopeKind.project)
            .toJson(),
    ];
    expect(
        ServiceAssemblyPlan.resolve(BlueprintDocument.fromJson(invalid))
            .diagnostics
            .any((d) =>
                d.code == 'SERVICE-CONFIG-01' && d.explanation.contains('租约')),
        isTrue);
  });
  test('共享装配接通无业务附加能力的明确状态归属', () {
    final blueprint = design();
    final plan = ServiceAssemblyPlan.resolve(blueprint);
    expect(plan.services.single.features, isEmpty);
    expect(plan.stateDomains.single.id, 'data.inventory');
    expect(plan.stateDomains.single.owner, 'service.inventory');
    expect(plan.valid, isTrue, reason: plan.diagnostics.toString());
    expect(plan.diagnostics, isEmpty);
    expect(
        plan.diagnostics.where((d) => d.code == 'SERVICE-STATE-01'), isEmpty);
    expect(
        plan.diagnostics.where((d) => d.explanation.contains('尚未纳入')), isEmpty);
    expect(plan.requiredModules, isNot(contains('zero-room')));
    expect(
        plan.requiredModules,
        containsAll([
          'zero-data-postgresql',
          'zero-ownership-postgresql',
          'zero-ownership-rpc'
        ]));
    expect(plan.requiredModules, isNot(contains('zero-rpc-kafka')));
    expect(
        plan.configurations['service.inventory']![
            'runtime.state.maxConnections'],
        8);
    expect(
        plan.bindings.any((binding) =>
            binding.contractRef == 'contract.serviceState.data.inventory'),
        isTrue);
    expect(blueprint.architecture.dataDomains.single.attributes['provider'],
        ServiceStateDomain.provider);
  });

  test('存储归属和双向owner引用不能被忽略或自动修正', () {
    for (final blueprint in [
      design(componentOwner: 'service.other'),
      design(ownerDomains: []),
      design(ownerDomains: ['data.inventory', 'data.inventory']),
    ]) {
      final before = blueprint.toJson().toString();
      final plan = ServiceAssemblyPlan.resolve(blueprint);
      expect(plan.valid, isFalse);
      expect(plan.diagnostics.any((d) => d.code == 'SERVICE-STATE-01'), isTrue);
      expect(blueprint.toJson().toString(), before);
    }
  });
}
