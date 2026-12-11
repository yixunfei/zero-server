import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

import 'service_call_assembly_test.dart' show together;
import 'service_process_assembly_test.dart' show twoProcesses;

ConfigValue _trace(Object value,
        {String? service, bool allowOverride = false}) =>
    ConfigValue(
      path: serviceTraceEnabledPath,
      type: 'bool',
      value: value,
      source: 'acceptance',
      scope: service == null ? ScopeKind.project : ScopeKind.role,
      scopeRef: service,
      allowOverride: allowOverride,
    );

BlueprintDocument _settings(
        BlueprintDocument blueprint, List<ConfigValue> values) =>
    BlueprintDocument.fromJson({
      ...blueprint.toJson(),
      'configuration': values.map((value) => value.toJson()).toList(),
    });

void main() {
  const editing = ServiceCallEditing();
  final kafka = editing.add(twoProcesses(),
      source: 'role.alpha',
      target: 'role.beta',
      operations: ['lookup'],
      transport: ServiceCallTransport.kafka,
      semantics: ServiceOperationSemantics.readOnly);

  test('追踪按有效布尔值贡献模块、来源与契约', () {
    final unselected = ServiceAssemblyPlan.resolve(kafka);
    expect(unselected.tracedServices, isEmpty);
    expect(unselected.requiredModules, isNot(contains('zero-log')));
    final configured = ServiceAssemblyPlan.resolve(_settings(kafka, [
      _trace(true, allowOverride: true),
      _trace(false, service: 'role.beta'),
    ]));
    expect(configured.valid, isTrue);
    expect(configured.tracedServices, ['role.alpha']);
    expect(configured.requiredModules, contains('zero-log'));
    final binding =
        configured.bindings.singleWhere((b) => b.moduleId == 'zero-log');
    expect(binding.contractRef, 'contract.serviceTrace.role.alpha');
    expect(
        configured.contracts.any((c) => c.id == binding.contractRef), isTrue);
    final value = configured
        .configurations['role.beta']!.values[serviceTraceEnabledPath]!;
    expect(value.value, false);
    expect(value.sourceChain.last, 'role:role.beta:acceptance');
  });

  test('错误类型和无通信读取方的追踪配置阻断', () {
    for (final invalid in [1, 'true']) {
      expect(
          ServiceAssemblyPlan.resolve(_settings(kafka, [_trace(invalid)]))
              .valid,
          isFalse);
    }
    final diagnostic = ServiceAssemblyPlan.resolve(
            _settings(together(), [_trace(true)]))
        .diagnostics
        .singleWhere((d) => d.path == 'configuration.$serviceTraceEnabledPath');
    expect(diagnostic.blocking, isTrue);
  });

  test('同进程关系可选追踪与本机出口，配置保持职责隔离', () {
    final local = editing.add(together(),
        source: 'role.alpha', target: 'role.beta', operations: ['lookup']);
    final disabled = ServiceAssemblyPlan.resolve(local);
    expect(disabled.valid, isTrue);
    expect(disabled.tracedServices, isEmpty);
    expect(disabled.configurations['role.alpha']!.values,
        isNot(contains(serviceTraceEnabledPath)));
    final alpha = ServiceDesign.read(local.architecture.roles
        .singleWhere((role) => role.id == 'role.alpha'))!;
    final editor = const ServiceConfigurationResolver()
        .resolve(local, alpha, offerCallTracing: true);
    expect(editor.values[serviceTraceEnabledPath]?.value, false);

    final selected = const ServiceDesignEditing().configureOtlpTrace(
        _settings(local, [_trace(true, service: 'role.alpha')]),
        roleId: 'role.alpha', enabled: true);
    final plan = ServiceAssemblyPlan.resolve(selected);
    expect(plan.diagnostics.where((d) => d.blocking), isEmpty);
    expect(plan.tracedServices, ['role.alpha']);
    expect(plan.otlpServices, ['role.alpha']);
    expect(plan.requiredModules, containsAll(['zero-log', 'zero-log-otlp-http']));
    expect(plan.requiredModules, isNot(contains('zero-rpc-kafka')));
    expect(plan.configurations['role.beta']!.values,
        isNot(contains(serviceTraceEnabledPath)));
  });

  test('本机 OTLP 仅为明确选中且开启追踪的 Kafka 服务装配', () {
    const services = ServiceDesignEditing();
    final traced = _settings(kafka, [_trace(true)]);
    final selected = services.configureOtlpTrace(traced,
        roleId: 'role.alpha', enabled: true);
    final plan = ServiceAssemblyPlan.resolve(selected);
    expect(plan.diagnostics.where((d) => d.blocking), isEmpty);
    expect(plan.otlpServices, ['role.alpha']);
    expect(plan.requiredModules, contains('zero-log-otlp-http'));
    expect(
        plan.configurations['role.alpha']!.values[serviceOtlpEnabledPath]!
            .value,
        true);
    expect(plan.configurations['role.beta']!.values,
        isNot(contains(serviceOtlpEnabledPath)));
    final binding =
        plan.bindings.singleWhere((b) => b.moduleId == 'zero-log-otlp-http');
    expect(plan.contracts.map((c) => c.id), contains(binding.contractRef));

    final removed = services.configureOtlpTrace(selected,
        roleId: 'role.alpha', enabled: false);
    final unselected = ServiceAssemblyPlan.resolve(removed);
    expect(unselected.tracedServices, ['role.alpha', 'role.beta']);
    expect(unselected.otlpServices, isEmpty);
    expect(unselected.requiredModules, isNot(contains('zero-log-otlp-http')));
  });

  test('本机 OTLP 的缺失追踪、未装配角色配置、非法端口均阻断', () {
    const services = ServiceDesignEditing();
    final selected =
        services.configureOtlpTrace(kafka, roleId: 'role.alpha', enabled: true);
    final inactive = ServiceAssemblyPlan.resolve(selected);
    expect(inactive.diagnostics.map((d) => d.path),
        contains('architecture.roles.role.alpha.otlpTrace'));
    for (final (role, port) in [('role.alpha', 65536), ('role.beta', 14318)]) {
      final invalid = ServiceAssemblyPlan.resolve(_settings(selected, [
        _trace(true),
        ConfigValue(
            path: '${serviceOtlpParameterPrefix}port',
            type: 'int',
            value: port,
            source: 'acceptance',
            scope: ScopeKind.role,
            scopeRef: role),
      ]));
      expect(invalid.valid, isFalse);
      expect(invalid.diagnostics.map((d) => d.path),
          contains('configuration.${serviceOtlpParameterPrefix}port'));
    }
  });
}
