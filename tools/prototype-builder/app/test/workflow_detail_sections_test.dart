import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/workflow.dart';
import 'package:prototype_builder_app/workflow_detail_sections.dart';

void main() {
  testWidgets('one editor is active and advanced details open on demand', (
    tester,
  ) async {
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkflowDetailSections(
            stage: workflowStepById('capabilities'),
            onDetailSelected: (value) => selected = value,
            detailBuilder: (detail) => Text('编辑器:${detail.id}'),
          ),
        ),
      ),
    );
    expect(find.text('编辑器:business'), findsOneWidget);
    expect(find.text('编辑器:communication'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('workflow-detail-communication')),
    );
    await tester.pump();
    expect(selected, 'communication');
    expect(find.text('编辑器:business'), findsNothing);
    expect(find.text('编辑器:communication'), findsOneWidget);
  });

  testWidgets('diagnostic target opens its exact editor on an existing stage', (
    tester,
  ) async {
    Widget view(String? target) => MaterialApp(
      home: Scaffold(
        body: WorkflowDetailSections(
          stage: workflowStepById('roles'),
          selectedDetailId: target,
          onDetailSelected: (_) {},
          detailBuilder: (detail) => Text('编辑器:${detail.id}'),
        ),
      ),
    );
    await tester.pumpWidget(view(null));
    expect(find.text('编辑器:roles'), findsOneWidget);
    await tester.pumpWidget(view('deployment'));
    expect(find.text('编辑器:deployment'), findsOneWidget);
    expect(find.text('编辑器:roles'), findsNothing);
    await tester.pumpWidget(view('unknown-old-step'));
    expect(find.text('编辑器:roles'), findsOneWidget);
  });
}
