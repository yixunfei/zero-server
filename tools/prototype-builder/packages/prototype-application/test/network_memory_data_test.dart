import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const empty = BlueprintDocument(
      project:
          ProjectSpec(id: 'network-memory-data', name: 'Network memory data'));
  final combined = const NetworkMemoryDataRequirementUseCase()
      .apply(empty, ['tcp', 'websocket']);
  test('only the explicit combination is admitted', () {
    expect(NetworkMemoryDataPlan.resolve(combined).blockers, isEmpty);
    final network =
        const NetworkProbeRequirementUseCase().apply(empty, ['tcp']);
    expect(
        () =>
            const NetworkMemoryDataRequirementUseCase().apply(network, ['tcp']),
        throwsA(isA<ProjectGenerationException>()));
    expect(NetworkMemoryDataPlan.resolve(network).blockers, isNotEmpty);
  });
  for (final transports in [
    <String>[],
    ['udp'],
    ['tcp', 'tcp'],
    ['tcp', 'kcp']
  ]) {
    test('rejects unsupported transports $transports', () {
      expect(
          () => const NetworkMemoryDataRequirementUseCase()
              .apply(empty, transports),
          throwsA(isA<ProjectGenerationException>()));
    });
  }
  for (final transports in [
    ['tcp'],
    ['websocket'],
    ['tcp', 'websocket']
  ]) {
    test('admits exact transport variant $transports', () {
      final b =
          const NetworkMemoryDataRequirementUseCase().apply(empty, transports);
      expect(NetworkMemoryDataPlan.resolve(b).blockers, isEmpty);
      expect(NetworkMemoryDataPlan.resolve(b).transports, transports);
    });
  }
  for (final key in [
    'architecture',
    'requirements',
    'extensions',
    'bindings'
  ]) {
    test('rejects extra $key', () {
      final json =
          jsonDecode(jsonEncode(combined.toJson())) as Map<String, dynamic>;
      if (key == 'architecture') {
        ((json[key] as Map)['roles'] as List).add(const BlueprintObject(
                id: 'extra', kind: 'role', name: 'extra', scope: ScopeKind.role)
            .toJson());
      } else if (key == 'requirements') {
        (((json[key] as Map)['nodes'] as List).single['attributes']
            as Map)['unexpected'] = true;
      } else if (key == 'bindings') {
        json[key] = [
          const ProviderBinding(
                  contractRef: 'wrong',
                  providerId: 'wrong',
                  moduleId: 'zero-monitor',
                  artifactRef: 'missing',
                  templateRef: 'wrong')
              .toJson()
        ];
      } else {
        json[key] = {'unexpected': true};
      }
      expect(
          NetworkMemoryDataPlan.resolve(BlueprintDocument.fromJson(json))
              .blockers,
          isNotEmpty);
    });
  }
}
