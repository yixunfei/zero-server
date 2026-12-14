import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_domain/prototype_domain.dart';

import 'ports.dart';
import 'project_writer.dart';

/// 正式草稿和恢复副本共用持久化边界。
String encodeStoredBlueprint(BlueprintDocument blueprint,
    [BlueprintCodec codec = const BlueprintCodec()]) {
  // 所有敏感值/schema检查先于创建目录、暂存或接触旧草稿。
  for (final source in blueprint.artifacts) {
    if (source.kind == SourceKind.local &&
        source.relativeRoot != null &&
        RegExp(r'^(?:[A-Za-z]:[\\/]|[\\/])').hasMatch(source.relativeRoot!)) {
      throw const BlueprintStoreException('蓝图不能保存本机绝对来源路径。');
    }
  }
  return codec.encode(blueprint);
}

/// 用户草稿存储。读取无写盘副作用；保存有摘要冲突检查及可恢复备份。
/// 同进程同草稿串行，有限检查不构成跨进程文件事务；保存期间避免其他写入者。
class JsonFileBlueprintStore implements BlueprintDraftStorePort {
  static final Map<String, Future<void>> _saveTails = {};

  final Directory root;
  final BlueprintCodec codec;
  final ProjectWriterFileSystemPort fileSystem;

  const JsonFileBlueprintStore({
    required this.root,
    this.codec = const BlueprintCodec(),
    this.fileSystem = const IoProjectWriterFileSystem(),
  });

  @override
  Future<BlueprintDocument?> load(String id) async {
    _validateId(id);
    final directory = await _draftDirectory(create: false);
    if (directory == null) return null;
    return (await _readOwned(path.join(directory.path, '$id.json'), id))
        ?.document;
  }

  @override
  Future<List<BlueprintDraftInfo>> listDrafts() async {
    final directory = await _draftDirectory(create: false);
    if (directory == null) return const [];
    final drafts = <BlueprintDraftInfo>[];
    await for (final entry in directory.list(followLinks: false)) {
      final filename = path.basename(entry.path);
      if (!filename.endsWith('.json')) continue;
      final id = filename.substring(0, filename.length - 5);
      DateTime? modified;
      try {
        _validateId(id);
        // 先拒绝链接和非普通文件，再读摘要或内容，不读取外部链接目标。
        final saved = await _readOwned(entry.path, id);
        if (saved == null) continue;
        modified = (await entry.stat()).modified;
        drafts.add(BlueprintDraftInfo(
          id: id,
          name: saved.document.project.name,
          modifiedAt: modified,
        ));
      } on Object {
        drafts.add(BlueprintDraftInfo(
          id: id,
          modifiedAt: modified,
          issue: '草稿损坏、标识不匹配或路径不安全；原文件已保留。',
        ));
      }
    }
    drafts.sort((a, b) {
      final time = (b.modifiedAt?.millisecondsSinceEpoch ?? -1)
          .compareTo(a.modifiedAt?.millisecondsSinceEpoch ?? -1);
      return time != 0 ? time : a.id.compareTo(b.id);
    });
    return List.unmodifiable(drafts);
  }

  @override
  Future<void> save(BlueprintDocument blueprint) async {
    _validateId(blueprint.project.id);
    final bytes = utf8.encode(encodeStoredBlueprint(blueprint, codec));
    final key = path.normalize(path.absolute(root.path));
    final queueKey =
        '${Platform.isWindows ? key.toLowerCase() : key}/${blueprint.project.id.toLowerCase()}';
    final previous = _saveTails[queueKey] ?? Future<void>.value();
    final completed = Completer<void>();
    _saveTails[queueKey] = completed.future;
    try {
      await previous;
      await _save(blueprint.project.id, bytes, blueprint.schemaVersion);
    } finally {
      completed.complete();
      if (identical(_saveTails[queueKey], completed.future)) {
        _saveTails.remove(queueKey);
      }
    }
  }

  Future<void> _save(String id, List<int> bytes, String schemaVersion) async {
    final directory = (await _draftDirectory(create: true))!;
    final target = path.join(directory.path, '$id.json');
    final previous = await _readOwned(target, id);
    final retainLegacy = schemaVersion == ModuleInstanceSpec.schemaVersion &&
        (previous?.document.schemaVersion.startsWith('1.') ?? false);
    final random = Random.secure();
    final nonce = List.generate(
            16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
    final staging = '$target.staging.$nonce';
    final backup = '$target.backup.$nonce';
    final expected = sha256.convert(bytes).toString();
    var backedUp = false;
    var installed = false;
    var backupAttempted = false;
    var installAttempted = false;
    try {
      await _requireMissing(staging);
      await _requireMissing(backup);
      await fileSystem.writeBytes(staging, bytes);
      await _requireDigest(staging, expected);
      await _requireCurrent(target, id, previous?.digest);
      if (previous != null) {
        await _requireMissing(backup);
        backupAttempted = true;
        await fileSystem.rename(target, backup);
        backedUp = true;
        await _requireDigest(backup, previous.digest);
      }
      await _requireMissing(target);
      await _requireDigest(staging, expected);
      installAttempted = true;
      await fileSystem.rename(staging, target);
      installed = true;
      await _requireDigest(target, expected);
      if (backedUp) {
        await _requireDigest(backup, previous!.digest);
        if (!retainLegacy) await fileSystem.delete(backup, recursive: false);
      }
    } on Object catch (error, stack) {
      final failures = <String>[];
      // rename可能已生效后才报告错误；先核对实际路径，不把未知当作未执行。
      // 仅识别本次尝试，暂存写入失败时不会误把原目标当作新安装文件。
      try {
        if (backupAttempted && !backedUp) {
          backedUp = await fileSystem.type(backup) != ProjectEntryType.missing;
        }
        if (installAttempted &&
            !installed &&
            await fileSystem.type(staging) == ProjectEntryType.missing) {
          installed = await fileSystem.type(target) != ProjectEntryType.missing;
        }
      } on Object {
        failures.add('无法核实重命名结果，请保留并复核：$target；$backup；$staging');
      }
      failures.addAll(await _rollback(
        target: target,
        staging: staging,
        backup: backup,
        expected: expected,
        installed: installed,
        backedUp: backedUp,
      ));
      if (failures.isNotEmpty) {
        throw BlueprintStoreException(
          '草稿保存失败；为保护现场保留恢复文件：${failures.join('；')}。',
          cause: error,
        );
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<List<String>> _rollback({
    required String target,
    required String staging,
    required String backup,
    required String expected,
    required bool installed,
    required bool backedUp,
  }) async {
    final failures = <String>[];
    var backupAvailable = false;
    if (backedUp) {
      try {
        backupAvailable =
            await fileSystem.type(backup) == ProjectEntryType.file;
        if (!backupAvailable) {
          failures.add('原备份已缺失或不可用，保留当前目标：$backup');
        }
      } on Object {
        failures.add('无法核实原备份，保留当前目标：$backup');
      }
    }
    // 删除备份可能结果未知；旧数据无法确认存在时绝不删除已安装的新文件。
    if (installed && (!backedUp || backupAvailable)) {
      try {
        await _requireDigest(target, expected);
        await fileSystem.delete(target, recursive: false);
      } on Object {
        failures.add('目标已变化或不可读取，未删除：$target');
      }
    }
    if (backedUp && backupAvailable) {
      try {
        await _requireMissing(target);
        if (await fileSystem.type(backup) != ProjectEntryType.file) {
          throw const BlueprintStoreException('备份不再是普通文件。');
        }
        await fileSystem.rename(backup, target);
      } on Object {
        failures.add('备份未覆盖当前目标，请人工复核：$backup');
      }
    }
    try {
      if (await fileSystem.type(staging) != ProjectEntryType.missing) {
        await _requireDigest(staging, expected);
        await fileSystem.delete(staging, recursive: false);
      }
    } on Object {
      failures.add('暂存已变化或不可读取，原样保留：$staging');
    }
    return failures;
  }

  Future<void> _requireCurrent(String target, String id, String? digest) async {
    final current = await _readOwned(target, id);
    if (current?.digest != digest) {
      throw const BlueprintStoreException('草稿在保存期间发生变化，拒绝覆盖；请重新打开复核。');
    }
  }

  Future<void> _requireMissing(String target) async {
    if (await fileSystem.type(target) != ProjectEntryType.missing) {
      throw const BlueprintStoreException('保存目标或恢复路径已存在，拒绝覆盖。');
    }
  }

  Future<void> _requireDigest(String target, String expected) async {
    if (await fileSystem.type(target) != ProjectEntryType.file ||
        sha256.convert(await fileSystem.readBytes(target)).toString() !=
            expected) {
      throw const BlueprintStoreException('草稿文件类型或摘要发生变化，拒绝继续写入。');
    }
  }

  Future<_StoredDraft?> _readOwned(String target, String id) async {
    final type = await fileSystem.type(target);
    if (type == ProjectEntryType.missing) return null;
    if (type != ProjectEntryType.file) {
      throw const BlueprintStoreException('草稿必须是普通文件，不能读取链接或目录。');
    }
    final bytes = await fileSystem.readBytes(target);
    BlueprintDocument document;
    try {
      document = codec.decode(utf8.decode(bytes));
    } on Object catch (error) {
      throw BlueprintStoreException('草稿内容无效或包含不安全数据，原文件已保留。', cause: error);
    }
    if (document.project.id != id) {
      throw const BlueprintStoreException('草稿内容的项目标识与文件名不一致，拒绝覆盖或打开。');
    }
    return _StoredDraft(document, sha256.convert(bytes).toString());
  }

  Future<Directory?> _draftDirectory({required bool create}) async {
    if (!await root.exists()) {
      if (!create) return null;
      await root.create(recursive: true);
    }
    final rootPath = await root.resolveSymbolicLinks();
    final directory = Directory(path.join(root.path, 'blueprints'));
    final type = await fileSystem.type(directory.path);
    if (type == ProjectEntryType.missing) {
      if (!create) return null;
      await directory.create();
    } else if (type != ProjectEntryType.directory &&
        type != ProjectEntryType.link) {
      throw const BlueprintStoreException('草稿目录不是安全的目录。');
    }
    final resolved = await directory.resolveSymbolicLinks();
    if (!path.isWithin(rootPath, resolved)) {
      throw const BlueprintStoreException('蓝图目录解析到存储根目录之外。');
    }
    return directory;
  }

  void _validateId(String id) {
    if (id.length > 128 ||
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$').hasMatch(id) ||
        id.endsWith('.') ||
        RegExp(r'^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$)',
                caseSensitive: false)
            .hasMatch(id)) {
      throw const BlueprintStoreException('蓝图 ID 含有不安全路径字符或系统保留名称。');
    }
  }
}

class _StoredDraft {
  final BlueprintDocument document;
  final String digest;
  const _StoredDraft(this.document, this.digest);
}

/// 对用户仅显示安全消息；底层cause供诊断保留，不回显可能包含敏感数据的内容。
class BlueprintStoreException implements Exception {
  final String message;
  final Object? cause;
  const BlueprintStoreException(this.message, {this.cause});
  @override
  String toString() => 'BlueprintStoreException: $message';
}
