import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_builder_app/config_operations_editor.dart';

void main() {
  testWidgets(
    'two schemas validate atomically and reopen without losing draft',
    (tester) async {
      const empty = BlueprintDocument(
        project: ProjectSpec(id: 'config-ops', name: 'Config'),
      );
      BlueprintDocument? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ConfigOperationsEditor(
                blueprint: empty,
                onApply: (c, o) =>
                    saved = const ConfigOperationsRequirementUseCase().apply(
                      empty,
                      c,
                      o,
                    ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('配置在线重载与运维组合'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '{"monitor":null}');
      await tester.ensureVisible(find.text('应用配置运维组合'));
      await tester.tap(find.text('应用配置运维组合'));
      await tester.pumpAndSettle();
      expect(saved, isNull);
      expect(find.byType(SelectableText), findsOneWidget);
      await tester.enterText(
        find.byType(TextField).last,
        '{"monitor":{"sampleIntervalMillis":2500}}',
      );
      await tester.ensureVisible(find.text('应用配置运维组合'));
      await tester.tap(find.text('应用配置运维组合'));
      await tester.pumpAndSettle();
      expect(
        ConfigOperationsPlan.resolve(saved!).operations!.sampleIntervalMillis,
        2500,
      );
      final reopened = BlueprintDocument.fromJson(
        jsonDecode(jsonEncode(saved!.toJson())),
      );
      expect(ConfigOperationsPlan.resolve(reopened).blockers, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
