import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/service_design_editor.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  const blank = BlueprintDocument(
    project: ProjectSpec(id: 'new', name: '新项目'),
  );

  Future<void> show(
    WidgetTester tester,
    BlueprintDocument initial,
    ValueChanged<BlueprintDocument> changed,
  ) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var blueprint = initial;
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

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('空白添加本地模块，名称独立于标识，六职责独立且不创建房间或监听', (tester) async {
    var blueprint = blank;
    await show(tester, blueprint, (value) => blueprint = value);
    await tap(tester, find.byKey(const ValueKey('service-add-local')));
    final id = blueprint.architecture.roles.single.id;
    await tester.enterText(
      find.byKey(const ValueKey('service-name')),
      '我的本地存档',
    );
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('service-feature:userData')));
    await tap(tester, find.byKey(const ValueKey('service-feature:statePush')));
    final service = ServiceDesign.read(blueprint.architecture.roles.single)!;
    expect(service.id, id);
    expect(service.role.scope, ScopeKind.role);
    expect(service.name, '我的本地存档');
    expect(service.location, ServiceRuntimeLocation.local);
    expect(service.features, {
      OnlineCapability.userData,
      OnlineCapability.statePush,
    });
    expect(find.text('在当前模块读取版本化快照。业务可以在本地发布更新。'), findsOneWidget);
    expect(find.text('以本地主体读写负责模块的私有内存数据，支持版本校验。'), findsOneWidget);
    expect(find.text(OnlineCapability.statePush.description), findsNothing);
    expect(find.byType(CheckboxListTile), findsNWidgets(6));
    expect(blueprint.architecture.endpoints, isEmpty);
    expect(blueprint.architecture.deployments, isEmpty);
    expect(
      blueprint.architecture.roles.where((r) => r.id.contains('room')),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('用户数据推导使用内存，取消职责保留数据并报告失效关系', (tester) async {
    var blueprint = blank;
    await show(tester, blueprint, (value) => blueprint = value);
    await tap(tester, find.byKey(const ValueKey('service-add-server')));
    expect(find.text(OnlineCapability.statePush.description), findsOneWidget);
    expect(find.text(OnlineCapability.userData.description), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('service-feature:userData')));
    await tap(tester, find.byKey(const ValueKey('service-derive-data')));
    final domain = blueprint.architecture.dataDomains.single;
    expect(domain.attributes['provider'], 'bounded-memory');
    expect(
      domain.attributes['ownerRef'],
      blueprint.architecture.roles.single.id,
    );
    expect(blueprint.architecture.components, hasLength(1));
    expect(find.byKey(const ValueKey('service-derive-data')), findsNothing);
    await tap(tester, find.byKey(const ValueKey('service-feature:userData')));
    expect(blueprint.architecture.dataDomains.single.id, domain.id);
    expect(find.textContaining('相应职责已取消'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('旧角色显式转换，保留原属性引用和名称', (tester) async {
    const old = BlueprintDocument(
      project: ProjectSpec(id: 'old', name: '旧设计'),
      architecture: ArchitectureBlueprint(
        roles: [
          BlueprintObject(
            id: 'role.legacy',
            kind: 'role',
            name: '已有游戏职责',
            scope: ScopeKind.project,
            refs: ['data.legacy'],
            attributes: {
              'custom': 'keep',
              'stateOwnerFor': ['data.legacy'],
            },
          ),
        ],
      ),
    );
    var blueprint = old;
    await show(tester, blueprint, (value) => blueprint = value);
    expect(ServiceDesign.read(blueprint.architecture.roles.single), isNull);
    expect(find.textContaining('原有内容保留'), findsOneWidget);
    await tap(tester, find.text('作为在线服务继续编辑'));
    final role = blueprint.architecture.roles.single;
    expect(role.id, 'role.legacy');
    expect(role.name, '已有游戏职责');
    expect(role.refs, ['data.legacy']);
    expect(role.attributes['custom'], 'keep');
    expect(role.attributes['stateOwnerFor'], ['data.legacy']);
    expect(ServiceDesign.read(role)!.location, ServiceRuntimeLocation.server);
  });

  testWidgets('未知职责声明保留原值，不用旧角色转换默默丢弃', (tester) async {
    const imported = BlueprintDocument(
      project: ProjectSpec(id: 'old', name: '导入设计'),
      architecture: ArchitectureBlueprint(
        roles: [
          BlueprintObject(
            id: 'role.unknown',
            kind: 'role',
            name: '新版职责',
            scope: ScopeKind.project,
            attributes: {
              'runtimeLocation': 'server',
              'serviceFeatures': ['userData', 'unknownFeature'],
            },
          ),
        ],
      ),
    );
    var changes = 0;
    await show(tester, imported, (_) => changes++);
    expect(find.textContaining('服务包含未知职责'), findsOneWidget);
    expect(find.textContaining('原值和引用均保留'), findsOneWidget);
    expect(find.text('作为在线服务继续编辑'), findsNothing);
    expect(changes, 0);
    expect(imported.architecture.roles.single.attributes['serviceFeatures'], [
      'userData',
      'unknownFeature',
    ]);
  });

  testWidgets('KCP 控制端与 UDP 数据端独立保存并绑定 TLS', (tester) async {
    var blueprint = blank;
    await show(tester, blueprint, (value) => blueprint = value);
    await tap(tester, find.byKey(const ValueKey('service-add-server')));
    await tap(tester, find.byKey(const ValueKey('service-transport:kcp')));
    final control = find.byKey(const ValueKey('service-port:kcp'));
    final data = find.byKey(const ValueKey('service-data-port:kcp'));
    await tester.ensureVisible(control);
    await tester.enterText(control, '9164');
    await tester.pumpAndSettle();
    await tester.ensureVisible(data);
    await tester.enterText(data, '9165');
    await tester.pumpAndSettle();
    final endpoint = blueprint.architecture.endpoints.single;
    expect(endpoint.attributes['security'], 'tls');
    expect(endpoint.attributes['bind'], {
      'address': '127.0.0.1', 'transport': 'kcp', 'port': 9164, 'dataPort': 9165,
    });
  });

  testWidgets('端点和进程由共享用例保存，零端口有准确说明', (tester) async {
    var blueprint = blank;
    await show(tester, blueprint, (value) => blueprint = value);
    await tap(tester, find.byKey(const ValueKey('service-add-server')));
    await tap(tester, find.byKey(const ValueKey('service-transport:tcp')));
    var bind =
        blueprint.architecture.endpoints.single.attributes['bind'] as Map;
    expect(bind, {'address': '127.0.0.1', 'port': 0, 'transport': 'tcp'});
    expect(find.textContaining('0 仅表示由操作系统分配临时端口'), findsOneWidget);
    final port = find.byKey(const ValueKey('service-port:tcp'));
    await tester.ensureVisible(port);
    final pending = find.descendant(of: port, matching: find.text('待填写'));
    expect(pending, findsNothing);
    await tester.enterText(port, '');
    await tester.pumpAndSettle();
    expect(pending, findsOneWidget);
    await tester.enterText(port, '9123');
    await tester.pumpAndSettle();
    expect(pending, findsNothing);
    bind = blueprint.architecture.endpoints.single.attributes['bind'] as Map;
    expect(bind['port'], 9123);
    await tester.enterText(port, 'invalid');
    await tester.pumpAndSettle();
    expect(
      (blueprint.architecture.endpoints.single.attributes['bind']
          as Map)['port'],
      'invalid',
    );
    expect(find.textContaining('整数端口；输入已保留'), findsOneWidget);
    await tester.enterText(port, '0');
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('service-default-process')));
    final process = blueprint.architecture.deployments.single;
    expect(process.id, 'process.main');
    expect(process.attributes['roleRefs'], [
      blueprint.architecture.roles.single.id,
    ]);
    await tap(tester, find.byKey(const ValueKey('service-transport:tcp')));
    expect(blueprint.architecture.endpoints, isEmpty);
    expect(blueprint.architecture.deployments, hasLength(1));
  });

  testWidgets('可直接新建独立进程，移动后明确清理空进程而不改运行边界', (tester) async {
    var blueprint = blank;
    await show(tester, blueprint, (value) => blueprint = value);
    await tap(tester, find.byKey(const ValueKey('service-add-server')));
    await tap(tester, find.byKey(const ValueKey('service-default-process')));
    final role = blueprint.architecture.roles.single.id;
    final initial = blueprint;
    await tap(tester, find.byKey(const ValueKey('service-new-process')));
    expect(find.text('预览进程迁移'), findsOneWidget);
    expect(blueprint, same(initial));
    await tap(tester, find.text('取消迁移'));
    await tap(tester, find.byKey(const ValueKey('service-new-process')));
    await tap(tester, find.text('确认迁移'));
    expect(blueprint.architecture.deployments, hasLength(2));
    final process = blueprint.architecture.deployments.last;
    expect(process.id, 'process.service1');
    expect(process.attributes['roleRefs'], [role]);
    expect(blueprint.extensions, blank.extensions);
    expect(find.textContaining('内存状态不共享'), findsOneWidget);
    await tap(
      tester,
      find.byKey(const ValueKey('service-remove-empty-process:process.main')),
    );
    expect(blueprint.architecture.deployments.single.id, process.id);
    expect(tester.takeException(), isNull);
  });

  testWidgets('未知职责可显式修复，取消不变且保存保留稳定引用', (tester) async {
    const role = BlueprintObject(
      id: 'role.future',
      kind: 'role',
      name: '导入服务',
      scope: ScopeKind.role,
      refs: ['data.keep'],
      attributes: {
        'runtimeLocation': 'server',
        'serviceFeatures': ['userData', 'futureFeature'],
        'custom': 'keep',
        'stateOwnerFor': ['data.keep'],
      },
    );
    var blueprint = const BlueprintDocument(
      project: ProjectSpec(id: 'repair', name: '修复导入'),
      architecture: ArchitectureBlueprint(roles: [role]),
    );
    var changes = 0;
    await show(tester, blueprint, (value) {
      changes++;
      blueprint = value;
    });
    final repair = find.byKey(const ValueKey('service-repair-declaration'));
    await tap(tester, repair);
    expect(find.textContaining('无法识别的值会被移除'), findsOneWidget);
    expect(find.text(OnlineCapability.userData.description), findsOneWidget);
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('repair-service-feature:userData')),
          )
          .value,
      isTrue,
    );
    await tap(tester, find.byKey(const ValueKey('repair-service-location')));
    await tap(tester, find.text(ServiceRuntimeLocation.local.label).last);
    expect(find.text('以本地主体读写负责模块的私有内存数据，支持版本校验。'), findsOneWidget);
    expect(find.text(OnlineCapability.userData.description), findsNothing);
    await tap(tester, find.text('取消'));
    expect(changes, 0);
    expect(blueprint.architecture.roles.single, same(role));
    await tap(tester, repair);
    await tap(tester, find.byKey(const ValueKey('repair-service-save')));
    expect(changes, 1);
    final repaired = blueprint.architecture.roles.single;
    expect(repaired.id, role.id);
    expect(repaired.name, role.name);
    expect(repaired.refs, role.refs);
    expect(repaired.attributes['custom'], 'keep');
    expect(repaired.attributes['stateOwnerFor'], ['data.keep']);
    expect(ServiceDesign.read(repaired)!.features, {OnlineCapability.userData});
    expect(find.byKey(const ValueKey('service-name')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('导入损坏的进程服务列表不会导致未捕获异常或覆盖原值', (tester) async {
    const role = BlueprintObject(
      id: 'role.imported',
      kind: 'role',
      name: '在线服务',
      scope: ScopeKind.role,
      attributes: {
        'runtimeLocation': 'server',
        'serviceFeatures': ['statePush'],
      },
    );
    var blueprint = const BlueprintDocument(
      project: ProjectSpec(id: 'bad', name: '导入设计'),
      architecture: ArchitectureBlueprint(
        roles: [role],
        deployments: [
          BlueprintObject(
            id: 'process.main',
            kind: 'deployment',
            name: '旧进程',
            scope: ScopeKind.deployment,
            attributes: {'roleRefs': 'invalid'},
          ),
        ],
      ),
    );
    var changes = 0;
    await show(tester, blueprint, (value) {
      blueprint = value;
      changes++;
    });
    await tap(tester, find.byKey(const ValueKey('service-default-process')));
    expect(changes, 0);
    expect(
      blueprint.architecture.deployments.single.attributes['roleRefs'],
      'invalid',
    );
    expect(find.textContaining('服务列表格式无效'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
