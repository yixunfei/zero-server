import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

class _ControlledFiles extends IoProjectWriterFileSystem {
  Future<void> Function(String, List<int>)? afterWrite;
  Future<void> Function(String, String)? beforeRename;
  Future<void> Function(String, String)? afterRename;
  Future<void> Function(String)? afterDelete;
  String? unreadable;
  int? remainingFailures;

  @override
  Future<void> writeBytes(String target, List<int> bytes) async {
    await super.writeBytes(target, bytes);
    await afterWrite?.call(target, bytes);
  }

  @override
  Future<void> rename(String source, String target) async {
    await beforeRename?.call(source, target);
    await super.rename(source, target);
    await afterRename?.call(source, target);
  }

  @override
  Future<List<int>> readBytes(String target) {
    if (target == unreadable &&
        (remainingFailures == null || remainingFailures! > 0)) {
      if (remainingFailures != null) remainingFailures = remainingFailures! - 1;
      throw const FileSystemException('injected read failure');
    }
    return super.readBytes(target);
  }

  @override
  Future<void> delete(String target, {required bool recursive}) async {
    await super.delete(target, recursive: recursive);
    await afterDelete?.call(target);
  }
}

void main() {
  late Directory parent;
  late Directory root;
  late JsonFileBlueprintStore store;

  BlueprintDocument draft(String id, String name) => BlueprintDocument(
        project: ProjectSpec(id: id, name: name),
      );
  String encoded(String name) =>
      const BlueprintCodec().encode(draft('demo', name));
  String getTarget() => path.join(root.path, 'blueprints', 'demo.json');
  Future<List<FileSystemEntity>> entries() =>
      Directory(path.join(root.path, 'blueprints')).list().toList();

  setUp(() async {
    parent = await Directory.systemTemp.createTemp('draft-store-safety-');
    root = Directory(path.join(parent.path, 'storage'));
    store = JsonFileBlueprintStore(root: root);
  });
  tearDown(() async {
    if (await parent.exists()) await parent.delete(recursive: true);
  });

  test(
      'list and load are read-only when the store or draft directory is absent',
      () async {
    expect(await store.load('missing'), isNull);
    expect(await store.listDrafts(), isEmpty);
    expect(await root.exists(), isFalse);
    await root.create();
    expect(await store.load('missing'), isNull);
    expect(await store.listDrafts(), isEmpty);
    expect(await root.list().isEmpty, isTrue);
  });

  test('lists legacy drafts and damaged entries without deleting any file',
      () async {
    await store.save(draft('new-game', '旧版草稿'));
    await store.save(draft('demo', '当前草稿'));
    final broken = File(path.join(root.path, 'blueprints', 'damaged.json'));
    await broken.writeAsString('not a blueprint');
    final result = await store.listDrafts();
    expect(result.map((item) => item.id),
        containsAll(['new-game', 'demo', 'damaged']));
    expect(result.singleWhere((item) => item.id == 'new-game').name, '旧版草稿');
    expect(result.singleWhere((item) => item.id == 'damaged').canOpen, isFalse);
    expect(() => result.clear(), throwsUnsupportedError);
    expect(await broken.readAsString(), 'not a blueprint');
    await expectLater(
        store.load('damaged'), throwsA(isA<BlueprintStoreException>()));
  });

  test('updates only the same project and preserves earlier recovery files',
      () async {
    await store.save(draft('demo', '初稿'));
    final legacyBackup = File('${getTarget()}.backup');
    await legacyBackup.writeAsString('旧恢复材料');
    await store.save(draft('demo', '修改稿'));
    await store.save(draft('second', '另一个项目'));
    expect((await store.load('demo'))?.project.name, '修改稿');
    expect((await store.load('second'))?.project.name, '另一个项目');
    expect(await legacyBackup.readAsString(), '旧恢复材料');
    expect(await entries(), hasLength(3));
  });

  test('rejects file and content ID mismatches without replacing user content',
      () async {
    await store.save(draft('demo', '初稿'));
    final target = File(getTarget());
    final foreign = const BlueprintCodec().encode(draft('different', '其他项目'));
    await target.writeAsString(foreign);
    await expectLater(
        store.load('demo'), throwsA(isA<BlueprintStoreException>()));
    await expectLater(store.save(draft('demo', '不得覆盖')),
        throwsA(isA<BlueprintStoreException>()));
    expect(await target.readAsString(), foreign);
    expect((await store.listDrafts()).single.canOpen, isFalse);
  });

  test('rejects Windows reserved and aliasing IDs before creating the root',
      () async {
    for (final id in ['CON', 'nul.txt', 'LPT9', 'demo.', '../escape']) {
      await expectLater(store.save(draft(id, '非法ID')),
          throwsA(isA<BlueprintStoreException>()));
    }
    expect(await root.exists(), isFalse);
  });

  test('rejects a linked draft before reading the outside file', () async {
    await store.save(draft('demo', '初稿'));
    final outside = File(path.join(parent.path, 'outside.json'));
    await outside.writeAsString(encoded('外部文件'));
    final link = Link(path.join(root.path, 'blueprints', 'linked.json'));
    await link.create(outside.path);
    await expectLater(
        store.load('linked'), throwsA(isA<BlueprintStoreException>()));
    expect(
        (await store.listDrafts())
            .singleWhere((item) => item.id == 'linked')
            .canOpen,
        isFalse);
    expect(await outside.readAsString(), encoded('外部文件'));
  });

  test('a draft directory link cannot escape the declared storage root',
      () async {
    await root.create();
    final outside = await Directory(path.join(parent.path, 'outside')).create();
    await Link(path.join(root.path, 'blueprints')).create(outside.path);
    await expectLater(
        store.load('demo'), throwsA(isA<BlueprintStoreException>()));
    await expectLater(
        store.listDrafts(), throwsA(isA<BlueprintStoreException>()));
    await expectLater(store.save(draft('demo', '不得写入')),
        throwsA(isA<BlueprintStoreException>()));
    expect(await outside.list().isEmpty, isTrue);
  });

  test('an edit during staging is retained and refuses replacement', () async {
    await store.save(draft('demo', '初稿'));
    final files = _ControlledFiles()
      ..afterWrite = (_, __) async {
        await File(getTarget()).writeAsString(encoded('保存期间的用户编辑'));
      };
    final guarded = JsonFileBlueprintStore(root: root, fileSystem: files);
    await expectLater(guarded.save(draft('demo', '本次更新')),
        throwsA(isA<BlueprintStoreException>()));
    expect(await File(getTarget()).readAsString(), encoded('保存期间的用户编辑'));
    expect(await entries(), hasLength(1));
  });

  test(
      'a new target after backup is preserved together with the original backup',
      () async {
    await store.save(draft('demo', '初稿'));
    final files = _ControlledFiles()
      ..afterRename = (source, target) async {
        if (target.contains('.backup.')) {
          await File(source).writeAsString(encoded('新建的用户文件'));
        }
      };
    final guarded = JsonFileBlueprintStore(root: root, fileSystem: files);
    await expectLater(guarded.save(draft('demo', '本次更新')),
        throwsA(isA<BlueprintStoreException>()));
    expect(await File(getTarget()).readAsString(), encoded('新建的用户文件'));
    final backups =
        (await entries()).where((entry) => entry.path.contains('.backup.'));
    expect(backups, hasLength(1));
    expect(await File(backups.single.path).readAsString(), encoded('初稿'));
  });

  test('modification of the actual moved file is restored rather than deleted',
      () async {
    await store.save(draft('demo', '初稿'));
    final files = _ControlledFiles()
      ..afterRename = (_, target) async {
        if (target.contains('.backup.')) {
          await File(target).writeAsString(encoded('移动期间的用户编辑'));
        }
      };
    final guarded = JsonFileBlueprintStore(root: root, fileSystem: files);
    await expectLater(guarded.save(draft('demo', '本次更新')),
        throwsA(isA<BlueprintStoreException>()));
    expect(await File(getTarget()).readAsString(), encoded('移动期间的用户编辑'));
    expect(await entries(), hasLength(1));
  });

  test(
      'an install failure restores the old draft and removes only its own staging',
      () async {
    await store.save(draft('demo', '初稿'));
    final files = _ControlledFiles()
      ..beforeRename = (source, _) async {
        if (source.contains('.staging.'))
          throw const FileSystemException('injected install failure');
      };
    final guarded = JsonFileBlueprintStore(root: root, fileSystem: files);
    await expectLater(guarded.save(draft('demo', '本次更新')),
        throwsA(isA<FileSystemException>()));
    expect(await File(getTarget()).readAsString(), encoded('初稿'));
    expect(await entries(), hasLength(1));
  });

  test(
      'a transient post-install read failure rolls back using the known digest',
      () async {
    await store.save(draft('demo', '初稿'));
    final files = _ControlledFiles();
    files.afterRename = (source, target) async {
      if (source.contains('.staging.')) {
        files.unreadable = target;
        files.remainingFailures = 1;
      }
    };
    final guarded = JsonFileBlueprintStore(root: root, fileSystem: files);
    await expectLater(guarded.save(draft('demo', '本次更新')),
        throwsA(isA<FileSystemException>()));
    expect(await File(getTarget()).readAsString(), encoded('初稿'));
    expect(await entries(), hasLength(1));
  });

  test('an unknown backup rename result restores the actual moved draft',
      () async {
    await store.save(draft('demo', '初稿'));
    final files = _ControlledFiles()
      ..afterRename = (_, target) async {
        if (target.contains('.backup.')) {
          throw const FileSystemException('unknown backup rename result');
        }
      };
    final guarded = JsonFileBlueprintStore(root: root, fileSystem: files);
    await expectLater(guarded.save(draft('demo', '本次更新')),
        throwsA(isA<FileSystemException>()));
    expect(await File(getTarget()).readAsString(), encoded('初稿'));
    expect(await entries(), hasLength(1));
  });

  test('an unknown install rename result rolls back only the matching output',
      () async {
    await store.save(draft('demo', '初稿'));
    final files = _ControlledFiles()
      ..afterRename = (source, _) async {
        if (source.contains('.staging.')) {
          throw const FileSystemException('unknown install rename result');
        }
      };
    final guarded = JsonFileBlueprintStore(root: root, fileSystem: files);
    await expectLater(guarded.save(draft('demo', '本次更新')),
        throwsA(isA<FileSystemException>()));
    expect(await File(getTarget()).readAsString(), encoded('初稿'));
    expect(await entries(), hasLength(1));
  });

  test(
      'persistent read failure retains the current target and the recovery backup',
      () async {
    await store.save(draft('demo', '初稿'));
    final files = _ControlledFiles();
    files.afterRename = (source, target) async {
      if (source.contains('.staging.')) files.unreadable = target;
    };
    final guarded = JsonFileBlueprintStore(root: root, fileSystem: files);
    await expectLater(guarded.save(draft('demo', '本次更新')),
        throwsA(isA<BlueprintStoreException>()));
    expect(await File(getTarget()).readAsString(), encoded('本次更新'));
    final backups =
        (await entries()).where((entry) => entry.path.contains('.backup.'));
    expect(backups, hasLength(1));
    expect(await File(backups.single.path).readAsString(), encoded('初稿'));
  });

  test('an unknown backup deletion result never deletes the installed draft',
      () async {
    await store.save(draft('demo', '初稿'));
    final files = _ControlledFiles()
      ..afterDelete = (target) async {
        if (target.contains('.backup.'))
          throw const FileSystemException('injected unknown delete result');
      };
    final guarded = JsonFileBlueprintStore(root: root, fileSystem: files);
    await expectLater(guarded.save(draft('demo', '本次更新')),
        throwsA(isA<BlueprintStoreException>()));
    expect(await File(getTarget()).readAsString(), encoded('本次更新'));
    expect(await entries(), hasLength(1));
  });

  test(
      'same-process saves of one project serialize without leaked staging files',
      () async {
    await Future.wait([
      store.save(draft('demo', '第一份')),
      store.save(draft('demo', '第二份')),
    ]);
    expect((await store.load('demo'))?.project.name, '第二份');
    expect(await entries(), hasLength(1));
  });
}
