import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

BlueprintDocument design(List<ConfigValue> values, {bool http = true}) =>
    BlueprintDocument(
      project: const ProjectSpec(id: 'http', name: '文档服务'),
      configuration: values,
      architecture: ArchitectureBlueprint(regions: const [
        BlueprintObject(
            id: 'region.local',
            kind: 'region',
            name: 'Local',
            scope: ScopeKind.realm)
      ], components: const [
        BlueprintObject(
            id: 'component.data',
            kind: 'component',
            name: 'Store',
            scope: ScopeKind.component)
      ], dataDomains: [
        BlueprintObject(
          id: 'data.documents',
          kind: 'dataDomain',
          name: 'Documents',
          scope: ScopeKind.dataDomain,
          attributes: {
            'store': 'json',
            'implementationRef': 'zero-data-json',
            'generationMode': 'runtime',
            'componentRef': 'component.data',
            'regionScope': 'global',
            'regions': ['region.local'],
            'writeRegion': 'region.local',
            if (http) ...{
              'httpApiRef': 'zero-data-json-http',
              'httpAuthentication': 'service-bearer'
            }
          },
        )
      ]),
    );

void main() {
  test(
      'single HTTP owner uses project defaults and effective plan without fictitious role',
      () {
    final blueprint = design(const []);
    final configured = DocumentHttpRuntimeConfiguration.resolve(blueprint);
    expect(configured.valid, isTrue);
    expect(configured.values, hasLength(6));
    expect(configured.toProperties(),
        contains('runtime.documentHttp.maxConnections=256\n'));
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
    expect(plan.resolvedConfiguration, hasLength(6));
    expect(
        plan.resolvedConfiguration.every((v) =>
            v.source == 'catalog.default' && v.scope == ScopeKind.project),
        isTrue);
    final ready = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    expect(ready.blockers.map((b) => b.message), isEmpty);
    expect(ready.ready, isTrue);
    expect(blueprint.architecture.roles, isEmpty);
    final offline = design(const [], http: false);
    final offlinePlan = const PrototypeComposer().compose(
        CompositionInput(blueprint: offline, catalog: builtInCatalog()));
    expect(offlinePlan.resolvedConfiguration, isEmpty);
  });

  test(
      'project overrides enter plan and resource; invalid scope keys and conflict block shared readiness',
      () {
    final values = [
      for (final p in documentHttpRuntimeParameters)
        ConfigValue(
            path: p.path,
            type: p.type,
            value: p.path.endsWith('maxConnections') ? 2 : p.defaultValue,
            unit: p.unit,
            source: 'test',
            scope: ScopeKind.project,
            scopeRef: 'http')
    ];
    final blueprint = design(values);
    final configured = DocumentHttpRuntimeConfiguration.resolve(blueprint);
    expect(configured.toProperties(),
        contains('runtime.documentHttp.maxConnections=2\n'));
    expect(
        configured.values['runtime.documentHttp.maxConnections']!.sourceChain,
        ['catalog.default', 'project:http:test']);
    final badValues = <List<ConfigValue>>[
      [values.first, values.first],
      [
        const ConfigValue(
            path: 'runtime.documentHttp.unknown',
            scope: ScopeKind.project,
            type: 'int',
            value: 1,
            source: 'test')
      ],
      [
        ConfigValue.fromJson({
          ...values.first.toJson(),
          'scope': 'dataDomain',
          'scopeRef': 'data.documents'
        })
      ],
      [
        ConfigValue.fromJson({...values.first.toJson(), 'value': 0})
      ],
      [
        ConfigValue.fromJson({...values.first.toJson(), 'unit': '毫秒'})
      ],
      [
        ConfigValue.fromJson({...values.first.toJson(), 'scopeRef': 'missing'})
      ],
      [
        const ConfigValue(
            path: 'runtime.documentHttp.transportTimeoutMillis',
            type: 'int',
            value: 2999,
            unit: '毫秒',
            source: 'test',
            scope: ScopeKind.project)
      ],
    ];
    for (final input in badValues) {
      final document = design(input);
      final resolved = DocumentHttpRuntimeConfiguration.resolve(document);
      expect(resolved.valid, isFalse, reason: '$input');
      expect(() => resolved.toProperties(), throwsStateError);
      final plan = const PrototypeComposer().compose(
          CompositionInput(blueprint: document, catalog: builtInCatalog()));
      expect(
          const GenerationReadinessUseCase()
              .check(blueprint: document, plan: plan)
              .ready,
          isFalse);
      expect(plan.diagnostics.any((d) => d.code.startsWith('HTTP-CONFIG-')),
          isTrue);
    }
    final unselected = design(values, http: false);
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: unselected, catalog: builtInCatalog()));
    expect(
        const GenerationReadinessUseCase()
            .check(blueprint: unselected, plan: plan)
            .ready,
        isFalse);
  });
}
