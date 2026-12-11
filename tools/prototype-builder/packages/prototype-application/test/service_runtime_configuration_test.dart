import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

ServiceDesign service(Set<OnlineCapability> capabilities) => ServiceDesign(
    role: const BlueprintObject(
        id: 'service.online',
        kind: 'role',
        name: '在线辅助',
        scope: ScopeKind.role),
    location: ServiceRuntimeLocation.server,
    features: capabilities);

BlueprintDocument blueprint(ServiceDesign service,
    [List<ConfigValue> values = const []]) {
  final original = const ServiceDesignEditing().save(
      BlueprintDocument(project: const ProjectSpec(id: 'online', name: '本地玩法')),
      service);
  return BlueprintDocument.fromJson({
    ...original.toJson(),
    'configuration': values.map((value) => value.toJson()).toList()
  });
}

ConfigValue override(String path, int value,
    {String? role, bool allow = false}) {
  final definition =
      serviceRuntimeParameters.singleWhere((p) => p.path == path);
  return ConfigValue(
      path: path,
      type: 'int',
      value: value,
      unit: definition.unit,
      source: 'user',
      scope: role == null ? ScopeKind.project : ScopeKind.role,
      scopeRef: role,
      allowOverride: allow);
}

void main() {
  const resolver = ServiceConfigurationResolver();
  test('本地缓存仅在选定服务生效，关闭或修复时保留其他输入', () {
    const editing = ServiceDesignEditing();
    const path = '${serviceLocalCacheParameterPrefix}maxEntries';
    final first = service({});
    final original = blueprint(first, [override(path, 2, role: first.id)]);
    final selected =
        editing.configureLocalCache(original, roleId: first.id, enabled: true);
    final role = selected.architecture.roles.single;
    final effective = resolver.resolve(selected, ServiceDesign.read(role)!);
    expect(effective[path], 2);
    final invalid = role.copyWith(attributes: {
      ...role.attributes,
      ServiceDesign.localCacheAttribute: 'true',
    });
    expect(() => ServiceDesign.read(invalid), throwsFormatException);
    final input = BlueprintDocument.fromJson({
      ...selected.toJson(),
      'architecture': {
        ...selected.architecture.toJson(),
        'roles': [invalid.toJson()],
      },
    });
    final repaired =
        editing.configureLocalCache(input, roleId: first.id, enabled: false);
    expect(repaired.toJson(), original.toJson());
    expect(resolver.resolve(repaired, first).values, isNot(contains(path)));
  });

  for (final path in [
    'runtime.network.initializationTimeoutMillis',
    'runtime.network.partialReadTimeoutMillis',
    'runtime.network.writeTimeoutMillis',
    'runtime.network.totalRequestTimeoutMillis',
  ]) {
    test('$path 按项目与服务覆盖解析，非法值拒绝且本地服务不取得网络参数', () {
      final selected = service({OnlineCapability.chat});
      expect(resolver.resolve(blueprint(selected), selected)[path], 10000);
      final configured = resolver.resolve(
          blueprint(selected, [
            override(path, 20000, allow: true),
            override(path, 250, role: selected.id),
          ]),
          selected);
      expect(configured.diagnostics, isEmpty);
      expect(configured[path], 250);
      expect(configured.values[path]!.sourceChain, [
        'catalog.default',
        'project:online:user',
        'role:service.online:user'
      ]);
      for (final invalid in [0, 300001]) {
        final original = blueprint(selected, [override(path, invalid)]);
        final rejected = resolver.resolve(original, selected);
        expect(rejected.diagnostics, isNotEmpty);
        expect(rejected.diagnostics.any((d) => d.path == 'configuration.$path'),
            isTrue);
        expect(original.configuration.single.value, invalid);
      }
      final wrongUnit = ConfigValue.fromJson({
        ...override(path, 5).toJson(),
        'unit': '秒',
      });
      expect(
          resolver
              .resolve(blueprint(selected, [wrongUnit]), selected)
              .diagnostics,
          isNotEmpty);
      final local = ServiceDesign(
          role: selected.role,
          location: ServiceRuntimeLocation.local,
          features: {OnlineCapability.userData});
      final localInput = blueprint(local, [override(path, 250)]);
      final localResult = resolver.resolve(localInput, local);
      expect(localResult.diagnostics, isEmpty);
      expect(
          localResult.values.keys.any((p) => p.startsWith('runtime.network.')),
          isFalse);
      expect(localInput.configuration.single.value, 250);
    });
  }
  test('出站预算跨字段冲突在服务覆盖后定位，合法覆盖保留来源且不随在途量改变', () {
    final selected = service({});
    const local = 'runtime.network.maxPendingBytesPerConnection';
    const total = 'runtime.network.maxPendingBytesTotal';
    final defaults = resolver.resolve(blueprint(selected), selected);
    expect(defaults[local], 524416);
    expect(defaults[total], 8390656);
    final changed = resolver.resolve(
        blueprint(selected, [
          override('runtime.network.maxInflight', 1),
          override(total, 2048, allow: true),
          override(total, 1024, role: selected.id),
          override(local, 1025),
        ]),
        selected);
    expect(changed.diagnostics.single.path, 'configuration.$local');
    expect(changed.values[total]!.sourceChain,
        ['catalog.default', 'project:online:user', 'role:service.online:user']);
    final repaired = resolver.resolve(
        blueprint(selected, [
          override(total, 2048, allow: true),
          override(total, 1024, role: selected.id),
          override(local, 1024),
        ]),
        selected);
    expect(repaired.diagnostics, isEmpty);
    expect(repaired[total], 1024);
    final independent = resolver.resolve(
        blueprint(selected, [
          override('runtime.network.maxInflight', 1),
        ]),
        selected);
    expect(independent[total], defaults[total]);
    for (final path in [local, total]) {
      for (final invalid in [0, 127, 268435457]) {
        expect(
            resolver
                .resolve(
                    blueprint(selected, [override(path, invalid)]), selected)
                .diagnostics
                .any((d) => d.path == 'configuration.$path'),
            isTrue);
      }
    }
  });
  test('入站帧与字节预算有界，业务等待与总期限独立且不重写用户值', () {
    final selected = service({});
    for (final entry in {
      'runtime.network.maxInboundFramesPerConnection': [16, 1, 65536],
      'runtime.network.maxInboundBytesPerConnection': [262208, 128, 268435456],
    }.entries) {
      final path = entry.key;
      final limits = entry.value;
      expect(resolver.resolve(blueprint(selected), selected)[path], limits[0]);
      final valid = resolver.resolve(
          blueprint(selected, [
            override(path, limits[1], allow: true),
            override(path, limits[2], role: selected.id),
          ]),
          selected);
      expect(valid.diagnostics, isEmpty);
      expect(valid[path], limits[2]);
      expect(valid.values[path]!.sourceChain.last, 'role:service.online:user');
      for (final invalid in [0, limits[1] - 1, limits[2] + 1]) {
        expect(
            resolver
                .resolve(
                    blueprint(selected, [override(path, invalid)]), selected)
                .diagnostics
                .any((d) => d.path == 'configuration.$path'),
            isTrue);
      }
    }
    for (final businessWait in [100, 10000]) {
      final result = resolver.resolve(
          blueprint(selected, [
            override('runtime.network.totalRequestTimeoutMillis', 1000),
            override('runtime.network.requestTimeoutMillis', businessWait),
          ]),
          selected);
      expect(result.diagnostics, isEmpty);
      expect(result['runtime.network.totalRequestTimeoutMillis'], 1000);
      expect(result['runtime.network.requestTimeoutMillis'], businessWait);
    }
  });
  test('独立聊天和Boss按贡献获得主题预算，好友和排行不取得主题资源参数', () {
    for (final feature in {
      OnlineCapability.chat,
      OnlineCapability.worldBoss,
      OnlineCapability.friends,
      OnlineCapability.ranking
    }) {
      final selected = service({feature});
      final result = resolver.resolve(blueprint(selected), selected);
      expect(result.diagnostics, isEmpty);
      expect(
          result.values.keys.any((p) => p.startsWith('runtime.topics.')),
          feature == OnlineCapability.chat ||
              feature == OnlineCapability.worldBoss);
      expect(result.values.keys.any((p) => p.startsWith('runtime.memory.')),
          isFalse);
      expect(result.values.keys.any((p) => p.startsWith('runtime.network.')),
          isTrue);
      expect(selected.features, {feature});
    }
  });
  test('组合共享一次主题参数，未选择族保留输入但不作为有效资源配置输出', () {
    final all = service(OnlineCapability.values.toSet());
    final result = resolver.resolve(blueprint(all), all);
    final selectedFamilies = {
      'network',
      'topics',
      ...OnlineCapability.values.map((feature) => feature.name),
    };
    expect(result.diagnostics, isEmpty);
    expect(
        result.values.keys.toSet(),
        serviceRuntimeParameters
            .where((p) => selectedFamilies.contains(p.appliesTo))
            .map((p) => p.path)
            .toSet());
    expect(
        result.values.keys.any((p) => p.startsWith('runtime.rpc.')), isFalse);
    expect(result.values.keys.any((p) => p.startsWith('runtime.stateQuery.')),
        isFalse);
    expect(
        result.values.keys.any((p) => p.startsWith('runtime.state.')), isFalse);
    final friends = service({OnlineCapability.friends});
    final original =
        blueprint(friends, [override('runtime.boss.minSubmitMillis', 75)]);
    final reduced = resolver.resolve(original, friends);
    expect(reduced.values.containsKey('runtime.boss.minSubmitMillis'), isFalse);
    expect(original.configuration.single.value, 75);
    expect(reduced.diagnostics, isEmpty);
  });
  test('项目与服务覆盖后的实际Boss期限发生冲突时在同一字段定位且保留来源', () {
    final selected = service({OnlineCapability.worldBoss});
    var original = blueprint(selected, [
      override('runtime.boss.attemptTtlMillis', 100),
      override('runtime.boss.minSubmitMillis', 50, allow: true),
      override('runtime.boss.minSubmitMillis', 100, role: selected.id),
    ]);
    final conflict = resolver.resolve(original, selected);
    expect(conflict.diagnostics.single.path,
        'configuration.runtime.boss.minSubmitMillis');
    expect(conflict.diagnostics.single.explanation, contains('严格小于'));
    expect(conflict.values['runtime.boss.minSubmitMillis']!.sourceChain,
        ['catalog.default', 'project:online:user', 'role:service.online:user']);
    original = blueprint(selected, [
      override('runtime.boss.attemptTtlMillis', 100),
      override('runtime.boss.minSubmitMillis', 50, allow: true),
      override('runtime.boss.minSubmitMillis', 99, role: selected.id),
    ]);
    final repaired = resolver.resolve(original, selected);
    expect(repaired.diagnostics, isEmpty);
    expect(repaired['runtime.boss.minSubmitMillis'], 99);
  });
}
