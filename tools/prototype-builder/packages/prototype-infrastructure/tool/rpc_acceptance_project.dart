import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_domain/prototype_domain.dart';

import 'acceptance_managed_project.dart';
import 'network_acceptance_config.dart';
import 'network_rpc_acceptance_project.dart';
import 'rpc_acceptance_fixtures.dart';
import 'rpc_acceptance_profile.dart';

/// 同设计独立工程证据；路径/所有权和来源核对先于任何Java/provider资源。
class RpcAcceptanceProject {
  final String root;
  final RpcAcceptanceProfile profile;
  final BlueprintDocument blueprint;
  final String designDigest;
  final String sourceSnapshot;
  final Map<String, Object?> report;
  const RpcAcceptanceProject(this.root, this.profile, this.blueprint,
      this.designDigest, this.sourceSnapshot, this.report);

  static Future<RpcAcceptanceProject> inspect(String directory,
      {String? evidence, String? userRole, bool requireBuild = true}) async {
    final root = await Directory(directory).resolveSymbolicLinks();
    requireNetworkRpc(
        path.equals(root, path.normalize(directory)), 'project alias refused');
    if (evidence != null)
      requireNetworkRpc(!networkPathsOverlap(root, evidence),
          'evidence must remain outside projects');
    await _file(root, '.prototype-builder/ownership.json');
    final (state, _) = await verifyAcceptanceOwnership(root);
    final managed = <String>{};
    // 共享预算/hash边界；S6额外拒绝工程内别名，避免用户工厂映射含糊。
    for (final item in state.files) {
      await _file(root, item.path);
      managed.add(item.path);
    }
    final blueprintFile = await _file(root, 'blueprint.json');
    final blueprint = const BlueprintCodec()
        .decode(await readNetworkText(blueprintFile.path, 4 * 1024 * 1024));
    requireNetworkRpc(blueprint.project.id == state.projectId,
        'project identity does not match ownership');
    final profile = RpcAcceptanceProfile.resolve(state.profileId, blueprint);
    requireNetworkRpc(managed.contains(profile.implementationReport),
        'selected implementation report must be managed');
    final sourceFile = await _file(root, 'reports/repository-source.json');
    final manifest =
        jsonDecode(await readNetworkText(sourceFile.path, 4 * 1024 * 1024))
            as Map;
    final snapshot = manifest['snapshotSha256'];
    requireNetworkRpc(
        snapshot is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(snapshot),
        'source digest required');
    final hashes = <String, String>{
      'blueprint.json':
          sha256.convert(await blueprintFile.readAsBytes()).toString(),
      'reports/repository-source.json':
          sha256.convert(await sourceFile.readAsBytes()).toString(),
    };
    String? monitorHash;
    if (profile.monitor) {
      requireNetworkRpc(managed.contains('monitor-schema.json'),
          'monitor schema must be managed');
      final schema = await _file(root, 'monitor-schema.json');
      monitorHash = sha256
          .convert(await readNetworkRpcBytes(schema.path, 262144))
          .toString();
    }
    if (requireBuild) {
      final main = await _file(root,
          'target/classes/${profile.mainClass.replaceAll('.', '/')}.class');
      hashes['defaultMainClass'] = sha256
          .convert(await readNetworkRpcBytes(main.path, 16 * 1024 * 1024))
          .toString();
      final dependency =
          await Directory(path.join(root, 'target', 'dependency'))
              .resolveSymbolicLinks();
      requireNetworkRpc(
          path.equals(dependency, path.join(root, 'target', 'dependency')),
          'dependency alias refused');
    }
    if (userRole != null) {
      for (final relative
          in rpcAcceptanceFiles(userRole, monitor: profile.monitor).keys) {
        requireNetworkRpc(
            !managed.contains(relative), 'user fixture must be unmanaged');
        final source = await _file(root, relative);
        hashes[relative] = sha256
            .convert(await readNetworkRpcBytes(source.path, 1024 * 1024))
            .toString();
        if (requireBuild && relative.startsWith('src/main/java/')) {
          final compiled =
              'target/classes/${relative.substring('src/main/java/'.length).replaceFirst(RegExp(r'\.java$'), '.class')}';
          final file = await _file(root, compiled);
          hashes[compiled] = sha256
              .convert(await readNetworkRpcBytes(file.path, 16 * 1024 * 1024))
              .toString();
        }
      }
    }
    final implementation = jsonDecode(await readNetworkText(
        (await _file(root, profile.implementationReport)).path,
        1024 * 1024)) as Map;
    final digest = sha256
        .convert(utf8.encode(jsonEncode({
          'profile': profile.id,
          'snapshot': snapshot,
          'monitorSchema': monitorHash
        })))
        .toString();
    return RpcAcceptanceProject(
        root, profile, blueprint, digest, snapshot as String, {
      'directory': root,
      'profile': profile.id,
      'hashes': hashes,
      'snapshotSha256': snapshot,
      'version': manifest['version'],
      'managedFileCount': state.files.length,
      'designSha256': digest,
      if (monitorHash != null) 'monitorSchemaSha256': monitorHash,
      if (implementation['diagnosticLogging'] != null ||
          implementation['runtimeDependencies'] != null)
        'diagnosticLogging': implementation['diagnosticLogging'] ??
            {
              'declaredRuntimeDependencies':
                  implementation['runtimeDependencies']
            }
    });
  }

  static Future<File> _file(String root, String relative) async {
    final file = await networkRpcInsideFile(root, relative);
    requireNetworkRpc(
        path.equals(file.path, path.normalize(path.join(root, relative))),
        'linked project file refused');
    return file;
  }
}
