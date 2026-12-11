import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';
import 'service_process_assembly_test.dart' show twoProcesses;
import 'service_runtime_configuration_test.dart' show override;

void main() {
  test('只读状态查询参数只归绑定调用方，解除后保留输入而不取得配置', () {
    var b = const ServiceStateEditing()
        .add(twoProcesses(), owner: 'role.beta', name: '记录');
    b = const ServiceCallEditing().add(b,
        source: 'role.alpha',
        target: 'role.beta',
        operations: ['receipt'],
        transport: ServiceCallTransport.kafka,
        semantics: ServiceOperationSemantics.readOnly,
        stateDomainRef: b.architecture.dataDomains.single.id);
    const path = 'runtime.stateQuery.maxConnections';
    b = BlueprintDocument.fromJson({
      ...b.toJson(),
      'configuration': [
        override(path, 7, allow: true).toJson(),
        override(path, 2, role: 'role.alpha').toJson(),
      ]
    });
    final plan = ServiceAssemblyPlan.resolve(b);
    final source = plan.configurations['role.alpha']!;
    final target = plan.configurations['role.beta']!;
    expect(source.diagnostics, isEmpty);
    expect(source[path], 2);
    expect(source['runtime.stateQuery.databaseTimeoutMillis'], 2000);
    expect(target.values.keys.any((p) => p.startsWith('runtime.stateQuery.')),
        isFalse);
    expect(
        source.values.keys.any((p) => p.startsWith('runtime.state.')), isFalse);
    expect(plan.valid, isTrue, reason: plan.diagnostics.toString());
    final removed = const ServiceCallEditing().update(b, plan.calls.single.id,
        source: 'role.alpha',
        target: 'role.beta',
        operations: ['receipt'],
        clearStateDomain: true);
    expect(removed.configuration.map((v) => v.toJson()),
        b.configuration.map((v) => v.toJson()));
    final after =
        ServiceAssemblyPlan.resolve(removed).configurations['role.alpha']!;
    expect(after.values.keys.any((p) => p.startsWith('runtime.stateQuery.')),
        isFalse);
  });

  test('只读查询连接和阶段预算拒绝零值，不以零代表关闭或无限', () {
    var b = const ServiceStateEditing()
        .add(twoProcesses(), owner: 'role.beta', name: '记录');
    b = const ServiceCallEditing().add(b,
        source: 'role.alpha',
        target: 'role.beta',
        operations: ['receipt'],
        transport: ServiceCallTransport.kafka,
        semantics: ServiceOperationSemantics.readOnly,
        stateDomainRef: b.architecture.dataDomains.single.id);
    for (final path in [
      'runtime.stateQuery.maxConnections',
      'runtime.stateQuery.databaseTimeoutMillis'
    ]) {
      final invalid = BlueprintDocument.fromJson({
        ...b.toJson(),
        'configuration': [override(path, 0).toJson()]
      });
      final result =
          ServiceAssemblyPlan.resolve(invalid).configurations['role.alpha']!;
      expect(result.diagnostics.any((d) => d.blocking && d.path.contains(path)),
          isTrue);
    }
  });
}
