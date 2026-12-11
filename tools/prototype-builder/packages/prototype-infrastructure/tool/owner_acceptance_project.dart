import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'acceptance_managed_project.dart';
import 'network_acceptance_config.dart';
import 'owner_acceptance_config.dart';

/// 精确profile与唯一共享准入，不复制装配规则。
class OwnerAcceptanceProfile {
  final String id;
  final String mode;
  const OwnerAcceptanceProfile(this.id, this.mode);
  String get mainClass => 'group.zn.zero.prototype.OwnerStateMain';

  static OwnerAcceptanceProfile resolve(
      String id, BlueprintDocument blueprint) {
    final mode = switch (id) {
      'ownership.kafka-static-v1' => 'static',
      'ownership.kafka-nacos-v1' => 'nacos',
      _ => throw const NetworkAcceptanceFailure('exact owner profile required')
    };
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
    final ready = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    requireOwner(ready.ready && ready.profileId == id,
        'blueprint failed shared owner readiness');
    return OwnerAcceptanceProfile(id, mode);
  }
}

/// 所有受管输入均复读摘要；构建和用户源码证据与工程来源分开记录。
class OwnerAcceptanceProject {
  final String root;
  final BlueprintDocument blueprint;
  final OwnerAcceptanceProfile profile;
  final String sourceSnapshot;
  final Map<String, Object?> report;
  const OwnerAcceptanceProject(this.root, this.blueprint, this.profile,
      this.sourceSnapshot, this.report);

  static Future<OwnerAcceptanceProject> inspect(String input,
      {bool requireBuild = true, bool controlled = false}) async {
    final root = await Directory(input).resolveSymbolicLinks();
    requireOwner(path.equals(path.normalize(path.absolute(input)), root),
        'linked project alias refused');
    final (ownership, managed) = await verifyAcceptanceOwnership(root);
    final blueprintFile = await acceptanceInsideFile(root, 'blueprint.json');
    final blueprint = const BlueprintCodec()
        .decode(await readNetworkText(blueprintFile.path, 4 * 1024 * 1024));
    requireOwner(blueprint.project.id == ownership.projectId,
        'project identity does not match ownership');
    final profile =
        OwnerAcceptanceProfile.resolve(ownership.profileId, blueprint);
    final sourceFile =
        await acceptanceInsideFile(root, 'reports/repository-source.json');
    final source =
        jsonDecode(await readNetworkText(sourceFile.path, 4 * 1024 * 1024));
    requireOwner(
        source is Map &&
            source['snapshotSha256'] is String &&
            RegExp(r'^[a-f0-9]{64}$').hasMatch(source['snapshotSha256']),
        'invalid source manifest');
    final report = <String, Object?>{
      'directory': root,
      'profile': profile.id,
      'mode': profile.mode,
      'managedFiles': managed.length,
      'blueprintSha256':
          sha256.convert(await blueprintFile.readAsBytes()).toString(),
      'sourceManifestSha256':
          sha256.convert(await sourceFile.readAsBytes()).toString(),
      'snapshotSha256': source['snapshotSha256'],
      'version': source['version']
    };
    if (requireBuild) {
      final main = await acceptanceInsideFile(root,
          'target/classes/${profile.mainClass.replaceAll('.', '/')}.class');
      report['mainClassSha256'] = sha256
          .convert(await readAcceptanceBytes(main.path, 16 * 1024 * 1024))
          .toString();
      final dependencies = await Directory(path.join(root, 'target/dependency'))
          .resolveSymbolicLinks();
      requireOwner(path.isWithin(root, dependencies),
          'dependency directory escapes project');
      if (controlled) {
        final userFiles = <String, String>{};
        for (final name in [
          'example.NormalizeStateMain',
          'group.zn.zero.ownership.prototype.OwnerAcceptanceProbe',
          'group.zn.zero.ownership.prototype.OwnerAcceptanceWire',
          'example.OwnerAcceptanceCaller',
          if (profile.mode == 'nacos')
            'group.zn.zero.ownership.prototype.OwnerAcceptanceDiscovery'
        ]) {
          final source = await acceptanceInsideFile(
              root, 'src/main/java/${name.replaceAll('.', '/')}.java');
          requireOwner(!managed.contains(source.path),
              'acceptance fixture must be unmanaged');
          final compiled = await acceptanceInsideFile(
              root, 'target/classes/${name.replaceAll('.', '/')}.class');
          userFiles['${name}.java'] = sha256
              .convert(await readAcceptanceBytes(source.path, 1024 * 1024))
              .toString();
          userFiles['${name}.class'] = sha256
              .convert(await readAcceptanceBytes(compiled.path, 1024 * 1024))
              .toString();
        }
        report['userFiles'] = userFiles;
      }
    }
    return OwnerAcceptanceProject(
        root, blueprint, profile, source['snapshotSha256'] as String, report);
  }
}
