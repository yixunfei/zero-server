import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'config_csv_java.dart';
import 'foundation_files.dart';
import 'snapshot_validation.dart';
import 'config_csv_templates.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';

/// schema 驱动的独立 Java 工程，每个输出关联需求及来源。
class ConfigCsvProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const ConfigCsvProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final config = ConfigCsvPlan.resolve(blueprint);
    if (config.blockers.isNotEmpty)
      throw ProjectGenerationException(config.blockers.first);
    final schema = config.schema!;
    final schemaText = schema.toText();
    final hash = sha256.convert(utf8.encode(schemaText)).toString();
    final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
    GeneratedProjectFile file(String path, String content,
            [String source = configCsvProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: content,
            sourceRef: source,
            requirementRefs: refs);
    const java = 'src/main/java/group/zn/zero/prototype/config';
    final files = [
      file('pom.xml', configCsvPom(snapshot)),
      file('README.md', '${configCsvReadme(schema)}\n$runtimeDesignReadme'),
      ...configCapabilityFiles(schema, file),
      file('$java/ConfigMain.java', configCsvMain(schema)),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/config-manifest.json',
          _json({
            'profile': configCsvProfileId,
            'schemaSha256': hash,
            'schemaFile': 'config-schema.json',
            'contract': configCsvContract,
            'tables': schema.tables.map((t) => t.toJson()).toList(),
            'modules': snapshot.modules.map((m) => m.id).toList(),
            'gaps': [
              'online reload',
              'cluster publication',
              'filesystem transaction',
              'monitoring',
              'GM'
            ],
          })),
      ...runtimeDesignFiles(blueprint, plan, catalog, requirementRefs: refs),
      for (final f in snapshot.files) file(f.path, f.contents, f.sourceRef),
    ];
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
        profileId: configCsvProfileId,
        files: List.unmodifiable(files));
  }

  String _json(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);
}
