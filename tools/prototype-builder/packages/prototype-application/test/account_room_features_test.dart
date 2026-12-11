import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 使用与桌面一致的业务需求作为装配基座。
BlueprintDocument _base() => const AccountAccessRequirementUseCase().addTo(
    const RoomLifecycleRequirementUseCase().addTo(const BlueprintDocument(
        project: ProjectSpec(id: 'assembly', name: 'Assembly'))));

/// 验证能力集合、契约、绑定和导入再组合，避免只验证布尔映射。
void main() {
  _reconfigurationTests();
  for (final config in [false, true]) {
    for (final monitoring in [false, true]) {
      test(
          'composes config=$config monitoring=$monitoring through binding and codec',
          () {
        final blueprint = const AccountRoomCompositionRequirementUseCase()
            .apply(_base(), config: config, monitoring: monitoring);
        final selected =
            AccountRoomFeatures(config: config, monitoring: monitoring);
        final composition = AccountRoomCompositionPlan.resolve(blueprint);
        expect(composition.blockers, isEmpty);
        expect(composition.profileId, selected.profileId);
        expect(composition.hasConfig, config);
        expect(composition.hasMonitor, monitoring);
        final bound = const RepositoryImplementationBinding().bind(
            blueprint,
            ArtifactSource(
                kind: SourceKind.local,
                id: 'repository.working-tree',
                version: '0.1.0',
                digest: 'a' * 64,
                license: 'MIT',
                relativeRoot: 'vendor',
                metadata: const {
                  'manifest': 'reports/repository-source.json'
                }));
        final imported =
            const BlueprintCodec().decode(const BlueprintCodec().encode(bound));
        final plan = const PrototypeComposer().compose(
            CompositionInput(blueprint: imported, catalog: builtInCatalog()));
        final readiness = const GenerationReadinessUseCase()
            .check(blueprint: imported, plan: plan);
        expect(readiness.blockers, isEmpty);
        expect(readiness.profileId, selected.profileId);
        expect(readiness.isAccountRoomComposition, isTrue);
        final root = imported.requirements.nodes
            .singleWhere((n) => n.id == accountRoomCompositionRequirementId);
        final contract = root.attributes['contract'] as Map;
        expect(
            (contract['resourceBudget'] as Map)
                .containsKey('monitorSchedulerThreads'),
            monitoring);
        expect(
            (contract['outputs'] as List).contains('AuthenticatedPrometheus'),
            monitoring);
        expect(imported.architecture.configSets.isNotEmpty, config);
        expect(imported.architecture.components.isNotEmpty, monitoring);
        expect(bound.bindings.length, 3);
      });
    }
  }
  test('disabled monitoring refuses a supplied monitor schema', () {
    expect(
        () => const AccountRoomCompositionRequirementUseCase().apply(_base(),
            monitoring: false, monitor: defaultAccountRoomMonitorSchema()),
        throwsA(isA<ProjectGenerationException>()));
  });
  test(
      'removing a selected capability cannot silently change the reviewed contract',
      () {
    final original =
        const AccountRoomCompositionRequirementUseCase().apply(_base());
    for (final field in ['components', 'configSets']) {
      final json = original.toJson();
      (json['architecture'] as Map)[field] = [];
      expect(
          AccountRoomCompositionPlan.resolve(BlueprintDocument.fromJson(json))
              .blockers,
          isNotEmpty);
    }
  });
  test('disabled monitoring still strictly checks the composition requirement',
      () {
    final original = const AccountRoomCompositionRequirementUseCase()
        .apply(_base(), config: false, monitoring: false);
    final json = original.toJson();
    final root = ((json['requirements'] as Map)['nodes'] as List)
        .cast<Map>()
        .singleWhere((n) => n['id'] == accountRoomCompositionRequirementId);
    root['decision'] = 'pending';
    expect(
        AccountRoomCompositionPlan.resolve(BlueprintDocument.fromJson(json))
            .blockers,
        isNotEmpty);
  });
}

/// 能力变化有明确的来源失效边界，不能复用旧绑定或覆盖用户改写的组合设计。
void _reconfigurationTests() {
  test('reconfiguring preserves business and invalidates old source bindings',
      () {
    const useCase = AccountRoomCompositionRequirementUseCase();
    final original = useCase.apply(_base(),
        monitor: MonitorSchema.parse('{"sampleIntervalMillis":2500}'));
    final bound = const RepositoryImplementationBinding().bind(
        original,
        ArtifactSource(
            kind: SourceKind.local,
            id: 'repository.working-tree',
            version: '0.1.0',
            digest: 'a' * 64,
            license: 'MIT',
            relativeRoot: 'vendor',
            metadata: const {'manifest': 'reports/repository-source.json'}));
    expect(
        identical(
            useCase.configure(bound, config: true, monitoring: true), bound),
        isTrue);
    final withoutConfig =
        useCase.configure(bound, config: false, monitoring: true);
    expect(
        AccountRoomCompositionPlan.resolve(withoutConfig)
            .monitor!
            .sampleIntervalMillis,
        2500);
    expect(withoutConfig.artifacts, isEmpty);
    expect(withoutConfig.bindings, isEmpty);
    final core =
        useCase.configure(withoutConfig, config: false, monitoring: false);
    final restored = useCase.configure(core, config: true, monitoring: true);
    expect(restored.requirements.nodes.map((n) => n.id),
        original.requirements.nodes.map((n) => n.id));
    expect(AccountRoomCompositionPlan.resolve(restored).blockers, isEmpty);
    expect(bound.bindings.length, 3);
    expect(bound.architecture.configSets.length, 1);
  });
  test('reconfiguring refuses an edited composition instead of erasing it', () {
    final original =
        const AccountRoomCompositionRequirementUseCase().apply(_base());
    final json = original.toJson();
    final root = ((json['requirements'] as Map)['nodes'] as List)
        .cast<Map>()
        .singleWhere((n) => n['id'] == accountRoomCompositionRequirementId);
    root['description'] = 'user rule requiring review';
    expect(
        () => const AccountRoomCompositionRequirementUseCase().configure(
            BlueprintDocument.fromJson(json),
            config: false,
            monitoring: false),
        throwsA(isA<ProjectGenerationException>()));
  });
}
