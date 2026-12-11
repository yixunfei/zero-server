import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

BlueprintDocument _blueprint(Map<String, dynamic> attributes,
    {List<BlueprintObject> components = const []}) {
  return BlueprintDocument(
    project: const ProjectSpec(id: 'data-demo', name: 'Data demo'),
    architecture: ArchitectureBlueprint(
      regions: const [
        BlueprintObject(
          id: 'region.local',
          kind: 'region',
          name: 'Local',
          scope: ScopeKind.realm,
        ),
      ],
      dataDomains: [
        BlueprintObject(
          id: 'data.players',
          kind: 'dataDomain',
          name: 'Players',
          scope: ScopeKind.dataDomain,
          attributes: attributes,
        ),
      ],
      components: components,
    ),
  );
}

void main() {
  test('unbound data domain remains a gap', () {
    final result = const DataDomainGenerationResolver().resolve(
      _blueprint(const {'store': '内存'}),
    );
    expect(result.bindings, isEmpty);
    expect(result.gaps.single, contains('implementationRef'));
    expect(result.blockers, isEmpty);
  });

  test('runtime data domain blocks unknown provider and missing component', () {
    final result = const DataDomainGenerationResolver().resolve(
      _blueprint(const {
        'store': 'Cassandra',
        'generationMode': 'runtime',
        'implementationRef': 'provider.cassandra',
      }),
    );
    expect(result.bindings, isEmpty);
    expect(result.blockers.single, contains('尚未注册'));
  });

  test('json provider enters composition dependencies and readiness', () {
    final blueprint = _blueprint(
      const {
        'store': 'json',
        'provider': 'json.memory',
        'generationMode': 'runtime',
        'implementationRef': 'zero-data-json',
        'componentRef': 'component.memory',
        'regionScope': 'global',
        'regions': ['region.local'],
        'writeRegion': 'region.local',
      },
      components: const [
        BlueprintObject(
          id: 'component.memory',
          kind: 'component',
          name: 'Memory store',
          scope: ScopeKind.component,
          attributes: {
            'runtime': 'embedded',
            'health': 'in-process',
            'dependencies': ['component.metrics'],
          },
        ),
      ],
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    expect(
      plan.diagnostics
          .where((item) => item.blocking)
          .map((item) => item.toJson()),
      isEmpty,
    );
    expect(
        plan.dependencies.nodes.map((item) => item.id),
        containsAll([
          'data.data.players',
          'module.zero-data-json',
          'component.component.memory',
          'component.component.metrics',
        ]));
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: plan,
    );
    expect(readiness.ready, isTrue);
    expect(readiness.profileId, genericJsonDataProfileId);
  });

  test('postgresql provider resolves to its own runtime profile', () {
    final blueprint = _blueprint(const {
      'store': 'PostgreSQL',
      'provider': 'postgresql.primary',
      'generationMode': 'runtime',
      'implementationRef': 'zero-data-postgresql',
      'componentRef': 'component.database',
      'regionScope': 'global',
      'regions': ['region.local'],
      'writeRegion': 'region.local',
    }, components: const [
      BlueprintObject(
        id: 'component.database',
        kind: 'component',
        name: 'PostgreSQL',
        scope: ScopeKind.component,
        attributes: {'runtime': 'external', 'health': 'tcp'},
      ),
    ]);
    final resolved = const DataDomainGenerationResolver().resolve(blueprint);
    expect(resolved.supportsPostgresqlJsonCrud, isTrue);
    expect(resolved.blockers, isEmpty);
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: plan,
    );
    expect(readiness.ready, isTrue);
    expect(readiness.profileId, genericPostgresqlDataProfileId);
  });

  test('mongo provider resolves to its own runtime profile', () {
    final blueprint = _blueprint(const {
      'store': 'MongoDB',
      'provider': 'mongo.primary',
      'generationMode': 'runtime',
      'implementationRef': 'zero-data-mongo',
      'componentRef': 'component.database',
      'regionScope': 'global',
      'regions': ['region.local'],
      'writeRegion': 'region.local',
    }, components: const [
      BlueprintObject(
        id: 'component.database',
        kind: 'component',
        name: 'MongoDB',
        scope: ScopeKind.component,
        attributes: {'runtime': 'external', 'health': 'tcp'},
      ),
    ]);
    final resolved = const DataDomainGenerationResolver().resolve(blueprint);
    expect(resolved.supportsMongoJsonCrud, isTrue);
    expect(resolved.blockers, isEmpty);
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: plan,
    );
    expect(readiness.ready, isTrue);
    expect(readiness.profileId, genericMongoDataProfileId);
  });

  test('redis provider resolves to its own runtime profile', () {
    final blueprint = _blueprint(const {
      'store': 'Redis',
      'provider': 'redis.primary',
      'generationMode': 'runtime',
      'implementationRef': 'zero-data-redis',
      'componentRef': 'component.database',
      'regionScope': 'global',
      'regions': ['region.local'],
      'writeRegion': 'region.local',
    }, components: const [
      BlueprintObject(
        id: 'component.database',
        kind: 'component',
        name: 'Redis',
        scope: ScopeKind.component,
        attributes: {'runtime': 'external', 'health': 'tcp'},
      ),
    ]);
    final resolved = const DataDomainGenerationResolver().resolve(blueprint);
    expect(resolved.supportsRedisJsonCrud, isTrue);
    expect(resolved.blockers, isEmpty);
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: plan,
    );
    expect(readiness.ready, isTrue);
    expect(readiness.profileId, genericRedisDataProfileId);
  });
  test('Redis rejects invalid bindings and storage identifiers', () {
    for (final implementation in [null, 'zero-data-mongo']) {
      final result = const DataDomainGenerationResolver().resolve(_blueprint({
        'store': 'Redis',
        'generationMode': 'runtime',
        'implementationRef': implementation,
      }));
      expect(result.blockers, isNotEmpty);
      expect(result.supportsRedisJsonCrud, isFalse);
    }
    final invalid = const BlueprintDocument(
      project: ProjectSpec(id: 'invalid', name: 'Invalid'),
      architecture: ArchitectureBlueprint(dataDomains: [
        BlueprintObject(
            id: 'bad:domain',
            kind: 'dataDomain',
            name: 'Invalid',
            scope: ScopeKind.dataDomain,
            attributes: {
              'store': 'Redis',
              'generationMode': 'runtime',
              'implementationRef': 'zero-data-redis',
            }),
      ]),
    );
    expect(
        const DataDomainGenerationResolver().resolve(invalid).blockers.single,
        contains('ASCII'));
  });

  test(
      'mixed runtime providers stay blocked rather than falling back to memory',
      () {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'mixed', name: 'Mixed'),
      architecture: ArchitectureBlueprint(
        components: const [
          BlueprintObject(
              id: 'db',
              kind: 'component',
              name: 'DB',
              scope: ScopeKind.component)
        ],
        dataDomains: [
          for (final store in ['Redis', 'MongoDB'])
            BlueprintObject(
                id: 'data.$store',
                kind: 'dataDomain',
                name: store,
                scope: ScopeKind.dataDomain,
                attributes: {
                  'store': store,
                  'generationMode': 'runtime',
                  'componentRef': 'db',
                  'implementationRef':
                      store == 'Redis' ? 'zero-data-redis' : 'zero-data-mongo',
                }),
        ],
      ),
    );
    final resolved = const DataDomainGenerationResolver().resolve(blueprint);
    expect(resolved.blockers, contains(contains('多个存储 provider')));
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
    final readiness = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    expect(readiness.ready, isFalse);
    expect(readiness.profileId, isNull);
  });
}
