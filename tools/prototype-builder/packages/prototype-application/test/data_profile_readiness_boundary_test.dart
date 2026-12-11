import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 使用已交付 CRUD 契约构建数据域，变化项只来自待验证边界。
BlueprintDocument _blueprint(String store) => BlueprintDocument(
      project: const ProjectSpec(id: 'data-boundary', name: 'Data boundary'),
      architecture: ArchitectureBlueprint(
        regions: const [
          BlueprintObject(
              id: 'region.local',
              kind: 'region',
              name: 'Local',
              scope: ScopeKind.realm)
        ],
        components: const [
          BlueprintObject(
              id: 'component.data',
              kind: 'component',
              name: 'Store',
              scope: ScopeKind.component,
              attributes: {'runtime': 'external', 'health': 'tcp'})
        ],
        dataDomains: [
          BlueprintObject(
              id: 'data.players',
              kind: 'dataDomain',
              name: 'Players',
              scope: ScopeKind.dataDomain,
              attributes: {
                'store': store,
                'provider': '$store.primary',
                'generationMode': 'runtime',
                'implementationRef': 'zero-data-$store',
                'componentRef': 'component.data',
                'regionScope': 'global',
                'regions': ['region.local'],
                'writeRegion': 'region.local',
              })
        ],
      ),
    );

/// 从真实序列化蓝图追加设计，保留原始作用域与 provider。
BlueprintDocument _change(
    BlueprintDocument source, void Function(Map<String, dynamic>) edit) {
  final json = source.toJson();
  edit(json);
  return BlueprintDocument.fromJson(json);
}

/// 经共享组合器检查，不绕过结构诊断。
GenerationReadiness _readiness(BlueprintDocument blueprint) {
  final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
  expect(plan.blocking, isFalse, reason: '样本必须是结构合法但运行实现未覆盖的设计');
  return const GenerationReadinessUseCase()
      .check(blueprint: blueprint, plan: plan);
}

/// 添加同 provider 数据域，用于区分共享资源与未确认资源。
void _addDomain(Map<String, dynamic> json, Map<String, dynamic> attributes) {
  final architecture = json['architecture'] as Map<String, dynamic>;
  final domains = architecture['dataDomains'] as List;
  final original = Map<String, dynamic>.from(domains.first as Map);
  domains.add({
    ...original,
    'id': 'data.inventory',
    'attributes': {
      ...Map<String, dynamic>.from(original['attributes'] as Map),
      ...attributes,
    }
  });
}

void main() {
  _unconsumedDesignTests();
  for (final store in ['json', 'postgresql', 'mongo', 'redis']) {
    test('$store keeps supported standalone shared-provider domains ready', () {
      final b = _change(_blueprint(store), (json) => _addDomain(json, {}));
      expect(_readiness(b).ready, isTrue);
    });
    test('$store cannot silently omit an ordinary business requirement', () {
      final b = _change(_blueprint(store), (json) {
        json['requirements'] = const RequirementGraph(nodes: [
          RequirementNode(
              id: 'business.inventory',
              description: '背包物品扣减',
              ownerRef: 'component.data',
              decision: DecisionState.confirmed),
        ]).toJson();
      });
      final result = _readiness(b);
      expect(result.ready, isFalse);
      expect(result.blockers.map((issue) => issue.requirementId),
          contains('business.inventory'));
    });
    test('$store cannot materialize a plan-only domain as runtime CRUD', () {
      final b = _change(_blueprint(store),
          (json) => _addDomain(json, {'generationMode': 'plan'}));
      final plan = const PrototypeComposer()
          .compose(CompositionInput(blueprint: b, catalog: builtInCatalog()));
      expect(
          const GenerationReadinessUseCase()
              .check(blueprint: b, plan: plan)
              .ready,
          isFalse);
    });
    test('$store cannot ignore a configured runtime policy', () {
      final b = _change(_blueprint(store), (json) {
        json['configuration'] = [
          const ConfigValue(
                  path: 'data.cache.maxEntries',
                  type: 'integer',
                  value: 25,
                  source: 'user',
                  scope: ScopeKind.project)
              .toJson()
        ];
      });
      expect(_readiness(b).ready, isFalse);
    });
  }
  for (final store in ['postgresql', 'mongo', 'redis']) {
    test('$store cannot merge different declared database components', () {
      final b = _change(_blueprint(store), (json) {
        _addDomain(json, {'componentRef': 'component.second'});
        final components = json['architecture']['components'] as List;
        components.add({
          ...Map<String, dynamic>.from(components.first as Map),
          'id': 'component.second'
        });
      });
      final plan = const PrototypeComposer()
          .compose(CompositionInput(blueprint: b, catalog: builtInCatalog()));
      expect(
          const GenerationReadinessUseCase()
              .check(blueprint: b, plan: plan)
              .ready,
          isFalse);
    });
  }
}

/// 非数据域结构不由 CRUD 示例代为实现；只规划的域仍保持为设计。
void _unconsumedDesignTests() {
  test('catalog selections cannot be silently ignored by CRUD generation', () {
    final b = _change(_blueprint('json'), (json) {
      json['selections'] = [
        const Selection(
            id: 'build.tool',
            optionId: 'BUILD.SYSTEM',
          relation: SelectionRelation.single,
            scope: ScopeKind.project,
            scopeRef: 'data-boundary',
            values: ['Gradle']).toJson()
      ];
    });
    final result = _readiness(b);
    expect(result.ready, isFalse);
    expect(result.blockers.map((issue) => issue.message).join(),
        contains('BUILD.SYSTEM'));
  });
  test('explicit unimplemented roles block a standalone data profile', () {
    final b = _change(_blueprint('json'), (json) {
      json['architecture']['roles'] = [
        const BlueprintObject(
                id: 'role.extra',
                kind: 'role',
                name: 'Extra',
                scope: ScopeKind.role)
            .toJson()
      ];
    });
    final result = _readiness(b);
    expect(result.ready, isFalse);
    expect(result.blockers.map((issue) => issue.message).join(),
        contains('role.extra'));
  });
  test('unbound planned domains cannot disappear from runtime generation', () {
    final b = _change(_blueprint('json'), (json) {
      _addDomain(json, {'generationMode': 'plan', 'implementationRef': null});
    });
    final result = const DataDomainGenerationResolver().resolve(b);
    expect(result.gaps.join(), contains('data.inventory'));
    expect(result.blockers.join(), contains('data.inventory'));
  });
  test('all-plan data remains nonblocking design without a runnable provider',
      () {
    final b = _change(_blueprint('json'), (json) {
      json['architecture']['dataDomains'][0]['attributes']['generationMode'] =
          'plan';
    });
    final result = const DataDomainGenerationResolver().resolve(b);
    expect(result.blockers, isEmpty);
    expect(result.hasRuntimeData, isFalse);
    expect(result.supportsJsonCrud, isFalse);
  });
}
