import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

/// 在真实磁盘上按阶段注入用户保存，验证冲突拒绝、字节保留及回滚。
void main() {
  late Directory root;
  late SafeProjectWriter writer;
  const manifest = '.prototype-builder/ownership.json';
  final original =
      _project({'src/Main.java': 'old', 'src/Old.java': 'obsolete'});
  final next = _project({'src/Main.java': 'new', 'src/Added.java': 'added'});

  setUp(() async {
    root = await Directory.systemTemp.createTemp('zero-writer-conflict-');
    writer = SafeProjectWriter();
  });
  tearDown(() => root.delete(recursive: true));

  Future<List<int>> bytes(String relative) =>
      File(path.join(root.path, relative)).readAsBytes();
  Future<void> noTransactions() async {
    expect(
        await Directory(path.join(root.path, '.prototype-builder'))
            .list()
            .map((entry) => path.basename(entry.path))
            .toList(),
        unorderedEquals(['ownership.json', 'transaction.lock']));
  }

  test('refuses another writer process before ownership installation',
      () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    final user = File(path.join(root.path, 'user.txt'));
    await user.writeAsString('user extension');
    final fs = _ConflictFileSystem(
      installRelative: 'manifest.json',
      onInstall: () async {
        entered.complete();
        await release.future;
      },
    );
    final pending =
        SafeProjectWriter(fileSystem: fs).write(root.path, original);
    try {
      await Future.any([
        entered.future,
        pending.then<void>((_) => throw StateError('writer did not pause')),
      ]).timeout(const Duration(seconds: 10));
      final contender = await _writeFromOtherProcess(root.path);
      expect(contender.exitCode, 1);
      expect((contender.stderr as String).trim(),
          'GENERATION-OUTPUT-LOCK-UNAVAILABLE');
      expect(await File(path.join(root.path, 'child.txt')).exists(), isFalse);
    } finally {
      release.complete();
      await pending;
    }

    final retry = await _writeFromOtherProcess(root.path);
    expect(retry.exitCode, 1);
    expect(retry.stderr, contains('已属于另一个项目'));
    expect(await user.readAsString(), 'user extension');
    await writer.write(root.path, next);
    expect(await bytes('src/Main.java'), utf8.encode('new'));
    await noTransactions();
  });

  for (final target in ['src/Main.java', 'src/Old.java', manifest]) {
    test('preserves edit during staging: $target', () async {
      await writer.write(root.path, original);
      final oldManifest = await bytes(manifest);
      // ownership也采用可解析但字节不同的内容，防止仅比较解码后的模型。
      final edit =
          target == manifest ? [...oldManifest, 10] : utf8.encode('user');
      final fs = _ConflictFileSystem(onStaged: () async {
        await File(path.join(root.path, target)).writeAsBytes(edit);
      });
      await expectLater(
          SafeProjectWriter(fileSystem: fs).write(root.path, next),
          throwsA(isA<ProjectGenerationException>()));
      expect(fs.triggered, isTrue);
      expect(await bytes(target), edit);
      if (target != 'src/Main.java')
        expect(await bytes('src/Main.java'), utf8.encode('old'));
      if (target != 'src/Old.java')
        expect(await bytes('src/Old.java'), utf8.encode('obsolete'));
      if (target != manifest) expect(await bytes(manifest), oldManifest);
      expect(
          await File(path.join(root.path, 'src/Added.java')).exists(), isFalse);
      await noTransactions();
    });
  }

  for (final target in ['src/Main.java', manifest]) {
    test('checks bytes actually moved to backup: $target', () async {
      await writer.write(root.path, original);
      final oldManifest = await bytes(manifest);
      final edit =
          target == manifest ? [...oldManifest, 10] : utf8.encode('user');
      final fs = _ConflictFileSystem(
          backupTarget: path.join(root.path, target),
          onBackup: (backup) => File(backup).writeAsBytes(edit));
      await expectLater(
          SafeProjectWriter(fileSystem: fs).write(root.path, next),
          throwsA(isA<ProjectGenerationException>()));
      expect(fs.triggered, isTrue);
      expect(await bytes(target), edit);
      expect(await bytes('src/Old.java'), utf8.encode('obsolete'));
      if (target != manifest) expect(await bytes(manifest), oldManifest);
      await noTransactions();
    });
  }

  test('restores a project manifest.json independently of ownership', () async {
    final before = _project({'manifest.json': 'old project manifest'});
    final after = _project({'manifest.json': 'updated project manifest'});
    await writer.write(root.path, before);
    final ownership = await bytes(manifest);
    final fs = _ConflictFileSystem(
      unknownInstallTarget: path.join(root.path, 'manifest.json'),
    );
    await expectLater(
      SafeProjectWriter(fileSystem: fs).write(root.path, after),
      throwsA(isA<ProjectGenerationException>().having(
          (error) => error.writeRecovery, 'recovery', ProjectWriteRecovery.rolledBack)),
    );
    expect(fs.triggered, isTrue);
    expect(await bytes('manifest.json'), utf8.encode('old project manifest'));
    expect(await bytes(manifest), ownership);
    await noTransactions();
  });

  for (final relative in ['new/src/Main.java', 'manifest.json']) {
    test('rejects changed staged bytes before installing $relative', () async {
      await writer.write(root.path, original);
      final ownership = await bytes(manifest);
      final fs = _ConflictFileSystem(onStaged: () async {
        final staging = await Directory(path.join(root.path, '.prototype-builder'))
            .list()
            .firstWhere((entry) => path.basename(entry.path).startsWith('.staging.'));
        await File(path.join(staging.path, relative)).writeAsString('changed');
      });
      await expectLater(
        SafeProjectWriter(fileSystem: fs).write(root.path, next),
        throwsA(isA<ProjectGenerationException>().having(
            (error) => error.writeRecovery, 'recovery', ProjectWriteRecovery.rolledBack)),
      );
      expect(fs.triggered, isTrue);
      expect(await bytes('src/Main.java'), utf8.encode('old'));
      expect(await bytes(manifest), ownership);
      await noTransactions();
    });
  }

  for (final deleted in [false, true]) {
    test('late edit to a preserved file rolls back the delta, deleted=$deleted',
        () async {
      const kept = 'README.md';
      await writer.write(
          root.path, _project({kept: 'preserved', 'src/Main.java': 'old'}));
      final before = await bytes(manifest);
      final file = File(path.join(root.path, kept));
      final fs = _ConflictFileSystem(
        installRelative: 'src/Main.java',
        onInstall: () async {
          if (deleted) {
            await file.delete();
          } else {
            await file.writeAsString('concurrent edit');
          }
        },
      );
      await expectLater(
        SafeProjectWriter(fileSystem: fs).write(
            root.path, _project({kept: 'preserved', 'src/Main.java': 'new'})),
        throwsA(isA<ProjectGenerationException>()
            .having((error) => error.failureKind, 'failure kind',
                ProjectGenerationFailureKind.managedFileModified)
            .having((error) => error.relatedFile, 'file', kept)
            .having((error) => error.writeRecovery, 'recovery',
                ProjectWriteRecovery.rolledBack)),
      );
      expect(fs.triggered, isTrue);
      expect(await bytes('src/Main.java'), utf8.encode('old'));
      expect(await bytes(manifest), before);
      if (deleted) {
        expect(await file.exists(), isFalse);
      } else {
        expect(await file.readAsString(), 'concurrent edit');
      }
      await noTransactions();
    });
  }

  for (final regenerate in [false, true]) {
    test('preserves new unowned target before install, regenerate=$regenerate',
        () async {
      if (regenerate) await writer.write(root.path, original);
      final oldManifest = regenerate ? await bytes(manifest) : null;
      final target = File(path.join(root.path, 'src/Added.java'));
      final fs = _ConflictFileSystem(
          installRelative: 'src/Added.java',
          onInstall: () async {
            await target.parent.create(recursive: true);
            await target.writeAsString('user');
          });
      await expectLater(
          SafeProjectWriter(fileSystem: fs).write(root.path, next),
          throwsA(isA<ProjectGenerationException>()));
      expect(fs.triggered, isTrue);
      expect(await target.readAsString(), 'user');
      if (regenerate) {
        expect(await bytes('src/Main.java'), utf8.encode('old'));
        expect(await bytes('src/Old.java'), utf8.encode('obsolete'));
        expect(await bytes(manifest), oldManifest);
        await noTransactions();
      } else {
        expect(await File(path.join(root.path, manifest)).exists(), isFalse);
        expect(await File(path.join(root.path, 'src/Main.java')).exists(),
            isFalse);
      }
    });
  }

  test('preserves ownership created before first manifest install', () async {
    final fs = _ConflictFileSystem(
        installRelative: 'manifest.json',
        onInstall: () async {
          await File(path.join(root.path, manifest))
              .writeAsString('user ownership');
        });
    await expectLater(SafeProjectWriter(fileSystem: fs).write(root.path, next),
        throwsA(isA<ProjectGenerationException>()));
    expect(fs.triggered, isTrue);
    expect(await File(path.join(root.path, manifest)).readAsString(),
        'user ownership');
    expect(await File(path.join(root.path, 'src/Main.java')).exists(), isFalse);
    expect(
        await File(path.join(root.path, 'src/Added.java')).exists(), isFalse);
    await noTransactions();
  });

  for (final target in ['src/Main.java', manifest]) {
    for (final duringBackup in [true, false]) {
      test(
          'restores move reported failed after completion: '
          '$target backup=$duringBackup', () async {
        await writer.write(root.path, original);
        final oldManifest = await bytes(manifest);
        final user = File(path.join(root.path, 'UserExtension.java'));
        await user.writeAsString('user extension');
        final destination = path.join(root.path, target);
        final fs = _ConflictFileSystem(
          unknownBackupSource: duringBackup ? destination : null,
          unknownInstallTarget: duringBackup ? null : destination,
        );
        await expectLater(
          SafeProjectWriter(fileSystem: fs).write(root.path, next),
          throwsA(isA<ProjectGenerationException>().having(
              (error) => error.writeRecovery,
              'recovery',
              ProjectWriteRecovery.rolledBack)),
        );
        expect(fs.triggered, isTrue);
        expect(await bytes('src/Main.java'), utf8.encode('old'));
        expect(await bytes('src/Old.java'), utf8.encode('obsolete'));
        expect(await bytes(manifest), oldManifest);
        expect(await user.readAsString(), 'user extension');
        expect(await File(path.join(root.path, 'src/Added.java')).exists(),
            isFalse);
        await noTransactions();

        await writer.write(root.path, next);
        final exact = await writer.write(root.path, next);
        expect(exact.noChanges, isTrue);
        expect(await bytes('src/Main.java'), utf8.encode('new'));
        expect(await user.readAsString(), 'user extension');
        await noTransactions();
      });
    }

    test('restores backup after transient backup read failure: $target',
        () async {
      await writer.write(root.path, original);
      final oldManifest = await bytes(manifest);
      final fs = _ConflictFileSystem(failBackupReadRelative: target);
      await expectLater(
          SafeProjectWriter(fileSystem: fs).write(root.path, next),
          throwsA(predicate<ProjectGenerationException>((error) =>
              error.message.contains('文件已回滚') &&
              !error.message.contains('回滚未完成'))));
      expect(fs.triggered, isTrue);
      expect(await bytes('src/Main.java'), utf8.encode('old'));
      expect(await bytes('src/Old.java'), utf8.encode('obsolete'));
      expect(await bytes(manifest), oldManifest);
      await noTransactions();
    });

    test('retains original backup if target reappears before install: $target',
        () async {
      await writer.write(root.path, original);
      final oldManifest = await bytes(manifest);
      final stagedRelative = target == manifest ? 'manifest.json' : target;
      final fs = _ConflictFileSystem(
          installRelative: stagedRelative,
          onInstall: () async {
            await File(path.join(root.path, target)).writeAsString('user');
          });
      await expectLater(
          SafeProjectWriter(fileSystem: fs).write(root.path, next),
          throwsA(predicate<ProjectGenerationException>(
              (error) => error.message.contains('回滚未完成'))));
      expect(fs.triggered, isTrue);
      expect(await bytes(target), utf8.encode('user'));
      expect(await bytes('src/Old.java'), utf8.encode('obsolete'));
      expect(
          await File(path.join(root.path, 'src/Added.java')).exists(), isFalse);
      final backups = await Directory(
              path.join(root.path, '.prototype-builder'))
          .list()
          .where((entry) => path.basename(entry.path).startsWith('.backup.'))
          .toList();
      expect(backups, hasLength(1));
      expect(
          await File(path.join(backups.single.path, 'old', target))
              .readAsBytes(),
          target == manifest ? oldManifest : utf8.encode('old'));
      if (target != manifest) expect(await bytes(manifest), oldManifest);
    });
  }

  test('keeps recovery files if the installed target was edited before error',
      () async {
    await writer.write(root.path, original);
    final oldManifest = await bytes(manifest);
    final destination = path.join(root.path, 'src/Main.java');
    final fs = _ConflictFileSystem(
      unknownInstallTarget: destination,
      onUnknownMove: () => File(destination).writeAsString('external edit'),
    );
    await expectLater(
      SafeProjectWriter(fileSystem: fs).write(root.path, next),
      throwsA(isA<ProjectGenerationException>().having(
          (error) => error.writeRecovery,
          'recovery',
          ProjectWriteRecovery.manualRecoveryRequired)),
    );
    expect(fs.triggered, isTrue);
    expect(await File(destination).readAsString(), 'external edit');
    expect(await bytes(manifest), oldManifest);
    final entries = await Directory(path.join(root.path, '.prototype-builder'))
        .list()
        .toList();
    final backup = entries
        .singleWhere((item) => path.basename(item.path).startsWith('.backup.'));
    expect(
        await File(path.join(backup.path, 'old/src/Main.java')).readAsString(),
        'old');
    expect(
        entries
            .where((item) => path.basename(item.path).startsWith('.staging.')),
        hasLength(1));
  });

  test('regeneration still rebuilds missing owned files', () async {
    await writer.write(root.path, original);
    await File(path.join(root.path, 'src/Main.java')).delete();
    await writer.write(root.path, next);
    expect(await bytes('src/Main.java'), utf8.encode('new'));
    expect(await bytes('src/Added.java'), utf8.encode('added'));
    expect(await File(path.join(root.path, 'src/Old.java')).exists(), isFalse);
    await noTransactions();
  });
}

Future<ProcessResult> _writeFromOtherProcess(String root) => Process.run(
      Platform.resolvedExecutable,
      [
        '--packages=.dart_tool/package_config.json',
        'test/fixtures/project_writer_child.dart',
        root
      ],
      stderrEncoding: utf8,
    );

GeneratedProject _project(Map<String, String> files) =>
    GeneratedProject(projectId: 'conflict', profileId: 'test-v1', files: [
      for (final file in files.entries)
        GeneratedProjectFile(
            path: file.key, contents: file.value, sourceRef: 'test')
    ]);

/// 仅在指定操作触发一次回调，所有其他操作使用真实文件系统。
class _ConflictFileSystem implements ProjectWriterFileSystemPort {
  final delegate = const IoProjectWriterFileSystem();
  final Future<void> Function()? onStaged;
  final String? backupTarget;
  final Future<void> Function(String)? onBackup;
  final String? installRelative;
  final Future<void> Function()? onInstall;
  final String? failBackupReadRelative;
  final String? unknownBackupSource;
  final String? unknownInstallTarget;
  final Future<void> Function()? onUnknownMove;
  bool triggered = false;

  _ConflictFileSystem(
      {this.onStaged,
      this.backupTarget,
      this.onBackup,
      this.installRelative,
      this.onInstall,
      this.failBackupReadRelative,
      this.unknownBackupSource,
      this.unknownInstallTarget,
      this.onUnknownMove});

  @override
  Future<void> writeBytes(String target, List<int> bytes) async {
    await delegate.writeBytes(target, bytes);
    if (!triggered &&
        onStaged != null &&
        target.contains('.staging.') &&
        path.basename(target) == 'manifest.json') {
      triggered = true;
      await onStaged!();
    }
  }

  @override
  Future<List<int>> readBytes(String target) async {
    if (!triggered &&
        failBackupReadRelative != null &&
        target.contains('.backup.') &&
        path
            .normalize(target)
            .endsWith(path.normalize(failBackupReadRelative!))) {
      triggered = true;
      throw FileSystemException('Injected backup read failure.', target);
    }
    if (!triggered &&
        onInstall != null &&
        target.contains('.staging.') &&
        path.normalize(target).endsWith(path.normalize(installRelative!))) {
      triggered = true;
      await onInstall!();
    }
    return delegate.readBytes(target);
  }

  @override
  Future<void> rename(String source, String target) async {
    await delegate.rename(source, target);
    if (!triggered &&
        ((unknownBackupSource != null &&
                path.equals(source, unknownBackupSource!) &&
                target.contains('.backup.')) ||
            (unknownInstallTarget != null &&
                path.equals(target, unknownInstallTarget!) &&
                source.contains('.staging.')))) {
      triggered = true;
      await onUnknownMove?.call();
      throw FileSystemException(
          'Injected error after rename completed.', target);
    }
    if (!triggered &&
        onBackup != null &&
        path.equals(source, backupTarget!) &&
        target.contains('.backup.')) {
      triggered = true;
      await onBackup!(target);
    }
  }

  @override
  Future<String> canonicalPath(String target) => delegate.canonicalPath(target);
  @override
  Future<void> createDirectory(String target) =>
      delegate.createDirectory(target);
  @override
  Future<void> delete(String target, {required bool recursive}) =>
      delegate.delete(target, recursive: recursive);
  @override
  Future<ProjectEntryType> type(String target) => delegate.type(target);
}
