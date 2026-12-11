import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_builder_app/runtime_boundary_editor.dart';

void main() {
  testWidgets('旧玩法字段默认折叠，显式编辑保留框架边界', (tester) async {
    var boundary = RuntimeBoundary.localOnline().copyWith(
      onlineCapabilities: {OnlineCapability.statePush},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: RuntimeBoundaryEditor(
                blueprint: BlueprintDocument(
                  project: const ProjectSpec(id: 'custom', name: '自定义'),
                  extensions: {RuntimeBoundary.extensionKey: boundary.toJson()},
                ),
                onChanged: (value) => setState(() => boundary = value),
              ),
            ),
          ),
        ),
      ),
    );
    final field = find.byType(DropdownButtonFormField<GameplayLocation>);
    expect(field, findsNothing);
    final legacy = find.text('已有蓝图需求与兼容选项');
    await tester.ensureVisible(legacy);
    await tester.tap(legacy);
    await tester.pumpAndSettle();
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('服务器').last);
    await tester.pumpAndSettle();
    expect(boundary.gameplay, GameplayLocation.server);
    expect(boundary.state, StateBoundary.split);
    expect(boundary.networkRequired, isTrue);
    expect(boundary.roomRequired, isFalse);
    expect(boundary.playersMutuallyVisible, isFalse);
    expect(boundary.deployment, ServerDeployment.singleProcess);
    expect(boundary.onlineCapabilities, {OnlineCapability.statePush});
    expect(find.text('框架运行边界'), findsOneWidget);
  });

  testWidgets('选择本地联网不自动开房间，切离线保留需求并定位冲突', (tester) async {
    var blueprint = const BlueprintDocument(
      project: ProjectSpec(id: 'new', name: '新建'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: RuntimeBoundaryEditor(
                blueprint: blueprint,
                onChanged: (value) => setState(() {
                  blueprint = BlueprintDocument(
                    project: blueprint.project,
                    extensions: {RuntimeBoundary.extensionKey: value.toJson()},
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('尚未指定'), findsOneWidget);
    await tester.tap(find.text('本地与远端协同'));
    await tester.pumpAndSettle();
    final initial = RuntimeBoundary.read(blueprint.extensions)!;
    expect(initial.roomRequired, isFalse);
    expect(initial.playersMutuallyVisible, isFalse);
    expect(initial.networkRequired, isTrue);
    final legacy = find.text('已有蓝图需求与兼容选项');
    await tester.ensureVisible(legacy);
    await tester.tap(legacy);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('聊天'));
    await tester.tap(find.text('聊天'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('仅本地运行'));
    await tester.tap(find.text('仅本地运行'));
    await tester.pumpAndSettle();
    final revised = RuntimeBoundary.read(blueprint.extensions)!;
    expect(revised.onlineCapabilities, {OnlineCapability.chat});
    expect(revised.deployment, ServerDeployment.none);
    expect(find.textContaining('已选择在线辅助能力，需要联网'), findsOneWidget);
  });
}
