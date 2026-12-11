import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

const _codec = BlueprintCodec();
const _modules = ModuleEditing();
const _ports = ArchitecturePortEditing();
const _source = ArchitecturePort(
  id: 'port.request',
  name: '访问',
  ownerRef: 'role.service1',
  direction: PortDirection.consume,
);
const _target = ArchitecturePort(
  id: 'port.resource',
  name: '访问',
  ownerRef: 'cache-one',
  direction: PortDirection.provide,
);
const _request = SaveArchitecturePortLink(
  'link.read',
  name: '读取',
  sourcePortRef: 'port.request',
  targetPortRef: 'port.resource',
  interaction: PortInteraction.requestResponse,
);

BlueprintDocument _legacy() => const ServiceDesignEditing().add(
      BlueprintDocument(
          project: const ProjectSpec(id: 'port-test', name: 'Port Test'),
          extensions: {
            RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson()
          }),
      ServiceRuntimeLocation.local,
    );

BlueprintDocument _initial() {
  final upgraded = _modules.previewMigration(_legacy()).upgraded!;
  return _modules.apply(upgraded,
      const AddCacheModule('cache-one', ownerRef: 'role.service1', name: '缓存'),
      base: upgraded);
}

BlueprintDocument _edit(BlueprintDocument blueprint, PortEdit command) =>
    _ports.apply(blueprint, command, base: blueprint);

BlueprintDocument _declare(BlueprintDocument blueprint) => _edit(
    _edit(blueprint, AddArchitecturePort(_source)),
    AddArchitecturePort(_target));

void main() {
  test('空白目标一次添加职责、提供端口和规划关系', () {
    final base = _edit(_initial(), AddArchitecturePort(_source));
    final original = _codec.encode(base);
    final result = _ports.createTarget(
      base,
      base: base,
      sourcePortRef: _source.id,
      targetName: ' 查询目标 ',
      location: ServiceRuntimeLocation.local,
      interaction: PortInteraction.oneWay,
    );
    expect(_codec.encode(base), original);
    final reopened = _codec.decode(_codec.encode(result.blueprint));
    final role = reopened.architecture.roles.last;
    final target = reopened.architecture.ports.last;
    final link = ArchitecturePortLink.read(reopened.architecture.links.single)!;
    expect(role.id, result.roleId);
    expect(role.name, '查询目标');
    expect(target.ownerRef, role.id);
    expect(target.direction, PortDirection.provide);
    expect(link.object.id, result.linkId);
    expect(link.interaction, PortInteraction.oneWay);
    expect(link.object.refs, [_source.id, target.id]);
    expect(validateArchitecturePorts(reopened), isEmpty);
    expect(ServiceAssemblyPlan.resolve(reopened).calls, isEmpty);

    ({BlueprintDocument blueprint, String roleId, String linkId}) create(
            BlueprintDocument current, BlueprintDocument expected, String id) =>
        _ports.createTarget(
          current,
          base: expected,
          sourcePortRef: id,
          targetName: '查询目标',
          location: ServiceRuntimeLocation.local,
          interaction: PortInteraction.requestResponse,
        );
    expect(() => create(base, reopened, _source.id), throwsFormatException);
    expect(() => create(reopened, reopened, target.id), throwsFormatException);
    final legacy = _legacy();
    expect(() => create(legacy, legacy, _source.id), throwsFormatException);
  });

  test('空白目标跳过旧对象和失效关系占用的端口 ID', () {
    const reserved = 'port.role.service2.provide';
    const oldSource = ArchitecturePort(
      id: 'port.old-source',
      name: '旧发起方',
      ownerRef: 'role.service1',
      direction: PortDirection.consume,
    );
    final base = _edit(_edit(_initial(), AddArchitecturePort(_source)),
        AddArchitecturePort(oldSource));
    final oldLink = ArchitecturePortLink.create(
      id: 'link.legacy',
      name: '旧关系',
      sourcePortRef: oldSource.id,
      targetPortRef: reserved,
      interaction: PortInteraction.requestResponse,
    );
    final json = base.toJson();
    final graph = json['architecture'] as Map<String, dynamic>;
    graph['links'] = [oldLink.toJson()];
    graph['ports'] = [
      ...base.architecture.ports.map((port) => port.toJson()),
      const ArchitecturePort(
        id: '$reserved.2',
        name: '既有端口',
        ownerRef: 'role.service1',
        direction: PortDirection.provide,
      ).toJson(),
    ];
    final legacy = BlueprintDocument.fromJson(json);
    final result = _ports.createTarget(
      legacy,
      base: legacy,
      sourcePortRef: _source.id,
      targetName: '新目标',
      location: ServiceRuntimeLocation.local,
      interaction: PortInteraction.requestResponse,
    );
    expect(
        result.blueprint.architecture.links.first.toJson(), oldLink.toJson());
    expect(result.blueprint.architecture.ports.last.id, '$reserved.3');
    expect(validateArchitecturePorts(result.blueprint).single.relatedIds,
        [oldLink.id, oldSource.id, reserved]);
  });

  test('中介保存为单一端口关系并保护外部组件引用', () {
    const dependencies = ArchitectureDependencyEditing();
    final declared =
        _declare(dependencies.add(_initial(), ArchitectureDependency.kafka));
    final via = declared.architecture.components.single.id;
    final direct = _edit(declared, _request);
    SaveArchitecturePortLink configure(String? viaRef) =>
        SaveArchitecturePortLink(
          'link.read',
          name: '读取',
          sourcePortRef: _source.id,
          targetPortRef: _target.id,
          interaction: PortInteraction.requestResponse,
          viaRef: viaRef,
          replace: true,
        );
    expect(() => _edit(direct, configure('missing')), throwsFormatException);
    expect(() => _edit(direct, configure(_source.ownerRef)),
        throwsFormatException);
    expect(() => _edit(direct, configure(_target.id)), throwsFormatException);
    final mediated = _edit(direct, configure(via));
    final reopened = _codec.decode(_codec.encode(mediated));
    final link = ArchitecturePortLink.read(reopened.architecture.links.single)!;
    expect(link.viaRef, via);
    expect(link.interaction, PortInteraction.requestResponse);
    expect(link.object.refs, [_source.id, _target.id, via]);
    expect(validateArchitecturePorts(reopened), isEmpty);
    expect(ServiceAssemblyPlan.resolve(reopened).calls, isEmpty);
    expect(() => dependencies.remove(reopened, via),
        throwsA(isA<ProjectGenerationException>()));
    final restored = _edit(reopened, configure(null));
    expect(_codec.encode(restored), _codec.encode(direct));
    expect(dependencies.remove(restored, via).architecture.components, isEmpty);
  });

  test('模块归属和关系引用往返，阻断运行但不触发监听校验', () {
    final initial = _initial();
    final declared = _declare(initial);
    final linked = _edit(
        _edit(declared, _request),
        const SaveArchitecturePortLink(
          'link.purge',
          name: '清理',
          sourcePortRef: 'port.request',
          targetPortRef: 'port.resource',
          interaction: PortInteraction.oneWay,
        ));
    final text = _codec.encode(linked);
    final reopened = _codec.decode(text);
    expect(_codec.encode(reopened), text);
    expect(reopened.architecture.endpoints, isEmpty);
    expect(reopened.architecture.moduleInstances.single.portRefs,
        ['port.resource']);
    expect(validateArchitecturePorts(reopened), isEmpty);
    final composition = const PrototypeComposer().compose(
      CompositionInput(blueprint: reopened, catalog: builtInCatalog()),
    );
    expect(composition.assembly.links, isEmpty);
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: reopened,
      plan: composition,
    );
    expect(readiness.ready, isFalse);
    expect(readiness.blockers.map((item) => item.diagnostic?.code).toSet(),
        {'ARCH-PORT-UNBOUND'});
    expect(
        readiness.blockers.map((item) => item.diagnostic?.path),
        unorderedEquals([
          'architecture.ports.port.request',
          'architecture.ports.port.resource',
          'architecture.links.link.read',
          'architecture.links.link.purge',
        ]));
    final configured = _modules.apply(reopened,
        ConfigureModule('cache-one', {'runtime.cache.local.maxEntries': 7}),
        base: reopened);
    expect(configured.architecture.moduleInstances.single.portRefs,
        ['port.resource']);
  });

  test('重复、悬空、错向与过期提交均保持原快照', () {
    final initial = _initial();
    final declared = _declare(initial);
    final before = _codec.encode(declared);
    expect(() => _edit(declared, AddArchitecturePort(_source)),
        throwsFormatException);
    expect(
        () => _edit(
            declared,
            AddArchitecturePort(const ArchitecturePort(
              id: 'port.missing',
              name: '缺归属',
              ownerRef: 'module.unknown',
              direction: PortDirection.provide,
            ))),
        throwsFormatException);
    expect(
        () => _edit(
            declared,
            const SaveArchitecturePortLink(
              'link.back',
              name: '反向误用',
              sourcePortRef: 'port.resource',
              targetPortRef: 'port.request',
              interaction: PortInteraction.requestResponse,
            )),
        throwsFormatException);
    expect(
        () => _edit(
            declared,
            const SaveArchitecturePortLink(
              'link.missing',
              name: '缺目标',
              sourcePortRef: 'port.request',
              targetPortRef: 'port.unresolved',
              interaction: PortInteraction.requestResponse,
            )),
        throwsFormatException);
    expect(() => _ports.apply(declared, _request, base: initial),
        throwsFormatException);
    expect(_codec.encode(declared), before);
  });

  test('必须先解除引用，完整移除恢复原设计且旧格式仍可读', () {
    final initial = _initial();
    final linked = _edit(_declare(initial), _request);
    expect(() => _edit(linked, const RemoveArchitecturePort('port.resource')),
        throwsFormatException);
    expect(
        () => _modules.apply(linked, const RemoveModule('cache-one'),
            base: linked),
        throwsFormatException);
    expect(
        () => _edit(
            linked,
            ConfigureArchitecturePort(const ArchitecturePort(
              id: 'port.resource',
              name: '新方向',
              ownerRef: 'cache-one',
              direction: PortDirection.consume,
            ))),
        throwsFormatException);
    final removedLink =
        _edit(linked, const RemoveArchitecturePortLink('link.read'));
    final removedSource =
        _edit(removedLink, const RemoveArchitecturePort('port.request'));
    final removedBoth =
        _edit(removedSource, const RemoveArchitecturePort('port.resource'));
    expect(_codec.encode(removedBoth), _codec.encode(initial));
    expect(ServiceAssemblyPlan.resolve(removedBoth).valid, isTrue);
    final v1 = _codec.encode(_legacy());
    expect(_codec.encode(_codec.decode(v1)), v1);
    expect(
        () => _codec
            .decode(_codec.encode(linked).replaceFirst('"2.0.0"', '"1.2.0"')),
        throwsA(isA<BlueprintSchemaException>()));
  });
}
