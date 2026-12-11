import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'repository_source_snapshot.dart';
import 'json_document_acceptance_java.dart';
import 'data_domain_design_files.dart';

/// Renders the reviewed PostgreSQL-backed JSON CRUD provider.
class PostgresqlDataDomainProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;

  const PostgresqlDataDomainProjectRenderer(this.snapshot);

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    final dataPlan = const DataDomainGenerationResolver().resolve(blueprint);
    if (!dataPlan.supportsPostgresqlJsonCrud || dataPlan.blockers.isNotEmpty) {
      throw const ProjectGenerationException(
          '当前蓝图不是已注册的 PostgreSQL JSON CRUD 数据域。');
    }
    final refs = dataPlan.bindings.map((item) => item.dataDomainRef).toList();
    final files = <GeneratedProjectFile>[
      _file(
          'pom.xml', _pom(snapshot), 'postgresql-json-data-domain.build', refs),
      _file(
          'README.md',
          '${_readme(dataPlan)}\n${persistentDataAcceptanceReadme('PostgresqlJsonDocumentService')}\n$dataDomainDesignReadme',
          'postgresql-json-data-domain.readme',
          refs),
      ...dataDomainDesignFiles(blueprint, plan, catalog),
      _file(
          'src/main/java/group/zn/zero/prototype/PostgresqlJsonDocumentService.java',
          _serviceSource(dataPlan),
          'postgresql-json-data-domain.service',
          refs),
      _file(
          'src/main/java/group/zn/zero/prototype/PostgresqlJsonDocumentExample.java',
          _exampleSource(dataPlan),
          'postgresql-json-data-domain.example',
          refs),
      _file(
          'src/main/java/group/zn/zero/prototype/DataDocumentAcceptance.java',
          persistentJsonDocumentAcceptanceJava(
              refs, 'PostgresqlJsonDocumentService'),
          'postgresql-json-data-domain.acceptance',
          refs),
      _file(
          'configuration/data-domains.json',
          _json({
            'profile': genericPostgresqlDataProfileId,
            'provider': 'zero-data-postgresql',
            'table': {
              'source': 'ZERO_POSTGRESQL_TABLE',
              'default': 'zero_data_object',
            },
            'connection': {
              'jdbcUrl': 'ZERO_POSTGRESQL_URL',
              'username': 'ZERO_POSTGRES_USER',
              'password': 'ZERO_POSTGRES_PASSWORD',
            },
            'domains': [
              for (final item in dataPlan.bindings)
                {
                  'id': item.dataDomainRef,
                  'namespace': 'postgresql-v1',
                  'collection': item.dataDomainRef,
                  'provider': item.providerId,
                  'module': item.moduleId,
                  if (item.componentRef != null)
                    'componentRef': item.componentRef,
                  'api': 'JsonDocumentApi',
                }
            ],
          }),
          'postgresql-json-data-domain.configuration',
          refs),
      _file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest', refs),
      _file(
          'reports/data-domain-implementation.json',
          _json({
            'profile': genericPostgresqlDataProfileId,
            'modules': snapshot.modules.map((item) => item.id).toList(),
            'api': ['create', 'read', 'update', 'delete'],
            'storage': 'postgresql-bytea-envelope',
            'versioning': 'compare-and-set',
            'idempotency': 'operationId',
            'authentication': 'external-boundary-required',
            'secrets': [
              'ZERO_POSTGRESQL_URL',
              'ZERO_POSTGRES_USER',
              'ZERO_POSTGRES_PASSWORD',
            ],
            'verification':
                'run DataDocumentAcceptance; PostgresqlJsonDocumentExample is a focused smoke',
          }),
          'postgresql-json-data-domain.implementation',
          refs),
      for (final file in snapshot.files)
        _file(file.path, file.contents, file.sourceRef, refs),
    ];
    files.add(dataDomainFileOwnership(
        files, 'postgresql-json-data-domain.file-ownership', refs));
    return GeneratedProject(
      projectId: blueprint.project.id,
      profileId: genericPostgresqlDataProfileId,
      files: List.unmodifiable(files),
    );
  }

  GeneratedProjectFile _file(
      String filePath, String contents, String source, List<String> refs) {
    return GeneratedProjectFile(
      path: filePath,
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
  <groupId>group.zn.zero.prototype</groupId><artifactId>postgresql-json-data-domain</artifactId><version>0.1.0-SNAPSHOT</version>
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
            'new JsonDocumentRepository("postgresql-v1", ${jsonEncode(item.dataDomainRef)}, '
            'new PostgresqlDriverEnvelopeStore("postgresql-v1", ${jsonEncode(item.dataDomainRef)}, '
            'settings.tableName(), pool)));')
        .join('\n');
    return '''package group.zn.zero.prototype;

import com.zaxxer.hikari.HikariDataSource;
import group.zn.zero.data.json.JsonDocumentApi;
import group.zn.zero.data.json.JsonDocumentRepository;
import group.zn.zero.data.postgresql.PostgresqlDriverEnvelopeStore;
import group.zn.zero.data.postgresql.PostgresqlDriverSettings;
import group.zn.zero.data.postgresql.PostgresqlPool;
import java.time.Duration;
import java.util.HashMap;
import java.util.Map;

/** Generated PostgreSQL JSON CRUD boundary; authentication belongs to the selected edge service. */
public final class PostgresqlJsonDocumentService implements AutoCloseable {
    private final HikariDataSource pool;
    private final JsonDocumentApi api;

    public PostgresqlJsonDocumentService() {
        var settings = PostgresqlDriverSettings.fromSystemProperties();
        pool = PostgresqlPool.createBounded(settings, 8, Duration.ofSeconds(3));
        try {
            var repositories = new HashMap<String, JsonDocumentRepository>();
$registrations
            api = new JsonDocumentApi(repositories);
        } catch (RuntimeException | Error failure) {
            try { pool.close(); } catch (RuntimeException cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    public String execute(final String request) { return api.execute(request); }

    @Override
    public void close() { pool.close(); }
}
''';
  }

  String _exampleSource(DataDomainGenerationPlan plan) {
    final domain = plan.bindings.first.dataDomainRef
        .replaceAll('\\', '\\\\')
        .replaceAll('"', '\\"');
    return '''package group.zn.zero.prototype;

/** PostgreSQL CRUD and restart-persistence smoke; connection values come from environment variables. */
public final class PostgresqlJsonDocumentExample {
    public static void main(final String[] args) {
        if (args.length != 0 && (args.length != 2 || !"verify".equals(args[0])
                || !args[1].matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}"))) {
            throw new IllegalArgumentException("no arguments or verify document-id");
        }
        try (var service = new PostgresqlJsonDocumentService()) {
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

    private static void run(final PostgresqlJsonDocumentService service, final String request) {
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
      '# PostgreSQL JSON data-domain example\n\n'
      'Generated domains: ${plan.bindings.map((item) => item.dataDomainRef).join(', ')}.\n\n'
      'The provider stores strict JSON CRUD envelopes in PostgreSQL bytea columns. '
      'Set ZERO_POSTGRESQL_URL, ZERO_POSTGRES_USER and ZERO_POSTGRES_PASSWORD before running the example.\n\n'
      'Java 21 / Maven. 在本工程目录执行：\n'
      '```powershell\n'
      'mvn -B -ntp verify dependency:copy-dependencies "-DincludeScope=runtime"\n'
      'java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.PostgresqlJsonDocumentExample\n'
      '```\n'
      '其他系统将classpath分隔符 ; 改为 :。此工程无quality profile，构建不能替代真实数据库CRUD验收。'
      '凭据只放运行环境，不写入参数/工程。样本完成自动关闭provider并退出；用户在新文件通过PostgresqlJsonDocumentService调用API，'
      '由入口负责关闭service，不编辑vendor。HTTP选择另见下文。\n';

  String _json(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);
}
