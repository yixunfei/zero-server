import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'acceptance_managed_project.dart';
import 'network_acceptance_config.dart';
import 'network_probe_acceptance_config.dart';

/// Read-only shared admission/ownership; no transport implementation here.
class NetworkProbeAcceptanceProject {
  final String root;
  final List<String> transports;
  final Map<String, Object?> evidence;
  final Set<String> managed;
  const NetworkProbeAcceptanceProject(
      this.root, this.transports, this.evidence, this.managed);
  bool get kcp => transports.contains('kcp');

  static Future<NetworkProbeAcceptanceProject> inspect(String directory,
      {bool requireBuild = true}) async {
    final root = absoluteNetworkPath(directory);
    requireProbe(
        path.equals(root, await Directory(root).resolveSymbolicLinks()),
        'project alias refused');
    final (ownership, managed) = await verifyAcceptanceOwnership(root);
    requireProbe(ownership.profileId == networkProbeProfileId,
        'diagnostic network profile required');
    final design = await acceptanceInsideFile(root, 'blueprint.json');
    final blueprint = const BlueprintCodec()
        .decode(await readNetworkText(design.path, 4 * 1024 * 1024));
    requireProbe(blueprint.project.id == ownership.projectId,
        'project identity mismatch');
    final catalog = builtInCatalog();
    final readiness = const GenerationReadinessUseCase().check(
        blueprint: blueprint,
        plan: const PrototypeComposer()
            .compose(CompositionInput(blueprint: blueprint, catalog: catalog)));
    requireProbe(
        readiness.ready && readiness.profileId == networkProbeProfileId,
        'shared diagnostic readiness refused');
    final selection = NetworkProbePlan.resolve(blueprint);
    requireProbe(selection.blockers.isEmpty && selection.transports.isNotEmpty,
        'diagnostic selection invalid');
    final sourceFile =
        await acceptanceInsideFile(root, 'reports/repository-source.json');
    final source =
        jsonDecode(await readNetworkText(sourceFile.path, 4 * 1024 * 1024));
    requireProbe(
        source is Map &&
            source['snapshotSha256'] is String &&
            RegExp(r'^[a-f0-9]{64}$')
                .hasMatch(source['snapshotSha256'] as String),
        'source digest required');
    final evidence = <String, Object?>{
      'directory': root,
      'profile': ownership.profileId,
      'transports': selection.transports,
      'sourceSnapshotSha256': source['snapshotSha256'],
      'sourceManifestSha256': await probeHash(sourceFile.path),
      'blueprintSha256': await probeHash(design.path),
      'managedFiles': ownership.files.length,
      'scope':
          '900001/900002 diagnostic entry; business handler910001 is a separate entry, never inferred from this result'
    };
    if (requireBuild) await _build(root, managed, evidence);
    return NetworkProbeAcceptanceProject(
        root, List.unmodifiable(selection.transports), evidence, managed);
  }

  static Future<void> _build(
      String root, Set<String> managed, Map<String, Object?> evidence) async {
    final classes = <String, String>{};
    for (final name in [probeMainClass, probeFixtureClass]) {
      final file = await acceptanceInsideFile(
          root, 'target/classes/${name.replaceAll('.', '/')}.class');
      classes[name] = await probeHash(file.path);
    }
    final fixture = await acceptanceInsideFile(
        root, 'src/main/java/${probeFixtureClass.replaceAll('.', '/')}.java');
    requireProbe(!managed.contains(fixture.path),
        'acceptance fixture must be an ordinary unowned file');
    evidence['fixtureSourceSha256'] = await probeHash(fixture.path);
    evidence['mainClasses'] = classes;
    final dependency = Directory(path.join(root, 'target/dependency'));
    requireProbe(
        path.equals(dependency.path, await dependency.resolveSymbolicLinks()),
        'dependency alias refused');
    final jars = <String, String>{};
    var total = 0;
    await for (final entry in dependency.list(followLinks: false)) {
      requireProbe(entry is File && entry.path.endsWith('.jar'),
          'unexpected runtime dependency entry');
      final bytes = await readAcceptanceBytes(entry.path, 64 * 1024 * 1024);
      total += bytes.length;
      requireProbe(jars.length < 512 && total <= 512 * 1024 * 1024,
          'dependency budget exceeded');
      requireProbe(
          path.equals(
              entry.path, await File(entry.path).resolveSymbolicLinks()),
          'dependency alias refused');
      jars[path.basename(entry.path)] = sha256.convert(bytes).toString();
    }
    requireProbe(jars.isNotEmpty, 'runtime dependencies required');
    evidence['runtimeDependencies'] = jars;
  }
}

Future<String> probeHash(String file) async => sha256
    .convert(await readAcceptanceBytes(file, 16 * 1024 * 1024))
    .toString();
void requireProbe(bool condition, String reason) {
  if (!condition) throw NetworkAcceptanceFailure(reason);
}
