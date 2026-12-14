import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'project_file_paths.dart';
import 'repository_output_boundary.dart';

enum ProjectEntryType { missing, file, directory, link, other }

abstract interface class ProjectWriterFileSystemPort {
  Future<ProjectEntryType> type(String target);
  Future<String> canonicalPath(String target);
  Future<void> createDirectory(String target);
  Future<List<int>> readBytes(String target);
  Future<void> writeBytes(String target, List<int> bytes);
  Future<void> rename(String source, String target);
  Future<void> delete(String target, {required bool recursive});
}

class IoProjectWriterFileSystem implements ProjectWriterFileSystemPort {
  const IoProjectWriterFileSystem();

  @override
  Future<ProjectEntryType> type(String target) async {
    final result = await FileSystemEntity.type(target, followLinks: false);
    return switch (result) {
      FileSystemEntityType.notFound => ProjectEntryType.missing,
      FileSystemEntityType.file => ProjectEntryType.file,
      FileSystemEntityType.directory => ProjectEntryType.directory,
      FileSystemEntityType.link => ProjectEntryType.link,
      _ => ProjectEntryType.other,
    };
  }

  @override
  Future<String> canonicalPath(String target) =>
      Directory(target).resolveSymbolicLinks();

  @override
  Future<void> createDirectory(String target) async =>
      Directory(target).create();

  @override
  Future<List<int>> readBytes(String target) => File(target).readAsBytes();

  @override
  Future<void> writeBytes(String target, List<int> bytes) =>
      File(target).writeAsBytes(bytes, flush: true);

  @override
  Future<void> rename(String source, String target) async {
    await File(source).rename(target);
  }

  @override
  Future<void> delete(String target, {required bool recursive}) async {
    final type = await FileSystemEntity.type(target, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await Directory(target).delete(recursive: recursive);
    } else {
      await File(target).delete();
    }
  }
}

class FileOwnershipEntry {
  final String path;
  final String sha256;
  final String sourceRef;
  final List<String> requirementRefs;

  const FileOwnershipEntry({
    required this.path,
    required this.sha256,
    required this.sourceRef,
    this.requirementRefs = const [],
  });

  Map<String, dynamic> toJson() => {
        'path': path,
        'owner': FileOwner.generated.name,
        'sha256': sha256,
        'sourceRef': sourceRef,
        'requirementRefs': requirementRefs,
      };

  /// 只接收 generated 归属，避免损坏清单把用户文件当作可覆盖文件。
  factory FileOwnershipEntry.fromJson(Map<String, dynamic> json) {
    if (json['owner'] != FileOwner.generated.name) {
      throw const FormatException('ownership manifest 文件 owner 必须为 generated。');
    }
    return FileOwnershipEntry(
      path: json['path'] as String,
      sha256: json['sha256'] as String,
      sourceRef: json['sourceRef'] as String? ?? 'unknown',
      requirementRefs: (json['requirementRefs'] as List<dynamic>? ?? const [])
          .cast<String>(),
    );
  }
}

class OwnershipManifest {
  final String projectId;
  final String profileId;
  final List<FileOwnershipEntry> files;

  const OwnershipManifest({
    required this.projectId,
    required this.profileId,
    required this.files,
  });

  Map<String, dynamic> toJson() => {
        'schema': 'zero.prototype.project-ownership',
        'schemaVersion': '1.0.0',
        'projectId': projectId,
        'profileId': profileId,
        'files': files.map((file) => file.toJson()).toList(growable: false),
      };

  factory OwnershipManifest.fromJson(Map<String, dynamic> json) {
    if (json['schema'] != 'zero.prototype.project-ownership' ||
        json['schemaVersion'] != '1.0.0') {
      throw const FormatException('不支持的 ownership manifest schema。');
    }
    final projectId = json['projectId'];
    final profileId = json['profileId'];
    final entries = json['files'];
    if (projectId is! String ||
        projectId.trim().isEmpty ||
        profileId is! String ||
        profileId.trim().isEmpty ||
        entries is! List ||
        entries.isEmpty) {
      throw const FormatException('ownership manifest 缺少项目、profile 或非空文件清单。');
    }
    final files = entries
        .map((item) => FileOwnershipEntry.fromJson(
              Map<String, dynamic>.from(item as Map),
            ))
        .toList(growable: false);
    validateProjectFilePaths(files.map((file) => file.path));
    if (files.any((file) => !RegExp(r'^[0-9a-f]{64}$').hasMatch(file.sha256))) {
      throw const FormatException('ownership manifest 含无效文件摘要。');
    }
    return OwnershipManifest(
      projectId: projectId,
      profileId: profileId,
      files: files,
    );
  }
}

/// 一次规范化后的写入目标。首次生成在建目录前及事务内复用相同的文件摘要。
class _WriteTarget {
  final GeneratedProject project;
  final List<GeneratedProjectFile> files;
  late final manifest = SafeProjectWriter._newManifest(project, files);
  late final bytes = utf8
      .encode(const JsonEncoder.withIndent('  ').convert(manifest.toJson()));
  late final hash = SafeProjectWriter._hash(bytes);

  _WriteTarget(this.project, this.files);
}

class SafeProjectWriter implements ProjectWriterPort {
  static const _metadataRelative = '.prototype-builder';
  static const _manifestRelative = '$_metadataRelative/ownership.json';
  static const transactionLockRelativePath =
      '$_metadataRelative/transaction.lock';
  static final Map<String, Future<void>> _rootTails = {};

  final ProjectWriterFileSystemPort fileSystem;
  final Random random;

  /// 复用上次输出时，仅更新已有归属清单的项目。
  final bool requireExistingProject;

  /// 只读预览与写入共享归属、路径和摘要检查。预览不创建目录或事务锁。
  final bool previewOnly;

  /// 仅在确认已有预览时指定。直接生成仍执行完整的归属与冲突检查。
  final String? expectedPreviewId;

  SafeProjectWriter({
    this.fileSystem = const IoProjectWriterFileSystem(),
    Random? random,
    this.requireExistingProject = false,
    this.previewOnly = false,
    this.expectedPreviewId,
  }) : random = random ?? Random.secure();

  @override
  Future<ProjectWriteReport> write(
    String outputDirectory,
    GeneratedProject project,
  ) async {
    // 纯文件树错误在创建目录前拒绝，避免依赖 staging 失败再回滚。
    if (project.projectId.trim().isEmpty || project.profileId.trim().isEmpty) {
      throw const ProjectGenerationException('生成项目标识与 profile 不能为空。');
    }
    final target = _WriteTarget(project, _normalizeFiles(project.files));
    final absoluteRoot = path.normalize(path.absolute(outputDirectory));
    final type = await fileSystem.type(absoluteRoot);
    if (type == ProjectEntryType.missing && requireExistingProject) {
      _rejectMissingProject();
    }
    if (type == ProjectEntryType.missing &&
        (previewOnly || expectedPreviewId != null)) {
      final root = await resolveOutputPath(absoluteRoot);
      final id = _checkPreview(root, target.hash, null, const {});
      if (previewOnly) {
        return ProjectWriteReport(
            outputDirectory: root,
            previewId: id,
            created: target.files.map((file) => file.path).toList(),
            ownershipChanged: true);
      }
    }
    if (previewOnly) {
      if (type != ProjectEntryType.directory) {
        throw const ProjectGenerationException('输出路径不是普通目录。');
      }
      final root = await fileSystem.canonicalPath(absoluteRoot);
      return _withRootLock(root, () => _inspectOrWrite(root, target));
    }
    await _ensureOutputRoot(absoluteRoot, type);
    final root = await fileSystem.canonicalPath(absoluteRoot);
    return _withRootLock(root, () => _writeExclusive(root, target));
  }

  // 旧清单和实际存在的路径一起区分“未改动”和“需要恢复”。
  // 新清单涵盖每个文件的内容、来源和需求。未受管的业务文件不参与比较。
  String _checkPreview(
      String root, String nextHash, String? previousHash, Set<String> present) {
    final id = _hash(utf8.encode(jsonEncode([
      'project-write-v1',
      path.normalize(root),
      previousHash,
      present.toList()..sort(),
      nextHash,
    ])));
    if (expectedPreviewId != null && expectedPreviewId != id) {
      const kind = ProjectGenerationFailureKind.previewChanged;
      throw ProjectGenerationException(kind.summary, failureKind: kind);
    }
    return id;
  }

  Future<void> _ensureOutputRoot(String root, ProjectEntryType type) async {
    if (type == ProjectEntryType.link ||
        type == ProjectEntryType.file ||
        type == ProjectEntryType.other) {
      throw ProjectGenerationException('输出路径不是普通目录：$root');
    }
    if (type == ProjectEntryType.missing) {
      await Directory(path.dirname(root)).create(recursive: true);
      await fileSystem.createDirectory(root);
    }
  }

  Future<ProjectWriteReport> _writeExclusive(
    String root,
    _WriteTarget target,
  ) async {
    final lockPath = path.join(root, transactionLockRelativePath);
    await _validatePathSegments(root, transactionLockRelativePath,
        targetIsFile: true);
    final lockType = await fileSystem.type(lockPath);
    if (lockType == ProjectEntryType.missing) {
      // 空目录和旧输出先只读校验，冲突拒绝时不会创建新的元数据。
      final previous = await _preflight(root, target.project, target.files);
      if (expectedPreviewId != null) {
        _checkPreview(
            root, target.hash, previous.manifestSha256, previous.present);
      }
      await _ensureDirectory(root, _metadataRelative);
    } else if (lockType != ProjectEntryType.file) {
      throw const ProjectGenerationException('生成事务锁不是普通文件。');
    }

    final lock = await File(lockPath).open(mode: FileMode.append);
    try {
      try {
        await lock.lock(FileLock.exclusive, 0, 1);
      } on FileSystemException {
        const kind = ProjectGenerationFailureKind.outputLockUnavailable;
        throw ProjectGenerationException(kind.summary, failureKind: kind);
      }
      if (await lock.length() != 0) {
        throw const ProjectGenerationException('生成事务锁必须是空文件。');
      }
      return await _inspectOrWrite(root, target);
    } finally {
      // 关闭句柄即释放锁。保留空文件，后续写入器始终锁定同一文件。
      await lock.close();
    }
  }

  Future<
      ({
        Map<String, FileOwnershipEntry> oldByPath,
        String? manifestSha256,
        Set<String> present,
      })> _preflight(
    String root,
    GeneratedProject project,
    List<GeneratedProjectFile> files,
  ) async {
    final manifestPath = path.join(root, _manifestRelative);
    final oldSnapshot = await _readManifest(root, manifestPath);
    final oldManifest = oldSnapshot?.manifest;
    if (oldManifest == null && requireExistingProject) _rejectMissingProject();
    if (oldManifest != null && oldManifest.projectId != project.projectId) {
      throw const ProjectGenerationException(
        '输出目录已属于另一个项目，拒绝接管。',
      );
    }
    if (oldManifest != null &&
        (oldManifest.profileId == planOnlyProfileId) !=
            (project.profileId == planOnlyProfileId)) {
      throw const ProjectGenerationException(
        '计划资料包与运行工程必须使用不同输出目录，拒绝跨类型覆盖。',
      );
    }
    final oldByPath = {
      for (final entry in oldManifest?.files ?? const <FileOwnershipEntry>[])
        entry.path: entry,
    };
    final present =
        await _validateTargets(root, files, oldByPath, manifestPath);
    return (
      oldByPath: oldByPath,
      manifestSha256: oldSnapshot?.sha256,
      present: present
    );
  }

  Never _rejectMissingProject() {
    const kind = ProjectGenerationFailureKind.managedOutputMissing;
    throw ProjectGenerationException(kind.summary, failureKind: kind);
  }

  Future<ProjectWriteReport> _inspectOrWrite(
    String root,
    _WriteTarget target,
  ) async {
    final files = target.files;
    final (:oldByPath, :manifestSha256, :present) =
        await _preflight(root, target.project, files);
    final newManifestHash = target.hash;
    // 正式确认必须在独占锁内复核，且先于无变化返回和任何暂存操作。
    final id = previewOnly || expectedPreviewId != null
        ? _checkPreview(root, newManifestHash, manifestSha256, present)
        : null;
    final ownershipChanged = newManifestHash != manifestSha256;
    final nextHashes = {
      for (final file in target.manifest.files) file.path: file.sha256
    };
    final preserved = [
      for (final old in oldByPath.values)
        if (present.contains(old.path) && old.sha256 == nextHashes[old.path])
          old,
    ];
    final unchanged = {for (final entry in preserved) entry.path};
    final writes =
        files.where((file) => !unchanged.contains(file.path)).toList();
    final report = ProjectWriteReport(
      outputDirectory: root,
      previewId: previewOnly ? id : null,
      created: [
        for (final file in writes)
          if (!oldByPath.containsKey(file.path)) file.path
      ],
      updated: [
        for (final file in writes)
          if (oldByPath.containsKey(file.path)) file.path
      ],
      removed:
          oldByPath.keys.where((file) => !nextHashes.containsKey(file)).toList()
            ..sort(),
      unchanged: unchanged.toList()..sort(),
      ownershipChanged: ownershipChanged,
    );
    if (previewOnly) return report;
    if (report.noChanges) {
      await _verifyUnchangedManifest(root, manifestSha256!);
      return report;
    }
    await _applyChanges(
        root,
        writes,
        oldByPath.values.where((entry) => !unchanged.contains(entry.path)),
        preserved,
        nextHashes: nextHashes,
        newManifestHash: newManifestHash,
        manifestBytes: ownershipChanged ? target.bytes : null,
        previousManifestHash: manifestSha256);
    return report;
  }

  Future<void> _applyChanges(
    String root,
    List<GeneratedProjectFile> writes,
    Iterable<FileOwnershipEntry> replacedOrRemoved,
    List<FileOwnershipEntry> preserved, {
    required Map<String, String> nextHashes,
    required String newManifestHash,
    required List<int>? manifestBytes,
    required String? previousManifestHash,
  }) async {
    final nonce =
        '${DateTime.now().microsecondsSinceEpoch}.${random.nextInt(1 << 30)}';
    final metadataDirectory = path.join(root, _metadataRelative);
    final staging = path.join(metadataDirectory, '.staging.$nonce');
    final backup = path.join(metadataDirectory, '.backup.$nonce');
    final stagedRoot = path.join(staging, 'new');
    final backupRoot = path.join(backup, 'old');

    final journal = <_FileChange>[];
    var rollbackComplete = true;
    try {
      await fileSystem.createDirectory(staging);
      await fileSystem.createDirectory(backup);
      await _stageFiles(stagedRoot, writes, manifestBytes, staging);
      await _backupOldFiles(
          root,
          backupRoot,
          replacedOrRemoved,
          path.join(root, _manifestRelative),
          manifestBytes == null ? null : previousManifestHash,
          backup,
          journal);
      await _installFiles(root, stagedRoot, writes, nextHashes, journal);
      // 原位保留的文件不会经过备份摘要检查，提交前再核对，避免写入一份失实的清单。
      for (final entry in preserved) {
        if (!await _validateOwnedFile(root, entry, retained: true)) {
          throw ProjectGenerationException.fileConflict(
              kind: ProjectGenerationFailureKind.managedFileModified,
              relativeFile: entry.path);
        }
      }
      if (manifestBytes == null) {
        await _verifyUnchangedManifest(root, previousManifestHash!);
      } else {
        await _installManifest(root, staging, newManifestHash, journal);
      }
    } on Object catch (error) {
      final conflict = error is ProjectGenerationException ? error : null;
      try {
        await _rollback(root, journal);
      } on Object catch (rollbackError) {
        rollbackComplete = false;
        throw ProjectGenerationException(
          '生成失败：$error；回滚未完成，保留备份 $backup 与暂存 $staging：$rollbackError',
          failureKind: conflict?.failureKind,
          relatedFile: conflict?.relatedFile,
          writeRecovery: ProjectWriteRecovery.manualRecoveryRequired,
        );
      }
      throw ProjectGenerationException('生成失败，文件已回滚：$error',
          failureKind: conflict?.failureKind,
          relatedFile: conflict?.relatedFile,
          writeRecovery: ProjectWriteRecovery.rolledBack);
    } finally {
      if (rollbackComplete) {
        await _cleanupDirectory(staging);
        await _cleanupDirectory(backup);
      }
    }
  }

  List<GeneratedProjectFile> _normalizeFiles(
    List<GeneratedProjectFile> files,
  ) {
    if (files.isEmpty || files.length > 2000) {
      throw const ProjectGenerationException('生成文件数量超出允许范围。');
    }
    try {
      validateProjectFilePaths(files.map((file) => file.path));
    } on FormatException catch (error) {
      throw ProjectGenerationException(error.message);
    }
    final normalized = <GeneratedProjectFile>[];
    for (final file in files) {
      final filePath = file.path;
      if (file.owner != FileOwner.generated) {
        throw ProjectGenerationException('owner 不允许：$filePath');
      }
      normalized.add(GeneratedProjectFile(
        path: filePath,
        contents: file.contents,
        owner: file.owner,
        sourceRef: file.sourceRef,
        requirementRefs: file.requirementRefs.toList()..sort(),
      ));
    }
    normalized.sort((left, right) => left.path.compareTo(right.path));
    return normalized;
  }

  Future<Set<String>> _validateTargets(
    String root,
    List<GeneratedProjectFile> files,
    Map<String, FileOwnershipEntry> oldByPath,
    String manifestPath,
  ) async {
    final nextPaths = files.map((file) => file.path).toSet();
    final present = <String>{};
    for (final old in oldByPath.values) {
      if (await _validateOwnedFile(root, old,
          retained: nextPaths.contains(old.path))) {
        present.add(old.path);
      }
    }
    for (final file in files) {
      if (oldByPath.containsKey(file.path)) continue;
      final target = path.join(root, file.path);
      await _validatePathSegments(root, file.path, targetIsFile: true);
      final type = await fileSystem.type(target);
      if (type == ProjectEntryType.missing) continue;
      throw ProjectGenerationException.fileConflict(
        kind: type == ProjectEntryType.file
            ? ProjectGenerationFailureKind.unownedTarget
            : ProjectGenerationFailureKind.targetNotRegular,
        relativeFile: file.path,
      );
    }
    final manifestType = await fileSystem.type(manifestPath);
    if (manifestType != ProjectEntryType.missing &&
        manifestType != ProjectEntryType.file) {
      throw const ProjectGenerationException('ownership manifest 不是普通文件。');
    }
    return present;
  }

  Future<bool> _validateOwnedFile(String root, FileOwnershipEntry entry,
      {required bool retained}) async {
    final target = path.join(root, entry.path);
    await _validatePathSegments(root, entry.path, targetIsFile: true);
    final type = await fileSystem.type(target);
    if (type == ProjectEntryType.missing) return false;
    if (type != ProjectEntryType.file) {
      throw ProjectGenerationException.fileConflict(
        kind: ProjectGenerationFailureKind.ownedTargetNotRegular,
        relativeFile: entry.path,
      );
    }
    final actual = _hash(await fileSystem.readBytes(target));
    if (actual != entry.sha256) {
      throw ProjectGenerationException.fileConflict(
        kind: retained
            ? ProjectGenerationFailureKind.managedFileModified
            : ProjectGenerationFailureKind.managedFileRemovalConflict,
        relativeFile: entry.path,
      );
    }
    return true;
  }

  Future<void> _verifyUnchangedManifest(
      String root, String expectedHash) async {
    await _validatePathSegments(root, _manifestRelative, targetIsFile: true);
    final target = path.join(root, _manifestRelative);
    if (await fileSystem.type(target) != ProjectEntryType.file ||
        _hash(await fileSystem.readBytes(target)) != expectedHash) {
      throw ProjectGenerationException.fileConflict(
          kind: ProjectGenerationFailureKind.managedFileModified,
          relativeFile: _manifestRelative);
    }
  }

  Future<void> _stageFiles(
    String stagedRoot,
    List<GeneratedProjectFile> files,
    List<int>? manifestBytes,
    String staging,
  ) async {
    for (final file in files) {
      final parent = path.dirname(path.join(stagedRoot, file.path));
      await _ensureDirectory(staging, path.relative(parent, from: staging));
      await fileSystem.writeBytes(
        path.join(stagedRoot, file.path),
        utf8.encode(file.contents),
      );
    }
    if (manifestBytes != null) {
      await fileSystem.writeBytes(
          path.join(staging, 'manifest.json'), manifestBytes);
    }
  }

  Future<void> _backupOldFiles(
    String root,
    String backupRoot,
    Iterable<FileOwnershipEntry> entries,
    String manifestPath,
    String? manifestSha256,
    String backup,
    List<_FileChange> journal,
  ) async {
    final ordered = entries.toList()
      ..sort((left, right) => left.path.compareTo(right.path));
    for (final entry in ordered) {
      final source = path.join(root, entry.path);
      await _validatePathSegments(root, entry.path, targetIsFile: true);
      if (await fileSystem.type(source) == ProjectEntryType.missing) continue;
      await _moveToBackup(
          source, entry.path, entry.sha256, backupRoot, backup, journal);
    }
    // 首次预检没有清单时不接管后来出现的清单，由安装前冲突检查拒绝。
    if (manifestSha256 != null) {
      await _validatePathSegments(root, _manifestRelative, targetIsFile: true);
      await _moveToBackup(
        manifestPath,
        _manifestRelative,
        manifestSha256,
        backupRoot,
        backup,
        journal,
      );
    }
  }

  Future<void> _moveToBackup(
    String source,
    String relative,
    String expectedSha256,
    String backupRoot,
    String backup,
    List<_FileChange> journal,
  ) async {
    if (await fileSystem.type(source) != ProjectEntryType.file) {
      throw ProjectGenerationException('备份目标不再是普通文件：$relative');
    }
    final target = path.join(backupRoot, relative);
    final parent = path.dirname(target);
    await _ensureDirectory(backup, path.relative(parent, from: backup));
    final change = _FileChange(destination: source, backup: target);
    journal.add(change);
    await fileSystem.rename(source, target);
    change.backupMoved = true;
    // 核对实际移走的字节；冲突也已入journal，回滚会保留并恢复用户保存。
    if (await fileSystem.type(target) != ProjectEntryType.file ||
        _hash(await fileSystem.readBytes(target)) != expectedSha256) {
      throw ProjectGenerationException('预检后文件发生变化，拒绝继续生成：$relative');
    }
  }

  Future<void> _installFiles(
    String root,
    String stagedRoot,
    List<GeneratedProjectFile> files,
    Map<String, String> nextHashes,
    List<_FileChange> journal,
  ) async {
    for (final file in files) {
      final staged = path.join(stagedRoot, file.path);
      final target = path.join(root, file.path);
      // 父链由 _ensureDirectory 逐段核验，安装前另行检查目标必须缺失。
      await _ensureDirectory(root, path.dirname(file.path));
      await _installStagedFile(staged, target, nextHashes[file.path]!, journal);
    }
  }

  Future<void> _installManifest(
    String root,
    String staging,
    String expectedHash,
    List<_FileChange> journal,
  ) async {
    final target = path.join(root, _manifestRelative);
    final source = path.join(staging, 'manifest.json');
    await _installStagedFile(source, target, expectedHash, journal);
  }

  /// 在安装前固定回滚依据，避免安装后读取失败使已安装文件无法恢复。
  /// 安装后仍校验内容；回滚只删除摘要匹配的文件，外部修改保留现场。
  Future<void> _installStagedFile(
    String source,
    String target,
    String expectedHash,
    List<_FileChange> journal,
  ) async {
    if (_hash(await fileSystem.readBytes(source)) != expectedHash) {
      throw FileSystemException('暂存文件与生成计划摘要不一致，拒绝安装。', source);
    }
    if (await fileSystem.type(target) != ProjectEntryType.missing) {
      throw ProjectGenerationException('安装目标已出现，拒绝覆盖：$target');
    }
    final change = _FileChange(destination: target, stagedSource: source)
      ..installedSha256 = expectedHash;
    journal.add(change);
    await fileSystem.rename(source, target);
    change.newFileInstalled = true;
    if (_hash(await fileSystem.readBytes(target)) != expectedHash) {
      throw FileSystemException('安装后文件摘要不一致，拒绝继续生成。', target);
    }
  }

  Future<void> _rollback(String root, List<_FileChange> journal) async {
    final failures = <String>[];
    for (final change in journal.reversed) {
      try {
        if (await _installedDuringAttempt(change)) {
          final type = await fileSystem.type(change.destination);
          if (type != ProjectEntryType.missing) {
            if (type != ProjectEntryType.file ||
                _hash(await fileSystem.readBytes(change.destination)) !=
                    change.installedSha256) {
              throw FileSystemException('回滚目标已被修改，拒绝删除。', change.destination);
            }
            await fileSystem.delete(change.destination, recursive: false);
          }
        }
        final backup = change.backup;
        if (backup != null && await _backupDuringAttempt(change, backup)) {
          final currentType = await fileSystem.type(change.destination);
          if (currentType != ProjectEntryType.missing) {
            throw FileSystemException('恢复目标已存在，拒绝覆盖。', change.destination);
          }
          await _ensureDirectory(root,
              path.dirname(path.relative(change.destination, from: root)));
          await fileSystem.rename(backup, change.destination);
        }
      } on Object catch (error) {
        failures.add('$error');
      }
    }
    if (failures.isNotEmpty) {
      throw ProjectGenerationException(failures.join('；'));
    }
  }

  /// 移动可能已完成才报错。只有暂存源已经移走时，才核对安装目标的摘要。
  Future<bool> _installedDuringAttempt(_FileChange change) async {
    if (change.newFileInstalled) return true;
    final source = change.stagedSource;
    if (source == null) return false;
    final type = await fileSystem.type(source);
    if (type == ProjectEntryType.missing) return true;
    if (type == ProjectEntryType.file) return false;
    throw FileSystemException('无法核实安装移动，保留暂存。', source);
  }

  /// 原目标仍在且没有备份时无需恢复。存在的普通备份按实际字节恢复。
  Future<bool> _backupDuringAttempt(_FileChange change, String backup) async {
    final type = await fileSystem.type(backup);
    if (type == ProjectEntryType.file) return true;
    if (type == ProjectEntryType.missing &&
        !change.backupMoved &&
        await fileSystem.type(change.destination) != ProjectEntryType.missing) {
      return false;
    }
    throw FileSystemException('无法核实原备份，保留现场。', backup);
  }

  Future<({OwnershipManifest manifest, String sha256})?> _readManifest(
    String root,
    String manifestPath,
  ) async {
    await _validatePathSegments(root, _manifestRelative, targetIsFile: true);
    final type = await fileSystem.type(manifestPath);
    if (type == ProjectEntryType.missing) return null;
    if (type != ProjectEntryType.file) {
      throw const ProjectGenerationException('ownership manifest 不是普通文件。');
    }
    try {
      final bytes = await fileSystem.readBytes(manifestPath);
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map)
        throw const FormatException('manifest 必须是 JSON object。');
      return (
        manifest:
            OwnershipManifest.fromJson(Map<String, dynamic>.from(decoded)),
        sha256: _hash(bytes),
      );
    } on Object catch (error) {
      throw ProjectGenerationException('ownership manifest 无法验证：$error');
    }
  }

  Future<void> _ensureDirectory(String root, String relative) async {
    if (relative == '.' || relative.isEmpty) return;
    var current = root;
    for (final segment in path.split(relative)) {
      current = path.join(current, segment);
      final type = await fileSystem.type(current);
      if (type == ProjectEntryType.link) {
        throw ProjectGenerationException('拒绝穿过符号链接/junction：$current');
      }
      if (type == ProjectEntryType.file || type == ProjectEntryType.other) {
        throw ProjectGenerationException('目标父路径不是目录：$current');
      }
      if (type == ProjectEntryType.missing) {
        await fileSystem.createDirectory(current);
      }
      final canonical = await fileSystem.canonicalPath(current);
      if (!_within(root, canonical)) {
        throw ProjectGenerationException('目录解析到根目录之外：$current');
      }
    }
  }

  Future<void> _validatePathSegments(
    String root,
    String relative, {
    required bool targetIsFile,
  }) async {
    final parts = path.split(relative);
    var current = root;
    for (var index = 0; index < parts.length; index++) {
      current = path.join(current, parts[index]);
      final type = await fileSystem.type(current);
      if (type == ProjectEntryType.link) {
        throw ProjectGenerationException('路径包含符号链接/junction：$current');
      }
      // 缺失目录下没有可核验的子项；实际安装会重新核验并创建父链。
      if (type == ProjectEntryType.missing) return;
      final isTarget = index == parts.length - 1;
      if (!isTarget && type == ProjectEntryType.file) {
        throw ProjectGenerationException('文件阻断了目标目录路径：$current');
      }
      if (isTarget && targetIsFile && type == ProjectEntryType.directory) {
        throw ProjectGenerationException('目标文件路径是目录：$relative');
      }
      final canonical = await fileSystem.canonicalPath(current);
      if (!_within(root, canonical)) {
        throw ProjectGenerationException('路径解析到输出根目录之外：$current');
      }
    }
  }

  static OwnershipManifest _newManifest(
    GeneratedProject project,
    List<GeneratedProjectFile> files,
  ) =>
      OwnershipManifest(
        projectId: project.projectId,
        profileId: project.profileId,
        files: files
            .map((file) => FileOwnershipEntry(
                  path: file.path,
                  sha256: _hash(utf8.encode(file.contents)),
                  sourceRef: file.sourceRef,
                  requirementRefs: file.requirementRefs,
                ))
            .toList(growable: false),
      );

  static bool _within(String root, String candidate) {
    final normalizedRoot = path.normalize(root);
    final normalizedCandidate = path.normalize(candidate);
    if (normalizedRoot == normalizedCandidate) return true;
    return path.isWithin(normalizedRoot, normalizedCandidate);
  }

  static String _hash(List<int> bytes) => sha256.convert(bytes).toString();

  Future<void> _cleanupDirectory(String target) async {
    if (await fileSystem.type(target) == ProjectEntryType.directory) {
      await fileSystem.delete(target, recursive: true);
    }
  }

  Future<T> _withRootLock<T>(String root, Future<T> Function() action) async {
    final key = Platform.isWindows ? root.toLowerCase() : root;
    final previous = _rootTails[key] ?? Future<void>.value();
    final gate = Completer<void>();
    _rootTails[key] = gate.future;
    await previous;
    try {
      return await action();
    } finally {
      gate.complete();
      if (identical(_rootTails[key], gate.future)) _rootTails.remove(key);
    }
  }
}

class _FileChange {
  final String destination;
  final String? backup;
  final String? stagedSource;
  bool backupMoved = false;
  bool newFileInstalled = false;
  String? installedSha256;

  _FileChange({required this.destination, this.backup, this.stagedSource});
}
