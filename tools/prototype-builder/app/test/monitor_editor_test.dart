import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_builder_app/monitor_editor.dart';

/// 真实控件编辑、拒绝非法草稿和保存重开。
void main() {
  const empty = BlueprintDocument(
    project: ProjectSpec(id: 'monitor', name: 'Monitor'),
  );
  testWidgets('draft applies shared schema and saved blueprint reopens', (
    tester,
  ) async {
    MonitorSchema? saved;
    Future<void> show(BlueprintDocument b) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MonitorEditor(
                key: ValueKey(b),
                blueprint: b,
                onApply: (s) => saved = s,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('本机 JVM 监控'));
      await tester.pumpAndSettle();
    }

    await show(empty);
    final field = find.byKey(const Key('monitor-schema-json'));
    await tester.enterText(
      field,
      '{"sampleIntervalMillis":2500,"heapWarningRatio":0.9,"alertHoldSeconds":5}',
    );
    expect(saved, isNull);
    await tester.ensureVisible(find.byKey(const Key('apply-monitor-schema')));
    await tester.tap(find.byKey(const Key('apply-monitor-schema')));
    await tester.pumpAndSettle();
    expect(saved!.sampleIntervalMillis, 2500);
    final b = const MonitorRequirementUseCase().apply(empty, saved!);
    final reopened = BlueprintDocument.fromJson(
      jsonDecode(jsonEncode(b.toJson())),
    );
    expect(MonitorPlan.resolve(reopened).blockers, isEmpty);
    await show(reopened);
    expect(tester.widget<TextField>(field).controller!.text, contains('2500'));
    await tester.enterText(
      field,
      '{"sampleIntervalMillis":1,"token":"private-canary"}',
    );
    saved = null;
    await tester.ensureVisible(find.byKey(const Key('apply-monitor-schema')));
    await tester.tap(find.byKey(const Key('apply-monitor-schema')));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(find.byKey(const Key('monitor-schema-error')), findsOneWidget);
    expect(
      tester
          .widget<SelectableText>(find.byKey(const Key('monitor-schema-error')))
          .data,
      isNot(contains('private-canary')),
    );
  });
}
