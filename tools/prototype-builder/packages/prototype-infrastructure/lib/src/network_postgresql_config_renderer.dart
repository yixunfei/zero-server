import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generated_project_quality.dart';
import 'network_handler_files.dart';
import 'network_postgresql_data_renderer.dart'
    show networkPostgresqlDataFiles, postgresqlLoggingDependencies;
import 'network_postgresql_config_java.dart';
import 'network_postgresql_config_test_java.dart';
import 'foundation_files.dart';
import 'network_project_pom.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';
import 'snapshot_validation.dart';

/// 只装配明确所选的业务传输和PostgreSQL文档；不引入诊断/KCP或其他运行能力。
class NetworkPostgresqlConfigProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const NetworkPostgresqlConfigProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final resolved = NetworkPostgresqlConfigPlan.resolve(blueprint);
    if (resolved.blockers.isNotEmpty) {
      throw ProjectGenerationException(resolved.blockers.first);
    }
    final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
    GeneratedProjectFile file(String path, String contents,
            [String source = networkPostgresqlConfigProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: source,
            requirementRefs: refs);
    final dataFiles = networkPostgresqlDataFiles(file);
    final files = [
      file(
          'pom.xml',
          withGeneratedQualityProfile(networkProjectPom(snapshot,
                  hasHandler: true,
                  artifactId: 'network-handler-postgresql-config')
              .replaceFirst('</dependencies>',
                  '$postgresqlLoggingDependencies</dependencies>'))),
      dataFiles.first,
      file('README.md', '$networkPostgresqlConfigReadme\n$runtimeDesignReadme'),
      ...networkHandlerFiles(resolved.transports, (p, c) => file(p, c),
          diagnosticSelfTest: false),
      ...dataFiles.skip(1),
      file(
          'src/main/java/group/zn/zero/prototype/NetworkPostgresqlConfigMain.java',
          networkPostgresqlConfigMainJava),
      file(
          'src/test/java/group/zn/zero/prototype/NetworkPostgresqlConfigContractTest.java',
          networkPostgresqlConfigTestJava(resolved.config!)),
      ...configCapabilityFiles(resolved.config!, file,
          startupProcessTest: false),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/network-postgresql-config-implementation.json',
          const JsonEncoder.withIndent('  ').convert({
            'profile': networkPostgresqlConfigProfileId,
            'transports': resolved.transports,
            'contract': networkPostgresqlConfigContract,
            'configSchema': jsonDecode(resolved.config!.toText()),
            'modules': snapshot.modules.map((m) => m.id).toList(),
            'quality': generatedQualityManifest,
            'runtimeDependencies': [
              {
                'groupId': 'org.slf4j',
                'artifactId': 'slf4j-api',
                'version': '2.0.17'
              },
              {
                'groupId': 'org.slf4j',
                'artifactId': 'slf4j-simple',
                'version': '2.0.17',
                'scope': 'runtime'
              },
            ],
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
        profileId: networkPostgresqlConfigProfileId,
        files: List.unmodifiable(files));
  }
}

const networkPostgresqlConfigReadme = r'''# 持久文档业务与CSV启动配置

Java21/Maven独立工程，精确network.handler-postgresql-config-v1。先提供运行环境：
ZERO_POSTGRESQL_URL（jdbc:postgresql://127.0.0.1:5432/example）、ZERO_POSTGRES_USER、ZERO_POSTGRES_PASSWORD，
可选ZERO_POSTGRESQL_TABLE（SQL标识符，默认zero_data_object）。数据库须已存在，专用账户有建表/CRUD权限；秘密勿写到URL、命令或工程。
执行 `mvn -B -ntp -Pquality clean verify dependency:copy-dependencies`，数据库测试用随机表且只清理自己的表；未配置PG会明确跳过，完整验收需真实PG且检查无跳过。
运行 `java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkPostgresqlConfigMain config`；POSIX classpath用冒号。
唯一参数为启动CSV目录。CONFIG_OK给出schema摘要与实际总行数，BUSINESS_READY给出回环业务实际端口，未选为-1；回车/EOF或Ctrl+C关闭。

所有表、类型、主键与跨表引用完整校验后，才创建PG池/初始化表/探测信封列，再调用工厂并开放业务监听。
GameConfig为进程内同一不可变强类型快照，运行时改CSV不会改变该实例；重启重载新配置，数据库/墓碑仍保留。
加载期间配置目录须保持静止，有逐文件预算，无整个启动IO硬期限；配置加载执行域在返回或失败前关闭。
配置不是数据库连接配置或数据迁移，不把CSV元数据用作任意SQL/凭据。配置完整校验失败不创建数据表、不调用用户工厂、不监听。
生成CSV样例属于受管文件；实际业务配置可复制到外部目录后通过入口参数加载，避免再生成时与人工修改冲突。

默认业务保持JSON文档API：910001/version1/flags0/无扩展，载荷为大端int64关联号加严格UTF8。
TCP四字节长度前缀，WS binary路径/business；协议文本4096/帧8192字节，默认请求额外限制2048 UTF8字节。
`{"operation":"create","domain":"documents","id":"one","expectedVersion":"0","operationId":"create-one","document":{"message":"你好"}}`
查询 `{"operation":"read","domain":"documents","id":"one"}`；update/delete需当前expectedVersion及新operationId，delete无document。
version为十进制字符串；单域documents/namespace postgresql-v1持久bytea信封，单文档CAS、最后一次相同操作回放、删除墓碑且id不复用，无历史收据或跨文档事务。
超时/中断/WRITE_UNKNOWN可能已提交，先查询原键，不自动重发写或回退内存；默认超大返回同样保守WRITE_UNKNOWN，输入超预算则INVALID_REQUEST且不执行。

用户新文件通过
`new NetworkPostgresqlConfigMain(Path.of("config"), HandlerServer.SELECTED, PostgresqlDriverSettings.fromSystemProperties(), (config, api) -> new MyGreetingService(config, api))`
接入强类型配置与同一JsonDocumentApi。工厂在启动线程仅调用一次，先于业务监听；返回线程安全GreetingService，业务在受管IO域并发执行。
默认业务只执行文档操作，CONFIG_OK展示配置摘要；用户可从生成的GameConfig表访问器读取类型字段决定业务行为，无需重复加载配置或创建池/线程池。
用户自有业务资源由用户关闭；组合关闭后配置仍可读，但不得继续使用借用API。新增用户文件再生成保留，受管文件修改拒绝，显式切换按ownership移除旧能力文件。

底层NetworkPostgresqlDataMain拥有唯一8连接池、1接入/2网络IO线程和64受管业务在途；连接等待3秒、驱动建连/读socket2秒、statement/lock_timeout2秒。
TCP顺序队列16帧/8192字节，超载关闭连接；无全局连接配额或空闲期限。关闭先停止准入并最多排空3秒，再关网络/执行域/池，失败聚合且保留中断，各资源另有期限。
PG/工厂/绑定失败反向清理，不撤销已提交数据；启动失败或关闭超时可能已有提交，不能当作未执行。
底层PG组件及原契约测试一起交付；单独运行该组件入口不加载CSV，组合运行使用上方ConfigMain。

SLF4J API/simple2.0.17单binding匹配Hikari7.1，默认WARN/stderr且关闭Hikari内部配置日志。入口/API返回稳定错误码，不输出原始配置或连接异常，自行开启调试日志须核对秘密。
zero-log/zero-monitor为CSV真实传递源码，不创建监控采样器/HTTP监听，不索取监控token；无监控资产、GM、RPC、其他provider或在线重载。
quality保持Checkstyle/PMD/SpotBugs和胶合LINE≥60%、BRANCH≥50%。仅可信本机示例，无业务认证/TLS，productionReady=false，无容量/长稳/生产SLO承诺。
''';
