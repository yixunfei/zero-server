import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_builder_app/operations_editor.dart';

/// 真实控件编辑、拒绝非法草稿和保存重开。
void main() {
  const empty = BlueprintDocument(
    project: ProjectSpec(id: 'monitor', name: 'Monitor'),
  );
  testWidgets('draft applies shared schema and saved blueprint reopens', (
    tester,
  ) async {
    LocalOperationsSchema? saved;
    Future<void> show(BlueprintDocument b) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LocalOperationsEditor(
                key: ValueKey(b),
                blueprint: b,
                onApply: (s) => saved = s,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('本机运维组合'));
      await tester.pumpAndSettle();
    }

    await show(empty);
    final field = find.byType(TextField);
    await tester.enterText(
      field,
      '{"gm":{"httpPort":12345},"monitor":{"sampleIntervalMillis":2500,"heapWarningRatio":0.9,"alertHoldSeconds":5}}',
    );
    expect(saved, isNull);
    await tester.ensureVisible(find.text('应用组合'));
    await tester.tap(find.text('应用组合'));
    await tester.pumpAndSettle();
    expect(saved!.sampleIntervalMillis, 2500);
    final b = const LocalOperationsRequirementUseCase().apply(empty, saved!);
    final reopened = BlueprintDocument.fromJson(
      jsonDecode(jsonEncode(b.toJson())),
    );
    expect(LocalOperationsPlan.resolve(reopened).blockers, isEmpty);
    await show(reopened);
    expect(tester.widget<TextField>(field).controller!.text, contains('2500'));
    await tester.enterText(field, '{"monitor":null,"token":"private-canary"}');
    saved = null;
    await tester.ensureVisible(find.text('应用组合'));
    await tester.tap(find.text('应用组合'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(find.byType(SelectableText), findsOneWidget);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      isNot(contains('private-canary')),
    );
  });
}
