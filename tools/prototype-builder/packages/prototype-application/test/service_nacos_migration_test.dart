import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

import 'service_process_assembly_test.dart' show twoProcesses;

void main() {
  test('迁移两端发现模块保留登记端点、材料别名和 Kafka 选路', () {
    const edit = ServiceDesignEditing();
    const migration = ServiceFrameworkMigration();
    var baseline = BlueprintDocument.fromJson({
      ...twoProcesses().toJson(),
      'schemaVersion': ModuleInstanceSpec.schemaVersion,
    });
    for (final role in ['role.alpha', 'role.beta']) {
      baseline =
          edit.configureNacosDiscovery(baseline, roleId: role, enabled: true);
    }
    baseline = edit.setMaterialAlias(baseline,
        roleId: 'role.beta',
        field: ServiceMaterialReference.discoveryField,
        alias: 'directory-provider');
    baseline = const ServiceCallEditing().add(baseline,
        source: 'role.alpha',
        target: 'role.beta',
        operations: ['lookup'],
        transport: ServiceCallTransport.kafka,
        discoverTarget: true,
        semantics: ServiceOperationSemantics.readOnly);
    final original = ServiceAssemblyPlan.resolve(baseline);
    expect(original.diagnostics.where((issue) => issue.blocking), isEmpty);
    final first =
        migration.preview(baseline, 'role.beta', LegacyServiceModule.nacos);
    expect(first.process, 'process.beta');
    expect(first.discovery!.materialKey, 'material.directory-provider');
    expect(first.discovery!.endpoints, ['endpoint.role.beta.tcp']);
    expect(
        first.discovery!.kafkaCalls, [baseline.architecture.links.single.id]);
    final mixed = first.accept(baseline);
    final second =
        migration.preview(mixed, 'role.alpha', LegacyServiceModule.nacos);
    final revised = second.accept(mixed);
    final plan = ServiceAssemblyPlan.resolve(revised);
    expect(plan.diagnostics.where((issue) => issue.blocking), isEmpty);
    expect(plan.discoveryServices, original.discoveryServices);
    expect(plan.discoveredCallTargets, {'role.beta'});
    expect(plan.bindings.map((binding) => binding.toJson()),
        original.bindings.map((binding) => binding.toJson()));
    expect(plan.materialKey('role.beta.discovery.credentialsFile'),
        'material.directory-provider');
    expect(
        revised.architecture.roles.any((role) =>
            role.attributes.containsKey(ServiceDesign.discoveryAttribute)),
        isFalse);
    expect(
        () =>
            migration.preview(revised, 'role.beta', LegacyServiceModule.nacos),
        throwsFormatException);
  });
}
