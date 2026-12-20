import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:xml/xml.dart';

import 'document_http_templates.dart';
import 'document_http_lifecycle_test.dart';

/// 在已审查的数据 provider 输出上追加共用 HTTP 边界；保留来源和文件所有权。
class DocumentHttpProjectRenderer implements ProjectRendererPort {
  final ProjectRendererPort storage;
  const DocumentHttpProjectRenderer(this.storage);

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    final data = const DataDomainGenerationResolver().resolve(blueprint);
    final project = storage.render(blueprint, plan, catalog);
    if (!data.httpEnabled) return project;
    if (data.blockers.isNotEmpty) {
      throw ProjectGenerationException(data.blockers.first);
    }
    final configuration = data.httpConfiguration!;
    if (!configuration.valid) {
      throw ProjectGenerationException(
          configuration.diagnostics.first.explanation);
    }
    final refs = data.bindings.map((item) => item.dataDomainRef).toList();
    final service = data.supportsPostgresqlJsonCrud
        ? 'PostgresqlJsonDocumentService'
        : data.supportsMongoJsonCrud
            ? 'MongoJsonDocumentService'
            : data.supportsRedisJsonCrud
                ? 'RedisJsonDocumentService'
                : 'JsonDocumentService';
    GeneratedProjectFile file(String path, String contents) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: 'data-domain.http-service-bearer',
            requirementRefs: refs);
    final files = <GeneratedProjectFile>[
      for (final original in project.files)
        if (original.path != 'reports/file-ownership.json')
          if (original.path == 'README.md')
            file(original.path, '${original.contents}\n${documentHttpReadme}')
          else if (original.path == 'pom.xml')
            file(original.path, _withLifecycleTests(original.contents))
          else if (original.path == 'reports/data-domain-implementation.json')
            file(
                original.path,
                _json({
                  ...jsonDecode(original.contents) as Map<String, dynamic>,
                  'authentication':
                      'service-bearer-sha256-exact-domain-operation',
                  'http': 'POST /v1/documents/execute; loopback-only',
                  'httpVerification':
                      'run DocumentHttpExample with external test tokens',
                }))
          else
            original,
      file(
          'src/main/java/group/zn/zero/prototype/DocumentHttpServer.java',
          documentHttpServerSource(service,
              persistent: !data.supportsJsonCrud)),
      file('src/main/java/group/zn/zero/prototype/DocumentHttpExample.java',
          documentHttpExampleSource(data.bindings.first.dataDomainRef)),
      file(
          'src/test/java/group/zn/zero/prototype/DocumentHttpLifecycleTest.java',
          documentHttpLifecycleTest),
      file('src/main/resources/document-http-runtime.properties',
          configuration.toProperties()),
      file(
          'configuration/document-http.json',
          _json({
            'implementation': 'zero-data-json-http',
            'bindHost': '127.0.0.1',
            'portEnvironment': 'ZERO_DOCUMENT_HTTP_PORT',
            'defaultPort': 8080,
            'authenticationFileEnvironment': 'ZERO_DOCUMENT_HTTP_AUTH_FILE',
            'runtimeResource': '/document-http-runtime.properties',
            'scope': 'project-single-http-entrypoint',
            'effectiveValues': {
              for (final entry in configuration.values.entries)
                entry.key: entry.value.toJson(),
            },
            'maxBodyBytes': 65536,
            'rotation': 'replace external file and restart',
            'permissions': {
              for (final ref in refs)
                ref: ['create', 'read', 'update', 'delete']
            },
            'credentials': 'External only. No default token is generated.',
          })),
    ];
    files.add(file(
        'reports/file-ownership.json',
        _json({
          'schema': 'zero.prototype.file-ownership',
          'schemaVersion': '1.0.0',
          'files': [
            for (final item in files)
              {
                'path': item.path,
                'owner': item.owner.name,
                'sourceRef': item.sourceRef,
                'requirementRefs': item.requirementRefs,
                'conflictPolicy': 'fail',
              }
          ],
        })));
    return GeneratedProject(
        projectId: project.projectId,
        profileId: project.profileId,
        files: List.unmodifiable(files));
  }

  String _json(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);

  // 只补齐 HTTP 生命周期测试所需的直接依赖与构建插件，保留存储配方已声明的版本。
  String _withLifecycleTests(String pom) {
    final document = XmlDocument.parse(pom);
    final root = document.rootElement;
    final dependencies = root.getElement('dependencies');
    final plugins = root.getElement('build')?.getElement('plugins');
    if (dependencies == null || plugins == null) {
      throw const ProjectGenerationException('存储配方缺少应用依赖或构建插件入口。');
    }
    bool contains(XmlElement parent, String element, String group, String id) =>
        parent.findElements(element).any((item) =>
            item.getElement('groupId')?.innerText.trim() == group &&
            item.getElement('artifactId')?.innerText.trim() == id);
    if (!contains(
        dependencies, 'dependency', 'org.junit.jupiter', 'junit-jupiter')) {
      dependencies.children.add(XmlDocument.parse(
              '<dependency><groupId>org.junit.jupiter</groupId><artifactId>junit-jupiter</artifactId><version>5.11.4</version><scope>test</scope></dependency>')
          .rootElement
          .copy());
    }
    if (!contains(plugins, 'plugin', 'org.apache.maven.plugins',
        'maven-surefire-plugin')) {
      plugins.children.add(XmlDocument.parse(
              '<plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-surefire-plugin</artifactId><version>3.2.5</version></plugin>')
          .rootElement
          .copy());
    }
    return document.toXmlString(pretty: true, indent: '  ') + '\n';
  }
}
