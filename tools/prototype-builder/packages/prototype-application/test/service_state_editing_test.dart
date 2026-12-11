import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

BlueprintDocument design() {
  var result = BlueprintDocument(
      project: const ProjectSpec(id: 'state', name: '状态职责'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
            .copyWith(onlineCapabilities: {}).toJson(),
        'keep': {'value': 'unchanged'}
      });
  for (final id in ['alpha', 'beta', 'local']) {
    result = const ServiceDesignEditing().save(
        result,
        ServiceDesign(
            role: BlueprintObject(
                id: 'service.$id',
                kind: 'role',
                name: id,
                scope: ScopeKind.role,
                attributes: const {'customMemo': 'keep'}),
            location: id == 'local'
                ? ServiceRuntimeLocation.local
                : ServiceRuntimeLocation.server,
            features: []));
  }
  return result;
}

void main() {
  const edit = ServiceStateEditing();
  test('空白职责直接选通用状态，改名/换负责服务保留稳定引用和无关输入', () {
    final original = design();
    final created = edit.add(original, owner: 'service.alpha', name: '库存快照');
    final state =
        ServiceStateDomain.read(created.architecture.dataDomains.single)!;
    expect(original.architecture.dataDomains, isEmpty);
    expect(
        created.architecture.roles
            .every((r) => ServiceDesign.read(r)!.features.isEmpty),
        isTrue);
    expect(state.id, 'data.state1');
    expect(state.component, 'store.state1');
    state.requireComponent(created.architecture.components.single);
    final renamed = edit.update(created, state.id,
        owner: state.owner, name: '共享记录', generation: state.generation);
    final moved = edit.update(renamed, state.id,
        owner: 'service.beta', name: '共享记录', generation: 0);
    final next =
        ServiceStateDomain.read(moved.architecture.dataDomains.single)!;
    expect(next.id, state.id);
    expect(next.component, state.component);
    expect(next.owner, 'service.beta');
    next.requireComponent(moved.architecture.components.single);
    expect(moved.architecture.roles.first.attributes['stateOwnerFor'], isEmpty);
    expect(moved.architecture.roles[1].attributes['stateOwnerFor'], [state.id]);
    expect(
        moved.architecture.roles
            .every((r) => r.attributes['customMemo'] == 'keep'),
        isTrue);
    for (final key in [
      'configuration',
      'bindings',
      'artifacts',
      'requirements',
      'extensions'
    ]) {
      expect(moved.toJson()[key], created.toJson()[key]);
    }
    expect(moved.extensions['keep'], original.extensions['keep']);
    expect(
        ServiceAssemblyPlan.resolve(moved)
            .diagnostics
            .where((d) => d.code == 'SERVICE-STATE-01'),
        isEmpty);
    expect(
        ServiceAssemblyPlan.resolve(moved)
            .diagnostics
            .any((d) => d.code == 'SERVICE-STATE-02'),
        isFalse);
  });

  test('多个状态域顺序保留，移除只清理精确声明且不删除其他引用', () {
    var b = edit.add(design(), owner: 'service.alpha', name: 'first');
    b = edit.add(b, owner: 'service.alpha', name: 'second');
    b = edit.update(b, 'data.state1',
        owner: 'service.alpha', name: 'renamed', generation: 0);
    expect(b.architecture.dataDomains.map((d) => d.id),
        ['data.state1', 'data.state2']);
    final json = b.toJson();
    (json['architecture'] as Map)['links'] = [
      const BlueprintObject(
          id: 'link.foreign',
          kind: 'link',
          scope: ScopeKind.project,
          name: '保留引用',
          refs: ['data.state1', 'store.state1']).toJson()
    ];
    b = BlueprintDocument.fromJson(json);
    expect(
        () => edit.update(b, 'data.state1',
            owner: 'service.beta', name: 'moved', generation: 0),
        throwsA(isA<ProjectGenerationException>()));
    final removed = edit.remove(b, 'data.state1');
    expect(removed.architecture.dataDomains.map((d) => d.id), ['data.state2']);
    expect(removed.architecture.components.map((c) => c.id),
        ['store.state1', 'store.state2']);
    expect(removed.architecture.links.single.toJson(),
        b.architecture.links.single.toJson());
    expect(removed.architecture.roles.first.attributes['stateOwnerFor'],
        ['data.state2']);
    final clean = edit.remove(removed, 'data.state2');
    expect(clean.architecture.components.map((c) => c.id), ['store.state1']);
  });

  test('未知来源/重复ID/非法代际/本地owner不能静默改成有效设计', () {
    final b = edit.add(design(), owner: 'service.alpha', name: 'state');
    for (final mode in ['provider', 'duplicate', 'attribute']) {
      final json = jsonDecode(jsonEncode(b.toJson())) as Map<String, dynamic>;
      final arch = json['architecture'] as Map;
      if (mode == 'provider')
        (arch['components'] as List).single['attributes']['provider'] = 'other';
      if (mode == 'attribute')
        (arch['components'] as List).single['attributes']['keepUnknown'] =
            'keep';
      if (mode == 'duplicate')
        (arch['components'] as List).add((arch['components'] as List).single);
      final invalid = BlueprintDocument.fromJson(json);
      final before = invalid.toJson();
      expect(
          () => edit.remove(invalid, 'data.state1'),
          throwsA(anyOf(
              isA<ProjectGenerationException>(), isA<FormatException>())));
      expect(invalid.toJson(), before);
    }
    expect(() => edit.add(b, owner: 'service.local', name: 'bad'),
        throwsA(isA<ProjectGenerationException>()));
    expect(
        () => edit.add(b, owner: 'service.alpha', name: 'bad', generation: -1),
        throwsFormatException);
    expect(
        () => edit.update(b, 'data.state1',
            owner: 'service.alpha', name: ' ', generation: 0),
        throwsFormatException);
  });

  test('另一服务声明同一状态归属仍是歧义，不以正向引用唯一就通过', () {
    final json = jsonDecode(jsonEncode(
            edit.add(design(), owner: 'service.alpha', name: 'state').toJson()))
        as Map<String, dynamic>;
    ((json['architecture'] as Map)['roles'] as List)[1]['attributes']
        ['stateOwnerFor'] = ['data.state1'];
    expect(
        ServiceAssemblyPlan.resolve(BlueprintDocument.fromJson(json))
            .diagnostics
            .any((d) => d.code == 'SERVICE-STATE-01'),
        isTrue);
  });

  test('移除后不复用旧持久ID，失效引用与分配记录随草稿往返保留', () {
    final first = edit.add(design(), owner: 'service.alpha', name: 'first');
    final removed =
        edit.remove(first, first.architecture.dataDomains.single.id);
    final restored =
        const BlueprintCodec().decode(const BlueprintCodec().encode(removed));
    final next = edit.add(restored, owner: 'service.alpha', name: 'new');
    expect(next.architecture.dataDomains.single.id, 'data.state2');
    expect(next.extensions[ServiceStateDomain.allocationExtension], 3);
    final json = design().toJson();
    (json['architecture'] as Map)['links'] = [
      const BlueprintObject(
          id: 'link.old',
          kind: 'link',
          name: '原引用',
          scope: ScopeKind.project,
          refs: ['data.state1']).toJson()
    ];
    final skipped = edit.add(BlueprintDocument.fromJson(json),
        owner: 'service.beta', name: 'state');
    expect(skipped.architecture.dataDomains.single.id, 'data.state2');
    final broken = design().toJson();
    broken['extensions'] = {
      ...design().extensions,
      ServiceStateDomain.allocationExtension: 'unknown'
    };
    expect(
        () => edit.add(BlueprintDocument.fromJson(broken),
            owner: 'service.alpha', name: 'state'),
        throwsA(isA<ProjectGenerationException>()));
  });
}
