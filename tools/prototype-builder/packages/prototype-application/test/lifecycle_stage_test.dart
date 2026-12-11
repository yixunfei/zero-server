import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

CompositionPlan _compose(Map<String, Map<String, dynamic>> declarations) =>
    const PrototypeComposer().compose(
      CompositionInput(
        blueprint: BlueprintDocument(
          project: const ProjectSpec(id: 'stages', name: 'Stages'),
          architecture: ArchitectureBlueprint(
            deployments: [
              for (final entry in declarations.entries)
                BlueprintObject(
                  id: entry.key,
                  kind: 'deployment',
                  name: entry.key,
                  scope: ScopeKind.deployment,
                  attributes: entry.value,
                ),
            ],
          ),
        ),
        catalog: builtInCatalog(),
      ),
    );

void main() {
  test('an earlier process may wait for a later process to become ready', () {
    final plan = _compose({
      'deploy.a': {
        'startAfterRefs': ['deploy.b'],
      },
      'deploy.b': {
        'readyAfterRefs': ['deploy.a'],
      },
    });

    expect(plan.lifecycle.startOrder, ['deploy.b', 'deploy.a']);
    expect(plan.lifecycle.readyOrder, ['deploy.a', 'deploy.b']);
    expect(plan.lifecycle.stopOrder, ['deploy.a', 'deploy.b']);
    expect(plan.dependencies.order, ['deploy.b', 'deploy.a']);
    expect(plan.diagnostics.where((item) => item.code == 'RULE-16'), isEmpty);
  });

  test('mutual readiness waits block readiness without blocking startup', () {
    final plan = _compose({
      'deploy.a': {
        'readyAfterRefs': ['deploy.b'],
      },
      'deploy.b': {
        'readyAfterRefs': ['deploy.a'],
      },
    });

    expect(plan.lifecycle.startOrder, ['deploy.a', 'deploy.b']);
    expect(plan.lifecycle.readyOrder, isEmpty);
    expect(
      plan.diagnostics.where((item) => item.code == 'RULE-16').single.path,
      'lifecycle.readyOrder',
    );
    expect(plan.blocking, isTrue);
  });

  test('unstartable processes cannot be marked ready', () {
    final plan = _compose({
      'deploy.a': {
        'startAfterRefs': ['deploy.b'],
      },
      'deploy.b': {
        'startAfterRefs': ['deploy.a'],
      },
      'deploy.independent': {},
    });

    expect(plan.lifecycle.startOrder, ['deploy.independent']);
    expect(plan.lifecycle.readyOrder, ['deploy.independent']);
    expect(plan.blocking, isTrue);
  });

  test('stage planning is stable across input order and duplicate references', () {
    final first = _compose({
      'deploy.c': {
        'readyAfterRefs': ['deploy.a', 'deploy.a'],
      },
      'deploy.b': {},
      'deploy.a': {
        'startAfterRefs': ['deploy.b'],
      },
    });
    final reordered = _compose({
      'deploy.a': {
        'startAfterRefs': ['deploy.b'],
      },
      'deploy.b': {},
      'deploy.c': {
        'readyAfterRefs': ['deploy.a'],
      },
    });

    expect(first.lifecycle.toJson(), reordered.lifecycle.toJson());
    expect(first.lifecycle.readyOrder, ['deploy.b', 'deploy.a', 'deploy.c']);
  });
}
