import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'generated_diagnostic_logging.dart';
import 'repository_pom.dart';
import 'repository_source_snapshot.dart';
import 'json_document_acceptance_java.dart';
import 'data_domain_design_files.dart';
import 'redis_data_domain_verification.dart';

/// 按已审查的 Redis 数据域生成 JSON CRUD 工程，驱动日志由应用提供绑定。
class RedisDataDomainProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;

  const RedisDataDomainProjectRenderer(this.snapshot);

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    final dataPlan = const DataDomainGenerationResolver().resolve(blueprint);
    if (!dataPlan.supportsRedisJsonCrud || dataPlan.blockers.isNotEmpty) {
      throw const ProjectGenerationException('当前蓝图不是已注册的 Redis JSON CRUD 数据域。');
    }
    final refs = dataPlan.bindings.map((item) => item.dataDomainRef).toList();
    final files = <GeneratedProjectFile>[
      _file('pom.xml', _pom(snapshot), 'redis-json-data-domain.build', refs),
      _file('src/main/resources/simplelogger.properties',
          diagnosticLoggingProperties, 'redis-json-data-domain.logging', refs),
      _file(
          'README.md',
          '${_readme(dataPlan)}\n${persistentDataAcceptanceReadme('RedisJsonDocumentService')}\n$dataDomainDesignReadme',
          'redis-json-data-domain.readme',
          refs),
      ...dataDomainDesignFiles(blueprint, plan, catalog),
      _file(
          'src/main/java/group/zn/zero/prototype/RedisJsonDocumentService.java',
          _serviceSource(dataPlan),
          'redis-json-data-domain.service',
          refs),
      _file(
          'src/main/java/group/zn/zero/prototype/RedisJsonDocumentExample.java',
          redisVerificationSource(dataPlan.bindings.first.dataDomainRef),
          'redis-json-data-domain.example',
          refs),
      _file(
          'src/main/java/group/zn/zero/prototype/DataDocumentAcceptance.java',
          persistentJsonDocumentAcceptanceJava(
              refs, 'RedisJsonDocumentService'),
          'redis-json-data-domain.acceptance',
          refs),
      _file('configuration/data-domains.json', _configuration(dataPlan),
          'redis-json-data-domain.configuration', refs),
      _file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest', refs),
      _file(
          'reports/data-domain-implementation.json',
          _json({
            'profile': genericRedisDataProfileId,
            'modules': snapshot.modules.map((item) => item.id).toList(),
            'api': ['create', 'read', 'update', 'delete'],
            'storage': 'redis-envelope',
            'runtimeDependencies': diagnosticLoggingDependencies,
            'diagnosticLogging': diagnosticLoggingManifest,
            'versioning': 'compare-and-set',
            'idempotency': 'operationId-last-write-replay',
            'tombstones': 'persistent-no-ttl',
            'authentication': 'external-boundary-required',
            'secrets': ['ZERO_REDIS_URI'],
            'verification':
                'run DataDocumentAcceptance; RedisJsonDocumentExample also verifies Redis TTL',
          }),
          'redis-json-data-domain.implementation',
          refs),
      for (final file in snapshot.files)
        _file(file.path, file.contents, file.sourceRef, refs),
    ];
    files.add(dataDomainFileOwnership(
        files, 'redis-json-data-domain.file-ownership', refs));
    return GeneratedProject(
      projectId: blueprint.project.id,
      profileId: genericRedisDataProfileId,
      files: List.unmodifiable(files),
    );
  }

  /// 输出非敏感连接来源和数据域布局，不含运行时凭据。
  String _configuration(DataDomainGenerationPlan dataPlan) => _json({
        'profile': genericRedisDataProfileId,
        'provider': 'zero-data-redis',
        'connection': {'uri': 'ZERO_REDIS_URI'},
        'persistence': {
          'ttl': 'disabled',
          'restartRecovery': 'redis-server-persistence',
          'tombstones': 'persistent',
        },
        'domains': [
          for (final item in dataPlan.bindings)
            {
              'id': item.dataDomainRef,
              'namespace': 'redis-v1',
              'collection': item.dataDomainRef,
              'provider': item.providerId,
              'module': item.moduleId,
              if (item.componentRef != null) 'componentRef': item.componentRef,
              'api': 'JsonDocumentApi',
            }
        ],
      });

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
    final pom = '''<project xmlns="http://maven.apache.org/POM/4.0.0">
  <modelVersion>4.0.0</modelVersion>
  <groupId>group.zn.zero.prototype</groupId><artifactId>redis-json-data-domain</artifactId><version>0.1.0-SNAPSHOT</version>
  <properties><maven.compiler.release>21</maven.compiler.release><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties>
  <dependencies></dependencies>
  <build><plugins><plugin><groupId>org.codehaus.mojo</groupId><artifactId>build-helper-maven-plugin</artifactId><version>3.6.1</version>
    <executions><execution><id>repository-sources</id><phase>generate-sources</phase><goals><goal>add-source</goal></goals><configuration><sources>$roots</sources></configuration></execution></executions>
  </plugin><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-compiler-plugin</artifactId><version>3.14.0</version></plugin></plugins></build>
</project>''';
    return withDiagnosticLogging(withRepositoryDependencies(pom, source));
  }

  String _serviceSource(DataDomainGenerationPlan plan) {
    final registrations = plan.bindings
        .map((item) =>
            '        repositories.put(${jsonEncode(item.dataDomainRef)}, '
            'new JsonDocumentRepository("redis-v1", ${jsonEncode(item.dataDomainRef)}, '
            'new RedisDriverEnvelopeStore("redis-v1", ${jsonEncode(item.dataDomainRef)}, '
            'client, new DefaultRedisDataKeyStrategy(), null)));')
        .join('\n');
    return '''package group.zn.zero.prototype;

import group.zn.zero.data.json.JsonDocumentApi;
import group.zn.zero.data.json.JsonDocumentRepository;
import group.zn.zero.data.redis.DefaultRedisDataKeyStrategy;
import group.zn.zero.data.redis.RedisDriverClientFactory;
import group.zn.zero.data.redis.RedisDriverEnvelopeStore;
import group.zn.zero.data.redis.RedisDriverSettings;
import java.time.Duration;
import java.util.HashMap;
import redis.clients.jedis.RedisClient;

/** Redis 文档读写入口。进程内调用方负责校验身份，选用 HTTP 时由接入层完成认证。 */
public final class RedisJsonDocumentService implements AutoCloseable {
    /** 由本服务拥有并在 close 时释放的 Redis client。 */
    private final RedisClient client;
    /** 固定数据域注册表对应的 JSON CRUD API。 */
    private final JsonDocumentApi api;

    /** 从 ZERO_REDIS_URI 创建 client 并注册各个数据域；同步构造可能访问 Redis 服务。 */
    public RedisJsonDocumentService() {
        String uri = System.getenv("ZERO_REDIS_URI");
        if (uri == null || uri.isBlank()) throw new IllegalArgumentException("ZERO_REDIS_URI is required");
        var settings = new RedisDriverSettings(uri);
        client = RedisDriverClientFactory.createBounded(settings, Duration.ofSeconds(3), 8);
        try {
            var repositories = new HashMap<String, JsonDocumentRepository>();
$registrations
            api = new JsonDocumentApi(repositories);
        } catch (RuntimeException | Error failure) {
            try { client.close(); } catch (RuntimeException cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    /** 执行严格 JSON CRUD 请求；调用方负责在网络边界完成认证和授权。 */
    public String execute(final String request) { return api.execute(request); }

    /** 关闭 Redis client；重复关闭由 Jedis 处理。 */
    @Override
    public void close() { client.close(); }
}
''';
  }

  String _readme(DataDomainGenerationPlan plan) =>
      '# Redis JSON data-domain example\n\n'
      'Generated domains: ${plan.bindings.map((item) => item.dataDomainRef).join(', ')}.\n\n'
      'The provider stores strict JSON CRUD envelopes in Redis with CAS, last-write operationId replay and persistent tombstones. '
      'Set ZERO_REDIS_URI before running the example. Missing configuration fails startup; no local default is used. '
      'The URI is read at runtime and is never written to generated configuration.\n\n'
      'Jedis diagnostics use SLF4J Simple $diagnosticLoggingVersion on stderr. '
      'Adjust src/main/resources/simplelogger.properties to change the log level.\n\n'
      'Use Java 21. Build: `mvn -B -ntp verify`. Resolve the runtime classpath with '
      '`mvn -B -ntp dependency:build-classpath "-Dmdep.outputFile=target/classpath.txt"`.\n'
      'PowerShell: `& "\$env:JAVA_HOME/bin/java.exe" -cp "target/classes;\$(Get-Content -Raw target/classpath.txt)" '
      'group.zn.zero.prototype.RedisJsonDocumentExample` (set ZERO_REDIS_URI in that terminal first).\n'
      'Pass `verify <suffix>` from the printed RESTART_SUFFIX in a new JVM and again after a Redis restart.\n\n'
      'Use standalone Redis 7 or newer with AOF/RDB persistence and noeviction. '
      'Grant the application access to its data, bucket index, collection directory and journal keys, '
      'including the zero:indexes namespace. '
      'The application does not configure durability. No TTL or physical tombstone cleanup is performed. '
      'Last-operation replay only: later writes replace the operationId receipt. '
      'The bounded Redis journal is not a complete recovery log. '
      '${plan.httpEnabled ? 'The selected service identity HTTP boundary is documented below. ' : 'The in-process profile supplies no HTTP/authentication boundary. '}'
      'No Cluster/Sentinel, multi-document transactions, HA, RPO/RTO or capacity guarantee is provided.\n';

  String _json(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);
}
