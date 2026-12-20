import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/architecture_board_operation_editor.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/workbench_appearance.dart';
import 'package:prototype_builder_app/workbench_input.dart';
import 'package:prototype_domain/prototype_domain.dart';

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
      final input = theme.inputDecorationTheme;
      final fill = WidgetStateProperty.resolveAs(
        input.fillColor!,
        <WidgetState>{},
      );
      final dialog = theme.dialogTheme.backgroundColor!;
      for (final text in [
        input.helperStyle!,
        input.hintStyle!,
        input.errorStyle!,
        WidgetStateProperty.resolveAs(input.floatingLabelStyle!, {
          WidgetState.focused,
        }),
        WidgetStateProperty.resolveAs(input.labelStyle!, <WidgetState>{}),
      ]) {
        expect(_contrast(text.color!, fill), greaterThanOrEqualTo(4.5));
        expect(_contrast(text.color!, dialog), greaterThanOrEqualTo(4.5));
      }
      for (final border in [
        input.enabledBorder!,
        input.focusedBorder!,
        input.errorBorder!,
        input.focusedErrorBorder!,
      ]) {
        expect(
          _contrast(border.borderSide.color, fill),
          greaterThanOrEqualTo(3),
        );
        expect(
          _contrast(border.borderSide.color, dialog),
          greaterThanOrEqualTo(3),
        );
      }
      for (final (ink, background) in [
        (scheme.onPrimary, scheme.primary),
        (scheme.primary, scheme.primaryContainer),
        (scheme.onSurfaceVariant, scheme.primaryContainer),
        (scheme.secondary, scheme.secondaryContainer),
        (scheme.tertiary, scheme.tertiaryContainer),
        (scheme.error, scheme.errorContainer),
        (scheme.onSecondaryContainer, scheme.secondaryContainer),
      ]) {
        expect(_contrast(ink, background), greaterThanOrEqualTo(4.5));
      }
      final button = theme.filledButtonTheme.style!;
      const disabled = {WidgetState.disabled};
      expect(
        _contrast(
          button.foregroundColor!.resolve(disabled)!,
          button.backgroundColor!.resolve(disabled)!,
        ),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('${brightness.name} 新增契约标出待填、待选，补齐后保存真实输入', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      OperationContract? saved;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildWorkbenchTheme(brightness),
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );
      final context = tester.element(find.byType(Scaffold));
      editBoardOperation(context, null, (edit) {
        saved = OperationContract.read(
          (edit as SaveOperationContract).protocol,
        );
      });
      await tester.pumpAndSettle();
      Finder field(String id) => find.byKey(ValueKey('board-operation-$id'));
      final save = find.byKey(const ValueKey('board-port-save'));
      expect(find.text('待填写'), findsNWidgets(3));
      expect(find.text('待选择'), findsOneWidget);
      expect(
        find.descendant(
          of: field('semantics'),
          matching: find.byIcon(Icons.arrow_drop_down),
        ),
        findsOneWidget,
      );
      expect(
        _contrast(context.workbenchWarning, context.workbenchPending),
        greaterThanOrEqualTo(4.5),
      );
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved, isNull);
      final notice = find.byType(WorkbenchNotice);
      expect(notice.hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(notice).dy,
        lessThan(tester.getTopLeft(save).dy),
      );
      for (final (id, value) in [
        ('id', 'protocol.read'),
        ('name', '读取'),
        ('operation', 'read'),
      ]) {
        await tester.ensureVisible(field(id));
        await tester.enterText(field(id), value);
        await tester.pumpAndSettle();
      }
      expect(find.text('待填写'), findsNothing);
      expect(notice, findsNothing);
      await tester.ensureVisible(field('semantics'));
      await tester.pumpAndSettle();
      await tester.tap(field('semantics'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('只读查询').last);
      await tester.pumpAndSettle();
      expect(find.text('待选择'), findsNothing);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved!.id, 'protocol.read');
      expect(saved!.semantics, ServiceOperationSemantics.readOnly);
      expect(saved!.operation, 'read');
      expect(saved!.request, isEmpty);
      expect(tester.takeException(), isNull);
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
