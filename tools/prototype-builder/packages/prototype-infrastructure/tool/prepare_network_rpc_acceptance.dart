import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'network_acceptance_config.dart';
import 'network_rpc_acceptance_config.dart';
import 'network_rpc_acceptance_fixtures.dart';
import 'network_rpc_acceptance_project.dart';

/// 从已有受管设计准备两个全新仓库外工程；不构建、不启动、不读取安全材料。
Future<void> main(List<String> args) async {
  if (args.length != 4) {
    stderr.writeln('repository template-project new-provider new-caller');
    exitCode = 2;
    return;
  }
  try {
    final result = await NetworkRpcAcceptancePreparer()
        .prepare(args[0], args[1], args[2], args[3]);
    stdout.writeln('NETWORK_RPC_USER_PREPARED ${result['profile']} '
        'build=not-executed runtime=not-executed');
  } on NetworkAcceptanceFailure {
    stderr.writeln('NETWORK_RPC_USER_PREPARE_REJECTED input or path boundary');
    exitCode = 2;
  } on Object catch (failure) {
    // 不回显异常正文/输入；已创建工程和用户现场均保留，不递归回滚目录。
    stderr.writeln('NETWORK_RPC_USER_PREPARE_FAILED ${failure.runtimeType} '
        'existing output preserved');
    exitCode = 1;
  }
}

/// 单次有界准备；公开工厂是唯一变化点，生成仍使用原RepositoryGenerationService。
class NetworkRpcAcceptancePreparer {
  final RepositoryGenerationService service;
  bool _used = false;
  NetworkRpcAcceptancePreparer({RepositoryGenerationService? service})
      : service = service ?? RepositoryGenerationService();

  Future<Map<String, Object?>> prepare(String repository, String template,
      String newProvider, String newCaller) async {
    requireNetworkRpc(!_used, 'preparer is single-use');
    _used = true;
    final roots = [repository, template, newProvider, newCaller]
        .map(absoluteNetworkPath)
        .toList();
    await _paths(roots);
    final (blueprint, profile, snapshot) = await _template(roots[1]);
    final prefix = profile.config
        ? 'tables=${ConfigCsvSchema.parse(await readNetworkText(path.join(roots[1], 'config-schema.json'), 262144)).tables.length}:'
        : '';
    final user = {
      'providerMainClass': networkRpcUserMain,
      'callerMainClass': networkRpcUserMain,
      'request': 'hello',
      'expectedResponse': 'OK\nclient:${prefix}user:${prefix}hello',
      'controlled': {'responsePrefix': 'client:${prefix}user:$prefix'}
    };
    final outputs = <Map<String, Object?>>[];
    for (final output in roots.skip(2)) {
      // 再次核对全部目标，避免第一个生成期间第二个目录已被其他操作占有。
      await _plainPath(output, missing: true);
      requireNetworkRpc(
          await FileSystemEntity.type(output, followLinks: false) ==
              FileSystemEntityType.notFound,
          'target appeared during preparation');
      await service.generate(
          repositoryRoot: roots[0],
          outputDirectory: output,
          blueprint: blueprint,
          catalog: builtInCatalog());
      await _plainPath(output);
      final receipt = jsonDecode(await readNetworkText(
          path.join(output, 'reports', 'repository-source.json'),
          4 * 1024 * 1024)) as Map;
      requireNetworkRpc(receipt['snapshotSha256'] == snapshot,
          'prepared source differs from template; preserve output and use a current template');
      final hashes = <String, String>{};
      for (final file in networkRpcUserFiles(profile).entries) {
        await _writeNew(output, file.key, file.value);
        hashes[file.key] = sha256.convert(utf8.encode(file.value)).toString();
      }
      final descriptor = const JsonEncoder.withIndent('  ').convert({
        'schema': 'zero.prototype.network-rpc-user',
        'schemaVersion': '1.0.0',
        'profile': profile.id,
        'sourceSnapshotSha256': snapshot,
        'user': user,
        'files': hashes,
        'build': 'not-executed',
        'runtime': 'not-executed',
        'ownership': 'user files; excluded from generator ownership',
        'security':
            'reference external role properties in separate runner settings',
      });
      await _writeNew(output, 'network-rpc-user.json', descriptor);
      outputs.add({'directory': output, 'userFiles': hashes});
    }
    return {'profile': profile.id, 'user': user, 'outputs': outputs};
  }

  Future<void> _paths(List<String> roots) async {
    for (var index = 0; index < roots.length; index++) {
      await _plainPath(roots[index], missing: index >= 2);
      if (index < 2) {
        requireNetworkRpc(await Directory(roots[index]).exists(),
            'existing repository and template required');
      } else {
        requireNetworkRpc(
            await FileSystemEntity.type(roots[index], followLinks: false) ==
                FileSystemEntityType.notFound,
            'new target directory required');
      }
    }
    for (var first = 0; first < roots.length; first++) {
      for (var second = first + 1; second < roots.length; second++) {
        requireNetworkRpc(!networkPathsOverlap(roots[first], roots[second]),
            'source, template and outputs must be independent');
      }
    }
  }

  Future<(BlueprintDocument, NetworkRpcAcceptanceProfile, String)> _template(
      String root) async {
    final ownershipFile =
        path.join(root, '.prototype-builder', 'ownership.json');
    await _plainPath(ownershipFile);
    final ownership = OwnershipManifest.fromJson(
        jsonDecode(await readNetworkText(ownershipFile, 4 * 1024 * 1024))
            as Map<String, dynamic>);
    requireNetworkRpc(
        ownership.files.length <= 10000, 'template file budget exceeded');
    var total = 0;
    for (final item in ownership.files) {
      final file = await networkRpcInsideFile(root, item.path);
      await _plainPath(file.path);
      final bytes = await readNetworkRpcBytes(file.path, 16 * 1024 * 1024);
      total += bytes.length;
      requireNetworkRpc(
          total <= 128 * 1024 * 1024 &&
              sha256.convert(bytes).toString() == item.sha256,
          'template managed file changed');
    }
    for (final required in [
      'blueprint.json',
      'reports/repository-source.json'
    ]) {
      requireNetworkRpc(ownership.files.any((file) => file.path == required),
          'template design/source must be managed');
    }
    final blueprint = const BlueprintCodec().decode(await readNetworkText(
        path.join(root, 'blueprint.json'), 4 * 1024 * 1024));
    final profile =
        NetworkRpcAcceptanceProfile.resolve(ownership.profileId, blueprint);
    if (profile.config)
      requireNetworkRpc(
          ownership.files.any((file) => file.path == 'config-schema.json'),
          'template schema must be managed');
    final receipt = jsonDecode(await readNetworkText(
        path.join(root, 'reports', 'repository-source.json'),
        4 * 1024 * 1024)) as Map;
    final digest = receipt['snapshotSha256'];
    requireNetworkRpc(
        digest is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(digest),
        'template source digest required');
    return (blueprint, profile, digest as String);
  }

  Future<void> _writeNew(String root, String relative, String contents) async {
    final target = path.join(root, relative);
    await _plainPath(target, missing: true);
    requireNetworkRpc(
        await FileSystemEntity.type(target, followLinks: false) ==
            FileSystemEntityType.notFound,
        'user file already exists');
    await Directory(path.dirname(target)).create(recursive: true);
    await _plainPath(path.dirname(target));
    final file = File(target);
    await file.create(exclusive: true);
    await file.writeAsString(contents, flush: true);
  }
}

/// 每个已有路径分量都禁止链接/重解析；只读检查，不为验证创建目录。
Future<void> _plainPath(String target, {bool missing = false}) async {
  var current = target;
  final components = <String>[];
  while (true) {
    components.add(current);
    final parent = path.dirname(current);
    if (path.equals(parent, current)) break;
    current = parent;
  }
  for (final component in components.reversed) {
    final type = await FileSystemEntity.type(component, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      requireNetworkRpc(missing, 'required path is missing');
      continue;
    }
    requireNetworkRpc(type != FileSystemEntityType.link, 'linked path refused');
    final resolved = type == FileSystemEntityType.directory
        ? await Directory(component).resolveSymbolicLinks()
        : await File(component).resolveSymbolicLinks();
    requireNetworkRpc(
        path.equals(component, resolved), 'redirected path refused');
  }
}
