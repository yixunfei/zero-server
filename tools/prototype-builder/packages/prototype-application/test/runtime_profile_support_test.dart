import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 在已确认示例上增加用户明确选择，用于防止生成忽略选项和配置。
BlueprintDocument configured(
    {List<Selection> selections = const [],
    List<ConfigValue> configuration = const []}) {
  final original = const IdentityAccessRequirementUseCase().addTo(
      const RoomLifecycleRequirementUseCase().addTo(const BlueprintDocument(
          project: ProjectSpec(id: 'profile', name: 'Profile'))));
  return BlueprintDocument(
      project: original.project,
      requirements: original.requirements,
      architecture: original.architecture,
      selections: selections,
      configuration: configuration);
}

void main() {
  test('unsupported database selection blocks a room profile', () {
    final blueprint = configured(selections: const [
      Selection(
          id: 'database',
          optionId: 'DATA.STORE',
          relation: SelectionRelation.single,
          scope: ScopeKind.project,
          scopeRef: 'profile',
          values: ['PostgreSQL'])
    ]);
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
    final result = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    expect(result.ready, isFalse);
    expect(result.blockers.any((issue) => issue.message.contains('PostgreSQL')),
        isTrue);
  });

  test('explicit TTL resolves units and rejects ambiguous or excessive values',
      () {
    for (final value in ['10s', '3min', '1h']) {
      final blueprint = configured(configuration: [
        ConfigValue(
            path: 'auth.sessions[].ttl',
            type: 'duration',
            value: value,
            source: 'user',
            scope: ScopeKind.project)
      ]);
      expect(const RuntimeProfileSupport().issues(blueprint, identity: true),
          isEmpty);
      expect(const RuntimeProfileSupport().sessionTtlMillis(blueprint),
          {'10s': 10000, '3min': 180000, '1h': 3600000}[value]);
    }
    for (final value in ['10', '0s', '25h']) {
      final blueprint = configured(configuration: [
        ConfigValue(
            path: 'auth.sessions[].ttl',
            type: 'duration',
            value: value,
            source: 'user',
            scope: ScopeKind.project)
      ]);
      expect(const RuntimeProfileSupport().issues(blueprint, identity: true),
          isNotEmpty);
    }
  });

  test(
      'registered source binding preserves the design and closes only matched gaps',
      () {
    final original = configured();
    final bound = const RepositoryImplementationBinding().bind(
        original,
        const ArtifactSource(
            kind: SourceKind.local,
            id: 'source',
            version: '1',
            digest: 'digest',
            license: 'MIT',
            relativeRoot: 'vendor'));
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: bound, catalog: builtInCatalog()));
    expect(plan.blocking, isFalse);
    expect(plan.gaps, isEmpty);
    expect(plan.bindings, hasLength(2));
    expect(bound.architecture, same(original.architecture));
    expect(bound.requirements, same(original.requirements));
    expect(original.bindings, isEmpty);
    expect(
        () => const RepositoryImplementationBinding().bind(
            bound,
            const ArtifactSource(
                kind: SourceKind.local,
                id: 'source',
                version: '1',
                digest: 'other',
                license: 'MIT',
                relativeRoot: 'vendor')),
        throwsA(isA<ProjectGenerationException>()));
  });
}
