import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/server_link_protocol_section.dart';
import 'package:prototype_builder_app/server_slot_controls.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

const _gameSlot = ServerSlot(
  key: 'game',
  name: '游戏逻辑',
  position: ServerPosition.business,
  transport: '自定义 RPC',
  internalListeners: [
    ServerListener(
      kind: 'internal',
      protocol: 'HTTP/REST',
      port: 8080,
      exposure: ServerExposure.internal,
      restriction: 'mTLS',
    ),
  ],
);

BlueprintDocument _starterBlueprint() =>
    const ArchitectureStarterUseCase().apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'link-protocol', name: '链路协议'),
      ),
      catalog: builtInCatalog(),
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includePersistence: true,
        serverSlots: [_gameSlot],
      ),
    );

/// 目标服务器用同一协议开了两个端口：链路必须自己指定连哪一个。
const _dualPortSlot = ServerSlot(
  key: 'game',
  name: '游戏逻辑',
  position: ServerPosition.business,
  transport: '自定义 RPC',
  internalListeners: [
    ServerListener(
      kind: 'internal',
      protocol: 'HTTP/REST',
      port: 8080,
      exposure: ServerExposure.internal,
      restriction: 'mTLS',
    ),
    ServerListener(
      kind: 'internal',
      protocol: 'HTTP/REST',
      port: 8081,
      exposure: ServerExposure.internal,
      restriction: 'mTLS',
    ),
  ],
);

BlueprintDocument _dualPortBlueprint() =>
    const ArchitectureStarterUseCase().apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'link-ports', name: '链路端口'),
      ),
      catalog: builtInCatalog(),
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includePersistence: true,
        serverSlots: [_dualPortSlot],
      ),
    );

/// 登录节点自己声明 HTTP 与 gRPC：管理面和网关都指向它，可以整组设置。
const _loginSlot = ServerSlot(
  key: 'login',
  name: '登录与会话',
  position: ServerPosition.login,
  transport: 'gRPC',
  internalListeners: [
    ServerListener(
      kind: 'internal',
      protocol: 'HTTP/REST',
      port: 8080,
      exposure: ServerExposure.internal,
      restriction: 'mTLS',
    ),
    ServerListener(
      kind: 'internal',
      protocol: 'gRPC',
      port: 10010,
      exposure: ServerExposure.internal,
      restriction: 'mTLS',
    ),
  ],
);

BlueprintDocument _sharedTargetBlueprint() =>
    const ArchitectureStarterUseCase().apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'link-group', name: '链路分组'),
      ),
      catalog: builtInCatalog(),
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includePersistence: true,
        includeIdentity: true,
        includeOperations: true,
        topology: ServerTopology.gatewayLogic,
        serverSlots: [_gameSlot, _loginSlot],
      ),
    );

class _SlotHarness {
  _SlotHarness(this.current);
  ServerSlot current;
}

class _ArchitectureHarness {
  _ArchitectureHarness(this.current);
  ArchitectureBlueprint current;
  int writes = 0;
}

Future<void> _pumpSection(
  WidgetTester tester,
  _ArchitectureHarness harness,
) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: StatefulBuilder(
            builder: (context, setState) => ServerLinkProtocolSection(
              architecture: harness.current,
              onChanged: (next) => setState(() {
                harness.current = next;
                harness.writes++;
              }),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<Object?> _linkAttributes(ArchitectureBlueprint architecture, String id) {
  final link = architecture.links.firstWhere((item) => item.id == id);
  return [
    link.attributes['transport'],
    link.attributes['targetPort'],
    link.attributes['transportOverride'],
  ];
}

Future<_SlotHarness> _pumpSlotControls(
  WidgetTester tester,
  ServerSlot slot,
) async {
  tester.view.physicalSize = const Size(1000, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = _SlotHarness(slot);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: StatefulBuilder(
            builder: (context, setState) => ServerSlotControls(
              slot: harness.current,
              monolith: false,
              onChanged: (next) => setState(() => harness.current = next),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

Future<void> _openListenerDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('server-slot-listener-add-game')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('adds a declared internal listener next to the derived one', (
    tester,
  ) async {
    final harness = await _pumpSlotControls(
      tester,
      const ServerSlot(
        key: 'game',
        name: '游戏逻辑',
        position: ServerPosition.business,
      ),
    );
    expect(find.textContaining('自动监听：gRPC'), findsOneWidget);

    await _openListenerDialog(tester);
    await tester.enterText(
      find.byKey(const ValueKey('server-listener-port')),
      '8080',
    );
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();

    expect(harness.current.internalListeners, hasLength(1));
    expect(harness.current.internalListeners.single.protocol, 'HTTP/REST');
    expect(harness.current.internalListeners.single.port, 8080);
    expect(find.text('HTTP/REST:8080'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects a listener on a port already declared on the server', (
    tester,
  ) async {
    final harness = await _pumpSlotControls(tester, _gameSlot);
    await _openListenerDialog(tester);
    await tester.enterText(
      find.byKey(const ValueKey('server-listener-port')),
      '8080',
    );
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();

    expect(find.textContaining('该端口已有内部监听'), findsOneWidget);
    expect(harness.current.internalListeners, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('changes one server link to a protocol its target listens on', (
    tester,
  ) async {
    final document = _starterBlueprint();
    final harness = _ArchitectureHarness(document.architecture);
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => ServerLinkProtocolSection(
                architecture: harness.current,
                onChanged: (next) => setState(() => harness.current = next),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('链路协议'), findsOneWidget);
    final selector = find.byKey(
      const ValueKey('server-link-transport-link.game-自定义 RPC'),
    );
    expect(selector, findsOneWidget);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('HTTP/REST · :8080').last);
    await tester.pumpAndSettle();

    final link = harness.current.links.firstWhere(
      (item) => item.id == 'link.game',
    );
    expect(link.attributes['transport'], 'HTTP/REST');
    expect(link.attributes['targetPort'], 8080);
    expect(link.attributes['transportOverride'], isTrue);
    expect(find.text(':8080'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pins one of several same-protocol listeners by port', (
    tester,
  ) async {
    final document = _dualPortBlueprint();
    final harness = _ArchitectureHarness(document.architecture);
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => ServerLinkProtocolSection(
                architecture: harness.current,
                onChanged: (next) => setState(() => harness.current = next),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('server-link-transport-link.game-自定义 RPC')),
    );
    await tester.pumpAndSettle();
    expect(find.text('HTTP/REST · :8080'), findsWidgets);
    await tester.tap(find.text('HTTP/REST · :8081').last);
    await tester.pumpAndSettle();

    final link = harness.current.links.firstWhere(
      (item) => item.id == 'link.game',
    );
    expect(link.attributes['transport'], 'HTTP/REST');
    expect(link.attributes['targetPort'], 8081);
    expect(find.text(':8081'), findsOneWidget);
    final diagnostics = const BlueprintValidator().validate(
      BlueprintDocument(
        project: document.project,
        architecture: harness.current,
      ),
    );
    expect(diagnostics.where((item) => item.code == 'SERVER-13'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('groups links by target server and offers a bulk action', (
    tester,
  ) async {
    final document = _sharedTargetBlueprint();
    final harness = _ArchitectureHarness(document.architecture);
    await _pumpSection(tester, harness);

    // 两条访问关系与两条消息路由分别保留，不能合并掉不同的契约端口。
    expect(find.text('→ 登录与会话 · 4 条'), findsOneWidget);
    expect(find.text('→ 接入网关 · 1 条'), findsOneWidget);
    final adminCalls = document.architecture.links
        .where(
          (link) =>
              link.attributes['kind'] == 'server' &&
              link.attributes['targetDeploymentRef'] == 'deployment.admin',
        )
        .toList();
    expect(adminCalls.map((item) => item.id), isNot(contains('link.admin')));
    expect(find.text('→ GM 管理后台 · ${adminCalls.length} 条'), findsOneWidget);
    expect(find.text('监听：HTTP/REST · :8080、gRPC · :10010'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('server-link-bulk-deployment.login')),
      findsOneWidget,
    );
    // 单条链路的目标没有“整组”，只有逐条下拉。
    expect(
      find.byKey(const ValueKey('server-link-bulk-deployment.game')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('bulk action rewrites every link into the same listener once', (
    tester,
  ) async {
    final document = _sharedTargetBlueprint();
    final harness = _ArchitectureHarness(document.architecture);
    await _pumpSection(tester, harness);

    await tester.tap(
      find.byKey(const ValueKey('server-link-bulk-deployment.login')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('统一设为 HTTP/REST · :8080').last);
    await tester.pumpAndSettle();

    expect(harness.writes, 1);
    expect(_linkAttributes(harness.current, 'link.login'), [
      'HTTP/REST',
      8080,
      true,
    ]);
    expect(_linkAttributes(harness.current, 'link.admin-account'), [
      'HTTP/REST',
      8080,
      true,
    ]);
    // 其他目标组不受影响。
    expect(_linkAttributes(harness.current, 'link.game'), [
      '自定义 RPC',
      10020,
      null,
    ]);
    for (final id in ['link.gateway-auth', 'link.admin-auth']) {
      expect(_linkAttributes(harness.current, id), ['HTTP/REST', 8080, true]);
    }
    expect(find.text(':8080'), findsNWidgets(4));
    final diagnostics = const BlueprintValidator().validate(
      BlueprintDocument(
        project: document.project,
        architecture: harness.current,
      ),
    );
    expect(diagnostics.where((item) => item.code == 'SERVER-13'), isEmpty);
    expect(tester.takeException(), isNull);
  });
}
