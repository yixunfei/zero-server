import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'repository_source_snapshot.dart';
import 'owner_state_templates.dart';
import 'generated_project_quality.dart';
import 'generated_diagnostic_logging.dart';
import 'runtime_design_files.dart';

/// 只生成已确认的有主资源组合；源码来源和运行语义可追溯。
class OwnerStateProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const OwnerStateProjectRenderer(this.snapshot);

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    final owner = OwnerStatePlan.resolve(blueprint);
    if (owner.blockers.isNotEmpty)
      throw ProjectGenerationException(owner.blockers.first);
    final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
    final discovery = owner.nacos
        ? DiscoveryRuntimeConfiguration.resolve(blueprint, ownerStateOwner.id)
        : null;
    GeneratedProjectFile file(String path, String contents, [String? source]) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: source ?? owner.profileId,
            requirementRefs: refs);
    final files = [
      file('pom.xml', ownerStatePom(snapshot)),
      file('README.md',
          '${ownerStateReadme(owner.nacos)}\n$runtimeDesignReadme${owner.nacos ? ownerDiscoveryConfigurationReadme : ''}'),
      file('src/main/java/group/zn/zero/prototype/OwnerStateMain.java',
          ownerStateMain(owner.nacos)),
      file('src/test/java/group/zn/zero/prototype/OwnedStateContractTest.java',
          ownerStateTest),
      if (discovery != null) ...[
        file('src/main/resources/discovery-runtime.properties',
            discovery.toProperties(), 'runtime.discovery.configuration'),
        file('reports/discovery-runtime-configuration.json',
            _json(discovery.toJson()), 'runtime.discovery.configuration'),
        file(
            'src/test/java/group/zn/zero/prototype/DiscoveryConfigurationTest.java',
            ownerDiscoveryConfigurationTest),
      ],
      file(
          'src/main/resources/simplelogger.properties',
          '$diagnosticLoggingProperties# Keep Kafka configuration and client internals out of application diagnostics.\n'
              'org.slf4j.simpleLogger.log.org.apache.kafka=warn\n'),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/ownership-implementation.json',
          _json({
            'profile': owner.profileId,
            'contractBudgetSemantics': 'defaults-and-protocol-invariants',
            if (discovery != null)
              'effectiveDiscoveryConfiguration':
                  'reports/discovery-runtime-configuration.json',
            'contract': ownerStateContract(owner.nacos ? 'nacos' : 'static'),
            'securityMaterials': 'external-files-only',
            'configurationEnvironment': 'ZERO_OWNER_CONFIG_FILE',
            'modules': snapshot.modules.map((m) => m.id).toList(),
            'quality': generatedQualityManifest,
            'diagnosticLogging': diagnosticLoggingManifest,
            'runtimeDependencies': diagnosticLoggingDependencies,
            'gaps': [
              'account/room migration',
              'automatic HA',
              'FIFO',
              'hard cancellation',
              'production capacity'
            ],
          })),
      ...runtimeDesignFiles(blueprint, plan, catalog, requirementRefs: refs),
      for (final source in snapshot.files)
        file(source.path, source.contents, source.sourceRef),
    ];
    appendGeneratedQualityFiles(files, file);
    files.add(file(
        'reports/file-ownership.json',
        _json({
          'schema': 'zero.prototype.file-ownership',
          'schemaVersion': '1.0.0',
          'files': [
            for (final f in files)
              {
                'path': f.path,
                'owner': f.owner.name,
                'sourceRef': f.sourceRef,
                'requirementRefs': f.requirementRefs,
                'conflictPolicy': 'fail'
              }
          ],
        })));
    return GeneratedProject(
        projectId: blueprint.project.id,
        profileId: owner.profileId,
        files: List.unmodifiable(files));
  }

  String _json(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);
}
