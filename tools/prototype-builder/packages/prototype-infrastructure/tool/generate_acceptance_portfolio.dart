import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'acceptance_portfolio_cases.dart';

/// 正式验收用途：只生成有限独立样本及实际摘要，不构建、不运行中间件/工程。
Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('repository new-portfolio-root');
    exitCode = 2;
    return;
  }
  try {
    final runner = AcceptancePortfolioGenerator();
    final report = await runner.generate(args[0], args[1]);
    exitCode = report['failed'] == 0 ? 0 : 1;
    stdout.writeln(
        'PORTFOLIO_GENERATION ${report['generated']}/${report['samples']} '
        'build=not-executed runtime=not-executed manifest=${runner.manifestPath}');
  } on FormatException {
    stderr.writeln(
        'PORTFOLIO_REJECTED invalid arguments, paths or existing target');
    exitCode = 2;
  } on Object {
    stderr.writeln(
        'PORTFOLIO_FAILED existing output and failure state preserved');
    exitCode = 1;
  }
}

/// 使用唯一RepositoryGenerationService；可替换服务仅用于故障边界测试。
class AcceptancePortfolioGenerator {
  final RepositoryGenerationService service;
  final List<AcceptancePortfolioCase> cases;
  String? manifestPath;
  String? _manifestHash;

  AcceptancePortfolioGenerator(
      {RepositoryGenerationService? service,
      List<AcceptancePortfolioCase>? cases})
      : service = service ?? RepositoryGenerationService(),
        cases = List.unmodifiable(cases ?? acceptancePortfolioCases());

  Future<Map<String, Object?>> generate(
      String repository, String output) async {
    if (manifestPath != null)
      throw const FormatException('portfolio generator is single-use');
    final source = path.normalize(path.absolute(repository));
    final root = path.normalize(path.absolute(output));
    await _validatePaths(source, root);
    _validateCases();
    await Directory(root).create(recursive: true);
    await _walkDirectories(root, allowMissing: false);
    if (!await Directory(root).list(followLinks: false).isEmpty) {
      throw const FormatException('new empty portfolio directory required');
    }
    manifestPath = path.join(root, 'portfolio.json');
    final command = [
      'dart',
      'run',
      'tool/generate_acceptance_portfolio.dart',
      source,
      root
    ];
    final entries = <Map<String, Object?>>[
      for (final item in cases)
        {
          'profileId': item.profileId,
          'variant': item.variant,
          'directory': item.directory,
          'projectId': item.blueprint.project.id,
          'generation': 'not-executed',
          'build': 'not-executed',
          'runtime': 'not-executed',
          'userExtension': 'not-executed',
          'command': command,
          'workingDirectory': Directory.current.path,
        }
    ];
    final report = <String, Object?>{
      'schema': 'zero.prototype.acceptance-portfolio',
      'schemaVersion': '1.0.0',
      'repositoryRoot': source,
      'outputRoot': root,
      'command': command,
      'workingDirectory': Directory.current.path,
      'startedAt': DateTime.now().toUtc().toIso8601String(),
      'status': 'generating',
      'samples': cases.length,
      'profiles': cases.map((v) => v.profileId).toSet().length,
      'generationOnly': true,
      'productionReady': false,
      'generated': 0,
      'failed': 0,
      'entries': entries,
      'build': 'not-executed',
      'runtime': 'not-executed',
      'scope':
          'finite representative samples; generation is not build, runtime or requirement acceptance',
    };
    await _save(report, first: true);
    final catalog = builtInCatalog();
    for (var i = 0; i < cases.length; i++) {
      final item = cases[i];
      final entry = entries[i];
      final target = path.join(root, item.directory);
      entry['generation'] = 'running';
      entry['stage'] = 'generate';
      entry['startedAt'] = DateTime.now().toUtc().toIso8601String();
      await _save(report);
      await _generateSample(source, target, item, entry, catalog);
      final counter = entry['generation'] == 'failed' ? 'failed' : 'generated';
      report[counter] = (report[counter] as int) + 1;
      entry['finishedAt'] = DateTime.now().toUtc().toIso8601String();
      await _save(report);
    }
    report['status'] = report['failed'] == 0
        ? 'generation-completed'
        : 'generation-completed-with-failures';
    report['exitCode'] = report['failed'] == 0 ? 0 : 1;
    report['finishedAt'] = DateTime.now().toUtc().toIso8601String();
    await _save(report);
    return Map.unmodifiable(report);
  }

  /// 每个样本隔离失败与现场；本方法不重试、不构建，也不影响其他独立样本。
  Future<void> _generateSample(
      String source,
      String target,
      AcceptancePortfolioCase item,
      Map<String, Object?> entry,
      CatalogSnapshot catalog) async {
    try {
      await _walkDirectories(target, allowMissing: true);
      if (await FileSystemEntity.type(target, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw const FormatException('sample target must be new');
      }
      await service.generate(
          repositoryRoot: source,
          outputDirectory: target,
          blueprint: item.blueprint,
          catalog: catalog);
      entry['stage'] = 'verify-generated-files';
      entry.addAll(await _summarize(target, item));
      entry['generation'] = 'generated-and-hash-verified';
      entry['exitCode'] = 0;
    } catch (error) {
      entry['generation'] = 'failed';
      entry['exitCode'] = 1;
      entry['failure'] = error is ProjectGenerationException
          ? 'generation-rejected'
          : error is FileSystemException
              ? 'file-io-failed'
              : 'delivery-validation-failed';
      // 原始异常可能包含调用方数据，不把其原文存入普通清单。
      entry['failureDetail'] =
          'The failed sample and earlier samples are preserved; no build or runtime was attempted.';
    }
  }

  void _validateCases() {
    final directories = <String>{};
    if (cases.isEmpty || cases.length > 64)
      throw const FormatException('finite nonempty cases required');
    for (final item in cases) {
      if (!RegExp(r'^[a-z0-9][a-z0-9-]{0,95}$').hasMatch(item.directory) ||
          !directories.add(item.directory.toLowerCase())) {
        throw const FormatException('unique safe sample directories required');
      }
    }
  }

  Future<void> _save(Map<String, Object?> report, {bool first = false}) async {
    final file = File(manifestPath!);
    await _walkDirectories(file.parent.path, allowMissing: false);
    if (first) {
      await file.create(exclusive: true);
    } else if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        sha256.convert(await file.readAsBytes()).toString() != _manifestHash) {
      throw const FileSystemException(
          'portfolio manifest changed; preserving external edits');
    }
    final bytes =
        utf8.encode('${const JsonEncoder.withIndent('  ').convert(report)}\n');
    await file.writeAsBytes(bytes, flush: true);
    _manifestHash = sha256.convert(bytes).toString();
  }

  Future<Map<String, Object?>> _summarize(
      String root, AcceptancePortfolioCase item) async {
    const statePath = '.prototype-builder/ownership.json';
    final stateBytes = await _read(root, statePath);
    final state = OwnershipManifest.fromJson(
        jsonDecode(utf8.decode(stateBytes)) as Map<String, dynamic>);
    if (state.profileId != item.profileId ||
        state.projectId != item.blueprint.project.id) {
      throw const FormatException('generated project identity mismatch');
    }
    final managed = {for (final entry in state.files) entry.path: entry.sha256};
    for (final entry in managed.entries) {
      if (sha256.convert(await _read(root, entry.key)).toString() !=
          entry.value) {
        throw const FormatException('generated ownership hash mismatch');
      }
    }
    final sourceBytes = await _read(root, 'reports/repository-source.json');
    final source = jsonDecode(utf8.decode(sourceBytes)) as Map<String, dynamic>;
    final snapshot = source['snapshotSha256'];
    if (snapshot is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(snapshot) ||
        source['files'] is! List ||
        (source['files'] as List).isEmpty) {
      throw const FormatException('invalid source snapshot');
    }
    for (final record in source['files'] as List) {
      if (record is! Map ||
          record['outputPath'] is! String ||
          managed[record['outputPath']] != record['sha256']) {
        throw const FormatException('source delivery hash mismatch');
      }
    }
    final blueprintPath = managed.containsKey('blueprint.json')
        ? 'blueprint.json'
        : 'plans/blueprint.json';
    final blueprintBytes = await _read(root, blueprintPath);
    final ownershipReport = await _read(root, 'reports/file-ownership.json');
    return {
      'actualProfileId': state.profileId,
      'managedFiles': managed.length,
      'sourceSnapshotSha256': snapshot,
      'sourceManifest': 'reports/repository-source.json',
      'sourceManifestSha256': sha256.convert(sourceBytes).toString(),
      'blueprint': blueprintPath,
      'blueprintSha256': sha256.convert(blueprintBytes).toString(),
      'ownership': statePath,
      'ownershipSha256': sha256.convert(stateBytes).toString(),
      'ownershipReportSha256': sha256.convert(ownershipReport).toString(),
    };
  }

  Future<List<int>> _read(String root, String relative) async {
    if (path.isAbsolute(relative) || path.split(relative).contains('..')) {
      throw const FormatException('invalid report path');
    }
    final target = path.join(root, relative);
    await _walkDirectories(path.dirname(target), allowMissing: false);
    if (await FileSystemEntity.type(target, followLinks: false) !=
        FileSystemEntityType.file) {
      throw const FormatException('regular generated file required');
    }
    return File(target).readAsBytes();
  }
}

Future<void> _validatePaths(String source, String target) async {
  void rejectOverlap(String source, String target) {
    final a = Platform.isWindows ? source.toLowerCase() : source;
    final b = Platform.isWindows ? target.toLowerCase() : target;
    if (path.equals(a, b) || path.isWithin(a, b) || path.isWithin(b, a)) {
      throw const FormatException('portfolio must be outside source');
    }
  }

  if ('$source$target'.contains(RegExp(r'[\r\n\x00]'))) {
    throw const FormatException('invalid portfolio path');
  }
  rejectOverlap(source, target);
  await _walkDirectories(source, allowMissing: false);
  await _walkDirectories(target, allowMissing: true);
  // 同时检查真实路径，避免短路径/盘符别名绕过词法关系；不为校验创建目录。
  var ancestor = target;
  final missing = <String>[];
  while (await FileSystemEntity.type(ancestor, followLinks: false) ==
      FileSystemEntityType.notFound) {
    missing.add(path.basename(ancestor));
    ancestor = path.dirname(ancestor);
  }
  final physicalSource = await Directory(source).resolveSymbolicLinks();
  final physicalTarget = path.joinAll(
      [await Directory(ancestor).resolveSymbolicLinks(), ...missing.reversed]);
  rejectOverlap(physicalSource, physicalTarget);
  if (await FileSystemEntity.type(target, followLinks: false) !=
      FileSystemEntityType.notFound) {
    throw const FormatException('portfolio target already exists');
  }
}

/// 每级拒绝链接/非目录；有限检查不构成跨进程事务，生成期间须保持路径静止。
Future<void> _walkDirectories(String absolute,
    {required bool allowMissing}) async {
  final segments = path.split(absolute);
  var current = segments.first;
  for (var i = 0; i < segments.length; i++) {
    if (i > 0) current = path.join(current, segments[i]);
    final type = await FileSystemEntity.type(current, followLinks: false);
    if (type != FileSystemEntityType.directory &&
        !(allowMissing && type == FileSystemEntityType.notFound)) {
      throw const FormatException('links or non-directory path rejected');
    }
  }
}
