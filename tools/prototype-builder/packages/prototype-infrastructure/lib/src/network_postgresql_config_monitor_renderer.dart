import 'network_postgresql_monitor_java.dart';
import 'network_postgresql_monitor_test_java.dart';
import 'monitor_java.dart';
import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generated_project_quality.dart';
import 'network_handler_files.dart';
import 'network_postgresql_data_renderer.dart'
    show networkPostgresqlDataFiles, postgresqlLoggingDependencies;
import 'network_postgresql_config_monitor_java.dart';
import 'network_postgresql_config_monitor_test_java.dart';
import 'foundation_files.dart';
import 'network_project_pom.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';
import 'snapshot_validation.dart';

/// 只装配明确所选的业务传输和PostgreSQL文档；不引入诊断/KCP或其他运行能力。
class NetworkPostgresqlConfigMonitorProjectRenderer
    implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const NetworkPostgresqlConfigMonitorProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final resolved = NetworkPostgresqlConfigMonitorPlan.resolve(blueprint);
    if (resolved.blockers.isNotEmpty) {
      throw ProjectGenerationException(resolved.blockers.first);
    }
    final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
    GeneratedProjectFile file(String path, String contents,
            [String source = networkPostgresqlConfigMonitorProfileId]) =>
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
                  artifactId: 'network-handler-postgresql-config-monitor')
              .replaceFirst('</dependencies>',
                  '$postgresqlLoggingDependencies</dependencies>'))),
      dataFiles.first,
      file('README.md',
          '$networkPostgresqlConfigMonitorReadme\n$runtimeDesignReadme'),
      ...networkHandlerFiles(resolved.transports, (p, c) => file(p, c),
          diagnosticSelfTest: false),
      ...dataFiles.skip(1),
      file(
          'src/main/java/group/zn/zero/prototype/NetworkPostgresqlConfigMonitorMain.java',
          networkPostgresqlConfigMonitorMainJava),
      file(
          'src/test/java/group/zn/zero/prototype/NetworkPostgresqlConfigMonitorContractTest.java',
          networkPostgresqlConfigMonitorTestJava(resolved.config!)),
      file(
          'src/main/java/group/zn/zero/prototype/NetworkPostgresqlMonitorMain.java',
          networkPostgresqlMonitorJava(resolved.monitor!)),
      file(
          'src/test/java/group/zn/zero/prototype/NetworkPostgresqlMonitorContractTest.java',
          networkPostgresqlMonitorTestJava),
      file(
          'src/test/java/group/zn/zero/prototype/monitor/MonitorContractTest.java',
          monitorContractTest),
      file('monitor-schema.json', resolved.monitor!.toText()),
      ...monitorCapabilityFiles(resolved.monitor!, file),
      ...configCapabilityFiles(resolved.config!, file,
          startupProcessTest: false),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/network-postgresql-config-monitor-implementation.json',
          const JsonEncoder.withIndent('  ').convert({
            'profile': networkPostgresqlConfigMonitorProfileId,
            'transports': resolved.transports,
            'contract': networkPostgresqlConfigMonitorContract,
            'configSchema': jsonDecode(resolved.config!.toText()),
            'monitorSchema': resolved.monitor!.toJson(),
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
        profileId: networkPostgresqlConfigMonitorProfileId,
        files: List.unmodifiable(files));
  }
}

const networkPostgresqlConfigMonitorReadme = r'''# CSV配置、持久文档业务与认证JVM监控

Java21/Maven精确组合 network.handler-postgresql-config-monitor-v1。环境提供 ZERO_POSTGRESQL_URL、ZERO_POSTGRES_USER、ZERO_POSTGRES_PASSWORD、可选 ZERO_POSTGRESQL_TABLE；秘密不写入URL、工程或命令。监控另需 ZERO_MONITOR_BEARER_TOKEN（32–128位URL-safe ASCII）。数据库须已存在且专用账户有建表/CRUD权限。
执行 `mvn -B -ntp -Pquality clean verify dependency:copy-dependencies`。数据库测试使用随机表且只删除自己的表；缺PG环境明确跳过，完整验收须真实PG且无跳过。
运行 `java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkPostgresqlConfigMonitorMain config 0`；POSIX classpath用冒号。两个参数为CSV目录、监控端口（0自动分配）；CONFIG_OK/MONITOR_LISTEN/BUSINESS_READY显示摘要与实际回环端口，未选传输为-1。回车/EOF或Ctrl+C关闭。

全部参数和CSV类型/主键/跨表引用完整校验后，才启动监控、取得唯一PG池、初始化表/探测信封列、调用一次业务工厂并监听。加载一次GameConfig；运行时改CSV不改变不可变快照，重启才重载，持久数据/墓碑保持。加载期间目录须静止，逐文件有预算，无总IO硬期限。无效配置不调用工厂、不建表、不取得监听。配置不是数据库连接配置或数据迁移。
/metrics、/health、/ready均需Authorization: Bearer。ready仅表示JVM样本新鲜；数据库故障时可能仍200，不能代表业务或PG健康。无混合ready/自动重试/内存回退。observability仅交付外部Prometheus/Grafana资产，不自动部署；自行提供实际token/端口。

业务保持910001/version1/flags0/无扩展，payload大端int64关联号加严格UTF8；TCP四字节长度前缀，WS binary路径/business。默认JSON文档操作：
`{"operation":"create","domain":"documents","id":"one","expectedVersion":"0","operationId":"create-one","document":{"message":"你好"}}`
read只需operation/domain/id；update/delete需当前expectedVersion和新operationId，delete无document。version为十进制字符串；单域documents、namespace postgresql-v1，持久bytea信封。单文档CAS、仅最后相同操作回放、墓碑/id不复用，无历史收据/跨文档事务。WRITE_UNKNOWN/超时/中断可能已提交，先查询原键，不自动重发写。文本4096/帧8192字节，默认请求额外限制2048 UTF8字节；超大输入INVALID_REQUEST不执行，超大返回保守WRITE_UNKNOWN。

继续开发：新增用户文件，通过
`new NetworkPostgresqlConfigMonitorMain(Path.of("config"), HandlerServer.SELECTED, PostgresqlDriverSettings.fromSystemProperties(), (config, api) -> new MyGreetingService(config, api), 0, token)`
借用同一GameConfig/JsonDocumentApi；强类型表访问器参与业务，无需加载CSV/创建池/线程池。工厂启动线程调用一次，返回线程安全GreetingService，业务在受管IO域并发执行。用户自有业务资源由用户关闭；组合关闭后配置可读，借用API不可再使用。生成CSV属受管文件，业务实际配置可复制外部目录。新增用户文件再生成保留，修改受管文件拒绝，显式切换按ownership清理旧文件。

外层根先加载配置再委托NetworkPostgresqlMonitorMain，它复用NetworkPostgresqlDataMain；唯一8连接池、1接入/2网络IO线程、64异步在途。池等待3秒、驱动建连/socket2秒、statement/lock_timeout2秒；TCP队列16帧/8192字节，超载关闭，无全局连接配额/空闲期限。监控独有采样器及2HTTP线程/16队列。失败反向回滚，不撤销已提交数据；关闭先停业务准入并最多排空3秒、关网络/执行域/池，再关监控及其执行器，聚合失败且保留中断，各资源另有期限。
底层PG/监控组件入口及测试同时交付；独立运行这些入口不会加载CSV，请使用上方组合入口。SLF4J API/simple2.0.17单binding，默认WARN/stderr，关闭Hikari配置日志；入口稳定错误码不输出原始配置。自行启用第三方调试日志须核对秘密。
quality保留Checkstyle/PMD/SpotBugs及胶合LINE≥60%、BRANCH≥50%。可信本机示例，无业务认证/TLS、GM/RPC/其他provider/在线重载；productionReady=false，不承诺容量/长稳/生产SLO。
''';
