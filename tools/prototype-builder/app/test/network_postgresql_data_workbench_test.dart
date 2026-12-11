import 'requirements_progressive_helpers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/workflow_chrome.dart';
import 'package:prototype_builder_app/network_probe_editor.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  testWidgets(
    'PostgreSQL data combination preserves choices and rejects UDP/KCP',
    (tester) async {
      List<String>? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NetworkProbeEditor(
              blueprint: const BlueprintDocument(
                project: ProjectSpec(id: 'monitor', name: 'Monitor'),
              ),
              onApply: (_) {},
              onPostgresqlData: (value) => selected = value,
            ),
          ),
        ),
      );
      final action = find.widgetWithText(
        OutlinedButton,
        '添加TCP/WebSocket业务与PostgreSQL文档组合',
      );
      await tester.tap(find.text('WebSocket'));
      await tester.pump();
      await tester.tap(action);
      expect(selected, ['tcp']);
      for (final transport in ['UDP', 'KCP']) {
        await tester.tap(find.text(transport));
        await tester.pump();
        expect(tester.widget<OutlinedButton>(action).onPressed, isNull);
        await tester.tap(find.text(transport));
        await tester.pump();
      }
    },
  );
  testWidgets(
    'workbench explicitly adds network and PostgreSQL data combination',
    (tester) async {
      await tester.pumpWidget(const PrototypeBuilderApp());
      await openPrototypeExamples(tester);
      await tester.pumpAndSettle();
      final action = find.text('添加TCP/WebSocket业务与PostgreSQL文档组合');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      final sidebar = find.byType(WorkbenchSidebar);
      final list = find.descendant(
        of: sidebar,
        matching: find.byType(ListView),
      );
      for (var i = 0; i < 14; i++) {
        final target = find.descendant(
          of: sidebar,
          matching: find.text('审查与生成'),
        );
        if (target.evaluate().isNotEmpty) {
          await tester.ensureVisible(target.first);
          await tester.tap(target.first);
          await tester.pumpAndSettle();
          expect(find.textContaining('业务与PostgreSQL文档'), findsWidgets);
          return;
        }
        await tester.drag(list, const Offset(0, -260));
        await tester.pumpAndSettle();
      }
      fail('组合审查不可见');
    },
  );
}
