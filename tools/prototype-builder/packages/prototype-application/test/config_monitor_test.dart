import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const empty = BlueprintDocument(
      project: ProjectSpec(id: 'config-monitor', name: 'Config monitor'));
  final config = ConfigCsvSchema.parse(configCsvExample);
  final monitor = MonitorSchema.parse('{}');
  final combined =
      const ConfigMonitorRequirementUseCase().apply(empty, config, monitor);
  test('exact profile and explicit switches; old mix stays rejected', () {
    expect(ConfigMonitorPlan.resolve(combined).blockers, isEmpty);
    final csv =
        switchConfigMonitor(combined, configCsvProfileId, config, monitor);
    expect(ConfigCsvPlan.resolve(csv).blockers, isEmpty);
    final mon = switchConfigMonitor(csv, monitorProfileId, config, monitor);
    expect(MonitorPlan.resolve(mon).blockers, isEmpty);
    expect(
        ConfigMonitorPlan.resolve(switchConfigMonitor(
                mon, configMonitorProfileId, config, monitor))
            .blockers,
        isEmpty);
    final mixed = const MonitorRequirementUseCase().apply(csv, monitor);
    expect(
        () =>
            switchConfigMonitor(mixed, configMonitorProfileId, config, monitor),
        throwsA(isA<ProjectGenerationException>()));
    expect(
        () => const ConfigMonitorRequirementUseCase()
            .apply(mixed, config, monitor),
        throwsA(isA<ProjectGenerationException>()));
  });
  for (final key in [
    'architecture',
    'requirements',
    'extensions',
    'bindings'
  ]) {
    test('reject unknown or conflicting $key before generation', () {
      final json =
          jsonDecode(jsonEncode(combined.toJson())) as Map<String, dynamic>;
      if (key == 'architecture') {
        ((json[key] as Map)['roles'] as List).add(const BlueprintObject(
                id: 'role.extra',
                kind: 'role',
                name: 'Extra',
                scope: ScopeKind.role)
            .toJson());
      } else if (key == 'requirements') {
        (((json[key] as Map)['nodes'] as List).single['attributes']
            as Map)['unknown'] = true;
      } else if (key == 'bindings') {
        json[key] = [
          const ProviderBinding(
                  contractRef: 'wrong',
                  providerId: 'wrong',
                  moduleId: 'zero-gm-rest',
                  artifactRef: 'missing',
                  templateRef: 'wrong')
              .toJson()
        ];
      } else {
        json[key] = {'unknown': true};
      }
      expect(
          ConfigMonitorPlan.resolve(BlueprintDocument.fromJson(json)).blockers,
          isNotEmpty);
    });
  }
}
