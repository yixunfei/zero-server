import 'dart:convert';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

BlueprintDocument document(RuntimeBoundary boundary,
        {ArchitectureBlueprint architecture = const ArchitectureBlueprint()}) =>
    BlueprintDocument(
      project: const ProjectSpec(id: 'custom', name: '自定义'),
      architecture: architecture,
      extensions: {RuntimeBoundary.extensionKey: boundary.toJson()},
    );

void main() {
  test('本地联网六能力不推导房间、可见性或集群，编码往返保持', () {
    final boundary = RuntimeBoundary.localOnline().copyWith(
      onlineCapabilities: OnlineCapability.values.reversed,
    );
    const codec = BlueprintCodec();
    final restored = codec.decode(codec.encode(document(boundary)));
    final actual = RuntimeBoundary.read(restored.extensions)!;
    expect(actual.gameplay, GameplayLocation.local);
    expect(actual.networkRequired, isTrue);
    expect(actual.roomRequired, isFalse);
    expect(actual.playersMutuallyVisible, isFalse);
    expect(actual.deployment, ServerDeployment.singleProcess);
    expect(actual.onlineCapabilities, OnlineCapability.values.toSet());
    expect(const BlueprintValidator().validate(restored), isEmpty);
    expect(codec.encode(restored), codec.encode(document(boundary)));
  });

  test('不联网本地状态没有远端对象或资源，旧蓝图保持未指定', () {
    final offline = document(RuntimeBoundary.offline());
    expect(offline.architecture.allObjects, isEmpty);
    expect(const BlueprintValidator().validate(offline), isEmpty);
    expect(RuntimeBoundary.read({}), isNull);
  });

  test('改变上游边界保留能力，冲突明确阻断而非隐式删除或联网', () {
    final boundary = RuntimeBoundary.localOnline().copyWith(
      onlineCapabilities: [OnlineCapability.chat],
    ).copyWith(networkRequired: false);
    final diagnostics = const BlueprintValidator().validate(document(boundary));
    expect(
        diagnostics.map((item) => item.code),
        containsAll([
          'BOUNDARY-ONLINE',
          'BOUNDARY-STATE',
        ]));
    expect(diagnostics.every((item) => item.blocking), isTrue);
    expect(boundary.onlineCapabilities, {OnlineCapability.chat});
  });

  test('不联网却残留监听和远端能力都拒绝', () {
    final boundary = RuntimeBoundary.offline().copyWith(
      onlineCapabilities: [OnlineCapability.worldBoss],
    );
    final diagnostics = const BlueprintValidator().validate(document(
      boundary,
      architecture: const ArchitectureBlueprint(endpoints: [
        BlueprintObject(
          id: 'endpoint.test',
          kind: 'endpoint',
          name: '监听',
          scope: ScopeKind.endpoint,
        )
      ]),
    ));
    expect(
        diagnostics.map((item) => item.code),
        containsAll([
          'BOUNDARY-ONLINE',
          'BOUNDARY-SERVER',
          'BOUNDARY-ENDPOINT',
        ]));
  });

  test('未知、空值、缺失、类型错误和重复能力不退回默认值且不回显载荷', () {
    final valid = RuntimeBoundary.localOnline().toJson();
    final invalid = [
      null,
      'secret-value',
      {},
      {...valid, 'gameplay': 'secret-value'},
      {...valid, 'networkRequired': 1},
      {...valid, 'roomRequired': null},
      {...valid, 'futureField': 'secret-value'},
      {
        ...valid,
        'onlineCapabilities': ['chat', 'chat']
      },
      {
        ...valid,
        'onlineCapabilities': ['secret-value']
      },
    ];
    for (final value in invalid) {
      final extensions = {RuntimeBoundary.extensionKey: value};
      expect(() => RuntimeBoundary.read(extensions), throwsFormatException);
      final imported = BlueprintDocument.fromJson({
        ...document(RuntimeBoundary.localOnline()).toJson(),
        'extensions': extensions,
      });
      final diagnostics = const BlueprintValidator().validate(imported);
      expect(diagnostics.single.code, 'BOUNDARY-FORMAT');
      expect(jsonEncode(diagnostics.single.toJson()),
          isNot(contains('secret-value')));
    }
  });

  test('状态与能力集合不暴露可变引用', () {
    final selected = {OnlineCapability.chat};
    final boundary =
        RuntimeBoundary.localOnline().copyWith(onlineCapabilities: selected);
    selected.clear();
    expect(boundary.onlineCapabilities, {OnlineCapability.chat});
    expect(() => boundary.onlineCapabilities.clear(), throwsUnsupportedError);
  });
}
