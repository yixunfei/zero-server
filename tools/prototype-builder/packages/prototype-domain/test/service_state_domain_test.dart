import 'dart:convert';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

BlueprintObject domain({Map<String, dynamic> values = const {}}) =>
    BlueprintObject(
      id: 'data.inventory',
      kind: 'dataDomain',
      name: '业务状态',
      scope: ScopeKind.role,
      scopeRef: 'service.inventory',
      refs: const ['service.inventory', 'store.inventory'],
      attributes: {
        'purpose': ServiceStateDomain.purpose,
        'ownerRef': 'service.inventory',
        'componentRef': 'store.inventory',
        'generation': 0,
        'regionScope': 'service',
        'provider': ServiceStateDomain.provider,
        'implementationRef': ServiceStateDomain.implementation,
        'generationMode': 'runtime',
        ...values,
      },
    );

void main() {
  test('分配记录只允许缺省或明确整数，未知值不重置旧持久身份', () {
    expect(ServiceStateDomain.readAllocationCursor({}), 1);
    for (final value in [1, 25, ServiceStateDomain.maximumAllocationCursor]) {
      expect(
          ServiceStateDomain.readAllocationCursor(
              {ServiceStateDomain.allocationExtension: value}),
          value);
    }
    for (final value in [null, '1', 1.5, 0, -1, 1000000001, false]) {
      final input = {ServiceStateDomain.allocationExtension: value};
      final original = jsonEncode(input);
      expect(() => ServiceStateDomain.readAllocationCursor(input),
          throwsFormatException);
      expect(jsonEncode(input), original);
    }
  });

  test('通用状态独立于业务能力，稳定身份和显式代际可往返', () {
    final original = domain(values: {'generation': 7});
    final restored = BlueprintObject.fromJson(
        jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>);
    final state = ServiceStateDomain.read(restored)!;
    expect(state.id, original.id);
    expect(state.owner, 'service.inventory');
    expect(state.component, 'store.inventory');
    expect(state.generation, 7);
    expect(ServiceStateDomain.read(original.copyWith(name: '改名'))!.id,
        original.id);
    expect(original.attributes.containsKey('serviceFeature'), isFalse);
  });

  test('旧数据声明不自动升级为通用持久状态', () {
    expect(ServiceStateDomain.read(domain(values: {'purpose': null})), isNull);
    expect(ServiceStateDomain.read(domain(values: {'purpose': 'unknown'})),
        isNull);
  });

  test('未知provider、字段和非法代际拒绝且保留输入', () {
    for (final values in <Map<String, dynamic>>[
      {'provider': 'bounded-memory'},
      {'provider': null},
      {'generation': -1},
      {'generation': 0.5},
      {'generation': '0'},
      {'generation': null},
      {'unwiredPolicy': 'silent-fallback'},
      {'regionScope': 'process'},
      {'generationMode': 'planOnly'},
      {'implementationRef': 'other'},
    ]) {
      final original = domain(values: values);
      final before = jsonEncode(original.toJson());
      expect(() => ServiceStateDomain.read(original), throwsFormatException,
          reason: values.toString());
      expect(jsonEncode(original.toJson()), before);
    }
  });

  test('归属、作用范围和引用必须明确且相互一致', () {
    final original = domain();
    for (final invalid in [
      original.copyWith(scope: ScopeKind.project),
      original.copyWith(scopeRef: 'service.other'),
      original.copyWith(refs: const ['service.inventory']),
      original.copyWith(refs: const ['service.inventory', 'service.inventory']),
      original.copyWith(id: 'store.inventory'),
      domain(values: {'ownerRef': 'service.other'}),
      domain(values: {'componentRef': 'service.inventory'}),
    ]) {
      expect(() => ServiceStateDomain.read(invalid), throwsFormatException);
    }
  });
}
