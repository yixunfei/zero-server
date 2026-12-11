import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/workbench_appearance.dart';

void main() {
  test('重开本机偏好时恢复主题并对无效值跟随系统', () async {
    final root = await Directory.systemTemp.createTemp('prototype-appearance-');
    final store = WorkbenchAppearanceStore(root);
    addTearDown(() async {
      if (await store.file.exists()) await store.file.delete();
      await root.delete();
    });
    expect(await store.load(), ThemeMode.system);
    await store.save(ThemeMode.dark);
    expect(await WorkbenchAppearanceStore(root).load(), ThemeMode.dark);
    await store.file.writeAsString('unknown');
    expect(await WorkbenchAppearanceStore(root).load(), ThemeMode.system);
  });

  for (final brightness in Brightness.values) {
    test('${brightness.name} 正文和焦点边框达到对比度目标', () {
      final theme = buildWorkbenchTheme(brightness);
      final scheme = theme.colorScheme;
      expect(
        _contrast(scheme.onSurface, scheme.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(scheme.onSurfaceVariant, scheme.surfaceContainerHigh),
        greaterThanOrEqualTo(4.5),
      );
      final focused =
          theme.inputDecorationTheme.focusedBorder!.borderSide.color;
      expect(
        _contrast(focused, scheme.surfaceContainerHigh),
        greaterThanOrEqualTo(3),
      );
    });
  }

  testWidgets('跟随系统并可即时切换，保留在编蓝图和撤销历史', (tester) async {
    tester.view.physicalSize = const Size(1300, 920);
    tester.view.devicePixelRatio = 1;
    final platform = tester.binding.platformDispatcher;
    platform.platformBrightnessTestValue = Brightness.dark;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const PrototypeBuilderApp());
    final board = find.byType(ArchitectureBoard);
    Brightness brightness() => Theme.of(tester.element(board)).brightness;
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('从空白开始'));
    await tap(find.byKey(const ValueKey('board-empty-add-server')));
    final snapshot = tester.widget<ArchitectureBoard>(board).snapshot;
    expect(brightness(), Brightness.dark);
    await tap(find.byKey(const ValueKey('workbench-appearance')));
    await tap(find.byKey(const ValueKey('workbench-appearance:light')));
    expect(brightness(), Brightness.light);
    expect(tester.widget<ArchitectureBoard>(board).snapshot, snapshot);
    expect(tester.widget<ArchitectureBoard>(board).canUndo, isTrue);

    await tap(find.byKey(const ValueKey('workbench-appearance')));
    await tap(find.byKey(const ValueKey('workbench-appearance:system')));
    expect(brightness(), Brightness.dark);
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.light);
    await tap(find.byKey(const ValueKey('workbench-appearance')));
    await tap(find.byKey(const ValueKey('workbench-appearance:dark')));
    expect(brightness(), Brightness.dark);
    expect(tester.widget<ArchitectureBoard>(board).snapshot, snapshot);
    expect(tester.takeException(), isNull);
  });
}

double _contrast(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return a >= b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
}
