import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

import 'service_call_assembly_test.dart' show together;
import 'service_process_assembly_test.dart' show twoProcesses;

const _migration = LegacyStateCallMigration();
const _codec = BlueprintCodec();

BlueprintDocument _legacy(Iterable<String> operations,
    {ServiceCallTransport transport = ServiceCallTransport.inProcess}) {
  final source = transport == ServiceCallTransport.kafka ? twoProcesses() : together();
  final base = const ModuleEditing().previewMigration(source).upgraded!;
  final state = const ServiceStateEditing()
      .add(base, owner: 'role.beta', name: '原权威域', generation: 3);
  return _link(state, operations, transport);
}

BlueprintDocument _link(BlueprintDocument design, Iterable<String> operations,
    ServiceCallTransport transport) => const ServiceCallEditing().add(
    design,
    source: 'role.alpha',
    target: 'role.beta',
    operations: operations,
    semantics: ServiceOperationSemantics.idempotentWrite,
    transport: transport,
    stateDomainRef: design.architecture.dataDomains.single.id,
  );

void main() {
  test('旧权威调用拆成提交和原结果查询，保留域、归属及期限', () {
    final old = _legacy(['commit', 'receipt']);
    final oldJson = _codec.encode(old);
    final link = old.architecture.links.single;
    final preview = _migration.preview(old, linkId: link.id);
    final encoded = _codec.encode(preview.accept(old));
    final current = _codec.decode(encoded);
    final before = ServiceAssemblyPlan.resolve(old);
    final after = ServiceAssemblyPlan.resolve(current);
    expect(after.diagnostics.where((item) => item.blocking), isEmpty);
    expect(current.architecture.ports.map((port) => port.id).toSet(), hasLength(4));
    expect(current.architecture.protocols, hasLength(2));
    expect(after.calls.map((link) => link.typedStateOwner?.domainRef).toSet(), {preview.domainRef});
    expect(after.calls.map((link) => link.typedStateOwner?.operation), PortStateOperation.values);
    expect(after.calls.first.id, link.id);
    expect(after.calls.last.id, isNot(link.id));
    expect(after.calls.first.operationContract!.semantics, ServiceOperationSemantics.idempotentWrite);
    expect(after.calls.last.operationContract!.semantics, ServiceOperationSemantics.readOnly);
    expect(after.calls.every((link) => link.portLink!.requestBinding!.deadlineMillis == 300000), isTrue);
    expect(after.processFor('role.alpha'), before.processFor('role.alpha'));
    expect(after.processFor('role.beta'), before.processFor('role.beta'));
    expect(after.materialReferences.keys, before.materialReferences.keys);
    expect(current.architecture.dataDomains.single.toJson(), old.architecture.dataDomains.single.toJson());
    expect(() => preview.accept(_codec.decode(oldJson)), throwsFormatException);
    expect(_codec.encode(old), oldJson);
    expect(_codec.encode(_migration.preview(old, linkId: link.id).accept(old)), encoded);
  });

  test('只有提交的旧关系不推断原结果查询', () {
    final old = _legacy(['commit']);
    final link = old.architecture.links.single;
    expect(_migration.supports(ServiceCallLink.read(link)!), isFalse);
    expect(() => _migration.preview(old, linkId: link.id), throwsFormatException);
  });

  test('跨进程迁移保留 Kafka、原状态域和只读材料，整域一次确认', () {
    const kafka = ServiceCallTransport.kafka;
    final old = _link(_legacy(['commit', 'receipt'], transport: kafka),
        ['commit', 'receipt'], kafka);
    final before = ServiceAssemblyPlan.resolve(old);
    final originalIds = before.calls.map((link) => link.id).toList();
    final preview = _migration.preview(old, linkId: originalIds.last, transport: kafka);
    final candidate = preview.accept(old);
    final after = ServiceAssemblyPlan.resolve(candidate);
    expect(after.diagnostics.where((item) => item.blocking), isEmpty);
    expect(preview.changes.map((change) => change.original.id), originalIds);
    expect(after.calls, hasLength(4));
    for (final change in preview.changes) {
      expect(change.sourceProcess, 'process.alpha');
      expect(change.targetProcess, 'process.beta');
      expect(change.calls[PortStateOperation.commit]!.id, change.original.id);
      expect(change.calls.values.map((call) => call.brokerRef).toSet(), {before.calls.first.brokerRef});
      expect(change.calls.values.map((call) => call.transport).toSet(), {kafka});
    }
    expect(after.materialReferences.keys.toSet(), before.materialReferences.keys.toSet());
    expect(candidate.architecture.dataDomains.single.toJson(), old.architecture.dataDomains.single.toJson());
    expect(candidate.architecture.components.map((entry) => entry.toJson()), old.architecture.components.map((entry) => entry.toJson()));
    expect(() => _migration.preview(old, linkId: originalIds.last,
        transport: ServiceCallTransport.inProcess), throwsFormatException);
  });

  test('同域含本次未支持的旧关系时报告该关系并保留整个原域', () {
    const kafka = ServiceCallTransport.kafka;
    final old = _link(_legacy(['commit', 'receipt'], transport: kafka), ['commit'], kafka);
    final first = old.architecture.links.first;
    final blocker = old.architecture.links.last;
    final encoded = _codec.encode(old);
    expect(() => _migration.preview(old, linkId: first.id),
        throwsA(isA<FormatException>().having((error) => error.message, 'message', contains(blocker.id))));
    expect(_codec.encode(old), encoded);
  });
}
