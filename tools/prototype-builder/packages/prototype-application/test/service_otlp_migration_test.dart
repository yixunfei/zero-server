import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

import 'service_call_assembly_test.dart' show together;

BlueprintDocument _legacy({bool enabled = true}) {
  final calls = const ServiceCallEditing().add(together(),
      source: 'role.alpha', target: 'role.beta', operations: ['lookup']);
  final selected = const ServiceDesignEditing()
      .configureOtlpTrace(calls, roleId: 'role.alpha', enabled: enabled);
  return BlueprintDocument.fromJson({
    ...selected.toJson(),
    'schemaVersion': ModuleInstanceSpec.schemaVersion,
    'configuration': [
      const ConfigValue(
              path: serviceTraceEnabledPath,
              type: 'bool',
              value: true,
              source: 'test',
              scope: ScopeKind.project)
          .toJson(),
      const ConfigValue(
              path: '${serviceOtlpParameterPrefix}port',
              type: 'int',
              value: 14318,
              unit: '端口',
              source: 'test',
              scope: ScopeKind.role,
              scopeRef: 'role.alpha')
          .toJson(),
    ],
  });
}

void main() {
  const migration = ServiceFrameworkMigration();

  test('迁移保留职责、进程、来源和有效参数，接受需要同一个编辑基线', () {
    final before = _legacy();
    final preview =
        migration.preview(before, 'role.alpha', LegacyServiceModule.otlp);
    expect(preview.process, 'process.beta');
    expect(preview.module.id, 'role.alpha.otlp-trace');
    final port = preview.parameters.singleWhere(
        (value) => value.parameter.path == '${serviceOtlpParameterPrefix}port');
    expect(port.value, 14318);
    expect(port.sourceChain.last, 'role:role.alpha:test');
    expect(port.allowsOverride, isFalse);
    final after = preview.accept(before);
    expect(after.configuration.map((v) => v.toJson()),
        before.configuration.map((v) => v.toJson()));
    expect(after.architecture.roles.first.attributes,
        isNot(contains(ServiceDesign.otlpTraceAttribute)));
    final plan = ServiceAssemblyPlan.resolve(after);
    expect(plan.diagnostics.where((issue) => issue.blocking), isEmpty);
    expect(plan.otlpServices, ['role.alpha']);
    expect(
        plan.bindings.map((binding) => binding.toJson()),
        ServiceAssemblyPlan.resolve(before)
            .bindings
            .map((binding) => binding.toJson()));
    expect(
        () => migration.preview(after, 'role.alpha', LegacyServiceModule.otlp),
        throwsFormatException);
    expect(() => preview.accept(_legacy()), throwsFormatException);
  });

  test('禁用开关和 ID 冲突拒绝迁移，混用开关与模块阻断装配', () {
    expect(
        () => migration.preview(
            _legacy(enabled: false), 'role.alpha', LegacyServiceModule.otlp),
        throwsFormatException);
    final before = _legacy();
    final module = migration
        .preview(before, 'role.alpha', LegacyServiceModule.otlp)
        .module;
    final json = before.toJson();
    final graph = json['architecture'] as Map<String, dynamic>;
    graph['moduleInstances'] = [module.toJson()];
    final conflict = BlueprintDocument.fromJson(json);
    expect(
        () =>
            migration.preview(conflict, 'role.alpha', LegacyServiceModule.otlp),
        throwsFormatException);
    expect(
        ServiceAssemblyPlan.resolve(conflict).diagnostics,
        anyElement(predicate<Diagnostic>((issue) =>
            issue.blocking &&
            issue.path == 'architecture.moduleInstances.${module.id}')));
  });
}
