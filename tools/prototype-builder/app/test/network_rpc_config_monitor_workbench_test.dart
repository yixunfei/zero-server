import 'requirements_progressive_helpers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/workflow_chrome.dart';
import 'package:prototype_builder_app/network_config_monitor_editor.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_application/prototype_application.dart';

void main() {
  testWidgets('schema, transport choice, invalid input and draft reload', (
    tester,
  ) async {
    List<String>? selected;
    ConfigCsvSchema? applied;
    const blueprint = BlueprintDocument(
      project: ProjectSpec(id: 'config', name: 'Config'),
    );
    Future<void> show(BlueprintDocument b) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: NetworkConfigMonitorEditor(
              target: NetworkConfigMonitorTarget.rpcQuery,
              blueprint: b,
              onApply: (t, s, m) {
                selected = t;
                applied = s;
              },
            ),
          ),
        ),
      ),
    );
    await show(blueprint);
    await tester.tap(find.text('配置、异步RPC与JVM监控'));
    await tester.pumpAndSettle();
    final action = find.widgetWithText(FilledButton, '应用配置RPC监控组合');
    await tester.tap(find.text('WebSocket查询业务'));
    await tester.ensureVisible(action);
    await tester.tap(action);
    expect(selected, ['tcp']);
    expect(applied!.tables, isNotEmpty);
    await tester.enterText(
      find.widgetWithText(TextField, '业务启动配置 schema JSON'),
      '{}',
    );
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pump();
    expect(find.byType(SelectableText), findsOneWidget);
    await show(
      const NetworkRpcConfigMonitorRequirementUseCase().apply(
        blueprint,
        ['websocket'],
        ConfigCsvSchema.parse(configCsvExample),
        MonitorSchema.parse('{}'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('蓝图已变化；请重新载入或应用草稿。'), findsOneWidget);
    final reload = find.text('重新载入组合配置');
    await tester.ensureVisible(reload);
    await tester.tap(reload);
    await tester.pump();
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'TCP查询业务'))
          .selected,
      isFalse,
    );
    await tester.tap(find.text('WebSocket查询业务'));
    await tester.pump();
    expect(tester.widget<FilledButton>(action).onPressed, isNull);
  });
  testWidgets('workbench explicitly adds configured business combination', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await openPrototypeExamples(tester);
    await tester.pumpAndSettle();
    final tile = find.text('配置、异步RPC与JVM监控');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    final action = find.text('应用配置RPC监控组合');
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    final sidebar = find.byType(WorkbenchSidebar);
    final list = find.descendant(of: sidebar, matching: find.byType(ListView));
    for (var i = 0; i < 14; i++) {
      final target = find.descendant(of: sidebar, matching: find.text('审查与生成'));
      if (target.evaluate().isNotEmpty) {
        await tester.ensureVisible(target.first);
        await tester.tap(target.first);
        await tester.pumpAndSettle();
        expect(find.textContaining('CSV配置、异步网络RPC与认证JVM监控'), findsWidgets);
        return;
      }
      await tester.drag(list, const Offset(0, -260));
      await tester.pumpAndSettle();
    }
    fail('组合审查不可见');
  });
}
