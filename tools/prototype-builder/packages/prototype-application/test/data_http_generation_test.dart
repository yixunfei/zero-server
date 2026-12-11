import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

BlueprintDocument blueprint(List<Map<String, dynamic>> attributes) =>
    BlueprintDocument(
      project: const ProjectSpec(id: 'http-data', name: 'HTTP Data'),
      architecture: ArchitectureBlueprint(
        regions: const [
          BlueprintObject(
              id: 'region.local',
              kind: 'region',
              name: 'Local',
              scope: ScopeKind.realm)
        ],
        components: const [
          BlueprintObject(
              id: 'component.data',
              kind: 'component',
              name: 'Store',
              scope: ScopeKind.component)
        ],
        dataDomains: [
          for (var i = 0; i < attributes.length; i++)
            BlueprintObject(
              id: 'data.d$i',
              kind: 'dataDomain',
              name: 'Data',
              scope: ScopeKind.dataDomain,
              attributes: {
                'store': 'json',
                'implementationRef': 'zero-data-json',
                'generationMode': 'runtime',
                'componentRef': 'component.data',
                'regionScope': 'global',
                'regions': ['region.local'],
                'writeRegion': 'region.local',
                ...attributes[i]
              },
            )
        ],
      ),
    );

void main() {
  const http = {
    'httpApiRef': 'zero-data-json-http',
    'httpAuthentication': 'service-bearer'
  };
  test('HTTP is optional and adds a real module dependency only when selected',
      () {
    expect(
        const DataDomainGenerationResolver()
            .resolve(blueprint([{}]))
            .httpEnabled,
        isFalse);
    final input = blueprint([http]);
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: input, catalog: builtInCatalog()));
    expect(
        const GenerationReadinessUseCase()
            .check(blueprint: input, plan: plan)
            .ready,
        isTrue);
    expect(plan.dependencies.nodes.map((node) => node.id),
        contains('module.zero-data-json-http'));
  });
  test(
      'mixed selection, player identity, unknown options and secrets block generation',
      () {
    for (final input in [
      blueprint([http, {}]),
      blueprint([
        {...http, 'httpAuthentication': 'player-token'}
      ]),
      blueprint([
        {...http, 'httpToken': 'do-not-export'}
      ]),
      blueprint([
        {...http, 'generationMode': 'plan'}
      ]),
    ]) {
      final resolution = const DataDomainGenerationResolver().resolve(input);
      expect(resolution.blockers, isNotEmpty);
      final plan = const PrototypeComposer().compose(
          CompositionInput(blueprint: input, catalog: builtInCatalog()));
      expect(
          const GenerationReadinessUseCase()
              .check(blueprint: input, plan: plan)
              .ready,
          isFalse);
    }
  });
}
