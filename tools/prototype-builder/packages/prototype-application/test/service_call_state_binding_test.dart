import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';
import 'service_process_assembly_test.dart' show twoProcesses;

void main() {
  const calls = ServiceCallEditing();
  BlueprintDocument bound() {
    final design = const ServiceStateEditing()
        .add(twoProcesses(), owner: 'role.beta', name: '共享库存');
    return calls.add(design,
        source: 'role.alpha',
        target: 'role.beta',
        operations: ['commit'],
        transport: ServiceCallTransport.kafka,
        semantics: ServiceOperationSemantics.idempotentWrite,
        stateDomainRef: design.architecture.dataDomains.single.id);
  }

  test('状态域绑定保留稳定引用；普通编辑不丢失，显式解除不删除数据域', () {
    final design = bound();
    final original = ServiceCallLink.read(design.architecture.links.single)!;
    expect(original.stateDomainRef, 'data.state1');
    expect(original.object.refs,
        ['role.alpha', 'role.beta', 'data.state1', original.brokerRef]);
    final restored =
        BlueprintDocument.fromJson(jsonDecode(jsonEncode(design.toJson())));
    expect(restored.toJson(), design.toJson());
    final updated = calls.update(restored, original.id,
        source: original.source,
        target: original.target,
        operations: ['commit', 'receipt']);
    expect(
        ServiceCallLink.read(updated.architecture.links.single)!.stateDomainRef,
        original.stateDomainRef);
    expect(updated.architecture.links.single.id, original.id);
    expect(updated.architecture.links.single.name, original.name);
    final cleared = calls.update(updated, original.id,
        source: original.source,
        target: original.target,
        operations: ['commit'],
        clearStateDomain: true);
    expect(
        ServiceCallLink.read(cleared.architecture.links.single)!.stateDomainRef,
        isNull);
    expect(cleared.architecture.links.single.refs,
        ['role.alpha', 'role.beta', original.brokerRef]);
    expect(cleared.architecture.dataDomains.single.toJson(),
        design.architecture.dataDomains.single.toJson());
    expect(
        () => calls.update(updated, original.id,
            source: original.source,
            target: original.target,
            operations: ['commit'],
            stateDomainRef: original.stateDomainRef,
            clearStateDomain: true),
        throwsA(isA<ProjectGenerationException>()));
  });

  test('有效状态调用准入；上游移除及错绑保留并准确定位', () {
    final design = bound();
    final link = ServiceCallLink.read(design.architecture.links.single)!;
    final plan = ServiceAssemblyPlan.resolve(design);
    expect(plan.valid, isTrue, reason: plan.diagnostics.toString());
    expect(plan.calls.single.stateDomainRef, link.stateDomainRef);
    expect(
        plan.diagnostics.any(
            (d) => d.path == 'architecture.links.${link.id}' && d.blocking),
        isFalse);
    final removed =
        const ServiceStateEditing().remove(design, link.stateDomainRef!);
    expect(removed.architecture.links.single.toJson(), link.object.toJson());
    expect(
        ServiceAssemblyPlan.resolve(removed)
            .diagnostics
            .any((d) => d.explanation.contains('状态域已失效或不唯一')),
        isTrue);
    final wrongOwner = calls.update(design, link.id,
        source: 'role.beta', target: 'role.alpha', operations: ['commit']);
    expect(
        ServiceAssemblyPlan.resolve(wrongOwner)
            .diagnostics
            .any((d) => d.explanation.contains('目标服务负责的持久状态域')),
        isTrue);
    expect(
        ServiceCallLink.read(wrongOwner.architecture.links.single)!
            .stateDomainRef,
        link.stateDomainRef);
  });

  test('状态协议操作与语义必须匹配；移动部署不隐式改变调用方式', () {
    final original = bound();
    final link = ServiceCallLink.read(original.architecture.links.single)!;
    for (final transport in [
      ServiceCallTransport.inProcess,
      ServiceCallTransport.kafka
    ]) {
      var design = original;
      if (transport == ServiceCallTransport.inProcess) {
        const editor = ServiceDesignEditing();
        design = editor.placeInProcess(design,
            roleId: 'role.alpha', processId: 'process.beta');
        design = editor.removeEmptyProcess(design, processId: 'process.alpha');
      }
      for (final semantics in ServiceOperationSemantics.values) {
        for (final operations in [
          <String>['commit'],
          ['receipt'],
          ['commit', 'receipt'],
          ['custom']
        ]) {
          final candidate = calls.update(design, link.id,
              source: link.source,
              target: link.target,
              operations: operations,
              semantics: semantics,
              transport: transport);
          final valid =
              semantics == ServiceOperationSemantics.idempotentWrite &&
                      !operations.contains('custom') ||
                  semantics == ServiceOperationSemantics.readOnly &&
                      operations.length == 1 &&
                      operations.single == 'receipt';
          expect(ServiceAssemblyPlan.resolve(candidate).valid, valid,
              reason: '$transport $semantics $operations');
          expect(
              ServiceCallLink.read(candidate.architecture.links.single)!
                  .stateDomainRef,
              link.stateDomainRef);
        }
      }
    }
  });

  test('非法/空/额外/不一致的引用拒绝，不转换为普通调用', () {
    final design = bound();
    for (final value in <Object?>[
      null,
      '',
      1,
      'role.alpha',
      'role.beta',
      'not a domain'
    ]) {
      final json =
          jsonDecode(jsonEncode(design.toJson())) as Map<String, dynamic>;
      final link = (json['architecture']['links'] as List).single as Map;
      link['attributes']['stateDomainRef'] = value;
      final changed = BlueprintDocument.fromJson(json);
      expect(() => ServiceCallLink.read(changed.architecture.links.single),
          throwsFormatException,
          reason: '$value');
      expect(ServiceAssemblyPlan.resolve(changed).valid, isFalse);
      expect(changed.toJson(), json);
    }
    for (final refs in [
      ['role.alpha', 'role.beta'],
      ['role.alpha', 'role.beta', 'data.state1', 'data.state1'],
      ['role.alpha', 'role.beta', 'data.other'],
    ]) {
      final link = design.architecture.links.single.copyWith(refs: refs);
      expect(() => ServiceCallLink.read(link), throwsFormatException);
    }
  });
}
