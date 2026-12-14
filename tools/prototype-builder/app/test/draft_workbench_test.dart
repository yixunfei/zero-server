import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitResponse;
import 'package:prototype_application/prototype_application.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/blueprint_file_actions.dart';
import 'package:prototype_builder_app/draft_picker.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/project_requirements_step.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

class _Drafts implements BlueprintDraftStorePort {
  final documents = <String, BlueprintDocument>{};
  final damaged = <BlueprintDraftInfo>[];
  bool failLoad = false;
  int loads = 0;
  Completer<void>? pendingSave;
  int saves = 0;
  bool failSave = false;

  @override
  Future<List<BlueprintDraftInfo>> listDrafts() async => [
    for (final document in documents.values)
      BlueprintDraftInfo(id: document.project.id, name: document.project.name),
    ...damaged,
  ];
  @override
  Future<BlueprintDocument?> load(String id) async {
    loads++;
    if (failLoad) throw const BlueprintStoreException('读取失败，草稿原文件已保留。');
    return documents[id];
  }

  @override
  Future<void> save(BlueprintDocument blueprint) async {
    saves++;
    if (failSave) throw const BlueprintStoreException('写入失败');
    await pendingSave?.future;
    documents[blueprint.project.id] = blueprint;
  }
}

class _Picker implements BlueprintFilePickerPort {
  @override
  Future<String?> chooseBlueprintToOpen() async => 'import.json';
  @override
  Future<String?> chooseJsonToSave(String suggestedName) async => null;
  @override
  Future<String?> chooseOutputDirectory() async => null;
  @override
  Future<String?> chooseRepositoryDirectory() async => null;
}

class _Files implements JsonFileAccessPort {
  String input;
  _Files(this.input);
  @override
  Future<String> read(String path) async => input;
  @override
  Future<void> write(String path, String contents) async {}
}

BlueprintDocument _draft(String id, String name) => BlueprintDocument(
  project: ProjectSpec(id: id, name: name),
);
BlueprintDocument _current(WidgetTester tester) => tester
    .widget<ProjectRequirementsStep>(find.byType(ProjectRequirementsStep))
    .blueprint;

Future<void> _rename(WidgetTester tester, String value) async {
  final step = tester.widget<ProjectRequirementsStep>(
    find.byType(ProjectRequirementsStep),
  );
  final field = find.byWidgetPredicate(
    (widget) =>
        widget is TextField &&
        identical(widget.controller, step.nameController),
  );
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, String name) async {
  await tester.tap(find.byTooltip('打开草稿'));
  await tester.pumpAndSettle();
  expect(find.byType(DraftPickerDialog), findsOneWidget);
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
}

class _History implements WorkbenchHistory {
  final objects = <String, BlueprintDocument>{};
  @override
  Directory get root => throw UnimplementedError();
  @override
  Future<List<RecoveryEntry>> recoveries() async => [
    for (final obj in objects.entries)
      (
        slot: obj.key,
        name: obj.value.project.name,
        modified: DateTime(2026),
        digest: 'fixture',
      ),
  ];
  @override
  Future<BlueprintDocument> recover(RecoveryEntry entry) async =>
      objects[entry.slot]!;
  @override
  Future<void> forget(String slot, {String? expected}) async {
    objects.remove(slot);
  }

  @override
  Future<void> saveRecovery(String slot, BlueprintDocument document) async {
    objects[slot] = document;
  }

  @override
  Future<WriteReceipt?> receipt(String projectId) async => null;
  @override
  Future<void> saveReceipt(String projectId, WriteReceipt receipt) async {}
}

void main() {
  testWidgets('异常终止后单独恢复，另存成功才移除恢复来源，放弃退出清理本次修改', (tester) async {
    final history = _History();
    final store = _Drafts();
    Widget app() => PrototypeBuilderApp(
      fileActions: BlueprintFileActions(store: store, history: history),
    );
    await tester.pumpWidget(app());
    await _rename(tester, '原稿');
    await tester.tap(find.byTooltip('保存草稿'));
    await tester.pumpAndSettle();
    final original = store.documents.keys.single;
    await _rename(tester, '需要找回');
    await tester.pump(const Duration(seconds: 2));
    expect(history.objects.values.single.project.name, '需要找回');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await _open(tester, '需要找回');
    expect(_current(tester).project.id, isNot(original));
    expect(_current(tester).project.name, '需要找回');
    store.failSave = true;
    await tester.tap(find.byTooltip('保存草稿'));
    await tester.pumpAndSettle();
    expect(history.objects, isNotEmpty);
    store.failSave = false;
    await tester.tap(find.byTooltip('保存草稿'));
    await tester.pumpAndSettle();
    expect(store.documents.length, 2);
    expect(store.documents[original]!.project.name, '原稿');
    expect(history.objects, isEmpty);
    await _rename(tester, '准备放弃');
    await tester.pump(const Duration(seconds: 2));
    expect(history.objects, isNotEmpty);
    final exit = tester.binding.handleRequestAppExit();
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃更改'));
    await tester.pumpAndSettle();
    expect(await exit, AppExitResponse.exit);
    expect(history.objects, isEmpty);
  });

  testWidgets('焦点在名称字段时 Ctrl+S 写入当前设计，未改动时直接退出', (tester) async {
    final store = _Drafts();
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
    );
    await _rename(tester, '新项目名称');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(store.documents.values.single.project.name, '新项目名称');
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
    expect(store.saves, 1);
  });

  testWidgets(
    '画板的快捷键保留容量框的全选、粘贴与取消输入',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') return {'text': '96'};
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(
        PrototypeBuilderApp(
          fileActions: BlueprintFileActions(store: _Drafts()),
        ),
      );
      Finder key(String name) => find.byKey(ValueKey(name));
      Future<void> tap(String name) async {
        await tester.ensureVisible(key(name));
        await tester.tap(key(name));
        await tester.pumpAndSettle();
      }

      Future<void> shortcut(LogicalKeyboardKey key) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }

      await tap('runtime-example:localCaches');
      await tap('use-runtime-example');
      const field = 'cache-capacity:cache-fast';
      await tap(field);
      final input = tester.widget<TextField>(key(field)).controller!;
      await shortcut(LogicalKeyboardKey.keyA);
      expect(input.selection.textInside(input.text), '128');
      await shortcut(LogicalKeyboardKey.keyV);
      expect(input.text, '96');
      expect(tester.widget<Text>(key('draft-status')).data, contains('未应用'));
      await tap('cancel-cache-capacity:cache-fast');
      expect(input.text, '128');
      expect(
        tester.widget<Text>(key('draft-status')).data,
        isNot(contains('未应用')),
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('已应用的双缓存容量退出前写入完整草稿，重新读盘可恢复', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('exit-draft-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));
    final store = JsonFileBlueprintStore(root: root);
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
    );
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Finder key(String name) => find.byKey(ValueKey(name));
    await tap(key('runtime-example:localCaches'));
    await tap(key('use-runtime-example'));
    final id = tester
        .widget<ArchitectureBoard>(find.byType(ArchitectureBoard))
        .snapshot
        .blueprint
        .project
        .id;
    await tester.runAsync(() => tester.tap(find.text('保存草稿')));
    Future<void> waitSaved() async {
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
        if (tester.widget<Text>(key('draft-status')).data!.startsWith('已保存')) {
          return;
        }
      }
      fail('未完成草稿保存');
    }

    await waitSaved();
    Future<Object?> capacity() async {
      final doc = await tester.runAsync(
        () => JsonFileBlueprintStore(root: root).load(id),
      );
      return ServiceAssemblyPlan.resolve(doc!).localCacheModules
          .firstWhere((c) => c.spec.id == 'cache-fast')
          .configuration['runtime.cache.local.maxEntries']!
          .value;
    }

    expect(await capacity(), 128);
    await tester.enterText(key('cache-capacity:cache-fast'), '96');
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(key('draft-status')).data, contains('未应用'));
    await tap(key('apply-cache-capacity:cache-fast'));
    expect(tester.widget<Text>(key('draft-status')).data, contains('未保存'));
    final exiting = tester.binding.handleRequestAppExit();
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('保存并退出')));
    await waitSaved();
    expect(await exiting, AppExitResponse.exit);
    expect(await capacity(), 96);
  });

  testWidgets('退出时可取消、放弃，写入失败和保存中的新修改均保留窗口', (tester) async {
    final store = _Drafts();
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
    );
    await _rename(tester, '修改名称');
    Future<AppExitResponse> choose(String action) async {
      final result = tester.binding.handleRequestAppExit();
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      return result;
    }

    expect(await choose('取消'), AppExitResponse.cancel);
    store.failSave = true;
    expect(await choose('保存并退出'), AppExitResponse.cancel);
    expect(store.documents, isEmpty);
    store.failSave = false;
    store.pendingSave = Completer<void>();
    final result = tester.binding.handleRequestAppExit();
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存并退出'));
    await tester.pumpAndSettle();
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.cancel);
    await _rename(tester, '写入时又改名');
    store.pendingSave!.complete();
    await tester.pumpAndSettle();
    expect(await result, AppExitResponse.cancel);
    expect(await choose('放弃更改'), AppExitResponse.exit);
    expect(store.documents.values.single.project.name, '修改名称');
  });

  testWidgets(
    'a pending draft save excludes a second save and opening another draft',
    (tester) async {
      final store = _Drafts()
        ..documents['other'] = _draft('other', '其他项目')
        ..pendingSave = Completer<void>();
      await tester.pumpWidget(
        PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
      );
      await _rename(tester, '待保存的修改');
      final id = _current(tester).project.id;
      await tester.tap(find.byTooltip('保存草稿'));
      await tester.pump();
      await tester.tap(find.byTooltip('保存草稿'));
      await tester.pump();
      await tester.tap(find.byTooltip('打开草稿'));
      await tester.pumpAndSettle();
      expect(store.saves, 1);
      expect(find.byType(DraftPickerDialog), findsNothing);
      store.pendingSave!.complete();
      await tester.pumpAndSettle();
      expect(store.documents[id]?.project.name, '待保存的修改');
      await _open(tester, '其他项目');
      expect(_current(tester).project.id, 'other');
    },
  );

  testWidgets('opens a legacy draft and updates the same ID after editing', (
    tester,
  ) async {
    final store = _Drafts()..documents['new-game'] = _draft('new-game', '旧版草稿');
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
    );
    await _open(tester, '旧版草稿');
    expect(_current(tester).project.id, 'new-game');
    await _rename(tester, '继续开发的项目');
    await tester.tap(find.byTooltip('保存草稿'));
    await tester.pumpAndSettle();
    expect(store.documents.keys, ['new-game']);
    expect(store.documents['new-game']?.project.name, '继续开发的项目');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'opening a draft protects unsaved edits until replacement is chosen',
    (tester) async {
      final store = _Drafts()..documents['saved'] = _draft('saved', '已保存项目');
      await tester.pumpWidget(
        PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
      );
      final originalId = _current(tester).project.id;
      await _rename(tester, '未保存设计');
      await _open(tester, '已保存项目');
      expect(find.text('替换未保存的设计？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(_current(tester).project.id, originalId);
      expect(_current(tester).project.name, '未保存设计');
      await _open(tester, '已保存项目');
      await tester.tap(find.text('替换当前设计'));
      await tester.pumpAndSettle();
      expect(_current(tester).project.id, 'saved');
      expect(_current(tester).project.name, '已保存项目');
    },
  );

  testWidgets(
    'damaged rows remain visible and cannot load or replace a design',
    (tester) async {
      final store = _Drafts()
        ..damaged.add(
          const BlueprintDraftInfo(id: 'damaged', issue: '草稿内容损坏；原文件已保留。'),
        );
      await tester.pumpWidget(
        PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
      );
      final id = _current(tester).project.id;
      await tester.tap(find.byTooltip('打开草稿'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('damaged'));
      await tester.pumpAndSettle();
      expect(find.textContaining('原文件已保留'), findsOneWidget);
      expect(store.loads, 0);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(_current(tester).project.id, id);
    },
  );

  testWidgets(
    'a load failure preserves the current design and reports the failure',
    (tester) async {
      final store = _Drafts()
        ..documents['saved'] = _draft('saved', '失败草稿')
        ..failLoad = true;
      await tester.pumpWidget(
        PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
      );
      final id = _current(tester).project.id;
      await _rename(tester, '保留当前设计');
      await _open(tester, '失败草稿');
      expect(_current(tester).project.id, id);
      expect(_current(tester).project.name, '保留当前设计');
      expect(find.textContaining('打开草稿失败'), findsOneWidget);
    },
  );

  testWidgets('new workbench projects receive independent stable draft IDs', (
    tester,
  ) async {
    final store = _Drafts();
    final actions = BlueprintFileActions(store: store);
    await tester.pumpWidget(PrototypeBuilderApp(fileActions: actions));
    final first = _current(tester).project.id;
    await _rename(tester, '第一个项目');
    await tester.tap(find.byTooltip('保存草稿'));
    await tester.pumpAndSettle();
    await _rename(tester, '第一个项目改名');
    await tester.tap(find.byTooltip('保存草稿'));
    await tester.pumpAndSettle();
    expect(_current(tester).project.id, first);
    expect(store.documents, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(PrototypeBuilderApp(fileActions: actions));
    final second = _current(tester).project.id;
    expect(second, isNot(first));
    await _rename(tester, '第二个项目');
    await tester.tap(find.byTooltip('保存草稿'));
    await tester.pumpAndSettle();
    expect(store.documents, hasLength(2));
    expect(store.documents[first]?.project.name, '第一个项目改名');
    expect(store.documents[second]?.project.name, '第二个项目');
  });

  testWidgets(
    'import preserves the imported ID and asks before replacing unsaved work',
    (tester) async {
      final store = _Drafts();
      final input = _Files(jsonEncode(_draft('imported', '导入项目').toJson()));
      await tester.pumpWidget(
        PrototypeBuilderApp(
          fileActions: BlueprintFileActions(
            store: store,
            filePicker: _Picker(),
            files: input,
          ),
        ),
      );
      final initial = _current(tester).project.id;
      await _rename(tester, '尚未保存');
      await tester.tap(find.byTooltip('导入蓝图 JSON'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(_current(tester).project.id, initial);
      await tester.tap(find.byTooltip('导入蓝图 JSON'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('替换当前设计'));
      await tester.pumpAndSettle();
      expect(_current(tester).project.id, 'imported');
      input.input = '{"unsafe":"never-echo-this-sentinel",';
      await tester.tap(find.byTooltip('导入蓝图 JSON'));
      await tester.pumpAndSettle();
      expect(_current(tester).project.id, 'imported');
      expect(find.textContaining('导入失败'), findsOneWidget);
      expect(find.textContaining('never-echo-this-sentinel'), findsNothing);
    },
  );

  testWidgets(
    'restarting quick start allocates a new ID without changing saved drafts',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = _Drafts()..documents['saved'] = _draft('saved', '旧项目');
      await tester.pumpWidget(
        PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
      );
      await _open(tester, '旧项目');
      expect(_current(tester).schemaVersion, '1.2.0');
      await tester.ensureVisible(find.text('重新快速开局'));
      await tester.tap(find.text('重新快速开局'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清空并重新开始'));
      await tester.pumpAndSettle();
      expect(_current(tester).project.id, isNot('saved'));
      expect(store.documents['saved']?.project.name, '旧项目');
      expect(store.documents['saved']?.schemaVersion, '1.2.0');
      final board = find.byKey(const ValueKey('workbench-architecture-board'));
      await tester.ensureVisible(board);
      await tester.tap(board);
      await tester.pumpAndSettle();
      final snapshot = tester
          .widget<ArchitectureBoard>(find.byType(ArchitectureBoard))
          .snapshot;
      expect(
        snapshot.blueprint.schemaVersion,
        ModuleInstanceSpec.schemaVersion,
      );
      expect(snapshot.blueprint.architecture.allObjects, isEmpty);
    },
  );

  testWidgets(
    'real file store resumes a saved draft through the desktop action',
    (tester) async {
      final root = await tester.runAsync(
        () => Directory.systemTemp.createTemp('draft-workbench-disk-'),
      );
      final store = JsonFileBlueprintStore(root: root!);
      await tester.runAsync(() => store.save(_draft('disk-draft', '磁盘草稿')));
      Future<void> waitForDiskResult(bool Function() isVisible) async {
        final elapsed = Stopwatch()..start();
        while (!isVisible() && elapsed.elapsed < const Duration(seconds: 5)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pumpAndSettle();
        }
      }

      try {
        await tester.pumpWidget(
          PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
        );
        await tester.runAsync(() => tester.tap(find.byTooltip('打开草稿')));
        final draftRow = find.text('磁盘草稿');
        await waitForDiskResult(() => draftRow.evaluate().isNotEmpty);
        expect(draftRow, findsOneWidget);
        await tester.runAsync(() => tester.tap(draftRow));
        await waitForDiskResult(
          () => _current(tester).project.id == 'disk-draft',
        );
        expect(_current(tester).project.id, 'disk-draft');
        expect(_current(tester).project.name, '磁盘草稿');
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() => root.delete(recursive: true));
      }
    },
  );
}
