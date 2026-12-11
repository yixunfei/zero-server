import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const empty = BlueprintDocument(
      project: ProjectSpec(id: 'network-monitor', name: 'Network monitor'));
  final monitor = ConfigCsvSchema.parse(configCsvExample);
  final combined = const NetworkPostgresqlConfigMonitorRequirementUseCase()
      .apply(empty, ['tcp', 'websocket'], monitor, MonitorSchema.parse('{}'));
  test('only the explicit combination is admitted', () {
    expect(
        NetworkPostgresqlConfigMonitorPlan.resolve(combined).blockers, isEmpty);
    final rpc = const NetworkProbeRequirementUseCase().apply(empty, ['tcp']);
    final mixed = const ConfigCsvRequirementUseCase()
        .apply(rpc, monitor);
    expect(
        () => const NetworkPostgresqlConfigMonitorRequirementUseCase()
            .apply(mixed, ['tcp'], monitor, MonitorSchema.parse('{}')),
        throwsA(isA<ProjectGenerationException>()));
    expect(NetworkProbePlan.resolve(mixed).blockers, isNotEmpty);
  });
  for (final transports in [
    <String>[],
    ['udp'],
    ['tcp', 'tcp'],
    ['tcp', 'kcp']
  ]) {
    test('rejects unsupported transports $transports', () {
      expect(
          () => const NetworkPostgresqlConfigMonitorRequirementUseCase()
              .apply(empty, transports, monitor, MonitorSchema.parse('{}')),
          throwsA(isA<ProjectGenerationException>()));
    });
  }
  for (final transports in [
    ['tcp'],
    ['websocket'],
    ['tcp', 'websocket']
  ]) {
    test('admits exact transport variant $transports', () {
      final b = const NetworkPostgresqlConfigMonitorRequirementUseCase()
          .apply(empty, transports, monitor, MonitorSchema.parse('{}'));
      expect(NetworkPostgresqlConfigMonitorPlan.resolve(b).blockers, isEmpty);
      expect(
          NetworkPostgresqlConfigMonitorPlan.resolve(b).transports, transports);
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
          NetworkPostgresqlConfigMonitorPlan.resolve(
                  BlueprintDocument.fromJson(json))
              .blockers,
          isNotEmpty);
    });
  }
}
