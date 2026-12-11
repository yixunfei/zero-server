import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_wizard/main.dart';

import '../test/widget_test.dart' show FakeSettingsStore, FakeWizardClient;

/// Local visual verification with Java fixtures under prototype-wizard/target.
/// Run: flutter test tool/capture_wizard_preview.dart
void main() {
  testWidgets('capture desktop and narrow configuration previews',
      (tester) async {
    final schema = jsonDecode(
            File('../prototype-wizard/target/schema-preview.json').readAsStringSync())
        as List;
    final plan = jsonDecode(
            File('../prototype-wizard/target/plan-preview.json').readAsStringSync())
        as Map<String, dynamic>;
    final font = FontLoader('WizardPreview');
    font.addFont(Future.value(ByteData.sublistView(
        File('C:/Windows/Fonts/msyh.ttc').readAsBytesSync())));
    await font.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final mono = FontLoader('monospace');
    mono.addFont(Future.value(ByteData.sublistView(
        File('C:/Windows/Fonts/consola.ttf').readAsBytesSync())));
    await mono.load();
    final boundary = GlobalKey();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 1080);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
            fontFamily: 'WizardPreview',
            colorScheme:
                ColorScheme.fromSeed(seedColor: const Color(0xff216c5b)),
            scaffoldBackgroundColor: const Color(0xfffafbf9),
            dividerColor: const Color(0xffdce2dd),
            useMaterial3: true),
        home: WizardPage(
            settingsStore: FakeSettingsStore(),
            clientFactory: (_) => _PreviewClient(schema, plan)),
      ),
    ));
    await tester.pumpAndSettle();
    final navigation = find.widgetWithText(ListTile, '热更新');
    await tester.ensureVisible(navigation);
    await tester.tap(navigation);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('option-config-watch')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await capture(tester, boundary, 'hot-update-desktop');
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await capture(tester, boundary, 'hot-update-narrow');
    await tester.drag(find.byKey(const ValueKey('question-hot-update')),
        const Offset(0, -650));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await capture(tester, boundary, 'hot-update-narrow-configuration');
    tester.view.physicalSize = const Size(1440, 1080);
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看生成计划'));
    await tester.pumpAndSettle();
    expect(find.text('待补全能力'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await capture(tester, boundary, 'blocked-plan-desktop');
  });
}

/// Writes only the current rendered frame to the ignored local preview folder.
Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final picture = await boundary.toImage();
    final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory('../prototype-wizard/target/ui-preview')
      ..createSync(recursive: true);
    File('${directory.path}/$name.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
    picture.dispose();
  });
}

/// Uses the exact Java schema and plan without starting a service or generation.
class _PreviewClient extends FakeWizardClient {
  final List<dynamic> schema;
  final Map<String, dynamic> plan;
  _PreviewClient(this.schema, this.plan);
  @override
  Future<List<dynamic>> loadSchema() async => schema;
  @override
  Future<Map<String, dynamic>> createPlan(Map<String, dynamic> request) async =>
      plan;
}
