import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/service_configuration_editor.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  const path = 'runtime.memory.records';
  final initial = const ServiceDesignEditing().save(
    const BlueprintDocument(
      project: ProjectSpec(id: 'sample', name: '样本'),
    ),
    ServiceDesign(
      role: const BlueprintObject(
        id: 'role.local',
        kind: 'role',
        name: '本地数据',
        scope: ScopeKind.project,
      ),
      location: ServiceRuntimeLocation.local,
      features: const [OnlineCapability.userData],
    ),
  );

  Future<void> show(
    WidgetTester tester,
    BlueprintDocument initial,
    ValueChanged<BlueprintDocument> changed, {
    Diagnostic? focusedIssue,
    double height = 2000,
  }) async {
    tester.view.physicalSize = Size(1400, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var blueprint = initial;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: ServiceConfigurationEditor(
                focusedIssue: focusedIssue,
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

  testWidgets('共享缓存容量应用前预览受影响实例并可取消、还原', (tester) async {
    const capacity = '${serviceLocalCacheParameterPrefix}maxEntries';
    final fixture = RuntimeStarter.localCaches.create(
      const BlueprintDocument(
        project: ProjectSpec(id: 'shared-cache', name: '缓存共享值'),
      ),
    );
    final original = const LocalCacheBatchEdit()
        .preview(fixture, [RuntimeStarter.fastCacheId], {capacity: null})
        .accept(fixture);
    var current = original;
    await show(tester, original, (next) => current = next);
    await tap(tester, find.byKey(const ValueKey('parameter:$capacity')));
    final edit = find.byKey(const ValueKey('edit-shared-cache:$capacity'));
    final input = find.byKey(const ValueKey('shared-cache-parameter-input'));
    final apply = find.byKey(const ValueKey('apply-shared-cache-impact'));
    Future<void> preview() async {
      await tap(tester, edit);
      await tester.enterText(input, '64');
      await tap(tester, find.text('预览影响'));
      expect(
        find.textContaining('1024条 · catalog.default → 64条'),
        findsOneWidget,
      );
      expect(find.textContaining('参考缓存 · cache-reference'), findsOneWidget);
      expect(find.textContaining('生效值与来源相同'), findsOneWidget);
    }

    await preview();
    await tap(tester, find.text('取消'));
    expect(current, same(original));
    await preview();
    await tap(tester, apply);
    Map<String, Object> capacities() => {
      for (final item in ServiceAssemblyPlan.resolve(current).localCacheModules)
        item.spec.id: item.configuration[capacity]!.value,
    };
    expect(capacities(), {'cache-fast': 64, 'cache-reference': 2048});
    await tap(tester, find.text('还原目录默认值'));
    await tap(tester, apply);
    expect(capacities(), {'cache-fast': 1024, 'cache-reference': 2048});
  });

  testWidgets('高级错误定位直接展开并显示输入，修改不会重置滚动位置', (tester) async {
    final query = const RpcQueryRequirementUseCase().apply(
      const BlueprintDocument(
        project: ProjectSpec(id: 'query', name: '查询'),
      ),
    );
    const target = 'runtime.rpc.connection.deliveryTimeoutMillis';
    final blueprint = BlueprintDocument.fromJson({
      ...query.toJson(),
      'configuration': [
        const ConfigValue(
          path: target,
          type: 'int',
          value: 455,
          unit: '毫秒',
          source: 'test',
          scope: ScopeKind.project,
        ).toJson(),
      ],
    });
    final issue = RpcRuntimeConfiguration.resolve(
      blueprint,
      blueprint.architecture.roles.single.id,
    ).diagnostics.singleWhere((d) => d.path == 'configuration.$target');
    await show(tester, blueprint, (_) {}, focusedIssue: issue, height: 894);
    // A desktop-height viewport must show the field without ensureVisible in the test.
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('parameter-input:$target'));
    expect(input.hitTestable(), findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, '455');
    await tester.enterText(input, '4550');
    await tester.pumpAndSettle();
    expect(input.hitTestable(), findsOneWidget);
    expect(find.text('最终值：4550毫秒 · 项目默认'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('失效服务不自动展开或代选错误字段', (tester) async {
    final blueprint = const RpcQueryRequirementUseCase().apply(
      const BlueprintDocument(
        project: ProjectSpec(id: 'query', name: '查询'),
      ),
    );
    await show(
      tester,
      blueprint,
      (_) {},
      focusedIssue: const Diagnostic(
        code: 'RPC-CONFIG-05',
        severity: DiagnosticSeverity.error,
        path: 'configuration.runtime.rpc.connection.deliveryTimeoutMillis',
        relatedIds: ['missing.service'],
        explanation: 'invalid',
        blocking: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('无法唯一定位'), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey(
          'parameter-input:runtime.rpc.connection.deliveryTimeoutMillis',
        ),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('跨服务诊断选择唯一关联服务，歧义不展开目标输入', (tester) async {
    final query = const RpcQueryRequirementUseCase().apply(
      const BlueprintDocument(
        project: ProjectSpec(id: 'query', name: '查询'),
      ),
    );
    final role = query.architecture.roles.single;
    final blueprint = BlueprintDocument.fromJson({
      ...query.toJson(),
      'architecture': {
        ...query.architecture.toJson(),
        'roles': [
          {...role.toJson(), 'id': 'other.service', 'name': '另一个服务'},
          role.toJson(),
        ],
      },
    });
    const path = 'runtime.rpc.connection.deliveryTimeoutMillis';
    Diagnostic issue(List<String> ids) => Diagnostic(
      code: 'RPC-CONFIG-05',
      severity: DiagnosticSeverity.error,
      path: 'configuration.$path',
      relatedIds: ids,
      explanation: 'invalid',
      blocking: true,
    );
    await show(
      tester,
      blueprint,
      (_) {},
      focusedIssue: issue([role.id]),
      height: 894,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('parameter-input:$path')).hitTestable(),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('configuration-service:${role.id}')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await show(
      tester,
      blueprint,
      (_) {},
      focusedIssue: issue([role.id, 'other.service']),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('无法唯一定位'), findsOneWidget);
    expect(find.byKey(const ValueKey('parameter-input:$path')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('连接细节按需展开，非法交叉预算可定位并修复', (tester) async {
    var blueprint = const RpcQueryRequirementUseCase().apply(
      const BlueprintDocument(
        project: ProjectSpec(id: 'query', name: '查询'),
      ),
    );
    await show(tester, blueprint, (value) => blueprint = value);
    expect(find.text('连接与资源细节'), findsOneWidget);
    expect(find.text('消息发布完成期限'), findsNothing);
    await tap(tester, find.text('连接与资源细节'));
    await tap(tester, find.text('消息发布完成期限'));
    const input = ValueKey(
      'parameter-input:runtime.rpc.connection.deliveryTimeoutMillis',
    );
    await tester.enterText(find.byKey(input), '999');
    await tester.pumpAndSettle();
    expect(find.text('消息发布完成期限不能小于消息服务单次请求上限。'), findsOneWidget);
    final owner = blueprint.architecture.roles.single.id;
    expect(RpcRuntimeConfiguration.resolve(blueprint, owner).valid, isFalse);
    await tester.enterText(find.byKey(input), '2000');
    await tester.pumpAndSettle();
    expect(RpcRuntimeConfiguration.resolve(blueprint, owner).valid, isTrue);
    expect(find.text('最终值：2000毫秒 · 项目默认'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('按职责显示共享参数和目录默认，未选网络没有连接配置', (tester) async {
    await show(tester, initial, (_) {});
    expect(find.text('用户文档容量'), findsOneWidget);
    expect(find.text('每份文档存储上限'), findsOneWidget);
    for (final parameter in serviceRuntimeParameters.where(
      (parameter) => parameter.appliesTo == 'network',
    )) {
      expect(find.text(parameter.label), findsNothing);
    }
    expect(find.text('最终值：1000条 · 目录默认'), findsOneWidget);
    await tap(tester, find.text('用户文档容量'));
    expect(find.text('默认 1000条；范围 1–1000000条；启动时读取。'), findsOneWidget);
    expect(find.text(path), findsNothing);
    await tap(tester, find.text('参数与来源详情'));
    expect(find.text(path), findsOneWidget);
    expect(find.text('catalog.default'), findsOneWidget);
  });

  testWidgets('项目默认编辑后通过组合与生成准入，导入恢复保留有效值', (tester) async {
    final editable = BlueprintDocument.fromJson({
      ...initial.toJson(),
      'extensions': {
        RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
      },
    });
    var blueprint = const ServiceDesignEditing().addDefaultDataDomain(
      editable,
      'role.local',
    );
    GenerationReadiness readiness(BlueprintDocument value) =>
        const GenerationReadinessUseCase().check(
          blueprint: value,
          plan: const PrototypeComposer().compose(
            CompositionInput(blueprint: value, catalog: builtInCatalog()),
          ),
        );
    expect(readiness(blueprint).ready, isTrue);
    await show(tester, blueprint, (value) => blueprint = value);
    await tap(tester, find.text('用户文档容量'));
    await tester.enterText(
      find.byKey(const ValueKey('parameter-input:$path')),
      '100',
    );
    await tester.pumpAndSettle();
    expect(blueprint.configuration.single.scope, ScopeKind.project);
    expect(blueprint.configuration.single.scopeRef, blueprint.project.id);
    expect(find.text('最终值：100条 · 项目默认'), findsOneWidget);
    for (final value in [
      blueprint,
      BlueprintDocument.fromJson(blueprint.toJson()),
    ]) {
      final result = readiness(value);
      expect(result.blockers, isEmpty);
      expect(result.ready, isTrue);
      expect(
        ServiceAssemblyPlan.resolve(value).configurations['role.local']![path],
        100,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('项目默认与服务覆盖使用原ConfigValue，来源链与其他值保留', (tester) async {
    var blueprint = initial;
    await show(tester, blueprint, (value) => blueprint = value);
    await tap(tester, find.text('用户文档容量'));
    final input = find.byKey(const ValueKey('parameter-input:$path'));
    await tester.enterText(input, '1200');
    await tester.pumpAndSettle();
    expect(blueprint.configuration.single.type, 'int');
    expect(blueprint.configuration.single.scope, ScopeKind.project);
    expect(blueprint.configuration.single.value, 1200);
    expect(find.text('最终值：1200条 · 项目默认'), findsOneWidget);
    await tap(tester, find.text('沿用项目默认'));
    await tap(tester, find.text('为当前服务单独设置').last);
    await tester.enterText(input, '250');
    await tester.pumpAndSettle();
    expect(blueprint.configuration, hasLength(2));
    expect(
      blueprint.configuration
          .where((c) => c.scope == ScopeKind.project)
          .single
          .value,
      1200,
    );
    final override = blueprint.configuration
        .where((c) => c.scope == ScopeKind.role)
        .single;
    expect(override.scopeRef, 'role.local');
    expect(override.value, 250);
    final effective = const ServiceConfigurationResolver().resolve(
      blueprint,
      ServiceDesign.read(blueprint.architecture.roles.single)!,
    );
    expect(effective.values[path]!.sourceChain, hasLength(3));
    expect(find.text('最终值：250条 · 当前服务覆盖'), findsOneWidget);
    await tap(tester, find.text('为当前服务单独设置'));
    await tap(tester, find.text('沿用项目默认').last);
    expect(blueprint.configuration, hasLength(1));
    expect(find.text('最终值：1200条 · 项目默认'), findsOneWidget);
  });

  testWidgets('非法数值和空白保留到蓝图，恢复后仍诊断，空白不解释为零', (tester) async {
    var blueprint = initial;
    await show(tester, blueprint, (value) => blueprint = value);
    await tap(tester, find.text('用户文档容量'));
    final input = find.byKey(const ValueKey('parameter-input:$path'));
    await tester.enterText(input, 'abc');
    await tester.pumpAndSettle();
    expect(blueprint.configuration.single.value, 'abc');
    expect(find.textContaining('修正后才能确认最终值'), findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, 'abc');
    await tester.enterText(input, '');
    await tester.pumpAndSettle();
    expect(blueprint.configuration.single.value, '');
    final restored = BlueprintDocument.fromJson(blueprint.toJson());
    expect(restored.configuration.single.value, '');
    expect(
      const ServiceConfigurationResolver()
          .resolve(
            restored,
            ServiceDesign.read(restored.architecture.roles.single)!,
          )
          .diagnostics,
      isNotEmpty,
    );
    await tester.enterText(input, '100');
    await tester.pumpAndSettle();
    expect(blueprint.configuration.single.value, 100);
    expect(find.text('最终值：100条 · 项目默认'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('禁止覆盖的项目值不会被服务覆盖静默绕开', (tester) async {
    final json = initial.toJson();
    json['configuration'] = [
      const ConfigValue(
        path: path,
        type: 'int',
        value: 500,
        unit: '条',
        source: 'imported',
        scope: ScopeKind.project,
        allowOverride: false,
      ).toJson(),
    ];
    var blueprint = BlueprintDocument.fromJson(json);
    await show(tester, blueprint, (value) => blueprint = value);
    await tap(tester, find.text('用户文档容量'));
    await tap(tester, find.text('沿用项目默认'));
    await tap(tester, find.text('为当前服务单独设置').last);
    expect(find.textContaining('项目值禁止覆盖'), findsOneWidget);
    expect(blueprint.configuration.first.allowOverride, isFalse);
    expect(find.textContaining('修正后才能确认最终值'), findsOneWidget);
  });
  testWidgets('发现服务复用覆盖编辑、非法定位和导入恢复', (tester) async {
    var blueprint = const OwnerStateRequirementUseCase().apply(
      const BlueprintDocument(
        project: ProjectSpec(id: 'discovery-ui', name: '发现框架'),
      ),
      nacos: true,
    );
    await show(tester, blueprint, (value) => blueprint = value);
    const capacity = 'runtime.discovery.notificationCapacity';
    expect(find.text('发现请求与状态等待'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('parameter:$capacity')));
    final input = find.byKey(const ValueKey('parameter-input:$capacity'));
    await tester.enterText(input, '7');
    await tester.pumpAndSettle();
    expect(OwnerStatePlan.resolve(blueprint).blockers, isEmpty);
    await tap(tester, find.text('沿用项目默认'));
    await tap(tester, find.text('为当前服务单独设置').last);
    await tester.enterText(input, '0');
    await tester.pumpAndSettle();
    expect(
      OwnerStatePlan.resolve(blueprint).configurationDiagnostics,
      isNotEmpty,
    );
    expect(find.textContaining('修正后才能确认最终值'), findsOneWidget);
    await tester.enterText(input, '3');
    await tester.pumpAndSettle();
    final restored = BlueprintDocument.fromJson(blueprint.toJson());
    final effective = DiscoveryRuntimeConfiguration.resolve(
      restored,
      ownerStateOwner.id,
    );
    expect(effective.values[capacity]!.value, 3);
    expect(effective.values[capacity]!.sourceChain, hasLength(3));
    expect(OwnerStatePlan.resolve(restored).blockers, isEmpty);
    expect(find.text('最终值：3个 · 当前服务覆盖'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('同进程关系通过服务参数启用追踪', (tester) async {
    const source = 'role.alpha';
    const target = 'role.beta';
    var blueprint = const BlueprintDocument(
      project: ProjectSpec(id: 'local-trace-ui', name: '同进程追踪'),
    );
    for (final id in [source, target]) {
      blueprint = const ServiceDesignEditing().save(
        blueprint,
        ServiceDesign(
          role: BlueprintObject(
            id: id,
            kind: 'role',
            name: id,
            scope: ScopeKind.project,
          ),
          location: ServiceRuntimeLocation.server,
          features: const [],
        ),
      );
    }
    blueprint = const ServiceCallEditing().add(
      blueprint,
      source: source,
      target: target,
      operations: const ['inspect'],
    );
    await show(tester, blueprint, (value) => blueprint = value);
    const enabled = serviceTraceEnabledPath;
    await tap(tester, find.byKey(const ValueKey('parameter:$enabled')));
    await tap(tester, find.byKey(const ValueKey('parameter-input:$enabled')));
    final saved = BlueprintDocument.fromJson(blueprint.toJson());
    for (final role in saved.architecture.roles) {
      final configuration = const ServiceConfigurationResolver().resolve(
        saved,
        ServiceDesign.read(role)!,
      );
      expect(configuration.callTracing, isTrue);
      expect(configuration.values, isNot(contains('runtime.rpc.closeMillis')));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('远程调用服务复用整数、开关、作用域及来源编辑', (tester) async {
    var blueprint = const RpcQueryRequirementUseCase().apply(
      const BlueprintDocument(
        project: ProjectSpec(id: 'query-ui', name: '查询框架'),
      ),
    );
    await show(tester, blueprint, (value) => blueprint = value);
    const timeout = 'runtime.rpc.requestTimeoutMillis';
    const enabled = 'runtime.rpc.trace.enabled';
    await tap(tester, find.byKey(const ValueKey('parameter:$timeout')));
    final input = find.byKey(const ValueKey('parameter-input:$timeout'));
    await tester.enterText(input, '700');
    await tester.pumpAndSettle();
    expect(RpcQueryPlan.resolve(blueprint).blockers, isEmpty);
    expect(find.text('最终值：700毫秒 · 项目默认'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('parameter:$enabled')));
    await tap(tester, find.byKey(const ValueKey('parameter-input:$enabled')));
    final restored = BlueprintDocument.fromJson(blueprint.toJson());
    final options = RpcRuntimeConfiguration.resolve(restored, rpcQueryOwner.id);
    expect(options.values[enabled]!.value, true);
    expect(options.values[timeout]!.value, 700);
    expect(options.values[enabled]!.source, contains('project:query-ui:'));
    expect(find.text('最终值：启用 · 项目默认'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
