import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/blueprint_file_actions.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/workflow_chrome.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

class _MemoryStore implements BlueprintStorePort {
  @override
  Future<BlueprintDocument?> load(String id) async => null;

  @override
  Future<void> save(BlueprintDocument blueprint) async {}
}

class _FixedFilePicker implements BlueprintFilePickerPort {
  String? openPath;
  String? savePath;

  @override
  Future<String?> chooseBlueprintToOpen() async => openPath;

  @override
  Future<String?> chooseJsonToSave(String suggestedName) async => savePath;

  @override
  Future<String?> chooseOutputDirectory() async => savePath;
  @override
  Future<String?> chooseRepositoryDirectory() async => null;
}

class _MemoryFiles implements JsonFileAccessPort {
  final contents = <String, String>{};
  var writes = 0;

  @override
  Future<String> read(String path) async => contents[path]!;

  @override
  Future<void> write(String path, String value) async {
    writes++;
    contents[path] = value;
  }
}

void main() {
  testWidgets(
    'blueprint picker buttons preserve the active editor',
    (tester) async {
      tester.view.physicalSize = const Size(1450, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        PrototypeBuilderApp(
          fileActions: BlueprintFileActions(
            store: _MemoryStore(),
            filePicker: _FixedFilePicker(),
          ),
        ),
      );
      final projectName = find.widgetWithText(TextField, '项目名称');
      await tester.enterText(projectName, '当前设计');
      await tester.pump();
      final editor = tester.widget<EditableText>(
        find.descendant(of: projectName, matching: find.byType(EditableText)),
      );
      expect(editor.focusNode.hasPrimaryFocus, isTrue);

      for (final trigger in [find.byTooltip('导入蓝图 JSON'), find.text('打开蓝图')]) {
        await tester.tap(trigger, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(editor.focusNode.hasPrimaryFocus, isTrue);
        expect(editor.controller.text, '当前设计');
      }
    },
    variant: TargetPlatformVariant({TargetPlatform.windows}),
  );

  test('import and export share the persistence safety boundary', () async {
    final picker = _FixedFilePicker()
      ..openPath = 'unsafe.json'
      ..savePath = 'existing.json';
    final files = _MemoryFiles()..contents['existing.json'] = '用户原文件';
    final actions = BlueprintFileActions(
      store: _MemoryStore(),
      filePicker: picker,
      files: files,
    );
    const unsafe = BlueprintDocument(
      project: ProjectSpec(id: 'unsafe', name: '不得写盘'),
      repositories: [
        RepositorySpec(
          id: 'unsafe.repo',
          url: 'https://user:dummy@repo.invalid',
        ),
      ],
    );
    files.contents['unsafe.json'] = jsonEncode(unsafe.toJson());
    await expectLater(
      actions.importBlueprint(),
      throwsA(isA<BlueprintSchemaException>()),
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: unsafe, catalog: builtInCatalog()),
    );
    await expectLater(
      actions.exportBlueprint(unsafe, plan),
      throwsA(isA<BlueprintSchemaException>()),
    );
    expect(files.writes, 0);
    expect(files.contents['existing.json'], '用户原文件');
  });

  test(
    'uses real disk access for catalog and blueprint export/import',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'prototype-file-actions-',
      );
      try {
        final picker = _FixedFilePicker();
        final actions = BlueprintFileActions(
          store: _MemoryStore(),
          filePicker: picker,
        );
        final catalogPath = '${root.path}/catalog.json';
        picker.savePath = catalogPath;

        expect(await actions.exportCatalog(builtInCatalog()), isTrue);
        final catalog = CatalogCodec().decode(
          await File(catalogPath).readAsString(),
        );
        expect(catalog.categories, hasLength(22));
        expect(catalog.configurationFields, hasLength(242));

        const blueprint = BlueprintDocument(
          project: ProjectSpec(id: 'disk-roundtrip', name: 'Disk roundtrip'),
        );
        final blueprintPath = '${root.path}/blueprint.json';
        picker.savePath = blueprintPath;
        final plan = const PrototypeComposer().compose(
          CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
        );
        expect(await actions.exportBlueprint(blueprint, plan), isTrue);

        picker.openPath = blueprintPath;
        final imported = await actions.importBlueprint();
        expect(imported?.project.name, 'Disk roundtrip');
        expect(
          plan.generation.files.map((file) => file.path),
          contains('verification/minimal-protocol-client-plan.json'),
        );
      } finally {
        await root.delete(recursive: true);
      }
    },
  );

  for (final failure in ['oversize', 'encoding', 'missing']) {
    testWidgets('failed $failure import keeps the current unsaved design', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1450, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('zero-import-failure-'),
      ))!;
      final input = File('${root.path}/input.json');
      try {
        await tester.runAsync(() async {
          if (failure == 'oversize') {
            await input.writeAsBytes(
              Uint8List(BlueprintFileReader.maximumBytes + 1),
            );
          } else if (failure == 'encoding') {
            await input.writeAsBytes([...utf8.encode('private-payload'), 0x80]);
          }
        });
        await tester.pumpWidget(
          PrototypeBuilderApp(
            fileActions: BlueprintFileActions(
              store: _MemoryStore(),
              filePicker: _FixedFilePicker()..openPath = input.path,
            ),
          ),
        );
        final name = find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == '项目名称',
        );
        await tester.enterText(name, '需要保留的当前设计');
        await tester.pump();
        final before = tester
            .widget<WorkbenchHeader>(find.byType(WorkbenchHeader))
            .blueprint;
        final button = tester.widget<IconButton>(
          find.byWidgetPredicate(
            (widget) => widget is IconButton && widget.tooltip == '导入蓝图 JSON',
          ),
        );
        // 等待真实导入按钮的异步操作，避免把 tap 完成误认为读盘结束。
        await tester.runAsync(
          () => (button.onPressed as Future<void> Function())(),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<WorkbenchHeader>(find.byType(WorkbenchHeader))
              .blueprint,
          same(before),
        );
        expect(before.project.name, '需要保留的当前设计');
        expect(find.textContaining('导入失败：'), findsOneWidget);
        if (failure != 'missing') {
          expect(
            find.textContaining(failure == 'oversize' ? '4 MiB' : 'UTF-8'),
            findsOneWidget,
          );
        }
        expect(find.textContaining('private-payload'), findsNothing);
        expect(find.text('替换未保存的设计？'), findsNothing);
        expect(find.textContaining('已导入蓝图'), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() => root.delete(recursive: true));
      }
    });
  }
}
