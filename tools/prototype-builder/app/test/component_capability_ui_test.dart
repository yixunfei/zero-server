import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/quick_start_panel.dart';

void main() {
  testWidgets('quick start exposes component chips and preserves selection', (
    tester,
  ) async {
    QuickStartRequest? changed;
    tester.view.physicalSize = const Size(1280, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: QuickStartPanel(
                initialRequest: const QuickStartRequest(
                  archetype: GameArchetype.turnBasedRoom,
                  scale: ArchitectureScale.singleRegion,
                  includePersistence: true,
                  deriveDefaultComponents: false,
                ),
                onChanged: (value) => changed = value,
                onApply: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('通用组件'), findsWidgets);
    expect(find.text('PostgreSQL'), findsOneWidget);
    final chip = find.text('PostgreSQL').first;
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(changed, isNotNull);
    expect(changed!.components, contains('component.postgres'));
    expect(changed!.deriveDefaultComponents, isFalse);
  });

  testWidgets('business capability cards expose the new player module', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: QuickStartPanel(
              initialRequest: const QuickStartRequest(
                archetype: GameArchetype.turnBasedRoom,
                scale: ArchitectureScale.singleRegion,
                includePersistence: true,
              ),
              onChanged: (_) {},
              onApply: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('业务模块'), findsOneWidget);
    expect(find.text('玩家档案'), findsOneWidget);
    expect(find.text('背包与物品'), findsOneWidget);
  });
}
