import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'repository_source_snapshot.dart';
import 'data_domain_design_files.dart';
import 'json_document_acceptance_java.dart';

/// Renders the first reusable data-domain slice: a bounded JSON CRUD API.
class JsonDataDomainProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;

  const JsonDataDomainProjectRenderer(this.snapshot);

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    final dataPlan = const DataDomainGenerationResolver().resolve(blueprint);
    if (!dataPlan.supportsJsonCrud || dataPlan.blockers.isNotEmpty) {
      throw const ProjectGenerationException('当前蓝图不是已注册的 JSON CRUD 数据域。');
    }
    final refs = dataPlan.bindings.map((item) => item.dataDomainRef).toList();
    final files = <GeneratedProjectFile>[
      _file('pom.xml', _pom(snapshot), 'json-data-domain.build', refs),
      _file('README.md', '${_readme(dataPlan)}\n$dataDomainDesignReadme',
          'json-data-domain.readme', refs),
      ...dataDomainDesignFiles(blueprint, plan, catalog),
      _file('src/main/java/group/zn/zero/prototype/JsonDocumentService.java',
          _serviceSource(dataPlan), 'json-data-domain.service', refs),
      _file('src/main/java/group/zn/zero/prototype/JsonDocumentExample.java',
          _exampleSource(dataPlan), 'json-data-domain.example', refs),
      _file(
          'src/main/java/group/zn/zero/prototype/JsonDocumentAcceptance.java',
          jsonDocumentAcceptanceJava(
              dataPlan.bindings.map((v) => v.dataDomainRef).toList()),
          'json-data-domain.acceptance',
          refs),
      _file(
          'configuration/data-domains.json',
          _json({
            'profile': genericJsonDataProfileId,
            'domains': [
              for (final item in dataPlan.bindings)
                {
                  'id': item.dataDomainRef,
                  'provider': item.providerId,
                  'module': item.moduleId,
                  if (item.componentRef != null)
                    'componentRef': item.componentRef,
                  'api': 'JsonDocumentApi',
                }
            ],
          }),
          'json-data-domain.configuration',
          refs),
      _file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest', refs),
      _file(
          'reports/data-domain-implementation.json',
          _json({
            'profile': genericJsonDataProfileId,
            'modules': snapshot.modules.map((item) => item.id).toList(),
            'api': ['create', 'read', 'update', 'delete'],
            'versioning': 'compare-and-set',
            'idempotency': 'operationId',
            'authentication': 'external-boundary-required',
            'verification':
                'run JsonDocumentAcceptance; JsonDocumentExample is a create-only demo',
          }),
          'json-data-domain.implementation',
          refs),
      for (final file in snapshot.files)
        _file(file.path, file.contents, file.sourceRef, refs),
    ];
    files.add(dataDomainFileOwnership(
        files, 'json-data-domain.file-ownership', refs));
    return GeneratedProject(
      projectId: blueprint.project.id,
      profileId: genericJsonDataProfileId,
      files: List.unmodifiable(files),
    );
  }

  GeneratedProjectFile _file(
      String path, String contents, String source, List<String> refs) {
    return GeneratedProjectFile(
      path: path,
      contents: contents,
      sourceRef: source,
      requirementRefs: List.unmodifiable(refs),
    );
  }

  String _pom(RepositorySourceSnapshot source) {
    final roots = source.modules
        .map((item) => '<source>vendor/${item.id}/src/main/java</source>')
        .join();
    final dependencies = source.externalDependencies
        .map((item) => '<dependency><groupId>${item.group}</groupId>'
            '<artifactId>${item.artifact}</artifactId><version>${item.version}</version></dependency>')
        .join();
    return '''<project xmlns="http://maven.apache.org/POM/4.0.0">
  <modelVersion>4.0.0</modelVersion>
  <groupId>group.zn.zero.prototype</groupId><artifactId>json-data-domain</artifactId><version>0.1.0-SNAPSHOT</version>
  <properties><maven.compiler.release>21</maven.compiler.release><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties>
  <dependencies>$dependencies</dependencies>
  <build><plugins><plugin><groupId>org.codehaus.mojo</groupId><artifactId>build-helper-maven-plugin</artifactId><version>3.6.1</version>
    <executions><execution><id>repository-sources</id><phase>generate-sources</phase><goals><goal>add-source</goal></goals><configuration><sources>$roots</sources></configuration></execution></executions>
  </plugin><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-compiler-plugin</artifactId><version>3.14.0</version></plugin></plugins></build>
</project>''';
  }

  String _serviceSource(DataDomainGenerationPlan plan) {
    final registrations = plan.bindings
        .map((item) =>
            '        repositories.put(${jsonEncode(item.dataDomainRef)}, '
            'new JsonDocumentRepository("json-v1", ${jsonEncode(item.dataDomainRef)}, '
            'new BoundedDocumentMemoryStore(1000, 1_048_576)));')
        .join('\n');
    return '''package group.zn.zero.prototype;

import group.zn.zero.data.json.BoundedDocumentMemoryStore;
import group.zn.zero.data.json.JsonDocumentApi;
import group.zn.zero.data.json.JsonDocumentRepository;
import java.util.HashMap;
import java.util.Map;

/** Generated JSON CRUD boundary; authentication belongs to the selected edge service. */
public final class JsonDocumentService {
    private final JsonDocumentApi api;
    public JsonDocumentService() {
        var repositories = new HashMap<String, JsonDocumentRepository>();
$registrations
        api = new JsonDocumentApi(repositories);
    }
    public String execute(final String request) { return api.execute(request); }
}
''';
  }

  String _exampleSource(DataDomainGenerationPlan plan) {
    final domain = plan.bindings.first.dataDomainRef
        .replaceAll('\\', '\\\\')
        .replaceAll('"', '\\"');
    return '''package group.zn.zero.prototype;

/** Minimal smoke example for the generated CRUD service. */
public final class JsonDocumentExample {
    public static void main(final String[] args) {
        var service = new JsonDocumentService();
        System.out.println(service.execute("{\\"operation\\":\\"create\\",\\"domain\\":\\"$domain\\",\\"id\\":\\"p1\\",\\"expectedVersion\\":\\"0\\",\\"operationId\\":\\"create-p1\\",\\"document\\":{\\"score\\":1}}"));
    }
}
''';
  }

  String _readme(DataDomainGenerationPlan plan) =>
      '# JSON data-domain example\n\n'
      'Generated domains: ${plan.bindings.map((item) => item.dataDomainRef).join(', ')}.\n\n'
      'The service exposes create/read/update/delete through JsonDocumentApi. '
      'It uses version compare-and-set and operationId idempotency. Add network authentication at the application boundary.\n\n'
      'Java 21 / Maven. 在本工程目录执行：\n'
      '```powershell\n'
      'mvn -B -ntp verify dependency:copy-dependencies "-DincludeScope=runtime"\n'
      'java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.JsonDocumentExample\n'
      '```\n'
      '其他系统将classpath分隔符 ; 改为 :。此进程内工程无quality profile、无外部服务；样本完成即退出，重启丢失内存数据。'
      '用户在新文件中通过JsonDocumentService调用API，不编辑vendor。HTTP选择另见下文。\n\n'
      '正式契约客户端（保留上方create演示）：`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.JsonDocumentAcceptance`。\n'
      '它对全部生成域断言CRUD/CAS/最后操作回放/墓碑/非法输入和新实例内存隔离，成功输出JSON_DOCUMENT_ACCEPTANCE_PASSED。\n'
      '使用打印的RESTART_PROBE在另一个JVM执行 `JsonDocumentAcceptance verify-empty <domain> <id>`，应输出JSON_DOCUMENT_RESTART_EMPTY。\n'
      '未提供数据库或持久恢复；这些检查不构成容量或生产SLO验收。\n';

  String _json(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);
}
