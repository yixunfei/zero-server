import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'network_acceptance_config.dart';
import 'network_rpc_acceptance_project.dart';
import 'rpc_acceptance_fixtures.dart';
import 'rpc_acceptance_profile.dart';
import 'rpc_acceptance_project.dart';

/// 原三参数准备普通RPC；可选第四参数从已有同设计模板准备RPC/监控，不读取秘密。
Future<void> main(List<String> args) async {
  try {
    if (args.length != 3 && args.length != 4) {
      throw const FormatException(
          'repository new-provider new-caller [template-project]');
    }
    final result = await RpcAcceptancePreparer().prepare(
        args[0], args[1], args[2],
        templateDirectory: args.length == 4 ? args[3] : null);
    for (final entry in result['outputs']! as List) {
      final row = entry as Map;
      stdout.writeln(
          'RPC_ACCEPTANCE_PREPARED ${row['role']} ${row['directory']}');
    }
  } on Object catch (failure) {
    stderr.writeln('RPC_ACCEPTANCE_PREPARE_FAILED ${failure.runtimeType}');
    exitCode = 1;
  }
}

/// 仅新增有限双角色用户样本；失败不删除已创建工程或用户现场，非跨进程事务。
class RpcAcceptancePreparer {
  final RepositoryGenerationService service;
  bool _used = false;
  RpcAcceptancePreparer({RepositoryGenerationService? service})
      : service = service ?? RepositoryGenerationService();

  Future<Map<String, Object?>> prepare(
      String repository, String newProvider, String newCaller,
      {String? templateDirectory}) async {
    requireNetworkRpc(!_used, 'preparer is single-use');
    _used = true;
    final source = path.normalize(path.absolute(repository));
    final outputs = [newProvider, newCaller]
        .map((value) => path.normalize(path.absolute(value)))
        .toList();
    final template = templateDirectory == null
        ? null
        : path.normalize(path.absolute(templateDirectory));
    final all = [source, if (template != null) template, ...outputs];
    for (final root in all) {
      requireNetworkRpc(path.equals(root, await networkProspectivePath(root)),
          'linked or redirected directory refused');
    }
    requireNetworkRpc(await Directory(source).exists(), 'repository required');
    for (var first = 0; first < all.length; first++) {
      for (var second = first + 1; second < all.length; second++) {
        requireNetworkRpc(!networkPathsOverlap(all[first], all[second]),
            'independent source/template/outputs required');
      }
    }
    for (final output in outputs)
      requireNetworkRpc(
          await FileSystemEntity.type(output, followLinks: false) ==
              FileSystemEntityType.notFound,
          'new output required');
    final model = template == null
        ? null
        : await RpcAcceptanceProject.inspect(template, requireBuild: false);
    final blueprint = model?.blueprint ??
        const RpcQueryRequirementUseCase().apply(const BlueprintDocument(
            project: ProjectSpec(id: 'rpc-query', name: 'Kafka RPC query')));
    final profile = model?.profile ??
        RpcAcceptanceProfile.resolve(rpcQueryProfileId, blueprint);
    String? snapshot = model?.sourceSnapshot;
    final results = <Map<String, Object?>>[];
    for (var index = 0; index < outputs.length; index++) {
      final output = outputs[index];
      final role = index == 0 ? 'provider' : 'caller';
      requireNetworkRpc(
          path.equals(output, await networkProspectivePath(output)) &&
              await FileSystemEntity.type(output, followLinks: false) ==
                  FileSystemEntityType.notFound,
          'output acquired during preparation');
      await service.generate(
          repositoryRoot: source,
          outputDirectory: output,
          blueprint: blueprint,
          catalog: builtInCatalog());
      final generated =
          await RpcAcceptanceProject.inspect(output, requireBuild: false);
      snapshot ??= generated.sourceSnapshot;
      requireNetworkRpc(
          generated.profile.id == profile.id &&
              generated.sourceSnapshot == snapshot,
          'prepared sources differ; preserve output and use a current template');
      final hashes = <String, String>{};
      for (final item
          in rpcAcceptanceFiles(role, monitor: profile.monitor).entries) {
        final file = File(path.join(output, item.key));
        requireNetworkRpc(
            path.equals(path.dirname(file.path),
                    await networkProspectivePath(path.dirname(file.path))) &&
                await FileSystemEntity.type(file.path, followLinks: false) ==
                    FileSystemEntityType.notFound,
            'user fixture already exists or parent redirected');
        await file.parent.create(recursive: true);
        await file.create(exclusive: true);
        await file.writeAsString(item.value, flush: true);
        hashes[item.key] = sha256.convert(utf8.encode(item.value)).toString();
      }
      final receipt = File(path.join(output, 'rpc-user.json'));
      await receipt.create(exclusive: true);
      await receipt.writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'profile': profile.id,
            'role': role,
            'sourceSnapshotSha256': snapshot,
            'files': hashes,
            'ownership': 'user files; excluded from generator ownership',
            'build': 'not-executed',
            'runtime': 'not-executed'
          }),
          flush: true);
      results.add({'directory': output, 'role': role, 'files': hashes});
    }
    return {'profile': profile.id, 'outputs': results};
  }
}
