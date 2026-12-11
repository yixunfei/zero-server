import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const empty = BlueprintDocument(
      project: ProjectSpec(id: 'rpc-monitor', name: 'RPC monitor'));
  final monitor = MonitorSchema.parse('{}');
  final combined = const RpcMonitorRequirementUseCase().apply(empty, monitor);
  test('only the explicit combination is admitted', () {
    expect(RpcMonitorPlan.resolve(combined).blockers, isEmpty);
    final rpc = const RpcQueryRequirementUseCase().apply(empty);
    final mixed = const MonitorRequirementUseCase().apply(rpc, monitor);
    expect(() => const RpcMonitorRequirementUseCase().apply(mixed, monitor),
        throwsA(isA<ProjectGenerationException>()));
    expect(RpcQueryPlan.resolve(mixed).blockers, isNotEmpty);
  });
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
      expect(RpcMonitorPlan.resolve(BlueprintDocument.fromJson(json)).blockers,
          isNotEmpty);
    });
  }
}
