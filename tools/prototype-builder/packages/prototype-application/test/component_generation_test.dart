import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const starter = ArchitectureStarterUseCase();
  final catalog = builtInCatalog();

  BlueprintDocument apply(QuickStartRequest request) => starter.apply(
        blueprint: const BlueprintDocument(
          project: ProjectSpec(id: 'components', name: 'Components'),
        ),
        catalog: catalog,
        request: request,
      );

  test('explicit components are generated as component objects', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.prototype,
        includePersistence: true,
        components: [
          'component.postgres',
          'component.redis',
          'component.kafka',
        ],
      ),
    );

    final components = {
      for (final component in blueprint.architecture.components)
        component.id: component,
    };
    expect(
        components.keys,
        containsAll([
          'component.postgres',
          'component.redis',
          'component.kafka',
        ]));
    expect(components['component.postgres']!.kind, 'component');
    expect(
      components['component.postgres']!.scope,
      ScopeKind.component,
    );
    expect(
      components['component.postgres']!.attributes['deploymentRef'],
      'deployment.game',
    );
    expect(components['component.postgres']!.attributes['port'], 5432);
    expect(
      components['component.kafka']!.attributes['category'],
      'messaging',
    );
    final selection = blueprint.selections.singleWhere(
      (item) => item.optionId == 'COMPONENT.CATALOG',
    );
    expect(
      selection.values,
      containsAll(['PostgreSQL', 'Redis', 'Kafka']),
    );
  });

  test('defaults include data, observability and broker components', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        includePersistence: true,
        includeObservability: true,
        capabilities: ['global.userActor'],
      ),
    );

    final ids = blueprint.architecture.components
        .map((component) => component.id)
        .toSet();
    expect(
        ids,
        containsAll([
          'component.postgres',
          'component.redis',
          'component.objectStore',
          'component.metrics',
          'component.logging',
          'component.tracing',
          'component.kafka',
        ]));
  });

  test('disabling defaults with an empty selection generates no components',
      () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includePersistence: true,
        deriveDefaultComponents: false,
      ),
    );

    expect(blueprint.architecture.components, isEmpty);
  });

  test('external integration component does not pretend to be a deployment',
      () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.asyncService,
        scale: ArchitectureScale.singleRegion,
        includePersistence: true,
        components: ['component.paymentGateway'],
      ),
    );

    final payment = blueprint.architecture.components.singleWhere(
      (component) => component.id == 'component.paymentGateway',
    );
    expect(payment.attributes['runtime'], 'external');
    expect(payment.attributes['deploymentRef'], isNull);
  });
}
