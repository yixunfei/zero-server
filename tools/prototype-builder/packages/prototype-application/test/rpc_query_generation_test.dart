import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const empty =
      BlueprintDocument(project: ProjectSpec(id: 'query', name: 'Query'));
  BlueprintDocument create() => const RpcQueryRequirementUseCase().apply(empty);
  GenerationReadiness check(BlueprintDocument b) =>
      const GenerationReadinessUseCase().check(
          blueprint: b,
          plan: const PrototypeComposer().compose(
              CompositionInput(blueprint: b, catalog: builtInCatalog())));
  BlueprintDocument edit(void Function(Map<String, dynamic>) mutation) {
    final json =
        jsonDecode(jsonEncode(create().toJson())) as Map<String, dynamic>;
    mutation(json);
    return BlueprintDocument.fromJson(json);
  }

  test('explicit profile survives serialization and traces module', () {
    final b = create();
    expect(check(b).profileId, rpcQueryProfileId);
    expect(check(BlueprintDocument.fromJson(b.toJson())).ready, isTrue);
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: b, catalog: builtInCatalog()));
    expect(
        plan.dependencies.nodes
            .any((node) => node.id == 'module.zero-rpc-query'),
        isTrue);
    expect(
        plan.contracts.single.failurePolicy['delivery'], 'kafka-at-least-once');
  });
  test('rejects contract weakening and unknown secret settings', () {
    for (final key in ['security', 'delivery', 'timeout', 'discovery']) {
      expect(
          check(edit((j) => j['requirements']['nodes'][0]['attributes']
              ['contract']['failurePolicy'][key] = 'none')).ready,
          isFalse);
    }
    expect(
        check(edit((j) => j['requirements']['nodes'][0]['attributes']
            ['contract']['resourceBudget']['pending'] = 1000)).ready,
        isFalse);
    expect(
        check(edit((j) => j['requirements']['nodes'][0]['attributes']
            ['password'] = 'secret')).ready,
        isFalse);
    expect(
        check(edit((j) => j['extensions']['unknown'] = true)).ready, isFalse);
  });
  test('rejects pending requirements and missing permission acceptance', () {
    expect(
        check(edit(
                (j) => j['requirements']['nodes'][0]['decision'] = 'pending'))
            .ready,
        isFalse);
    expect(
        check(edit((j) => (j['requirements']['acceptanceCases'] as List)
            .removeWhere((c) => c['kind'] == 'permission'))).ready,
        isFalse);
  });
  test('preserves mixed requirements and blocks unsupported composition', () {
    final network =
        const NetworkProbeRequirementUseCase().apply(empty, ['tcp']);
    final mixed = const RpcQueryRequirementUseCase().apply(network);
    expect(mixed.requirements.nodes.length, 2);
    expect(check(mixed).ready, isFalse);
  });

  test('unbound artifact cannot be silently copied into the query blueprint',
      () {
    expect(
        check(edit((j) => j['artifacts'] = [
              {
                'id': 'unreviewed',
                'kind': 'local',
                'version': '1',
                'metadata': {'ignored': true}
              }
            ])).ready,
        isFalse);
  });
}
