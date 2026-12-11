import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

BlueprintDocument create() => const ConfigOperationsRequirementUseCase().apply(
    const BlueprintDocument(project: ProjectSpec(id: 'cfg', name: 'Config')),
    ConfigCsvSchema.parse(configCsvExample),
    LocalOperationsSchema.parse('{}'));
void main() {
  test('fixed profile roundtrip and binding are ready', () {
    final b =
        BlueprintDocument.fromJson(jsonDecode(jsonEncode(create().toJson())));
    expect(ConfigOperationsPlan.resolve(b).blockers, isEmpty);
    expect(
        const GenerationReadinessUseCase()
            .check(
                blueprint: b,
                plan: const PrototypeComposer().compose(
                    CompositionInput(blueprint: b, catalog: builtInCatalog())))
            .profileId,
        configOperationsProfileId);
    final bound = const RepositoryImplementationBinding().bind(
        b,
        ArtifactSource(
            kind: SourceKind.local,
            id: 'repository.working-tree',
            version: 'test',
            digest: 'a' * 64,
            license: 'MIT',
            relativeRoot: 'vendor',
            metadata: const {'manifest': 'reports/repository-source.json'}));
    expect(ConfigOperationsPlan.resolve(bound).blockers, isEmpty);
    expect(
        () => const ConfigOperationsRequirementUseCase().apply(
            bound,
            ConfigCsvSchema.parse(configCsvExample),
            LocalOperationsSchema.parse('{}')),
        throwsA(isA<ProjectGenerationException>()));
  });
  test('unknown raw fields and altered publication policy reject', () {
    final raw =
        jsonDecode(jsonEncode(create().toJson())) as Map<String, dynamic>;
    raw['architecture']['components'][0]['unexpected'] = true;
    expect(() => BlueprintDocument.fromJson(raw), throwsFormatException);
    raw['architecture']['components'][0].remove('unexpected');
    raw['architecture']['configSets'][0]['attributes']['publication'] =
        'startup-snapshot';
    expect(
        ConfigOperationsPlan.resolve(BlueprintDocument.fromJson(raw)).blockers,
        isNotEmpty);
  });
  test('duplicate schema keys and generated member collisions reject', () {
    for (final text in [
      configCsvExample.replaceFirst('"tables":', '"tables":[],"tables":'),
      configCsvExample.replaceAll('kinds', 'tables'),
      configCsvExample.replaceAll('kinds', 'loadOnManagedIo')
    ]) {
      expect(() => ConfigCsvSchema.parse(text),
          throwsA(isA<ProjectGenerationException>()));
    }
  });
  test('existing profiles cannot be silently combined', () {
    final old = const LocalOperationsRequirementUseCase().apply(
        const BlueprintDocument(project: ProjectSpec(id: 'old', name: 'old')),
        LocalOperationsSchema.parse('{}'));
    expect(
        () => const ConfigOperationsRequirementUseCase().apply(
            old,
            ConfigCsvSchema.parse(configCsvExample),
            LocalOperationsSchema.parse('{}')),
        throwsA(isA<ProjectGenerationException>()));
  });
}
