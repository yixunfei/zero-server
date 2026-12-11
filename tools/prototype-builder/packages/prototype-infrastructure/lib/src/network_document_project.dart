import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generated_project_quality.dart';
import 'network_handler_files.dart';
import 'network_project_pom.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';

/// 已验证持久文档组合共享输出边界；provider贡献数据入口/测试/日志，资源仍由Java组合根拥有。
GeneratedProject renderNetworkDocumentProject({
  required RepositorySourceSnapshot snapshot,
  required BlueprintDocument blueprint,
  required CompositionPlan plan,
  required CatalogSnapshot catalog,
  required String profileId,
  required List<String> transports,
  required Map<String, Object> contract,
  required String artifactId,
  required String readme,
  required String implementationPath,
  required String loggingDependencies,
  required List<Map<String, String>> runtimeDependencies,
  required List<GeneratedProjectFile> Function(
          GeneratedProjectFile Function(String, String))
      providerFiles,
}) {
  final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
  GeneratedProjectFile file(String path, String contents, [String? source]) =>
      GeneratedProjectFile(
          path: path,
          contents: contents,
          sourceRef: source ?? profileId,
          requirementRefs: refs);
  final dataFiles = providerFiles(file);
  final files = [
    file(
        'pom.xml',
        withGeneratedQualityProfile(networkProjectPom(snapshot,
                hasHandler: true, artifactId: artifactId)
            .replaceFirst(
                '</dependencies>', '$loggingDependencies</dependencies>'))),
    dataFiles.first,
    file('README.md', '$readme\n$runtimeDesignReadme'),
    ...networkHandlerFiles(transports, (p, c) => file(p, c),
        diagnosticSelfTest: false),
    ...dataFiles.skip(1),
    file('reports/repository-source.json', snapshot.manifest,
        'repository.source-manifest'),
    file(
        implementationPath,
        const JsonEncoder.withIndent('  ').convert({
          'profile': profileId,
          'transports': transports,
          'contract': contract,
          'modules': snapshot.modules.map((m) => m.id).toList(),
          'quality': generatedQualityManifest,
          'runtimeDependencies': runtimeDependencies,
        })),
    ...runtimeDesignFiles(blueprint, plan, catalog, requirementRefs: refs),
    for (final source in snapshot.files)
      file(source.path, source.contents, source.sourceRef),
  ];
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
      profileId: profileId,
      files: List.unmodifiable(files));
}
