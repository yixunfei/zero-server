import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  test('renders deterministic plan-only files and redacts sensitive values',
      () {
    const blueprint = BlueprintDocument(
      project: ProjectSpec(id: 'planning-demo', name: 'Planning demo'),
      configuration: [
        ConfigValue(
          path: 'auth.credential',
          type: 'string',
          value: 'do-not-export',
          source: 'user',
          scope: ScopeKind.project,
          sensitive: true,
        ),
      ],
    );
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    const renderer = PlanOnlyProjectRenderer();

    final first = renderer.render(blueprint, plan, catalog);
    final second = renderer.render(blueprint, plan, catalog);
    final firstFiles = {
      for (final file in first.files) file.path: file.contents,
    };
    final secondFiles = {
      for (final file in second.files) file.path: file.contents,
    };

    expect(first.profileId, planOnlyProfileId);
    expect(firstFiles, secondFiles);
    expect(firstFiles.keys, contains('bundle.json'));
    expect(firstFiles.keys, isNot(contains('src/main/java/Main.java')));
    expect(firstFiles.values.join('\n'), isNot(contains('do-not-export')));
    expect(firstFiles['plans/blueprint.json'], contains('"redacted": true'));
    expect(
      (jsonDecode(firstFiles['bundle.json']!)
          as Map)['runtimeGenerationAllowed'],
      isFalse,
    );
  });

  test('rejects absolute local roots and embedded repository credentials', () {
    const base = BlueprintDocument(
      project: ProjectSpec(id: 'unsafe-planning', name: 'Unsafe planning'),
    );
    final catalog = builtInCatalog();
    final composer = const PrototypeComposer();
    final absoluteRoot = base.copyWith(
      artifacts: const [
        ArtifactSource(
          kind: SourceKind.local,
          id: 'local.source',
          version: '0.1.0',
          digest: 'sha256:test',
          license: 'MIT',
          relativeRoot: r'C:\private\module',
        ),
      ],
    );
    final rootPlan = composer.compose(
      CompositionInput(blueprint: absoluteRoot, catalog: catalog),
    );
    expect(
      () => const PlanOnlyProjectRenderer().render(
        absoluteRoot,
        rootPlan,
        catalog,
      ),
      throwsA(isA<ProjectGenerationException>()),
    );

    final credentialRepository = base.copyWith(
      repositories: const [
        RepositorySpec(
          id: 'private.repo',
          url: 'https://repo.invalid/maven?token=embedded',
        ),
      ],
    );
    final repositoryPlan = composer.compose(
      CompositionInput(blueprint: credentialRepository, catalog: catalog),
    );
    expect(
      () => const PlanOnlyProjectRenderer().render(
        credentialRepository,
        repositoryPlan,
        catalog,
      ),
      throwsA(isA<ProjectGenerationException>()),
    );
  });

  test(
      'plan-only redaction does not allow an unmarked secret configuration slot',
      () {
    const blueprint = BlueprintDocument(
      project: ProjectSpec(id: 'unsafe-slot', name: '不得导出的秘密槽位'),
      configuration: [
        ConfigValue(
          path: 'mongo.password',
          type: 'string',
          value: 'never-export-this-sentinel',
          source: 'user',
          scope: ScopeKind.project,
        ),
      ],
    );
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    expect(
      () => const PlanOnlyProjectRenderer().render(blueprint, plan, catalog),
      throwsA(isA<BlueprintSchemaException>()),
    );
  });
}

extension on BlueprintDocument {
  BlueprintDocument copyWith({
    List<ArtifactSource>? artifacts,
    List<RepositorySpec>? repositories,
  }) =>
      BlueprintDocument(
        schema: schema,
        schemaVersion: schemaVersion,
        catalogVersion: catalogVersion,
        project: project,
        requirements: requirements,
        architecture: architecture,
        selections: selections,
        configuration: configuration,
        contracts: contracts,
        bindings: bindings,
        artifacts: artifacts ?? this.artifacts,
        repositories: repositories ?? this.repositories,
        decisions: decisions,
        openQuestions: openQuestions,
        extensions: extensions,
      );
}
