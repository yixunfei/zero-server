import 'rpc_runtime_configuration_files.dart';
import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'repository_source_snapshot.dart';
import 'rpc_query_templates.dart';
import 'runtime_design_files.dart';
import 'generated_project_quality.dart';
import 'snapshot_validation.dart';
import 'generated_diagnostic_logging.dart';

/// 输出独立可编译的 RPC 工程，保留来源与文件所有权证据。
class RpcQueryProjectRenderer implements ProjectRendererPort {
  /// 已校验来源闭包。
  final RepositorySourceSnapshot snapshot;
  const RpcQueryProjectRenderer(this.snapshot);

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final issues = RpcQueryPlan.resolve(blueprint).blockers;
    if (issues.isNotEmpty) throw ProjectGenerationException(issues.first);
    final refs = blueprint.requirements.nodes.map((node) => node.id).toList();
    GeneratedProjectFile file(String path, String contents,
            [String source = rpcQueryProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: source,
            requirementRefs: refs);
    final files = [
      file(
          'pom.xml',
          withGeneratedQualityProfile(
              withDiagnosticLogging(rpcQueryPom(snapshot)))),
      file('README.md', '$rpcQueryReadme\n$runtimeDesignReadme'),
      file(
          'src/main/resources/simplelogger.properties',
          diagnosticLoggingProperties
              .replaceFirst('defaultLogLevel=info', 'defaultLogLevel=warn')
              .replaceFirst('business logging stays with zero-log.',
                  'application outcomes use QUERY_* markers.')),
      file('src/main/java/group/zn/zero/prototype/RpcQueryMain.java',
          rpcQueryMain),
      file('src/main/java/group/zn/zero/prototype/EchoQueryService.java',
          rpcQueryService),
      file('src/test/java/group/zn/zero/prototype/QueryContractTest.java',
          rpcQueryTest),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/rpc-implementation.json',
          _json({
            'profile': rpcQueryProfileId,
            'contractBudgetSemantics': 'defaults-and-protocol-invariants',
            'effectiveRpcConfiguration':
                'reports/rpc-runtime-configuration.json',
            'contract': rpcQueryContract,
            'securityMaterials': 'external-files-only',
            'configurationEnvironment': 'ZERO_RPC_CONFIG_FILE',
            'businessInterface': 'group.zn.zero.rpc.query.QueryService',
            'providerDrainMillis':
                RpcRuntimeConfiguration.resolve(blueprint, rpcQueryOwner.id)
                    .values['runtime.rpc.drainMillis']!
                    .value,
            'quality': generatedQualityManifest,
            'runtimeDependencies': diagnosticLoggingDependencies,
            'diagnosticLogging': {
              ...diagnosticLoggingManifest,
              'defaultLevel': 'warn',
              'traceId': 'not-provided-by-third-party-binding',
              'configurationDump': false,
            },
            'modules': snapshot.modules.map((module) => module.id).toList(),
            'gaps': [
              'stateful commands',
              'oneway',
              'dynamic discovery',
              'game configuration',
              'monitoring',
              'production capacity'
            ]
          })),
      ...runtimeDesignFiles(blueprint, plan, catalog, requirementRefs: refs),
      for (final source in snapshot.files)
        file(source.path, source.contents, source.sourceRef),
    ];
    appendRpcRuntimeConfigurationFiles(files, blueprint, rpcQueryOwner.id,
        (path, contents) => file(path, contents, 'runtime.rpc.configuration'));
    appendGeneratedQualityFiles(
        files, (path, contents) => file(path, contents));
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
          ]
        })));
    return GeneratedProject(
        projectId: blueprint.project.id,
        profileId: rpcQueryProfileId,
        files: List.unmodifiable(files));
  }

  String _json(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);
}
