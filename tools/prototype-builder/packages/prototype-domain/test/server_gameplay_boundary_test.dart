import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

const support = BlueprintObject(
  id: 'deployment.town',
  kind: 'deployment',
  name: '小镇数据与通知',
  scope: ScopeKind.deployment,
  attributes: {
    'exposure': ServerExposure.internal,
    'logicRole': ServerLogicRole.center,
    'logicRoles': [ServerLogicRole.center],
  },
);

List<Diagnostic> validate(Map<String, dynamic> extensions,
        {List<BlueprintObject> deployments = const [support],
        List<BlueprintObject> roles = const []}) =>
    const BlueprintValidator().validate(BlueprintDocument(
      project: const ProjectSpec(id: 'town', name: '小镇'),
      architecture:
          ArchitectureBlueprint(deployments: deployments, roles: roles),
      extensions: extensions,
    ));

void main() {
  test('已放入进程的类型化远端服务是业务落点，不能再要求复制旧游戏职能', () {
    final boundary = RuntimeBoundary.localOnline().copyWith(
        gameplay: GameplayLocation.server, state: StateBoundary.remote);
    final service = ServiceDesign(
        role: const BlueprintObject(
            id: 'role.business',
            kind: 'role',
            name: '自定义业务',
            scope: ScopeKind.role),
        location: ServiceRuntimeLocation.server,
        features: const []).toRole();
    const process = BlueprintObject(
        id: 'process.main',
        kind: 'deployment',
        name: '服务进程',
        scope: ScopeKind.deployment,
        attributes: {
          'roleRefs': ['role.business']
        });
    final extensions = {RuntimeBoundary.extensionKey: boundary.toJson()};
    expect(
        validate(extensions, deployments: [process], roles: [service])
            .where((d) => d.code == 'SERVER-07'),
        isEmpty);
    expect(
        validate(extensions, roles: [service])
            .where((d) => d.code == 'SERVER-07'),
        hasLength(1));
    final local = service.copyWith(
        attributes: {...service.attributes, 'runtimeLocation': 'local'});
    expect(
        validate(extensions, deployments: [process], roles: [local])
            .where((d) => d.code == 'SERVER-07'),
        hasLength(1));
  });

  test('本地主要玩法加在线辅助无需远端游戏逻辑，简单业务服务器同样无需房间', () {
    final local = RuntimeBoundary.localOnline().copyWith(onlineCapabilities: [
      OnlineCapability.userData,
      OnlineCapability.statePush,
    ]);
    final simple = local.copyWith(
        gameplay: GameplayLocation.none, state: StateBoundary.remote);
    for (final boundary in [local, simple]) {
      final issues =
          validate({RuntimeBoundary.extensionKey: boundary.toJson()});
      expect(issues.where((d) => d.code == 'SERVER-07'), isEmpty);
      expect(issues.where((d) => d.code.startsWith('BOUNDARY-')), isEmpty);
    }
  });

  test('明确离线玩法不因残留部署草稿推导远端游戏逻辑', () {
    final extensions = {
      RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson()
    };
    expect(validate(extensions).where((d) => d.code == 'SERVER-07'), isEmpty);
    expect(
        validate(extensions, deployments: [])
            .where((d) => d.code == 'SERVER-07'),
        isEmpty);
  });

  test('远端主要玩法和没有声明边界的旧设计仍保留原缺口', () {
    final server = RuntimeBoundary.localOnline().copyWith(
      gameplay: GameplayLocation.server,
      state: StateBoundary.remote,
    );
    for (final extensions in <Map<String, dynamic>>[
      {},
      {RuntimeBoundary.extensionKey: server.toJson()},
    ]) {
      final gap =
          validate(extensions).where((d) => d.code == 'SERVER-07').single;
      expect(gap.blocking, isFalse);
      expect(gap.explanation, contains('游戏逻辑'));
    }
  });

  test('未知或非法边界不能被猜成没有玩法，格式错误继续阻断', () {
    for (final raw in [
      null,
      {
        ...RuntimeBoundary.localOnline().toJson(),
        'gameplay': 'unknown-private-input'
      },
      {...RuntimeBoundary.localOnline().toJson(), 'networkRequired': 'yes'},
      {'gameplay': 'none'},
    ]) {
      final issues = validate({RuntimeBoundary.extensionKey: raw});
      expect(issues.where((d) => d.code == 'BOUNDARY-FORMAT' && d.blocking),
          hasLength(1));
      expect(issues.where((d) => d.code == 'SERVER-07'), hasLength(1));
      expect(issues.any((d) => d.explanation.contains('unknown-private-input')),
          isFalse);
    }
  });

  test('不要求远端玩法不会绕过暴露、端口或状态owner规则', () {
    final issues = validate(
      {RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline().toJson()},
      deployments: const [
        BlueprintObject(
          id: 'deployment.town',
          kind: 'deployment',
          name: '小镇',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.external,
            'logicRole': ServerLogicRole.center,
            'logicRoles': [ServerLogicRole.center],
            'listeners': [
              {
                'kind': 'client',
                'protocol': 'TCP',
                'port': 8080,
                'exposure': ServerExposure.external,
                'restriction': ServerRestriction.none
              },
              {
                'kind': 'client',
                'protocol': 'WebSocket',
                'port': 8080,
                'exposure': ServerExposure.external,
                'restriction': ServerRestriction.none
              },
            ],
          },
        )
      ],
      roles: const [
        BlueprintObject(
            id: 'role.first',
            kind: 'role',
            name: '一',
            scope: ScopeKind.role,
            attributes: {'stateOwnerFor': 'data.players'}),
        BlueprintObject(
            id: 'role.second',
            kind: 'role',
            name: '二',
            scope: ScopeKind.role,
            attributes: {'stateOwnerFor': 'data.players'}),
      ],
    );
    expect(issues.where((d) => d.code == 'SERVER-07'), isEmpty);
    for (final code in ['SERVER-02', 'SERVER-03', 'OWNER-02']) {
      expect(issues.any((d) => d.code == code && d.blocking), isTrue,
          reason: code);
    }
  });
}
