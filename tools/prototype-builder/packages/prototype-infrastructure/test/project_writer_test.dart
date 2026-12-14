import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  late Directory parent;
  late Directory output;
  late SafeProjectWriter writer;

  setUp(() async {
    parent = await Directory.systemTemp.createTemp('prototype-project-writer-');
    output = Directory(path.join(parent.path, 'output'));
    writer = SafeProjectWriter();
  });

  tearDown(() async {
    if (await parent.exists()) await parent.delete(recursive: true);
  });

  test('preview never creates the root and rechecks conflicts at write time', () async {
    final preview = SafeProjectWriter(previewOnly:true);
    final first = _project([_file('a','old'),_file('b','old')]);
    final next = _project([_file('a','new'),_file('c','new')]);
    expect((await preview.write(output.path,first)).created,['a','b']);
    expect(output.existsSync(),isFalse);
    await writer.write(output.path,first);
    final report = await preview.write(output.path,next);
    expect(report.created,['c']);
    expect(report.updated,['a']);
    expect(report.removed,['b']);
    final a=File(path.join(output.path,'a'));
    expect(a.readAsStringSync(),'old');
    expect(File(path.join(output.path,'b')).existsSync(),isTrue);
    expect(File(path.join(output.path,'c')).existsSync(),isFalse);
    await a.writeAsString('edited');
    for(final port in [writer,preview]){
      await expectLater(port.write(output.path,next),throwsA(isA<ProjectGenerationException>()
        .having((e)=>e.failureKind,'kind',ProjectGenerationFailureKind.managedFileModified)));
    }
    expect(a.readAsStringSync(),'edited');
  });

  group('confirmed preview', () {
    final preview = SafeProjectWriter(previewOnly: true);
    final initial = _project([_file('a', 'one'), _file('b', 'two')]);
    final next = _project([_file('a', 'new')]);
    final stale = throwsA(isA<ProjectGenerationException>().having(
        (e) => e.failureKind,
        'kind',
        ProjectGenerationFailureKind.previewChanged));

    Future<SafeProjectWriter> confirm(GeneratedProject project) async {
      final report = await preview.write(output.path, project);
      return SafeProjectWriter(expectedPreviewId: report.previewId!);
    }

    test('binds target and bytes before creating a missing output', () async {
      final confirmed = await confirm(initial);
      final other = Directory(path.join(parent.path, 'other'));
      await expectLater(confirmed.write(other.path, initial), stale);
      await expectLater(
          confirmed.write(output.path,
              _project([_file('a', 'changed'), _file('b', 'two')])),
          stale);
      expect(await parent.list().toList(), isEmpty);
      expect((await confirmed.write(output.path, initial)).created, ['a', 'b']);
      await expectLater(confirmed.write(output.path, initial), stale);
    });

    test('rejects another generation even when the path diff is identical',
        () async {
      await writer.write(output.path, initial);
      final confirmed = await confirm(next);
      await writer.write(
          output.path, _project([_file('a', 'concurrent'), _file('b', 'two')]));
      await expectLater(confirmed.write(output.path, next), stale);
      expect(
          File(path.join(output.path, 'a')).readAsStringSync(), 'concurrent');
      expect(File(path.join(output.path, 'b')).readAsStringSync(), 'two');
      final fresh = await confirm(next);
      expect((await fresh.write(output.path, next)).removed, ['b']);
    });

    test(
        'rechecks existence for unchanged and removed files, ignores user additions',
        () async {
      await writer.write(output.path, initial);
      final unchanged = await confirm(initial);
      final removed = await confirm(next);
      final user = File(path.join(output.path, 'User.java'))
        ..writeAsStringSync('mine');
      expect((await unchanged.write(output.path, initial)).noChanges, isTrue);
      final b = File(path.join(output.path, 'b'))..deleteSync();
      await expectLater(unchanged.write(output.path, initial), stale);
      await expectLater(removed.write(output.path, next), stale);
      expect(b.existsSync(), isFalse);
      final restore = await confirm(initial);
      expect((await restore.write(output.path, initial)).updated, ['b']);
      expect(user.readAsStringSync(), 'mine');
    });
  });

  test('writes files and deterministic ownership manifest', () async {
    final report = await writer.write(
        output.path,
        _project([
          _file('src/Main.java', 'class Main {}'),
          _file('README.md', '# Demo'),
        ]));

    expect(report.created, ['README.md', 'src/Main.java']);
    expect(report.unchanged, isEmpty);
    expect(report.ownershipChanged, isTrue);
    final manifest = jsonDecode(
      await File(path.join(output.path, '.prototype-builder', 'ownership.json'))
          .readAsString(),
    ) as Map<String, dynamic>;
    expect(manifest['projectId'], 'demo');
    expect(manifest['files'], hasLength(2));
    expect(
        await File(path.join(output.path, 'src', 'Main.java')).readAsString(),
        'class Main {}');
  });

  test('reuse updates only an existing managed project', () async {
    final reuse = SafeProjectWriter(requireExistingProject: true);
    final original = _project([_file('README.md', '# Original')]);
    final updated = _project([_file('README.md', '# Updated')]);
    final missing = throwsA(isA<ProjectGenerationException>().having(
        (error) => error.failureKind,
        'failureKind',
        ProjectGenerationFailureKind.managedOutputMissing));

    await expectLater(reuse.write(output.path, original), missing);
    expect(await output.exists(), isFalse);

    await output.create();
    final notes = File(path.join(output.path, 'notes.txt'));
    await notes.writeAsString('user data');
    await expectLater(reuse.write(output.path, original), missing);
    expect(
        await output.list().map((entry) => entry.path).toList(), [notes.path]);

    await writer.write(output.path, original);
    final report = await reuse.write(output.path, updated);
    expect(report.updated, ['README.md']);
    expect((await reuse.write(output.path, updated)).noChanges, isTrue);
    final manifest =
        File(path.join(output.path, '.prototype-builder', 'ownership.json'));
    await manifest.delete();
    await expectLater(reuse.write(output.path, original), missing);
    expect(await manifest.exists(), isFalse);
    expect(await File(path.join(output.path, 'README.md')).readAsString(),
        '# Updated');
    expect(await notes.readAsString(), 'user data');
  });

  test('keeps plan-only and runtime profiles in separate output directories',
      () async {
    await writer.write(output.path, _planProject());

    await expectLater(
      writer.write(output.path, _project([_file('README.md', '# Runtime')])),
      throwsA(
        predicate<ProjectGenerationException>(
          (error) => error.message.contains('不同输出目录'),
        ),
      ),
    );

    final runtimeOutput = Directory(path.join(parent.path, 'runtime'));
    await writer.write(
        runtimeOutput.path, _project([_file('README.md', '# Runtime')]));
    await expectLater(
      writer.write(runtimeOutput.path, _planProject()),
      throwsA(
        predicate<ProjectGenerationException>(
          (error) => error.message.contains('不同输出目录'),
        ),
      ),
    );
  });

  test('writes and deterministically regenerates a complete plan-only bundle',
      () async {
    const blueprint = BlueprintDocument(
      project: ProjectSpec(id: 'plan-only-e2e', name: 'Plan only E2E'),
    );
    final catalog = builtInCatalog();
    final generator = GeneratePlanOnlyProjectUseCase(
      renderer: const PlanOnlyProjectRenderer(),
      writer: writer,
    );

    final first = await generator.generate(
      blueprint: blueprint,
      catalog: catalog,
      outputDirectory: output.path,
    );
    final preserved = [
      for (final relative in [
        ...first.created,
        '.prototype-builder/ownership.json'
      ])
        File(path.join(output.path, relative)),
    ];
    final stamp = DateTime.utc(2001, 1, 2);
    for (final file in preserved) {
      await file.setLastModified(stamp);
    }
    final second = await generator.generate(
      blueprint: blueprint,
      catalog: catalog,
      outputDirectory: output.path,
    );

    expect(first.created, contains('bundle.json'));
    expect(first.created, contains('plans/blueprint.json'));
    expect(first.created, contains('reports/gaps.json'));
    expect(second.noChanges, isTrue);
    expect(second.unchanged, first.created);
    expect(second.ownershipChanged, isFalse);
    for (final file in preserved) {
      expect((await file.lastModified()).toUtc(), stamp, reason: file.path);
    }
    expect(
      await File(path.join(output.path, 'bundle.json')).readAsString(),
      contains('"runtimeGenerationAllowed": false'),
    );
    final javaFiles = await output
        .list(recursive: true)
        .where((entry) => entry is File && entry.path.endsWith('.java'))
        .toList();
    expect(javaFiles, isEmpty);
  });

  test('updates owned files and removes only unchanged obsolete files',
      () async {
    await writer.write(
        output.path,
        _project([
          _file('README.md', '# Keep'),
          _file('src/Main.java', 'class Main { int value = 1; }'),
          _file('src/Old.java', 'class Old {}'),
        ]));
    final keep = File(path.join(output.path, 'README.md'));
    final stamp = DateTime.utc(2001, 1, 2);
    await keep.setLastModified(stamp);
    final report = await writer.write(
        output.path,
        _project([
          _file('README.md', '# Keep'),
          _file('src/Main.java', 'class Main { int value = 2; }'),
        ]));

    expect(report.updated, ['src/Main.java']);
    expect(report.removed, ['src/Old.java']);
    expect(report.unchanged, ['README.md']);
    expect((await keep.lastModified()).toUtc(), stamp);
    expect(
        await File(path.join(output.path, 'src', 'Main.java')).readAsString(),
        'class Main { int value = 2; }');
    expect(await File(path.join(output.path, 'src', 'Old.java')).exists(),
        isFalse);
  });

  test('writes ownership metadata without replacing identical file bytes',
      () async {
    final old = _project([_file('README.md', '# Keep')]);
    await writer.write(output.path, old);
    final keep = File(path.join(output.path, 'README.md'));
    final stamp = DateTime.utc(2001, 1, 2);
    await keep.setLastModified(stamp);
    final revised = _project(const [
      GeneratedProjectFile(
          path: 'README.md',
          contents: '# Keep',
          sourceRef: 'new-source',
          requirementRefs: ['requirement.updated']),
    ]);
    final report = await writer.write(output.path, revised);
    expect(report.ownershipChanged, isTrue);
    expect(report.noChanges, isFalse);
    expect(report.updated, isEmpty);
    expect(report.unchanged, ['README.md']);
    expect((await keep.lastModified()).toUtc(), stamp);
    final manifest =
        File(path.join(output.path, '.prototype-builder/ownership.json'));
    final entry = OwnershipManifest.fromJson(
            jsonDecode(await manifest.readAsString()) as Map<String, dynamic>)
        .files
        .single;
    expect(entry.sourceRef, 'new-source');
    expect(entry.requirementRefs, ['requirement.updated']);
    expect((await writer.write(output.path, revised)).noChanges, isTrue);
  });

  test('rejects path traversal and absolute paths before writing', () async {
    for (final unsafe in [
      '../outside.txt',
      'src/../../outside.txt',
      r'C:\temp\x'
    ]) {
      await expectLater(
        writer.write(output.path, _project([_file(unsafe, 'bad')])),
        throwsA(isA<ProjectGenerationException>()),
      );
    }
    expect(await Directory(path.join(parent.path, 'outside.txt')).exists(),
        isFalse);
  });

  test('does not overwrite unowned or user-modified files', () async {
    await output.create(recursive: true);
    final unowned = File(path.join(output.path, 'README.md'));
    final lock = File(
        path.join(output.path, SafeProjectWriter.transactionLockRelativePath));
    await unowned.writeAsString('user file');
    await expectLater(
      writer.write(output.path, _project([_file('README.md', '# Generated')])),
      throwsA(isA<ProjectGenerationException>()
          .having((error) => error.failureKind, 'failureKind',
              ProjectGenerationFailureKind.unownedTarget)
          .having((error) => error.relatedFile, 'relatedFile', 'README.md')
          .having((error) => error.safeSummary, 'safeSummary',
              ProjectGenerationFailureKind.unownedTarget.summary)),
    );
    expect(await unowned.readAsString(), 'user file');
    expect(await lock.exists(), isFalse);

    await unowned.delete();
    await writer.write(
        output.path, _project([_file('README.md', '# Generated')]));
    await lock.delete(); // 模拟旧版输出的相同 ownership schema。
    await unowned.writeAsString('# User edit');
    await expectLater(
      writer.write(output.path, _project([_file('README.md', '# Generated')])),
      throwsA(isA<ProjectGenerationException>()
          .having((error) => error.failureKind, 'failureKind',
              ProjectGenerationFailureKind.managedFileModified)
          .having((error) => error.relatedFile, 'relatedFile', 'README.md')
          .having((error) => error.message, 'legacy diagnostic',
              '用户修改了生成文件，拒绝覆盖：README.md')),
    );
    expect(await unowned.readAsString(), '# User edit');
    final manifest =
        File(path.join(output.path, '.prototype-builder', 'ownership.json'));
    final manifestBytes = await manifest.readAsBytes();
    await expectLater(
      writer.write(output.path, _project([_file('New.java', 'class New {}')])),
      throwsA(isA<ProjectGenerationException>()
          .having((error) => error.failureKind, 'failureKind',
              ProjectGenerationFailureKind.managedFileRemovalConflict)
          .having((error) => error.relatedFile, 'relatedFile', 'README.md')
          .having((error) => error.message, 'removal diagnostic',
              '用户修改了生成文件，拒绝删除：README.md')),
    );
    expect(await unowned.readAsString(), '# User edit');
    expect(await manifest.readAsBytes(), manifestBytes);
    expect(await File(path.join(output.path, 'New.java')).exists(), isFalse);
    expect(await lock.exists(), isFalse);

    await unowned.writeAsString('# Generated');
    final migrated = await writer.write(
        output.path, _project([_file('README.md', '# Updated')]));
    expect(migrated.updated, ['README.md']);
    expect(await lock.length(), 0);
  });

  test('rejects a simulated junction in the output path', () async {
    final fileSystem = _LinkingFileSystem(
      const IoProjectWriterFileSystem(),
      linkPath: path.join(output.path, 'src'),
    );
    final linkedWriter = SafeProjectWriter(fileSystem: fileSystem);
    await output.create(recursive: true);
    await Directory(path.join(output.path, 'src')).create();
    await expectLater(
      linkedWriter.write(output.path, _project([_file('src/Main.java', 'x')])),
      throwsA(isA<ProjectGenerationException>()),
    );
    expect(await File(path.join(output.path, 'src', 'Main.java')).exists(),
        isFalse);
  });

  for (final installed in [
    'src/Main.java',
    '.prototype-builder/ownership.json'
  ]) {
    test('restores all original bytes after installed read failure: $installed',
        () async {
      await writer.write(
          output.path,
          _project([
            _file('src/Main.java', 'old'),
            _file('src/Removed.java', 'removed'),
          ]));
      final manifest =
          File(path.join(output.path, '.prototype-builder', 'ownership.json'));
      final originalManifest = await manifest.readAsBytes();
      final userFile = File(path.join(output.path, 'User.java'));
      await userFile.writeAsString('user');
      final faults = _InstalledReadFailureFileSystem(
        const IoProjectWriterFileSystem(),
        path.join(output.path, installed),
      );
      await expectLater(
        SafeProjectWriter(fileSystem: faults).write(
            output.path,
            _project([
              _file('src/Main.java', 'new'),
              _file('src/New.java', 'added'),
            ])),
        throwsA(predicate<ProjectGenerationException>((error) =>
            error.message.contains('文件已回滚') &&
            !error.message.contains('回滚未完成'))),
      );
      expect(faults.failed, isTrue);
      expect(await File(path.join(output.path, 'src/Main.java')).readAsString(),
          'old');
      expect(
          await File(path.join(output.path, 'src/Removed.java')).readAsString(),
          'removed');
      expect(
          await File(path.join(output.path, 'src/New.java')).exists(), isFalse);
      expect(await manifest.readAsBytes(), originalManifest);
      expect(await userFile.readAsString(), 'user');
      expect(
          await Directory(path.join(output.path, '.prototype-builder'))
              .list()
              .map((entry) => path.basename(entry.path))
              .toList(),
          unorderedEquals(['ownership.json', 'transaction.lock']));
      await writer.write(
          output.path, _project([_file('src/Main.java', 'retry')]));
    });
  }

  for (final installed in [
    'src/Main.java',
    '.prototype-builder/ownership.json'
  ]) {
    test('first generation rolls back installed read failure: $installed',
        () async {
      final faults = _InstalledReadFailureFileSystem(
          const IoProjectWriterFileSystem(), path.join(output.path, installed));
      await expectLater(
        SafeProjectWriter(fileSystem: faults)
            .write(output.path, _project([_file('src/Main.java', 'new')])),
        throwsA(predicate<ProjectGenerationException>(
            (error) => error.message.contains('文件已回滚'))),
      );
      expect(faults.failed, isTrue);
      expect(
          await output
              .list(recursive: true)
              .where((entry) => entry is File)
              .map((entry) => path.relative(entry.path, from: output.path))
              .toList(),
          [path.normalize(SafeProjectWriter.transactionLockRelativePath)]);
      await writer.write(
          output.path, _project([_file('src/Main.java', 'retry')]));
    });
  }

  for (final throwRead in [true, false]) {
    test(
        'retains external edit and backup after install, read throws=$throwRead',
        () async {
      await writer.write(
          output.path, _project([_file('src/Main.java', 'old')]));
      final target = File(path.join(output.path, 'src/Main.java'));
      final faults = _InstalledReadFailureFileSystem(
          const IoProjectWriterFileSystem(), target.path,
          mutateInstalled: true, throwRead: throwRead);
      await expectLater(
        SafeProjectWriter(fileSystem: faults)
            .write(output.path, _project([_file('src/Main.java', 'new')])),
        throwsA(predicate<ProjectGenerationException>((error) =>
            error.message.contains('回滚未完成') &&
            (throwRead || error.message.contains('安装后文件摘要不一致')))),
      );
      expect(await target.readAsString(), 'external edit');
      final backups = await Directory(
              path.join(output.path, '.prototype-builder'))
          .list()
          .where((entry) => path.basename(entry.path).startsWith('.backup.'))
          .toList();
      expect(backups, hasLength(1));
      expect(
          await File(path.join(backups.single.path, 'old/src/Main.java'))
              .readAsString(),
          'old');
    });
  }

  test('rolls back an interrupted regeneration and cleans staging files',
      () async {
    await writer.write(
        output.path,
        _project([
          _file('src/Main.java', 'old'),
          _file('src/Removed.java', 'old removed'),
        ]));
    final failingWriter = SafeProjectWriter(
      fileSystem: _FailingRenameFileSystem(
        const IoProjectWriterFileSystem(),
        failSourceSuffix: path.join('new', 'src', 'Main.java'),
      ),
    );

    await expectLater(
      failingWriter.write(
          output.path, _project([_file('src/Main.java', 'new')])),
      throwsA(isA<ProjectGenerationException>()),
    );
    expect(
        await File(path.join(output.path, 'src', 'Main.java')).readAsString(),
        'old');
    expect(
        await File(path.join(output.path, 'src', 'Removed.java'))
            .readAsString(),
        'old removed');
    final metadata = Directory(path.join(output.path, '.prototype-builder'));
    expect(
      (await metadata.list().map((item) => path.basename(item.path)).toList())
          .where((name) =>
              name.startsWith('.staging.') || name.startsWith('.backup.')),
      isEmpty,
    );
  });
}

GeneratedProject _project(List<GeneratedProjectFile> files) => GeneratedProject(
      projectId: 'demo',
      profileId: 'room-lifecycle-websocket-json-v1',
      files: files,
    );

GeneratedProject _planProject() => const GeneratedProject(
      projectId: 'demo',
      profileId: planOnlyProfileId,
      files: [
        GeneratedProjectFile(
          path: 'README.md',
          contents: '# Plan only',
          sourceRef: 'plan.bundle.readme',
        ),
      ],
    );

GeneratedProjectFile _file(String path, String contents) =>
    GeneratedProjectFile(path: path, contents: contents, sourceRef: 'test');

class _LinkingFileSystem implements ProjectWriterFileSystemPort {
  final ProjectWriterFileSystemPort delegate;
  final String linkPath;

  const _LinkingFileSystem(this.delegate, {required this.linkPath});

  @override
  Future<String> canonicalPath(String target) => delegate.canonicalPath(target);

  @override
  Future<void> createDirectory(String target) =>
      delegate.createDirectory(target);

  @override
  Future<void> delete(String target, {required bool recursive}) =>
      delegate.delete(target, recursive: recursive);

  @override
  Future<void> rename(String source, String target) =>
      delegate.rename(source, target);

  @override
  Future<List<int>> readBytes(String target) => delegate.readBytes(target);

  @override
  Future<ProjectEntryType> type(String target) async {
    if (path.normalize(target) == path.normalize(linkPath)) {
      return ProjectEntryType.link;
    }
    return delegate.type(target);
  }

  @override
  Future<void> writeBytes(String target, List<int> bytes) =>
      delegate.writeBytes(target, bytes);
}

class _FailingRenameFileSystem implements ProjectWriterFileSystemPort {
  final ProjectWriterFileSystemPort delegate;
  final String failSourceSuffix;
  bool failed = false;

  _FailingRenameFileSystem(this.delegate, {required this.failSourceSuffix});

  @override
  Future<String> canonicalPath(String target) => delegate.canonicalPath(target);

  @override
  Future<void> createDirectory(String target) =>
      delegate.createDirectory(target);

  @override
  Future<void> delete(String target, {required bool recursive}) =>
      delegate.delete(target, recursive: recursive);

  @override
  Future<void> rename(String source, String target) async {
    if (!failed &&
        path.normalize(source).endsWith(path.normalize(failSourceSuffix))) {
      failed = true;
      throw FileSystemException('Injected move failure.', source);
    }
    await delegate.rename(source, target);
  }

  @override
  Future<List<int>> readBytes(String target) => delegate.readBytes(target);

  @override
  Future<ProjectEntryType> type(String target) => delegate.type(target);

  @override
  Future<void> writeBytes(String target, List<int> bytes) =>
      delegate.writeBytes(target, bytes);
}

/// 只在新文件已安装后触发一次真实读取错误，不影响预检与回滚读取。
class _InstalledReadFailureFileSystem extends _LinkingFileSystem {
  final String target;
  final bool mutateInstalled;
  final bool throwRead;
  bool installed = false;
  bool failed = false;

  _InstalledReadFailureFileSystem(
      ProjectWriterFileSystemPort delegate, this.target,
      {this.mutateInstalled = false, this.throwRead = true})
      : super(delegate, linkPath: 'unused');

  @override
  Future<void> rename(String source, String destination) async {
    await delegate.rename(source, destination);
    if (path.equals(destination, target) && source.contains('.staging.')) {
      installed = true;
    }
  }

  @override
  Future<List<int>> readBytes(String file) async {
    if (installed && !failed && path.equals(file, target)) {
      failed = true;
      if (mutateInstalled)
        await delegate.writeBytes(file, utf8.encode('external edit'));
      if (throwRead)
        throw FileSystemException('Injected installed read failure.', file);
    }
    return delegate.readBytes(file);
  }
}
