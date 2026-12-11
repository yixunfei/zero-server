import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

const _batch = LocalCacheBatchEdit();
const _ids = ['cache.anchor1', 'cache.anchor2'];
const _capacity = 'runtime.cache.local.maxEntries';
const _ttl = 'runtime.cache.local.ttlMillis';

BlueprintDocument _fixture() {
  const services = ServiceDesignEditing();
  const modules = ModuleEditing();
  var document = BlueprintDocument(
    schemaVersion: ModuleInstanceSpec.schemaVersion,
    project: const ProjectSpec(id: 'batch-config', name: '批量配置'),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson()
    },
  );
  for (var index = 0; index < 2; index++) {
    document = services.add(document, ServiceRuntimeLocation.local);
  }
  for (final (id, owner) in const [
    ('cache.anchor1', 'role.service1'),
    ('cache.anchor2', 'role.service2'),
    ('cache.other', 'role.service2'),
  ]) {
    document = modules.apply(
      document,
      AddCacheModule(id, ownerRef: owner, name: id),
      base: document,
    );
  }
  for (final (id, ttl) in [(_ids[0], 60000), (_ids[1], 120000)]) {
    document = modules.apply(document, ConfigureModule(id, {_ttl: ttl}),
        base: document);
  }
  return BlueprintDocument.fromJson({
    ...document.toJson(),
    'configuration': [
      for (final (role, value) in [('role.service1', 4), ('role.service2', 2)])
        ConfigValue(
          path: _capacity,
          type: 'int',
          value: value,
          unit: '条',
          source: 'role-policy',
          scope: ScopeKind.role,
          scopeRef: role,
          allowOverride: true,
        ).toJson(),
    ],
  });
}

ModuleInstanceSpec _module(BlueprintDocument source, String id) =>
    source.architecture.moduleInstances.singleWhere((item) => item.id == id);

void main() {
  test('同一批设置保留未修改字段和未选实例，可一次恢复继承', () {
    final source = _fixture();
    final preview = _batch.preview(source, _ids, {_capacity: 8});
    expect(preview.diagnostics, isEmpty);
    expect(preview.currentValuesDiffer(_capacity), isTrue);
    expect(preview.currentValuesDiffer(_ttl), isTrue);
    expect(preview.instances['cache.anchor1']!.before[_capacity]!.value, 4);
    expect(preview.instances['cache.anchor2']!.before[_capacity]!.value, 2);
    final configured = preview.accept(source);
    expect(_module(configured, 'cache.anchor1').configuration,
        {_ttl: 60000, _capacity: 8});
    expect(_module(configured, 'cache.anchor2').configuration,
        {_ttl: 120000, _capacity: 8});
    const held = 'cache.other';
    expect(_module(configured, held).toJson(), _module(source, held).toJson());
    expect(ServiceAssemblyPlan.resolve(configured).valid, isTrue);
    final undoOverrides = _batch.preview(configured, _ids, {_capacity: null});
    expect(undoOverrides.currentValuesDiffer(_capacity), isFalse);
    final restored = undoOverrides.accept(configured);
    expect(const BlueprintCodec().encode(restored),
        const BlueprintCodec().encode(source));
    expect(() => preview.accept(configured), throwsFormatException);
  });

  test('其中一个职责禁止覆盖时拒绝整批', () {
    final valid = _fixture();
    final source = BlueprintDocument.fromJson({
      ...valid.toJson(),
      'configuration': [
        for (final item in valid.configuration)
          {
            ...item.toJson(),
            if (item.scopeRef == 'role.service2') 'allowOverride': false
          },
      ],
    });
    final preview = _batch.preview(source, _ids, {_capacity: 8});
    expect(preview.canApply, isFalse);
    expect(preview.diagnostics.single.explanation, contains('禁止覆盖'));
    expect(preview.diagnostics.single.relatedIds, contains('cache.anchor2'));
    expect(_module(source, 'cache.anchor1').configuration, {_ttl: 60000});
    expect(_module(source, 'cache.anchor2').configuration, {_ttl: 120000});
    expect(() => preview.accept(source), throwsFormatException);
  });

  test('空白预览显示原值，重复实例、未知字段和无效范围明确拒绝', () {
    final source = _fixture();
    final inspection = _batch.preview(source, _ids, {});
    expect(inspection.canApply, isFalse);
    expect(inspection.diagnostics, isEmpty);
    expect(inspection.currentValuesDiffer(_capacity), isTrue);
    expect(inspection.instances.keys, _ids);
    expect(
        () => _batch.preview(source, [_ids.first, _ids.first], {_capacity: 8}),
        throwsFormatException);
    expect(() => _batch.preview(source, _ids, {'unsupported': null}),
        throwsFormatException);
    expect(() => _batch.preview(source, _ids, {_capacity: 0}),
        throwsFormatException);
  });
}
