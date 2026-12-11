import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'repository_source_snapshot.dart';
import 'json_document_acceptance_java.dart';
import 'generated_project_quality.dart';
import 'mongo_data_contract_test_java.dart';
import 'snapshot_validation.dart';
import 'data_domain_design_files.dart';

/// Renders the reviewed MongoDB-backed JSON CRUD provider.
class MongoDataDomainProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;

  const MongoDataDomainProjectRenderer(this.snapshot);

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final dataPlan = const DataDomainGenerationResolver().resolve(blueprint);
    if (!dataPlan.supportsMongoJsonCrud || dataPlan.blockers.isNotEmpty) {
      throw const ProjectGenerationException(
          '当前蓝图不是已注册的 MongoDB JSON CRUD 数据域。');
    }
    final refs = dataPlan.bindings.map((item) => item.dataDomainRef).toList();
    final files = <GeneratedProjectFile>[
      _file('pom.xml', withGeneratedQualityProfile(_pom(snapshot)),
          'mongo-json-data-domain.build', refs),
      _file(
          'README.md',
          '${_readme(dataPlan)}\n${persistentDataAcceptanceReadme('MongoJsonDocumentService')}\n$dataDomainDesignReadme',
          'mongo-json-data-domain.readme',
          refs),
      ...dataDomainDesignFiles(blueprint, plan, catalog),
      _file(
          'src/main/java/group/zn/zero/prototype/MongoJsonDocumentService.java',
          _serviceSource(dataPlan),
          'mongo-json-data-domain.service',
          refs),
      _file(
          'src/main/java/group/zn/zero/prototype/MongoJsonDocumentExample.java',
          _exampleSource(dataPlan),
          'mongo-json-data-domain.example',
          refs),
      _file(
          'src/main/java/group/zn/zero/prototype/DataDocumentAcceptance.java',
          persistentJsonDocumentAcceptanceJava(
              refs, 'MongoJsonDocumentService'),
          'mongo-json-data-domain.acceptance',
          refs),
      _file(
          'configuration/data-domains.json',
          _json({
            'profile': genericMongoDataProfileId,
            'provider': 'zero-data-mongo',
            'connection': {
              'uri': 'ZERO_MONGO_URI',
              'database': 'ZERO_MONGO_DATABASE',
            },
            'domains': [
              for (final item in dataPlan.bindings)
                {
                  'id': item.dataDomainRef,
                  'namespace': 'mongo-v1',
                  'collection': item.dataDomainRef,
                  'provider': item.providerId,
                  'module': item.moduleId,
                  if (item.componentRef != null)
                    'componentRef': item.componentRef,
                  'api': 'JsonDocumentApi',
                }
            ],
          }),
          'mongo-json-data-domain.configuration',
          refs),
      _file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest', refs),
      _file(
          'reports/data-domain-implementation.json',
          _json({
            'profile': genericMongoDataProfileId,
            'modules': snapshot.modules.map((item) => item.id).toList(),
            'api': ['create', 'read', 'update', 'delete'],
            'storage': 'mongo-bson-envelope',
            'versioning': 'compare-and-set',
            'idempotency': 'operationId',
            'deletion': 'tombstone',
            'authentication': 'external-boundary-required',
            'secrets': ['ZERO_MONGO_URI', 'ZERO_MONGO_DATABASE'],
            'verification':
                'run DataDocumentAcceptance; MongoJsonDocumentExample is a focused smoke',
          }),
          'mongo-json-data-domain.implementation',
          refs),
      for (final file in snapshot.files)
        _file(file.path, file.contents, file.sourceRef, refs),
    ];
    files.add(_file(
        'src/test/java/group/zn/zero/prototype/MongoDataContractTest.java',
        mongoDataContractTest(dataPlan.bindings.first.dataDomainRef,
            http: dataPlan.httpEnabled),
        'mongo-json-data-domain.contract-test',
        refs));
    appendGeneratedQualityFiles(
        files,
        (path, contents) =>
            _file(path, contents, 'mongo-json-data-domain.quality', refs));
    files.add(dataDomainFileOwnership(
        files, 'mongo-json-data-domain.file-ownership', refs));
    return GeneratedProject(
      projectId: blueprint.project.id,
      profileId: genericMongoDataProfileId,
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
  <groupId>group.zn.zero.prototype</groupId><artifactId>mongo-json-data-domain</artifactId><version>0.1.0-SNAPSHOT</version>
  <properties><maven.compiler.release>21</maven.compiler.release><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties>
  <dependencies>$dependencies<dependency><groupId>org.junit.jupiter</groupId><artifactId>junit-jupiter</artifactId><version>5.11.4</version><scope>test</scope></dependency></dependencies>
  <build><plugins><plugin><groupId>org.codehaus.mojo</groupId><artifactId>build-helper-maven-plugin</artifactId><version>3.6.1</version>
    <executions><execution><id>repository-sources</id><phase>generate-sources</phase><goals><goal>add-source</goal></goals><configuration><sources>$roots</sources></configuration></execution></executions>
  </plugin><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-compiler-plugin</artifactId><version>3.14.0</version></plugin><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-surefire-plugin</artifactId><version>3.2.5</version></plugin><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-dependency-plugin</artifactId><version>3.8.1</version></plugin></plugins></build>
</project>''';
  }

  String _serviceSource(DataDomainGenerationPlan plan) {
    final registrations = plan.bindings
        .map((item) =>
            '        repositories.put(${jsonEncode(item.dataDomainRef)}, '
            'new JsonDocumentRepository("mongo-v1", ${jsonEncode(item.dataDomainRef)}, '
            'new MongoDriverEnvelopeStore(database, "mongo-v1", ${jsonEncode(item.dataDomainRef)})));')
        .join('\n');
    return '''package group.zn.zero.prototype;

import com.mongodb.client.MongoClient;
import com.mongodb.client.MongoDatabase;
import group.zn.zero.data.json.JsonDocumentApi;
import group.zn.zero.data.json.JsonDocumentRepository;
import group.zn.zero.data.mongo.MongoDataAdapter;
import group.zn.zero.data.mongo.MongoDriverEnvelopeStore;
import group.zn.zero.data.mongo.MongoDriverSettings;
import java.time.Duration;
import java.util.HashMap;

/** Generated MongoDB JSON CRUD boundary; authentication belongs to the selected edge service. */
public final class MongoJsonDocumentService implements AutoCloseable {
    /** 由本服务拥有并在 close 时释放的 MongoDB client。 */
    private final MongoClient client;
    /** 固定数据域注册表对应的 JSON CRUD API。 */
    private final JsonDocumentApi api;

    /** 从环境变量创建 Mongo client 并注册各个数据域；同步构造可能访问 Mongo 服务。 */
    public MongoJsonDocumentService() {
        requireSetting(MongoDriverSettings.PROPERTY_MONGO_URI, MongoDriverSettings.ENV_MONGO_URI);
        requireSetting(MongoDriverSettings.PROPERTY_MONGO_DATABASE, MongoDriverSettings.ENV_MONGO_DATABASE);
        var settings = MongoDriverSettings.fromSystemProperties();
        client = new MongoDataAdapter().createBoundedClient(settings, Duration.ofSeconds(3), 8);
        try {
            MongoDatabase database = client.getDatabase(settings.databaseName());
            var repositories = new HashMap<String, JsonDocumentRepository>();
$registrations
            api = new JsonDocumentApi(repositories);
        } catch (RuntimeException | Error failure) {
            try { client.close(); } catch (RuntimeException cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    private static void requireSetting(final String property, final String environment) {
        String value = System.getProperty(property);
        if (value == null || value.isBlank()) value = System.getenv(environment);
        if (value == null || value.isBlank()) throw new IllegalArgumentException(environment + " must be explicitly configured");
    }

    /** 执行一个严格 JSON CRUD 请求；只修改请求中指定数据域的单个文档。 */
    public String execute(final String request) { return api.execute(request); }

    /** 关闭并释放本服务创建的 Mongo client。 */
    @Override
    public void close() { client.close(); }
}
''';
  }

  String _exampleSource(DataDomainGenerationPlan plan) {
    final domain = plan.bindings.first.dataDomainRef
        .replaceAll('\\', '\\\\')
        .replaceAll('"', '\\"');
    return '''package group.zn.zero.prototype;

/** MongoDB CRUD, CAS, idempotency, tombstone and restart-persistence smoke. */
public final class MongoJsonDocumentExample {
    /** 运行 CRUD、冲突与墓碑 smoke；verify 模式读取另一次运行创建的文档。 */
    public static void main(final String[] args) {
        if (args.length != 0 && (args.length != 2 || !"verify".equals(args[0])
                || !args[1].matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}"))) {
            throw new IllegalArgumentException("no arguments or verify document-id");
        }
        try (var service = new MongoJsonDocumentService()) {
            if (args.length > 0 && "verify".equals(args[0])) {
                expectContains(service.execute(read(args[1])), "\\"persistent\\":true");
                System.out.println("RESTART_PERSISTENCE_PASSED");
                return;
            }
            String suffix = java.util.UUID.randomUUID().toString().replace("-", "");
            String lifecycleId = "lifecycle-" + suffix;
            run(service, write("create", lifecycleId, "0", "create-" + suffix, "{\\"score\\":1}"));
            run(service, write("create", lifecycleId, "0", "create-" + suffix, "{\\"score\\":1}"));
            run(service, write("update", lifecycleId, "1", "update-" + suffix, "{\\"score\\":2}"));
            expectError(service.execute(write("update", lifecycleId, "1", "stale-" + suffix, "{\\"score\\":3}")), "VERSION-CONFLICT");
            run(service, delete(lifecycleId, "2", "delete-" + suffix));
            expectContains(service.execute(read(lifecycleId)), "\\"deleted\\":true");
            String restartId = "restart-" + suffix;
            run(service, write("create", restartId, "0", "restart-" + suffix, "{\\"persistent\\":true}"));
            System.out.println("RESTART_DOCUMENT_ID=" + restartId);
        }
    }

    private static String write(final String operation, final String id, final String version,
                                final String operationId, final String document) {
        return "{\\"operation\\":\\"" + operation + "\\",\\"domain\\":\\"$domain\\",\\"id\\":\\"" + id
                + "\\",\\"expectedVersion\\":\\"" + version + "\\",\\"operationId\\":\\"" + operationId
                + "\\",\\"document\\":" + document + "}";
    }

    private static String delete(final String id, final String version, final String operationId) {
        return "{\\"operation\\":\\"delete\\",\\"domain\\":\\"$domain\\",\\"id\\":\\"" + id
                + "\\",\\"expectedVersion\\":\\"" + version + "\\",\\"operationId\\":\\"" + operationId + "\\"}";
    }

    private static String read(final String id) {
        return "{\\"operation\\":\\"read\\",\\"domain\\":\\"$domain\\",\\"id\\":\\"" + id + "\\"}";
    }

    private static void run(final MongoJsonDocumentService service, final String request) {
        String response = service.execute(request);
        expectContains(response, "\\"ok\\":true");
        System.out.println(response);
    }

    private static void expectError(final String response, final String error) {
        expectContains(response, error);
        System.out.println(response);
    }

    private static void expectContains(final String actual, final String expected) {
        if (!actual.contains(expected)) throw new IllegalStateException("expected response to contain " + expected + ": " + actual);
    }
}
''';
  }

  String _readme(DataDomainGenerationPlan plan) =>
      '# MongoDB JSON data-domain example\n\n'
      'Generated domains: ${plan.bindings.map((item) => item.dataDomainRef).join(', ')}.\n\n'
      'The provider stores strict JSON CRUD envelopes in MongoDB BSON documents. '
      'Set ZERO_MONGO_URI and ZERO_MONGO_DATABASE before running the example. '
      'The URI is read at runtime and is never written to the generated configuration.\n\n'
      '在本工程目录设置上述运行环境后执行（PowerShell；其他系统将classpath分隔符 ; 改为 :）：\n'
      '```powershell\n'
      'mvn -B -ntp -Pquality clean verify dependency:copy-dependencies "-DincludeScope=runtime"\n'
      'java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.MongoJsonDocumentExample\n'
      '```\n'
      '样本完成自动关闭provider并退出；业务在用户新文件通过MongoJsonDocumentService接入，由入口负责关闭service，不编辑vendor。\n'
      '构建测试前设置上述真实Mongo环境，mvn -Pquality clean verify执行JUnit/Checkstyle/PMD/SpotBugs/JaCoCo原门禁；测试使用随机文档ID，不删除旧数据。\n'
      '选择HTTP时同时提供ZERO_DOCUMENT_HTTP_AUTH_FILE、ZERO_DOCUMENT_HTTP_TOKEN（CRUD权限）、ZERO_DOCUMENT_HTTP_READ_TOKEN（只读权限），并为所选domain授权；测试不生成默认凭据。\n';

  String _json(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);
}
