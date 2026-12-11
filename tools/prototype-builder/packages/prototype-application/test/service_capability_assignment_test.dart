import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

const editing = ServiceDesignEditing();

BlueprintObject role(String id,
        {Iterable<OnlineCapability> features = const [],
        ServiceRuntimeLocation location = ServiceRuntimeLocation.server}) =>
    ServiceDesign(
            role: BlueprintObject(
                id: id,
                kind: 'role',
                name: id,
                scope: ScopeKind.role,
                attributes: const {'custom': 'preserved'}),
            location: location,
            features: features)
        .toRole();

BlueprintDocument design(
        {Iterable<OnlineCapability> needs = OnlineCapability.values,
        List<BlueprintObject>? roles,
        RuntimeBoundary? boundary}) =>
    BlueprintDocument(
        project: const ProjectSpec(id: 'custom', name: '明确职责'),
        architecture: ArchitectureBlueprint(roles: roles ?? [role('town')]),
        extensions: {
          RuntimeBoundary.extensionKey: (boundary ??
                  RuntimeBoundary.localOnline()
                      .copyWith(onlineCapabilities: needs))
              .toJson(),
          'custom': {'preserve': true},
        });

ServiceCapabilityAssignmentPreview preview(BlueprintDocument b,
        [String? id = 'town']) =>
    editing.previewUnassignedOnlineCapabilities(b, roleId: id);

BlueprintDocument apply(BlueprintDocument b, Set<OnlineCapability> expected,
        [String id = 'town']) =>
    editing.assignUnassignedOnlineCapabilities(b,
        roleId: id, expectedAdditions: expected);

void main() {
  test('六需求共用覆盖差集，尚缺配置不妨碍明确分配，不擅自取得资源', () {
    final b = design();
    final p = preview(b);
    expect(p.canApply, isTrue);
    expect(p.target!.id, 'town');
    expect(p.additions, OnlineCapability.values.toSet());
    expect(identical(p.additions, p.assembly.unassignedOnlineCapabilities),
        isTrue);
    expect(() => p.additions.clear(), throwsUnsupportedError);
    expect(p.assembly.valid, isFalse);
    final next = apply(b, p.additions);
    final expectedRole = ServiceDesign.read(b.architecture.roles.single)!;
    final manual = editing.save(
        b,
        ServiceDesign(
            role: expectedRole.role,
            location: expectedRole.location,
            features: OnlineCapability.values));
    expect(next.toJson(), manual.toJson());
    expect(next.architecture.dataDomains, isEmpty);
    expect(next.architecture.endpoints, isEmpty);
    expect(next.architecture.deployments, isEmpty);
    expect(next.bindings, isEmpty);
    expect(next.artifacts, isEmpty);
    expect(preview(next).canApply, isFalse);
    expect(preview(next).additions, isEmpty);
    final composed = const PrototypeComposer()
        .compose(CompositionInput(blueprint: next, catalog: builtInCatalog()));
    expect(composed.diagnostics.any((d) => d.blocking), isTrue);
    expect(composed.diagnostics.any((d) => d.explanation.contains('尚未分配')),
        isFalse);
  });

  test('其他服务已承担的能力不抢占，本地职责不覆盖在线需求，其他输入原样保留', () {
    var b = design(roles: [
      role('town', features: [OnlineCapability.statePush]),
      role('chat', features: [OnlineCapability.chat]),
      role('local',
          features: [OnlineCapability.userData],
          location: ServiceRuntimeLocation.local),
    ]);
    b = editing.addDefaultDataDomain(b, 'local');
    b = BlueprintDocument.fromJson({
      ...b.toJson(),
      'configuration': [
        const ConfigValue(
                path: 'runtime.memory.records',
                type: 'int',
                value: 77,
                unit: '条',
                source: 'user',
                scope: ScopeKind.project)
            .toJson()
      ],
      'requirements': const RequirementGraph(nodes: [
        RequirementNode(
            id: 'requirement.keep',
            description: '保留原需求',
            ownerRef: 'town',
            acceptanceRefs: ['acceptance.keep'])
      ], acceptanceCases: [
        AcceptanceCase(
            id: 'acceptance.keep',
            requirementRef: 'requirement.keep',
            title: '旧案例',
            steps: ['原步骤'],
            assertions: ['原断言'])
      ], edges: [
        RequirementEdge(
            from: 'requirement.keep',
            to: 'requirement.keep',
            relation: 'followup')
      ]).toJson(),
      'bindings': ServiceAssemblyPlan.resolve(b)
          .bindings
          .map((entry) => entry.toJson())
          .toList(),
    });
    final p = preview(b);
    expect(p.additions, {
      OnlineCapability.friends,
      OnlineCapability.ranking,
      OnlineCapability.worldBoss,
      OnlineCapability.userData
    });
    final next = apply(b, p.additions);
    final beforeRest = b.toJson();
    final afterRest = next.toJson();
    (beforeRest['architecture'] as Map).remove('roles');
    (afterRest['architecture'] as Map).remove('roles');
    expect(afterRest, beforeRest);
    expect(next.architecture.roles.skip(1).map((r) => r.toJson()),
        b.architecture.roles.skip(1).map((r) => r.toJson()));
    expect(ServiceDesign.read(next.architecture.roles.first)!.features,
        {...p.additions, OnlineCapability.statePush});
    expect(next.architecture.roles.first.attributes['custom'], 'preserved');
  });

  test('陈旧集合新增、删减、由其他服务接手及重复点击均拒绝，不更新原设计', () {
    final b = design(needs: [OnlineCapability.chat]);
    final reviewed = preview(b).additions;
    final completed = apply(b, reviewed);
    for (final changed in [
      design(needs: [OnlineCapability.chat, OnlineCapability.friends]),
      design(needs: []),
      design(needs: [
        OnlineCapability.chat
      ], roles: [
        role('town'),
        role('other', features: [OnlineCapability.chat])
      ]),
      completed,
    ]) {
      final before = changed.toJson();
      expect(() => apply(changed, reviewed),
          throwsA(isA<ProjectGenerationException>()));
      expect(changed.toJson(), before);
    }
    expect(() => apply(b, {}), throwsA(isA<ProjectGenerationException>()));
  });

  test('边界未声明、离线、格式未知和语义冲突不猜测在线集合', () {
    final unknown = design().toJson();
    ((unknown['extensions'] as Map)['runtimeBoundary'] as Map)['gameplay'] =
        'future';
    final candidates = [
      const BlueprintDocument(project: ProjectSpec(id: 'blank', name: '空白')),
      design(boundary: RuntimeBoundary.offline()),
      BlueprintDocument.fromJson(unknown),
      design(
          boundary: RuntimeBoundary.offline()
              .copyWith(onlineCapabilities: [OnlineCapability.chat])),
    ];
    for (final b in candidates) {
      expect(preview(b).blockedReason, isNotNull);
      expect(preview(b).canApply, isFalse);
      expect(() => apply(b, {OnlineCapability.chat}),
          throwsA(isA<ProjectGenerationException>()));
    }
  });

  test('缺失目标、本地目标、旧未知声明与重复标识保留并拒绝猜测', () {
    final unknown = role('unknown').copyWith(attributes: {
      'runtimeLocation': 'server',
      'serviceFeatures': ['future']
    });
    final candidates = [
      design(roles: [role('local', location: ServiceRuntimeLocation.local)]),
      design(roles: [
        role('town'),
        const BlueprintObject(
            id: 'legacy', kind: 'role', name: '旧角色', scope: ScopeKind.role)
      ]),
      design(roles: [role('town'), unknown]),
      design(roles: [role('town'), role('town')]),
    ];
    expect(preview(design(), null).blockedReason, isNotNull);
    expect(preview(design(), 'missing').blockedReason, isNotNull);
    for (final b in candidates) {
      final id = b.architecture.roles.first.id;
      final before = b.toJson();
      expect(preview(b, id).blockedReason, isNotNull);
      expect(() => apply(b, OnlineCapability.values.toSet(), id),
          throwsA(isA<ProjectGenerationException>()));
      expect(b.toJson(), before);
    }
    final duplicate = candidates.last;
    expect(
        () => editing.save(
            duplicate, ServiceDesign.read(duplicate.architecture.roles.first)!),
        throwsA(isA<ProjectGenerationException>()));
  });

  test('架构跨类ID或连接进程重复不任选一个，也不泄漏 single 异常', () {
    final b = design();
    for (final field in ['endpoints', 'deployments']) {
      final id = field == 'endpoints' ? 'endpoint.town.tcp' : 'process.main';
      final object = BlueprintObject(
          id: id,
          kind: field == 'endpoints' ? 'endpoint' : 'deployment',
          name: '旧对象',
          scope: ScopeKind.deployment);
      final raw = b.toJson();
      (raw['architecture'] as Map)[field] = [object.toJson(), object.toJson()];
      final ambiguous = BlueprintDocument.fromJson(raw);
      expect(preview(ambiguous).blockedReason, isNotNull);
      expect(
          () => field == 'endpoints'
              ? editing.configureEndpoint(ambiguous,
                  roleId: 'town', transport: 'tcp', enabled: false)
              : editing.placeInProcess(ambiguous,
                  roleId: 'town', processId: 'process.main'),
          throwsA(isA<ProjectGenerationException>()));
    }
    final raw = b.toJson();
    (raw['architecture'] as Map)['deployments'] = [
      const BlueprintObject(
              id: 'town',
              kind: 'deployment',
              name: '冲突',
              scope: ScopeKind.deployment)
          .toJson()
    ];
    final collision = BlueprintDocument.fromJson(raw);
    expect(preview(collision).blockedReason, isNotNull);
    expect(
        () => editing.save(collision,
            ServiceDesign.read(collision.architecture.roles.single)!),
        throwsA(isA<ProjectGenerationException>()));
  });
}
