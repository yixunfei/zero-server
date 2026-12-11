import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

const _move = ModuleOwnerMove();
const _modules = ModuleEditing();
const _ports = ArchitecturePortEditing();
const _id = 'module.sample';
const _source = 'role.service1';
const _target = 'role.service2';
const _capacity = 'runtime.cache.local.maxEntries';

BlueprintDocument _architecture(
    {bool planning = false, bool keepSourceCache = true}) {
  const services = ServiceDesignEditing();
  var document = BlueprintDocument(
    schemaVersion: ModuleInstanceSpec.schemaVersion,
    project: const ProjectSpec(id: 'move-module', name: '归属移动'),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson()
    },
  );
  for (final name in ['源职责', '目标职责']) {
    document = services.add(document, ServiceRuntimeLocation.local, name: name);
  }
  if (!planning) {
    for (final role in [if (keepSourceCache) _source, _target]) {
      document = _modules.apply(
        document,
        AddCacheModule('anchor.$role', ownerRef: role, name: '保留缓存'),
        base: document,
      );
    }
  }
  document = BlueprintDocument.fromJson({
    ...document.toJson(),
    'configuration': [
      if (!planning)
        for (final (role, value) in [(_source, 2), (_target, 4)])
          ConfigValue(
            path: _capacity,
            type: 'int',
            value: value,
            unit: '条',
            source: 'role-policy',
            scope: ScopeKind.role,
            scopeRef: role,
          ).toJson(),
    ],
  });
  return _modules.apply(
    document,
    planning
        ? const AddPlanningModule(_id, ownerRef: _source, name: '规划')
        : const AddCacheModule(_id, ownerRef: _source, name: '缓存'),
    base: document,
  );
}

BlueprintDocument _connect(BlueprintDocument document, {required bool cache}) {
  for (final (port, owner, direction) in [
    ('port.out', cache ? _source : _id, PortDirection.consume),
    ('port.in', cache ? _id : _target, PortDirection.provide),
  ]) {
    document = _ports.apply(
      document,
      AddArchitecturePort(
        ArchitecturePort(
            id: port, ownerRef: owner, name: port, direction: direction),
      ),
      base: document,
    );
  }
  document = _ports.apply(
    document,
    SaveArchitecturePortLink('link.sample',
        name: '内部关系',
        sourcePortRef: 'port.out',
        targetPortRef: 'port.in',
        interaction: cache
            ? PortInteraction.resourceAccess
            : PortInteraction.requestResponse),
    base: document,
  );
  return cache
      ? _ports.apply(
          document,
          const ConfigurePortResource(
              'link.sample', PortResourceBinding.localCache),
          base: document,
        )
      : document;
}

void main() {
  test('规划模块换职责保留端口、内部关系及稳定标识', () {
    final source = _connect(_architecture(planning: true), cache: false);
    final preview = _move.preview(source, _id, _target);
    expect(preview.diagnostics, isEmpty);
    expect(preview.affectedLinks, ['link.sample']);
    final moved = preview.accept(source);
    expect(moved.architecture.moduleInstances.single.ownerRef, _target);
    expect(moved.architecture.moduleInstances.single.portRefs, ['port.out']);
    expect(moved.architecture.links.single.toJson(),
        source.architecture.links.single.toJson());
    expect(moved.architecture.ports.map((port) => port.toJson()),
        source.architecture.ports.map((port) => port.toJson()));
  });

  test('已装配的本地借用保持时拒绝跨职责移动', () {
    final source = _connect(_architecture(), cache: true);
    final preview = _move.preview(source, _id, _target);
    expect(preview.canApply, isFalse);
    expect(preview.affectedLinks, ['link.sample']);
    expect(preview.diagnostics.single.code, 'ARCH-CACHE-ACCESS-01');
    expect(_module(source).ownerRef, _source);
    expect(() => preview.accept(source), throwsFormatException);
  });

  test('独立缓存移动后根据目标职责解析有效配置，旧确认失效', () {
    final source = _architecture();
    final preview = _move.preview(source, _id, _target);
    expect(preview.diagnostics, isEmpty);
    expect(preview.before[_capacity]!.value, 2);
    expect(preview.after[_capacity]!.value, 4);
    expect(preview.before[_capacity]!.source, 'role:$_source:role-policy');
    expect(preview.after[_capacity]!.source, 'role:$_target:role-policy');
    final moved = preview.accept(source);
    final plan = ServiceAssemblyPlan.resolve(moved);
    expect(plan.diagnostics.where((item) => item.blocking), isEmpty);
    final assembled =
        plan.localCacheModules.singleWhere((item) => item.spec.id == _id);
    expect(assembled.spec.id, _id);
    expect(assembled.spec.ownerRef, _target);
    expect(assembled.configuration[_capacity]!.value, 4);
    expect(_module(source).ownerRef, _source);
    expect(() => preview.accept(moved), throwsFormatException);
  });

  test('移动须让源职责的显式缓存覆盖继续有消费方', () {
    final source = _architecture(keepSourceCache: false);
    expect(ServiceAssemblyPlan.resolve(source).valid, isTrue);
    final preview = _move.preview(source, _id, _target);
    expect(preview.canApply, isFalse);
    expect(preview.after[_capacity]!.value, 4);
    expect(preview.diagnostics.single.code, 'ARCH-MODULE-OWNER-02');
    expect(preview.diagnostics.single.path, 'configuration.$_capacity');
    expect(_module(source).ownerRef, _source);
  });

  test('不明确的拓扑引用及重复对象标识阻断归属修改', () {
    final original = _architecture(planning: true);
    final json = original.toJson();
    final graph = json['architecture'] as Map<String, Object?>;
    graph['integrations'] = [
      const BlueprintObject(
        id: 'integration.test',
        kind: 'integration',
        name: '自定义集成',
        scope: ScopeKind.project,
        attributes: {
          'modules': [_id]
        },
      ).toJson(),
    ];
    final source = BlueprintDocument.fromJson(json);
    final preview = _move.preview(source, _id, _target);
    expect(preview.canApply, isFalse);
    expect(
        preview.diagnostics.single.explanation, contains('integration.test'));
    graph['integrations'] = [
      {...(graph['integrations'] as List).single as Map, 'id': _id},
    ];
    final duplicate = BlueprintDocument.fromJson(json);
    expect(() => _move.preview(duplicate, _id, _target), throwsFormatException);
  });
}

ModuleInstanceSpec _module(BlueprintDocument document) =>
    document.architecture.moduleInstances.singleWhere((item) => item.id == _id);
