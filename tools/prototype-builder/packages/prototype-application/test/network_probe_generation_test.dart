import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const empty =
      BlueprintDocument(project: ProjectSpec(id: 'probe', name: 'Probe'));
  const useCase = NetworkProbeRequirementUseCase();
  BlueprintDocument create(
          [List<String> transports = const ['tcp', 'websocket']]) =>
      useCase.apply(empty, transports);
  GenerationReadiness check(BlueprintDocument blueprint) =>
      const GenerationReadinessUseCase().check(
        blueprint: blueprint,
        plan: const PrototypeComposer().compose(
            CompositionInput(blueprint: blueprint, catalog: builtInCatalog())),
      );
  BlueprintDocument edit(void Function(Map<String, dynamic>) change) {
    final json =
        jsonDecode(jsonEncode(create().toJson())) as Map<String, dynamic>;
    change(json);
    return BlueprintDocument.fromJson(json);
  }

  test('each transport choice has explicit contract and module dependency', () {
    for (final transports in [
      ['tcp'],
      ['websocket'],
      ['tcp', 'websocket'],
      ['udp'],
      ['tcp', 'udp'],
      ['websocket', 'udp'],
      ['tcp', 'websocket', 'udp'],
      ['kcp'],
      ['tcp', 'kcp'],
      ['websocket', 'kcp'],
      ['udp', 'kcp'],
      ['tcp', 'websocket', 'kcp'],
      ['tcp', 'udp', 'kcp'],
      ['websocket', 'udp', 'kcp'],
      ['tcp', 'websocket', 'udp', 'kcp']
    ]) {
      final blueprint = create(transports);
      expect(check(blueprint).profileId, networkProbeProfileId);
      final plan = const PrototypeComposer().compose(
          CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
      expect(
          plan.dependencies.nodes.any((n) => n.id == 'module.zero-net-probe'),
          isTrue);
      expect(plan.contracts.single.failurePolicy['recovery'], 'not-supported');
      expect(
          check(BlueprintDocument.fromJson(blueprint.toJson())).ready, isTrue);
    }
  });

  test('KCP rejects stale or weakened security and capacity contracts', () {
    for (final field in ['kcpControl', 'kcpProtection', 'kcpRecovery']) {
      final json = jsonDecode(jsonEncode(create(['kcp']).toJson()))
          as Map<String, dynamic>;
      json['requirements']['nodes'][0]['attributes']['contract']
          ['failurePolicy'][field] = 'disabled';
      expect(check(BlueprintDocument.fromJson(json)).ready, isFalse);
    }
    final json = jsonDecode(jsonEncode(create(['kcp']).toJson()))
        as Map<String, dynamic>;
    json['requirements']['nodes'][0]['attributes']['contract']['resourceBudget']
        ['kcpControlConnections'] = 10000;
    expect(check(BlueprintDocument.fromJson(json)).ready, isFalse);
  });

  test('rejects unsupported transport, codec, address and unknown options', () {
    for (final transports in [
      <String>[],
      ['quic'],
      ['tcp', 'tcp']
    ]) {
      expect(check(create(transports)).ready, isFalse);
    }
    for (final entry in {
      'payloadCodec': 'protobuf',
      'frameCodec': 'raw-json',
      'host': '0.0.0.0',
      'port': 1234,
      'authToken': 'secret'
    }.entries) {
      final blueprint = edit((json) => json['requirements']['nodes'][0]
          ['attributes'][entry.key] = entry.value);
      expect(check(blueprint).ready, isFalse, reason: entry.key);
    }
  });

  test('rejects protocol collision, added data, pending or missing acceptance',
      () {
    final collision = edit((json) => json['architecture']['protocols'] = [
          const BlueprintObject(
              id: 'protocol.other',
              kind: 'protocol',
              name: 'Other',
              scope: ScopeKind.project,
              attributes: {'protocolId': 900001}).toJson(),
        ]);
    expect(NetworkProbePlan.resolve(collision).blockers.join(), contains('冲突'));
    expect(check(collision).ready, isFalse);
    expect(
        check(edit((json) =>
            json['requirements']['nodes'][0]['decision'] = 'pending')).ready,
        isFalse);
    expect(
        check(edit((json) => json['requirements']['acceptanceCases'] = []))
            .ready,
        isFalse);
    expect(
        check(edit((json) => json['requirements']['nodes'].add(
            const RequirementNode(id: 'other', description: 'Do business')
                .toJson()))).ready,
        isFalse);
    expect(
        check(edit((json) => json['architecture']['dataDomains'] = [
              const BlueprintObject(
                      id: 'data.other',
                      kind: 'dataDomain',
                      name: 'Other',
                      scope: ScopeKind.dataDomain)
                  .toJson(),
            ])).ready,
        isFalse);
  });

  test('UDP contract is explicit and incorrect budgets cannot be ignored', () {
    final blueprint = create(['udp']);
    final contract =
        blueprint.requirements.nodes.single.attributes['contract'] as Map;
    expect(contract['resourceBudget']['udpDatagramBytes'], 1200);
    expect(contract['resourceBudget']['udpInFlight'], 64);
    expect(contract['failurePolicy']['udpDelivery'],
        'single-send-unreliable-unordered-no-dedup');
    final json =
        jsonDecode(jsonEncode(blueprint.toJson())) as Map<String, dynamic>;
    json['requirements']['nodes'][0]['attributes']['contract']['resourceBudget']
        ['udpDatagramBytes'] = 65536;
    expect(check(BlueprintDocument.fromJson(json)).ready, isFalse);
    expect(create(['tcp']).requirements.nodes.single.attributes['contract'],
        networkProbeContract);
  });

  test('updates choice without duplicating or erasing unrelated requirements',
      () {
    final changed = useCase.apply(create(), ['tcp']);
    expect(changed.requirements.nodes, hasLength(1));
    expect(changed.architecture.roles, hasLength(1));
    expect(changed.requirements.acceptanceCases, hasLength(4));
    final mixed = edit((json) => json['requirements']['nodes'].add(
        const RequirementNode(id: 'other', description: 'Other').toJson()));
    final retained = useCase.apply(mixed, ['websocket']);
    expect(retained.requirements.nodes, hasLength(2));
    expect(check(retained).ready, isFalse);
  });
}
