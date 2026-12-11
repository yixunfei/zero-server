import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_builder_app/config_csv_editor.dart';

void main() {
  const empty = BlueprintDocument(
    project: ProjectSpec(id: 'config', name: 'Config'),
  );
  Future<void> show(
    WidgetTester tester,
    ValueChanged<ConfigCsvSchema> apply, {
    BlueprintDocument b = empty,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ConfigCsvEditor(blueprint: b, onApply: apply),
          ),
        ),
      ),
    );
    await tester.tap(find.text('游戏配置表'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'table field key reference editing and save reload use shared rules',
    (tester) async {
      ConfigCsvSchema? saved;
      await show(tester, (s) => saved = s);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'categories');
      await tester.enterText(fields.at(1), 'categories.csv');
      await tester.enterText(fields.at(13), 'config.categories');
      await tester.ensureVisible(find.byKey(const Key('apply-config-schema')));
      await tester.tap(find.byKey(const Key('apply-config-schema')));
      await tester.pumpAndSettle();
      expect(saved, isNotNull);
      expect(saved!.tables.first.name, 'categories');
      expect(saved!.tables[1].fields[1].target, 'config.categories');
      final blueprint = const ConfigCsvRequirementUseCase().apply(
        empty,
        saved!,
      );
      final roundtrip = BlueprintDocument.fromJson(
        jsonDecode(jsonEncode(blueprint.toJson())),
      );
      expect(ConfigCsvPlan.resolve(roundtrip).blockers, isEmpty);
    },
  );
  testWidgets(
    'error locates invalid primary; import JSON supports other schema',
    (tester) async {
      ConfigCsvSchema? saved;
      await show(tester, (s) => saved = s);
      await tester.enterText(find.byType(TextFormField).at(2), 'absent');
      await tester.ensureVisible(find.byKey(const Key('apply-config-schema')));
      await tester.tap(find.byKey(const Key('apply-config-schema')));
      await tester.pumpAndSettle();
      expect(saved, isNull);
      expect(find.textContaining('tables[0].primary'), findsOneWidget);
      await tester.ensureVisible(find.text('导入 / 复制 schema'));
      await tester.tap(find.text('导入 / 复制 schema'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('config-schema-json')),
        '{"tables":[{"name":"levels","file":"levels.csv","primary":"key","fields":[{"name":"key","type":"string"}]}]}',
      );
      await tester.tap(find.text('载入草稿'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('apply-config-schema')));
      await tester.tap(find.byKey(const Key('apply-config-schema')));
      await tester.pumpAndSettle();
      expect(saved!.tables.single.name, 'levels');
    },
  );
}
