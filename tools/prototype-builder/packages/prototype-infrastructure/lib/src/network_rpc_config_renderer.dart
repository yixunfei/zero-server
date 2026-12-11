import 'rpc_runtime_configuration_files.dart';
import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generated_project_quality.dart';
import 'network_rpc_query_files.dart';
import 'foundation_files.dart';
import 'network_rpc_config_java.dart';
import 'network_rpc_config_test_java.dart';
import 'network_rpc_config_readme.dart';
import 'generated_diagnostic_logging.dart';
import 'network_project_pom.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';
import 'snapshot_validation.dart';

/// 只装配明确所选的业务传输和认证RPC查询；不引入诊断/KCP或其他运行能力。
class NetworkRpcConfigProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const NetworkRpcConfigProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final resolved = NetworkRpcConfigPlan.resolve(blueprint);
    if (resolved.blockers.isNotEmpty) {
      throw ProjectGenerationException(resolved.blockers.first);
    }
    final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
    GeneratedProjectFile file(String path, String contents,
            [String source = networkRpcConfigProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: source,
            requirementRefs: refs);
    final files = [
      file(
          'pom.xml',
          withGeneratedQualityProfile(withDiagnosticLogging(networkProjectPom(
              snapshot,
              hasHandler: true,
              artifactId: 'network-handler-rpc-query-config')))),
      file('README.md', '$networkRpcConfigReadme\n$runtimeDesignReadme'),
      ...networkRpcQueryFiles(resolved.transports, (p, c) => file(p, c)),
      file('src/main/java/group/zn/zero/prototype/NetworkRpcConfigMain.java',
          networkRpcConfigMainJava),
      file(
          'src/test/java/group/zn/zero/prototype/NetworkRpcConfigContractTest.java',
          networkRpcConfigTestJava(resolved.config!)),
      ...configCapabilityFiles(resolved.config!, file,
          startupProcessTest: false),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/network-rpc-config-implementation.json',
          const JsonEncoder.withIndent('  ').convert({
            'profile': networkRpcConfigProfileId,
            'transports': resolved.transports,
            'contractBudgetSemantics': 'defaults-and-protocol-invariants',
            'effectiveRpcConfiguration':
                'reports/rpc-runtime-configuration.json',
            'contract': networkRpcConfigContract,
            'modules': snapshot.modules.map((m) => m.id).toList(),
            'quality': generatedQualityManifest,
            'runtimeDependencies': diagnosticLoggingDependencies,
            'configurationEnvironment': 'ZERO_RPC_CONFIG_FILE',
            'securityMaterials': 'external-files-only',
          })),
      ...runtimeDesignFiles(blueprint, plan, catalog, requirementRefs: refs),
      for (final source in snapshot.files)
        file(source.path, source.contents, source.sourceRef),
    ];
    appendRpcRuntimeConfigurationFiles(
        files,
        blueprint,
        networkRpcConfigOwner.id,
        (path, contents) => file(path, contents, 'runtime.rpc.configuration'));
    appendGeneratedQualityFiles(files, (p, c) => file(p, c));
    files.add(file(
        'reports/file-ownership.json',
        const JsonEncoder.withIndent('  ').convert({
          'schema': 'zero.prototype.file-ownership',
          'schemaVersion': '1.0.0',
          'files': [
            for (final f in files)
              {
                'path': f.path,
                'owner': f.owner.name,
                'sourceRef': f.sourceRef,
                'requirementRefs': f.requirementRefs,
                'conflictPolicy': 'fail',
              }
          ],
        })));
    return GeneratedProject(
        projectId: blueprint.project.id,
        profileId: networkRpcConfigProfileId,
        files: List.unmodifiable(files));
  }
}
