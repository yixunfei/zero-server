import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 消费桌面导出的同一蓝图；不设场景配方、不清除来源、不旁路准入或writer。
Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--help') {
    stdout.writeln('dart run tool/generate_service_project.dart '
        '<repository-root> <output-directory> <blueprint.json> '
        '[--preview | --expect-preview <previewId>]');
    return;
  }
  try {
    final preview = args.length == 4 && args.last == '--preview';
    final confirm = args.length == 5 &&
        args[3] == '--expect-preview' &&
        RegExp(r'^[0-9a-f]{64}$').hasMatch(args.last);
    if (!preview && !confirm && args.length != 3) {
      stderr.writeln(jsonEncode({
        'status': 'failed',
        'message':
            '请提供源码目录、输出目录和蓝图。预览用 --preview，确认用 --expect-preview 加预览返回的完整 previewId。',
      }));
      exitCode = 1;
      return;
    }
    final contents = await const BlueprintFileReader().read(args[2]);
    final blueprint = const BlueprintCodec().decode(contents);
    final service = RepositoryGenerationService();
    final writer = confirm ? service.forConfirmedPreview(args.last) : service;
    final action = preview ? service.preview : writer.generate;
    final report = await action(
        repositoryRoot: args[0],
        outputDirectory: args[1],
        blueprint: blueprint,
        catalog: builtInCatalog());
    stdout.writeln(jsonEncode({
      'status': preview ? 'preview' : 'generated',
      if (preview) ...{
        'previewId': report.previewId,
        'created': report.created,
        'updated': report.updated,
        'removed': report.removed,
      },
      'sourceBinding': ServiceSourceState.hasSnapshot(blueprint)
          ? 'matchedSnapshot'
          : 'automaticFirstBinding',
      'outputDirectory': report.outputDirectory,
      'createdCount': report.created.length,
      'updatedCount': report.updated.length,
      'removedCount': report.removed.length,
      'unchangedCount': report.unchanged.length,
      'ownershipChanged': report.ownershipChanged,
      if (!preview) 'fileDetails': 'reports/file-ownership.json',
      'runtimeVerifiedByThisCommand': false,
      'productionReady': false,
    }));
  } on BlueprintFileReadException catch (failure) {
    stderr.writeln(jsonEncode({
      'status': 'failed',
      'message': failure.message,
      'failureType': failure.runtimeType.toString(),
    }));
    exitCode = 1;
  } on ProjectGenerationException catch (failure) {
    final recovery = failure.writeRecovery;
    stderr.writeln(jsonEncode({
      'status': 'refused',
      'message': failure.safeSummary ??
          (recovery == null ? failure.message : '生成写入失败。'),
      if (recovery != null) ...{
        'writeRecovery': recovery.name,
        'recoveryMessage': recovery.summary,
      },
      if (failure.relatedFile != null) 'relatedFile': failure.relatedFile,
      if (failure.failureKind != null) 'kind': failure.failureKind!.name,
      if (failure.readiness != null)
        'blockers': [
          for (final issue in failure.readiness!.blockers)
            {
              'message': issue.message,
              'area': issue.area.name,
              if (issue.diagnostic case final diagnostic?) ...{
                'code': diagnostic.code,
                'path': diagnostic.path,
                if (diagnostic.relatedIds.isNotEmpty)
                  'relatedIds': diagnostic.relatedIds,
              },
            }
        ],
    }));
    exitCode = 1;
  } on Object catch (failure) {
    // 解析/IO异常可能携带输入片段，不将原文或堆栈输出到普通日志。
    stderr.writeln(jsonEncode({
      'status': 'failed',
      'message': '请核对三个路径、4 MiB以内的有效蓝图和明确的运行边界。',
      'failureType': failure.runtimeType.toString(),
    }));
    exitCode = 1;
  }
}
