import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

ConfigValue parameter(String name, Object value,
    {bool role = false, bool allow = true}) {
  final p =
      discoveryRuntimeParameters.singleWhere((p) => p.path.endsWith('.$name'));
  return ConfigValue(
      path: p.path,
      type: p.type,
      value: value,
      unit: p.unit,
      source: 'user',
      scope: role ? ScopeKind.role : ScopeKind.project,
      scopeRef: role ? ownerStateOwner.id : null,
      allowOverride: allow);
}

BlueprintDocument design(List<ConfigValue> values, {bool nacos = true}) {
  final initial = const OwnerStateRequirementUseCase().apply(
      const BlueprintDocument(
          project: ProjectSpec(id: 'discovery', name: '发现配置')),
      nacos: nacos);
  return BlueprintDocument.fromJson({
    ...initial.toJson(),
    'configuration': values.map((v) => v.toJson()).toList()
  });
}

void main() {
  test('覆盖链、计划与准入一致，序列化后不丢来源', () {
    final blueprint = design([
      parameter('requestTimeoutMillis', 8000),
      parameter('requestTimeoutMillis', 1237, role: true),
      parameter('notificationCapacity', 7),
    ]);
    for (final current in [
      blueprint,
      BlueprintDocument.fromJson(blueprint.toJson())
    ]) {
      final resolved =
          DiscoveryRuntimeConfiguration.resolve(current, ownerStateOwner.id);
      expect(resolved.toProperties(),
          'runtime.discovery.requestTimeoutMillis=1237\nruntime.discovery.notificationCapacity=7\n');
      expect(
          resolved
              .values['runtime.discovery.requestTimeoutMillis']!.sourceChain,
          [
            'catalog.default',
            'project:discovery:user',
            'role:${ownerStateOwner.id}:user'
          ]);
      expect(OwnerStatePlan.resolve(current).blockers, isEmpty);
      final plan = const PrototypeComposer().compose(
          CompositionInput(blueprint: current, catalog: builtInCatalog()));
      expect(
          plan.contracts.single.resourceBudget['discoveryRequestTimeoutMillis'],
          1237);
      expect(
          plan.contracts.single.resourceBudget['discoveryNotificationCapacity'],
          7);
      expect(
          plan.contracts.single.resourceBudget['discoveryRequestRetries'], 0);
      expect(
          const GenerationReadinessUseCase()
              .check(blueprint: current, plan: plan)
              .blockers,
          isEmpty);
    }
  });
  test('错误保留定位，非法值不伪装默认，静态发现拒绝未消费参数', () {
    for (final values in <List<ConfigValue>>[
      [parameter('requestTimeoutMillis', 0)],
      [parameter('requestTimeoutMillis', 300001)],
      [parameter('notificationCapacity', 65537)],
      [parameter('notificationCapacity', '7')],
      [
        parameter('notificationCapacity', 7),
        parameter('notificationCapacity', 8)
      ],
      [
        parameter('notificationCapacity', 7, allow: false),
        parameter('notificationCapacity', 8, role: true)
      ],
      [
        const ConfigValue(
            path: 'runtime.discovery.unknown',
            type: 'int',
            value: 1,
            source: 'user',
            scope: ScopeKind.project)
      ],
    ]) {
      final blueprint = design(values);
      final resolved =
          DiscoveryRuntimeConfiguration.resolve(blueprint, ownerStateOwner.id);
      expect(resolved.valid, isFalse);
      expect(resolved.toProperties, throwsStateError);
      final plan = const PrototypeComposer().compose(
          CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
      expect(
          plan.contracts.single.resourceBudget
              .containsKey('discoveryRequestTimeoutMillis'),
          isFalse);
      final readiness = const GenerationReadinessUseCase()
          .check(blueprint: blueprint, plan: plan);
      expect(readiness.ready, isFalse);
      expect(
          readiness.blockers.any((b) =>
              b.diagnostic?.code == 'DISCOVERY-CONFIG-01' &&
              b.diagnostic!.path
                  .startsWith('configuration.runtime.discovery.')),
          isTrue);
    }
    final static = design([parameter('notificationCapacity', 7)], nacos: false);
    expect(OwnerStatePlan.resolve(static).configurationDiagnostics.single.code,
        'DISCOVERY-CONFIG-03');
    expect(discoveryRuntimeServiceIds(static), isEmpty);
    expect(DiscoveryRuntimeConfiguration.resolve(design([]), 'missing').valid,
        isFalse);
  });
  test('配置解析不以样本ID限制作用服务', () {
    final blueprint = BlueprintDocument(
        project: const ProjectSpec(id: 'custom', name: '自定义'),
        architecture: const ArchitectureBlueprint(roles: [
          BlueprintObject(
              id: 'custom-service',
              kind: 'role',
              name: '目录消费者',
              scope: ScopeKind.role)
        ]),
        configuration: [parameter('requestTimeoutMillis', 700)]);
    final configured =
        DiscoveryRuntimeConfiguration.resolve(blueprint, 'custom-service');
    expect(configured.valid, isTrue);
    expect(configured.values['runtime.discovery.requestTimeoutMillis']!.value,
        700);
  });
}
