import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/service_design_editor.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  BlueprintDocument initial() {
    const editing = ServiceDesignEditing();
    var blueprint = editing.save(
      const BlueprintDocument(
        project: ProjectSpec(id: 'tls', name: '入口'),
      ),
      ServiceDesign(
        role: const BlueprintObject(
          id: 'role.service',
          kind: 'role',
          name: '服务',
          scope: ScopeKind.role,
        ),
        location: ServiceRuntimeLocation.server,
        features: [],
      ),
    );
    return editing.configureEndpoint(
      blueprint,
      roleId: 'role.service',
      transport: 'tcp',
      enabled: true,
    );
  }

  Future<void> show(
    WidgetTester tester,
    BlueprintDocument blueprint,
    ValueChanged<BlueprintDocument> changed,
  ) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: ServiceDesignEditor(
                blueprint: blueprint,
                onChanged: (value) {
                  changed(value);
                  setState(() => blueprint = value);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> select(
    WidgetTester tester,
    String current,
    ServiceEndpointSecurity target, {
    String transport = 'tcp',
  }) async {
    final menu = find.byKey(ValueKey('service-security:$transport:$current'));
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text(target.label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('端点保护使用统一名称，编辑地址端口保留TLS选择', (tester) async {
    var blueprint = initial();
    await show(tester, blueprint, (value) => blueprint = value);
    await select(tester, 'plaintext', ServiceEndpointSecurity.tls);
    expect(
      ServiceEndpointSecurity.read(blueprint.architecture.endpoints.single),
      ServiceEndpointSecurity.tls,
    );
    expect(find.text(ServiceEndpointSecurity.tls.description), findsOneWidget);
    final address = find.byKey(const ValueKey('service-host:tcp'));
    await tester.ensureVisible(address);
    await tester.enterText(address, '0.0.0.0');
    await tester.pumpAndSettle();
    final port = find.byKey(const ValueKey('service-port:tcp'));
    await tester.ensureVisible(port);
    await tester.enterText(port, '8443');
    await tester.pumpAndSettle();
    expect(
      ServiceEndpointSecurity.read(blueprint.architecture.endpoints.single),
      ServiceEndpointSecurity.tls,
    );
    expect(
      (blueprint.architecture.endpoints.single.attributes['bind']
          as Map)['port'],
      8443,
    );
    await select(tester, 'tls', ServiceEndpointSecurity.plaintext);
    expect(
      (blueprint.architecture.endpoints.single.attributes['bind']
          as Map)['address'],
      '0.0.0.0',
    );
    expect(
      ServiceEndpointSecurity.read(blueprint.architecture.endpoints.single),
      ServiceEndpointSecurity.plaintext,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('导入未知安全值不显示为明文，显式选择可以修复', (tester) async {
    final json =
        jsonDecode(jsonEncode(initial().toJson())) as Map<String, dynamic>;
    ((json['architecture']['endpoints'] as List).single['attributes']
            as Map)['security'] =
        null;
    var blueprint = BlueprintDocument.fromJson(json);
    await show(tester, blueprint, (value) => blueprint = value);
    expect(find.textContaining('传输保护选择无法识别'), findsOneWidget);
    expect(
      blueprint.architecture.endpoints.single.attributes['security'],
      isNull,
    );
    await select(tester, 'unknown', ServiceEndpointSecurity.tls);
    expect(find.textContaining('传输保护选择无法识别'), findsNothing);
    expect(
      ServiceEndpointSecurity.read(blueprint.architecture.endpoints.single),
      ServiceEndpointSecurity.tls,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('WebSocket 可启用 TLS、修改监听并保留另一个 TCP 端点', (tester) async {
    var blueprint = initial();
    final tcp = blueprint.architecture.endpoints.single;
    await show(tester, blueprint, (value) => blueprint = value);

    final checkbox = find.byKey(const ValueKey('service-transport:websocket'));
    await tester.ensureVisible(checkbox);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    await select(
      tester,
      'plaintext',
      ServiceEndpointSecurity.tls,
      transport: 'websocket',
    );

    final address = find.byKey(const ValueKey('service-host:websocket'));
    await tester.ensureVisible(address);
    await tester.enterText(address, '0.0.0.0');
    await tester.pumpAndSettle();
    final port = find.byKey(const ValueKey('service-port:websocket'));
    await tester.ensureVisible(port);
    await tester.enterText(port, '8443');
    await tester.pumpAndSettle();
    final expected = const ServiceDesignEditing().configureEndpoint(
      initial(),
      roleId: 'role.service',
      transport: 'websocket',
      enabled: true,
      security: ServiceEndpointSecurity.tls,
      host: '0.0.0.0',
      port: 8443,
    );
    expect(blueprint.architecture.toJson(), expected.architecture.toJson());

    await tester.ensureVisible(checkbox);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    expect(blueprint.architecture.endpoints.single.toJson(), tcp.toJson());
    expect(tester.takeException(), isNull);
  });
}
