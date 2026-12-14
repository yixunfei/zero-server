import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'blueprint_file_reader.dart';
import 'blueprint_file_writer.dart';
import 'storage.dart';

String _digest(String text) => sha256.convert(utf8.encode(text)).toString();

/// 每次编辑使用独立的随机文件名，不以项目 ID 覆盖已有恢复副本。
String newRecoveryId() {
  final random = Random.secure();
  return List.generate(
      16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

typedef RecoveryEntry = ({
  String slot,
  String name,
  DateTime modified,
  String digest
});

/// 仅用于历史核对。没有路径、凭据、配置正文、文件列表或可重用的来源确认。
class WriteReceipt {
  final String schemaVersion;
  final String signature;
  final DateTime completedAt;
  final bool planOnly;
  final int created, updated, removed, unchanged;

  static String _signature(BlueprintDocument blueprint) {
    final data = const BlueprintCodec().normalize(blueprint);
    data.remove('editorView');
    return _digest(jsonEncode(data));
  }

  WriteReceipt(BlueprintDocument blueprint, ProjectWriteReport report,
      {required this.completedAt, required this.planOnly})
      : schemaVersion = blueprint.schemaVersion,
        signature = _signature(blueprint),
        created = report.created.length,
        updated = report.updated.length,
        removed = report.removed.length,
        unchanged = report.unchanged.length;

  bool matches(BlueprintDocument blueprint) =>
      signature == _signature(blueprint);

  Map<String, Object> _json() => {
        'schema': schemaVersion,
        'signature': signature,
        'at': completedAt.toUtc().toIso8601String(),
        'planOnly': planOnly,
        'created': created,
        'updated': updated,
        'removed': removed,
        'unchanged': unchanged,
      };

  WriteReceipt._read(Map<String, dynamic> data)
      : schemaVersion = data['schema'] as String,
        signature = data['signature'] as String,
        completedAt = DateTime.parse(data['at'] as String),
        planOnly = data['planOnly'] as bool,
        created = data['created'] as int,
        updated = data['updated'] as int,
        removed = data['removed'] as int,
        unchanged = data['unchanged'] as int {
    if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(schemaVersion) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(signature) ||
        [created, updated, removed, unchanged].any((value) => value < 0)) {
      throw const FormatException('回执格式无效');
    }
  }
}

/// 工作台私有数据。读取无创建副作用，临时文件落盘后同目录替换。
class WorkbenchHistory {
  final Directory root;
  const WorkbenchHistory(this.root);
  static final _slot = RegExp(r'^[a-f0-9]{32}$');

  Future<Directory?> _directory({bool create = false}) async {
    final dir = Directory(path.join(root.path, 'history'));
    final type = await FileSystemEntity.type(dir.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      if (!create) return null;
      await dir.create(recursive: true);
    }
    if (await FileSystemEntity.type(dir.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        !path.isWithin(await root.resolveSymbolicLinks(),
            await dir.resolveSymbolicLinks())) {
      throw const BlueprintStoreException('历史目录不可用。');
    }
    return dir;
  }

  String _file(String slot) {
    if (!_slot.hasMatch(slot)) throw const FormatException('恢复标识无效');
    return 'draft-$slot.json';
  }

  Future<File?> _existing(String name) async {
    final dir = await _directory();
    if (dir == null) return null;
    final file = File(path.join(dir.path, name));
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.file)
      throw const BlueprintStoreException('历史记录必须是普通文件。');
    return file;
  }

  Future<void> _put(String name, String contents) async {
    final dir = (await _directory(create: true))!;
    final staging = File(path.join(dir.path, '$name.${newRecoveryId()}.tmp'));
    final bytes = BlueprintFileWriter.checkedBytes(contents);
    await staging.create(exclusive: true);
    try {
      await staging.writeAsBytes(bytes, flush: true);
      await _existing(name);
      await staging.rename(path.join(dir.path, name));
    } finally {
      if (await staging.exists()) await staging.delete();
    }
  }

  /// 恢复使用与正式草稿相同的敏感信息及格式校验，不接受任意原始输入。
  Future<void> saveRecovery(String slot, BlueprintDocument document) async {
    final name = _file(slot);
    final contents = encodeStoredBlueprint(document);
    await _put(name, contents);
  }

  Future<List<RecoveryEntry>> recoveries() async {
    final dir = await _directory();
    if (dir == null) return const [];
    final result = <RecoveryEntry>[];
    await for (final item in dir.list(followLinks: false)) {
      final match = RegExp(r'^draft-([a-f0-9]{32})\.json$')
          .firstMatch(path.basename(item.path));
      if (match == null || item is! File) continue;
      try {
        final text = await const BlueprintFileReader().read(item.path);
        final doc = const BlueprintCodec().decode(text);
        result.add((
          slot: match[1]!,
          name: doc.project.name,
          modified: await item.lastModified(),
          digest: _digest(text)
        ));
      } on Object {
        // 损坏记录保留原件，仍可选择其他可读副本。
        result.add((
          slot: match[1]!,
          name: '副本无法读取，原文件已保留',
          modified: DateTime.fromMillisecondsSinceEpoch(0),
          digest: ''
        ));
      }
    }
    result.sort((a, b) => b.modified.compareTo(a.modified));
    return List.unmodifiable(result);
  }

  Future<BlueprintDocument> recover(RecoveryEntry entry) async {
    final file = await _existing(_file(entry.slot));
    if (file != null) {
      final text = await const BlueprintFileReader().read(file.path);
      if (_digest(text) == entry.digest)
        return const BlueprintCodec().decode(text);
    }
    throw const BlueprintStoreException('副本已变化，请重新打开列表。');
  }

  Future<void> forget(String slot, {String? expected}) async {
    final file = await _existing(_file(slot));
    if (file == null) return;
    if (expected != null &&
        _digest(await const BlueprintFileReader().read(file.path)) != expected)
      return;
    await file.delete();
  }

  String _receipt(String id) => 'receipt-${_digest(id)}.json';

  Future<void> saveReceipt(String projectId, WriteReceipt receipt) =>
      _put(_receipt(projectId), jsonEncode(receipt._json()));

  Future<WriteReceipt?> receipt(String projectId) async {
    final file = await _existing(_receipt(projectId));
    if (file == null) return null;
    if (await file.length() > 2048) throw const FormatException('回执超出大小限制');
    return WriteReceipt._read(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>);
  }
}
