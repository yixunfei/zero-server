import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

BlueprintDocument create() => const LocalOperationsRequirementUseCase().apply(
      const BlueprintDocument(project: ProjectSpec(id: 'ops', name: '运维')),
      LocalOperationsSchema.parse('{}'),
    );

GenerationReadiness check(BlueprintDocument blueprint) =>
    const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
      ),
    );

void main() {
  test('explicit null malformed input and every typed boundary reject', () {
    for (final text in [
      'null',
      '{',
      '{"gm',
      '{"gm":null}',
      '{"monitor":null}',
      '{"gm":[]}',
      '{"gm":{"httpPort":null}}',
      '{"monitor":{"httpPort":null}}',
      '{"monitor":{"sampleIntervalMillis":null}}',
      '{"monitor":{"heapWarningRatio":null}}',
      '{"monitor":{"alertHoldSeconds":null}}',
      '{"gm":{"httpPort":1.0}}',
      '{"gm":{"httpPort":65536}}',
      '{"monitor":{"sampleIntervalMillis":999}}',
      '{"monitor":{"alertHoldSeconds":301}}',
      '{"monitor":{"heapWarningRatio":"0.8"}}',
      '{"monitor":{"heapWarningRatio":1e999}}',
      ' ' * 16385,
    ]) {
      expect(() => LocalOperationsSchema.parse(text),
          throwsA(isA<ProjectGenerationException>()),
          reason: text);
    }
    expect(
        LocalOperationsSchema.parse(
                '{"gm":{"httpPort":65535},"monitor":{"sampleIntervalMillis":10000,"heapWarningRatio":0.95,"alertHoldSeconds":300}}')
            .gmHttpPort,
        65535);
  });

  test('component configuration stays owned by its capability', () {
    final components = create().architecture.components;
    expect(components.first.attributes['schema'], {'httpPort': 0});
    expect(
        (components.last.attributes['schema'] as Map).keys,
        unorderedEquals([
          'httpPort',
          'sampleIntervalMillis',
          'heapWarningRatio',
          'alertHoldSeconds'
        ]));
  });

  test('forged source location and contract reject before readiness', () {
    final b = const RepositoryImplementationBinding().bind(
        create(),
        ArtifactSource(
            kind: SourceKind.local,
            id: 'repository.working-tree',
            version: 'test',
            digest: 'a' * 64,
            license: 'MIT',
            relativeRoot: 'vendor',
            metadata: const {'manifest': 'reports/repository-source.json'}));
    for (final field in ['url', 'ref', 'credentialRef', 'repositoryId']) {
      final json = jsonDecode(jsonEncode(b.toJson())) as Map<String, dynamic>;
      json['artifacts'][0][field] = 'unexpected';
      expect(check(BlueprintDocument.fromJson(json)).ready, isFalse);
    }
    final json =
        jsonDecode(jsonEncode(create().toJson())) as Map<String, dynamic>;
    json['requirements']['nodes'][0]['attributes']['contract']['failurePolicy']
        ['close'] = 'wrong';
    expect(check(BlueprintDocument.fromJson(json)).ready, isFalse);
  });
  test('strict composition is ready and round trips', () {
    final blueprint =
        BlueprintDocument.fromJson(jsonDecode(jsonEncode(create().toJson())));
    expect(check(blueprint).profileId, localOperationsProfileId);
    expect(LocalOperationsPlan.resolve(blueprint).blockers, isEmpty);
    final updated = const LocalOperationsRequirementUseCase().apply(
        blueprint, LocalOperationsSchema.parse('{"gm":{"httpPort":12345}}'));
    expect(LocalOperationsPlan.resolve(updated).schema!.gmHttpPort, 12345);
  });

  test('configuration boundaries and fixed port conflict reject', () {
    expect(LocalOperationsSchema.parse('{}').monitorHttpPort, 0);
    expect(
        () => LocalOperationsSchema.parse(
            '{"gm":{"httpPort":1},"monitor":{"httpPort":1}}'),
        throwsA(isA<ProjectGenerationException>()));
    expect(
        () => LocalOperationsSchema.parse('{"gm":{"httpPort":1,"httpPort":2}}'),
        throwsA(isA<ProjectGenerationException>()));
    expect(() => LocalOperationsSchema.parse('{"gm":{},"gm":{"httpPort":2}}'),
        throwsA(isA<ProjectGenerationException>()));
    expect(
        () => LocalOperationsSchema.parse(
            '{"monitor":{"heapWarningRatio":0.99}}'),
        throwsA(isA<ProjectGenerationException>()));
    expect(() => LocalOperationsSchema.parse('{"unknown":true}'),
        throwsA(isA<ProjectGenerationException>()));
  });

  test('mixed independent requirements are blocked', () {
    final monitor = const MonitorRequirementUseCase()
        .apply(create(), MonitorSchema.parse('{}'));
    expect(check(monitor).ready, isFalse);
  });
}
