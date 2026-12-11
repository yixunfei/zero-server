import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'network_acceptance_config.dart';
import 'owner_acceptance_config.dart';
import 'owner_acceptance_fixtures.dart';
import 'owner_acceptance_project.dart';

/// repository template-project new-provider new-caller；没有秘密或运行时操作。
Future<void> main(List<String> args) async {
  try {
    if (args.length != 4)
      throw const FormatException(
          'repository template new-provider new-caller');
    final report = await OwnerAcceptancePreparer()
        .prepare(args[0], args[1], args[2], args[3]);
    for (final item in report['outputs']! as List)
      stdout.writeln('OWNER_ACCEPTANCE_PREPARED ${(item as Map)['directory']}');
  } on Object catch (failure) {
    stderr.writeln('OWNER_ACCEPTANCE_PREPARE_FAILED ${failure.runtimeType}');
    exitCode = 1;
  }
}

/// 全体目标在写入前拒绝已有/重叠/链接；失败保留已产生现场，非跨进程事务。
class OwnerAcceptancePreparer {
  final RepositoryGenerationService service;
  bool _used = false;
  OwnerAcceptancePreparer({RepositoryGenerationService? service})
      : service = service ?? RepositoryGenerationService();

  Future<Map<String, Object?>> prepare(String repository,
      String templateDirectory, String newProvider, String newCaller) async {
    requireOwner(!_used, 'preparer is single-use');
    _used = true;
    final roots = [repository, templateDirectory, newProvider, newCaller]
        .map((value) => path.normalize(path.absolute(value)))
        .toList();
    for (final root in roots)
      requireOwner(path.equals(root, await networkProspectivePath(root)),
          'linked or redirected path refused');
    for (var a = 0; a < roots.length; a++) {
      for (var b = a + 1; b < roots.length; b++)
        requireOwner(!networkPathsOverlap(roots[a], roots[b]),
            'independent repository/template/outputs required');
    }
    for (final output in roots.skip(2))
      requireOwner(
          await FileSystemEntity.type(output, followLinks: false) ==
              FileSystemEntityType.notFound,
          'new output required');
    final template =
        await OwnerAcceptanceProject.inspect(roots[1], requireBuild: false);
    final outputs = <Map<String, Object?>>[];
    for (final output in roots.skip(2)) {
      requireOwner(
          path.equals(output, await networkProspectivePath(output)) &&
              await FileSystemEntity.type(output, followLinks: false) ==
                  FileSystemEntityType.notFound,
          'output acquired during preparation');
      await service.generate(
          repositoryRoot: roots[0],
          outputDirectory: output,
          blueprint: template.blueprint,
          catalog: builtInCatalog());
      final project =
          await OwnerAcceptanceProject.inspect(output, requireBuild: false);
      requireOwner(
          project.profile.id == template.profile.id &&
              project.sourceSnapshot == template.sourceSnapshot,
          'template source differs; preserve output and select a current template');
      final files =
          await writeOwnerAcceptanceFiles(output, template.profile.mode);
      outputs.add({'directory': output, 'files': files});
    }
    return {'profile': template.profile.id, 'outputs': outputs};
  }
}

/// 仅写明确定义且不存在的未受管样本；内部供preparer和验收测试调用。
Future<Map<String, String>> writeOwnerAcceptanceFiles(
    String root, String mode) async {
  requireOwner(
      mode == 'static' || mode == 'nacos', 'exact owner mode required');
  final files = ownerAcceptanceFiles(mode);
  for (final relative in [...files.keys, 'owner-user.json']) {
    final file = File(path.join(root, relative));
    requireOwner(
        await FileSystemEntity.type(file.path, followLinks: false) ==
                FileSystemEntityType.notFound &&
            path.equals(file.parent.path,
                await networkProspectivePath(file.parent.path)),
        'user fixture exists or parent redirected');
  }
  final hashes = <String, String>{};
  for (final entry in files.entries) {
    final file = File(path.join(root, entry.key));
    await file.parent.create(recursive: true);
    await file.create(exclusive: true);
    await file.writeAsString(entry.value, flush: true);
    hashes[entry.key] = sha256.convert(utf8.encode(entry.value)).toString();
  }
  final receipt = File(path.join(root, 'owner-user.json'));
  await receipt.create(exclusive: true);
  await receipt.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'mode': mode,
        'files': hashes,
        'ownership': 'unmanaged user/QA acceptance files',
        'build': 'not-executed',
        'runtime': 'not-executed'
      }),
      flush: true);
  return hashes;
}
