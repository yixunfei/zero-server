import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/config_monitor_editor.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  testWidgets(
    'explicit selector disables unused schema and emits selected profile',
    (tester) async {
      const empty = BlueprintDocument(
        project: ProjectSpec(id: 'test', name: 'Test'),
      );
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ConfigMonitorEditor(
                blueprint: empty,
                onApply: (profile, config, monitor) {
                  selected = profile;
                  expect(
                    ConfigCsvPlan.resolve(
                      switchConfigMonitor(empty, profile, config, monitor),
                    ).blockers,
                    isEmpty,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('启动配置与本机监控'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('仅CSV启动配置').last);
      await tester.pumpAndSettle();
      expect(find.text('JVM监控 schema JSON'), findsNothing);
      await tester.ensureVisible(find.text('应用所选能力'));
      await tester.tap(find.text('应用所选能力'));
      await tester.pumpAndSettle();
      expect(selected, configCsvProfileId);
      expect(tester.takeException(), isNull);
    },
  );
}
