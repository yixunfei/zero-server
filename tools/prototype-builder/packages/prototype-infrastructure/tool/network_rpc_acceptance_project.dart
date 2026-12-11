import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'acceptance_managed_project.dart';
import 'network_acceptance_config.dart';
import 'network_rpc_acceptance_config.dart';

void requireNetworkRpc(bool condition, String message) {
  if (!condition) throw NetworkAcceptanceFailure(message);
}

/// 已确认只读工程的摘要；配置原目录不会由专项修改。
class NetworkRpcAcceptanceProject {
  final String root;
  final NetworkRpcAcceptanceProfile profile;
  final String configRoot;
  final String designDigest;
  final Map<String, Object?> report;
  const NetworkRpcAcceptanceProject(
      this.root, this.profile, this.configRoot, this.designDigest, this.report);

  static Future<NetworkRpcAcceptanceProject> inspect(
      String root, String? csvRoot, String? userClass, String evidence) async {
    final actualRoot = await Directory(root).resolveSymbolicLinks();
    requireNetworkRpc(!networkPathsOverlap(actualRoot, evidence),
        'evidence must be outside both projects');
    final (ownership, managed) = await _verifiedOwnership(actualRoot);
    final blueprintFile =
        await networkRpcInsideFile(actualRoot, 'blueprint.json');
    final blueprint = const BlueprintCodec()
        .decode(await readNetworkText(blueprintFile.path, 4 * 1024 * 1024));
    requireNetworkRpc(blueprint.project.id == ownership.projectId,
        'project identity does not match ownership');
    final profile =
        NetworkRpcAcceptanceProfile.resolve(ownership.profileId, blueprint);
    final sourceFile = await networkRpcInsideFile(
        actualRoot, 'reports/repository-source.json');
    final source =
        jsonDecode(await readNetworkText(sourceFile.path, 4 * 1024 * 1024));
    requireNetworkRpc(
        source is Map &&
            source['snapshotSha256'] is String &&
            RegExp(r'^[0-9a-f]{64}$')
                .hasMatch(source['snapshotSha256'] as String),
        'invalid source manifest');
    final build = await _buildEvidence(actualRoot, profile, userClass, managed);
    String configRoot = path.join(actualRoot, 'config');
    final schemas = <String, String>{};
    final csvInputs = <String, Object?>{};
    if (profile.config) {
      configRoot =
          await Directory(csvRoot ?? configRoot).resolveSymbolicLinks();
      requireNetworkRpc(
          csvRoot != null || path.isWithin(actualRoot, configRoot),
          'default CSV directory escapes project; declare an explicit external source');
      requireNetworkRpc(!networkPathsOverlap(configRoot, evidence),
          'CSV source must remain outside evidence');
      final schema =
          await networkRpcInsideFile(actualRoot, 'config-schema.json');
      requireNetworkRpc(
          ownership.files.any((item) => item.path == 'config-schema.json'),
          'CSV schema must be managed');
      schemas['config'] = sha256.convert(await schema.readAsBytes()).toString();
      final definition =
          ConfigCsvSchema.parse(await readNetworkText(schema.path, 262144));
      for (final table in definition.tables) {
        final file = await networkRpcInsideFile(configRoot, table.file);
        final bytes = await readNetworkRpcBytes(file.path, 16 * 1024 * 1024);
        csvInputs[table.file] = {
          'sha256': sha256.convert(bytes).toString(),
          'bytes': bytes.length
        };
      }
    } else {
      requireNetworkRpc(csvRoot == null, 'unselected CSV source refused');
    }
    if (profile.monitor) {
      final schema =
          await networkRpcInsideFile(actualRoot, 'monitor-schema.json');
      requireNetworkRpc(
          ownership.files.any((item) => item.path == 'monitor-schema.json'),
          'monitor schema must be managed');
      schemas['monitor'] =
          sha256.convert(await schema.readAsBytes()).toString();
    }
    final design = sha256
        .convert(utf8.encode(jsonEncode({
          'profile': profile.id,
          'transports': profile.transports,
          'schemas': schemas,
          'snapshot': (source as Map)['snapshotSha256']
        })))
        .toString();
    return NetworkRpcAcceptanceProject(
        actualRoot, profile, configRoot, design, {
      'directory': actualRoot,
      'profile': profile.id,
      'designSha256': design,
      'managedFileCount': ownership.files.length,
      'blueprintSha256':
          sha256.convert(await blueprintFile.readAsBytes()).toString(),
      'sourceManifestSha256':
          sha256.convert(await sourceFile.readAsBytes()).toString(),
      'snapshotSha256': source['snapshotSha256'],
      'version': source['version'],
      ...build,
      if (profile.config) 'configRootReference': configRoot,
      if (profile.config) 'configInputs': csvInputs,
      'schemas': schemas,
    });
  }

  static Future<(OwnershipManifest, Set<String>)> _verifiedOwnership(
          String root) =>
      verifyAcceptanceOwnership(root);

  static Future<Map<String, Object?>> _buildEvidence(
      String root,
      NetworkRpcAcceptanceProfile profile,
      String? userClass,
      Set<String> managed) async {
    final main = await networkRpcInsideFile(
        root, 'target/classes/${profile.mainClass.replaceAll('.', '/')}.class');
    final dependencies =
        await Directory(path.join(root, 'target', 'dependency'))
            .resolveSymbolicLinks();
    requireNetworkRpc(path.isWithin(root, dependencies),
        'runtime dependency directory escapes project');
    final result = <String, Object?>{
      'mainClassSha256': sha256
          .convert(await readNetworkRpcBytes(main.path, 16 * 1024 * 1024))
          .toString()
    };
    if (userClass != null) {
      final source = await networkRpcInsideFile(
          root, 'src/main/java/${userClass.replaceAll('.', '/')}.java');
      requireNetworkRpc(!managed.any((item) => path.equals(item, source.path)),
          'user main must be an unmanaged extension');
      final compiled = await networkRpcInsideFile(
          root, 'target/classes/${userClass.replaceAll('.', '/')}.class');
      result.addAll({
        'userMainClass': userClass,
        'userSourceSha256': sha256
            .convert(await readNetworkRpcBytes(source.path, 16 * 1024 * 1024))
            .toString(),
        'userClassSha256': sha256
            .convert(await readNetworkRpcBytes(compiled.path, 16 * 1024 * 1024))
            .toString()
      });
    }
    return result;
  }
}

Future<List<int>> readNetworkRpcBytes(String file, int budget) =>
    readAcceptanceBytes(file, budget);

Future<File> networkRpcInsideFile(String root, String relative) =>
    acceptanceInsideFile(root, relative);

/// 读取外部材料只为期限、身份对照及日志脱敏；Java仍是真实认证的准入权威。
Future<Map<String, String>> readNetworkRpcMaterials(
    String file, List<String> secrets, Map<String, Object?> references,
    {String? positiveRole, required List<String> forbiddenRoots}) async {
  final resolved = await File(file).resolveSymbolicLinks();
  requireNetworkRpc(
      forbiddenRoots.every((root) => !path.isWithin(root, resolved)),
      'security material must remain outside projects and evidence');
  final configBytes = await readNetworkRpcBytes(resolved, 16384);
  final text = utf8.decode(configBytes);
  final values = <String, String>{};
  for (final line in const LineSplitter().convert(text)) {
    if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;
    final index = line.indexOf('=');
    requireNetworkRpc(
        index > 0, 'acceptance requires simple key=value materials');
    final key = line.substring(0, index).trim();
    requireNetworkRpc(
        !values.containsKey(key), 'duplicate external material key');
    values[key] = line.substring(index + 1).trim();
  }
  final password = values['password'];
  requireNetworkRpc(
      password != null && RegExp(r'^[A-Za-z0-9_-]{32,128}$').hasMatch(password),
      'password must use documented base64url format');
  secrets.add(password!);
  final keyPath = absoluteNetworkPath(values['hmacKeyFile']);
  final actualKey = await File(keyPath).resolveSymbolicLinks();
  requireNetworkRpc(
      forbiddenRoots.every((root) => !path.isWithin(root, actualKey)),
      'HMAC material must remain outside projects and evidence');
  final handle = await File(actualKey).open();
  late List<int> key;
  try {
    key = await handle.read(33);
  } finally {
    await handle.close();
  }
  requireNetworkRpc(
      key.length == 32, 'HMAC file must contain exactly 32 bytes');
  secrets.addAll([
    base64.encode(key),
    base64Url.encode(key),
    key.map((b) => b.toRadixString(16).padLeft(2, '0')).join()
  ]);
  if (positiveRole != null) {
    final expiry = DateTime.tryParse(values['expiresAt'] ?? '');
    final now = DateTime.now().toUtc();
    requireNetworkRpc(
        values['role'] == positiveRole &&
            expiry != null &&
            expiry.isAfter(now) &&
            !expiry.isAfter(now.add(const Duration(hours: 24))),
        'positive identity role or expiry invalid');
    references[positiveRole] = {
      'reference': resolved,
      'sha256': sha256.convert(configBytes).toString(),
      'expiresAt': expiry!.toUtc().toIso8601String()
    };
  }
  return values;
}
