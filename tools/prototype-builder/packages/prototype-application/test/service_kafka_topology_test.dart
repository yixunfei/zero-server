import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

import 'service_process_assembly_test.dart' show twoProcesses;

void main() {
  const calls = ServiceCallEditing();
  const brokers = ServiceKafkaEditing();

  BlueprintDocument add(BlueprintDocument design, String operation,
          {String? broker}) =>
      calls.add(
        design,
        source: 'role.alpha',
        target: 'role.beta',
        operations: [operation],
        transport: ServiceCallTransport.kafka,
        semantics: ServiceOperationSemantics.readOnly,
        brokerRef: broker,
        name: operation,
      );

  test(
      'parallel calls retain independent IDs and share one selected broker per service',
      () {
    final first = add(twoProcesses(), 'lookup');
    final second = add(first, 'snapshot');
    final brokerId = second.architecture.components.single.id;
    final assembly = ServiceAssemblyPlan.resolve(second);
    expect(assembly.valid, isTrue);
    expect(assembly.calls.map((call) => call.name), ['lookup', 'snapshot']);
    expect(assembly.calls.map((call) => call.id).toSet(), hasLength(2));
    expect(assembly.calls.every((call) => call.brokerRef == brokerId), isTrue);
    expect(assembly.kafkaBrokers.keys,
        unorderedEquals(['role.alpha', 'role.beta']));
    expect(() => brokers.remove(second, brokerId),
        throwsA(isA<ProjectGenerationException>()));
    final selected = ServiceContainerSettings(resources: {
      brokerId: LocalContainerResource(LocalContainerProvider.kafka, port: 19092),
    }).install(second);
    final remaining = calls.remove(selected, assembly.calls.first.id);
    expect(ServiceAssemblyPlan.resolve(remaining).valid, isTrue);
    expect(remaining.architecture.components.single.id, brokerId);
    expect(ServiceContainerSettings.removedResources(selected, remaining), isEmpty);
    final removed = calls.remove(remaining, assembly.calls.last.id);
    expect(removed.architecture.components, isEmpty);
    expect(ServiceContainerSettings.removedResources(remaining, removed), [brokerId]);
    expect(ServiceContainerSettings.validate(removed, ServiceAssemblyPlan.resolve(removed)), isNull);
    expect(ServiceContainerSettings.read(remaining).resources.keys, [brokerId]);
  });

  test('multiple broker nodes cannot silently overwrite the same service peer',
      () {
    final first = add(twoProcesses(), 'lookup');
    final next = brokers.add(first);
    final conflicting =
        add(next, 'snapshot', broker: next.architecture.components.last.id);
    final plan = ServiceAssemblyPlan.resolve(conflicting);
    expect(plan.valid, isFalse);
    expect(
        plan.diagnostics.any((issue) =>
            issue.code == ServiceCallLink.diagnosticCode &&
            issue.relatedIds.contains(conflicting.architecture.links.last.id) &&
            issue.explanation.contains('同一个 Kafka 节点')),
        isTrue);
  });

  test('explicit merge remaps a conflicting cluster and preserves relation IDs',
      () {
    final first = add(twoProcesses(), 'lookup');
    final two = brokers.add(first);
    final old = two.architecture.components.last.id;
    final retained = two.architecture.components.first.id;
    final conflicting = add(two, 'snapshot', broker: old);
    final preview = brokers.previewMerge(conflicting, old, retained);
    expect(preview.removed.id, old);
    expect(preview.retained.id, retained);
    expect(
        preview.references.single.id, conflicting.architecture.links.last.id);
    expect(conflicting.architecture.components, hasLength(2));
    final merged = preview.apply(conflicting);
    final assembly = ServiceAssemblyPlan.resolve(merged);
    expect(assembly.valid, isTrue);
    expect(merged.architecture.components.single.id, retained);
    expect(assembly.calls.map((call) => call.id),
        conflicting.architecture.links.map((link) => link.id));
    expect(assembly.calls.map((call) => call.brokerRef).toSet(), {retained});
    expect(
        () => preview.apply(two), throwsA(isA<ProjectGenerationException>()));
    final local = ServiceContainerSettings(resources: {
      old: LocalContainerResource(LocalContainerProvider.kafka, port: 19092),
    }).install(conflicting);
    expect(() => brokers.previewMerge(local, old, retained),
        throwsA(isA<ProjectGenerationException>()));
  });

  test('Kafka address overrides use explicit environment and resource IDs', () {
    final canonical =
        const ModuleEditing().previewMigration(twoProcesses()).upgraded!;
    final json = canonical.toJson();
    (json['architecture'] as Map)['environments'] = [
      const BlueprintObject(
              id: 'environment.lab',
              kind: 'environment',
              name: '隔离验证',
              scope: ScopeKind.environment)
          .toJson(),
    ];
    final draft = BlueprintDocument.fromJson(json);
    final placed = ServiceProcessEnvironment.assign(
        draft, 'process.alpha', 'environment.lab',
        base: draft);
    final linked = add(placed, 'lookup');
    final broker = linked.architecture.components.single.id;
    final unpinned = brokers.update(linked, broker,
        name: '共享 Kafka',
        bootstrap: 'default.example:9094',
        environments: {'environment.lab': 'lab.example:9094'});
    final rejected = ServiceAssemblyPlan.resolve(unpinned);
    expect(rejected.valid, isFalse);
    expect(rejected.diagnostics.singleWhere((issue) =>
        issue.code == ServiceKafkaBroker.diagnosticCode).relatedIds,
        containsAll([broker, linked.architecture.links.single.id]));
    const id = 'Q5lhV_9lTF2QOxB5XFnDxA';
    final configured = brokers.update(unpinned, broker,
        name: '共享 Kafka', bootstrap: 'default.example:9094',
        expectedClusterId: id);
    final plan = ServiceAssemblyPlan.resolve(configured);
    expect(plan.valid, isTrue);
    expect(plan.kafkaBrokers['role.alpha']?.bootstrap, 'lab.example:9094');
    expect(plan.kafkaBrokers['role.alpha']?.environmentRef, 'environment.lab');
    expect(plan.kafkaBrokers['role.beta']?.bootstrap, 'default.example:9094');
    expect(plan.kafkaBrokers['role.beta']?.id, broker);
    expect(plan.kafkaBrokers.values.map((broker) => broker.expectedClusterId).toSet(), {id});
    expect(
        () => brokers.update(linked, broker,
            name: 'Kafka',
            bootstrap: '',
            environments: {'environment.missing': 'lab.example:9094'}),
        throwsFormatException);
  });

  test(
      'legacy and dangling broker declarations are blocked and can be repaired',
      () {
    final current = add(twoProcesses(), 'lookup');
    final call = ServiceCallLink.read(current.architecture.links.single)!;
    final json = current.toJson();
    final architecture = json['architecture'] as Map<String, dynamic>;
    architecture['components'] = <Object>[];
    architecture['links'] = [
      call.object.copyWith(
        refs: [call.source, call.target],
        attributes: {...call.object.attributes}..remove('brokerRef'),
      ).toJson(),
    ];
    final legacy = BlueprintDocument.fromJson(json);
    expect(ServiceAssemblyPlan.resolve(legacy).valid, isFalse);
    final repaired = calls.update(legacy, call.id,
        source: call.source, target: call.target, operations: call.operations);
    expect(repaired.architecture.links.single.id, call.id);
    final repairedId = repaired.architecture.components.single.id;
    expect(ServiceAssemblyPlan.resolve(repaired).valid, isTrue);
    final configured = brokers.update(repaired, repairedId,
        name: '测试 broker', bootstrap: 'localhost:19092');
    expect(
        ServiceAssemblyPlan.resolve(configured)
            .kafkaBrokers[call.source]
            ?.bootstrap,
        'localhost:19092');
    expect(
        () => brokers.update(configured, repairedId,
            name: 'Kafka', bootstrap: 'https://localhost:19092'),
        throwsFormatException);
  });
}
