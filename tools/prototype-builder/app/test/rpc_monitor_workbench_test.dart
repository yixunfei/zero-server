import 'requirements_progressive_helpers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/workflow_chrome.dart';

void main() {
  testWidgets('workbench explicitly adds RPC and monitor combination', (
    tester,
  ) async {
    await tester.pumpWidget(const PrototypeBuilderApp());
    await openPrototypeExamples(tester);
    await tester.pumpAndSettle();
    final action = find.text('添加认证 Kafka 查询与 JVM 监控组合');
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
        expect(find.textContaining('认证 Kafka 查询与本机 JVM 监控'), findsWidgets);
        return;
      }
      await tester.drag(list, const Offset(0, -260));
      await tester.pumpAndSettle();
    }
    fail('组合审查不可见');
  });
}
