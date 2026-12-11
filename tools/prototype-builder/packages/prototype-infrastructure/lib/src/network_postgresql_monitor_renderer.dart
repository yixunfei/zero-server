import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generated_project_quality.dart';
import 'network_handler_files.dart';
import 'network_postgresql_data_renderer.dart'
    show networkPostgresqlDataFiles, postgresqlLoggingDependencies;
import 'network_postgresql_monitor_java.dart';
import 'network_postgresql_monitor_test_java.dart';
import 'foundation_files.dart';
import 'monitor_java.dart';
import 'network_project_pom.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';
import 'snapshot_validation.dart';

/// 复用PG业务组件与监控文件贡献，仅装配显式选择的组合。
class NetworkPostgresqlMonitorProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const NetworkPostgresqlMonitorProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final resolved = NetworkPostgresqlMonitorPlan.resolve(blueprint);
    if (resolved.blockers.isNotEmpty) {
      throw ProjectGenerationException(resolved.blockers.first);
    }
    final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
    GeneratedProjectFile file(String path, String contents,
            [String source = networkPostgresqlMonitorProfileId]) =>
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
                  artifactId: 'network-handler-postgresql-monitor')
              .replaceFirst('</dependencies>',
                  '$postgresqlLoggingDependencies</dependencies>'))),
      dataFiles.first,
      file(
          'README.md', '$networkPostgresqlMonitorReadme\n$runtimeDesignReadme'),
      ...networkHandlerFiles(resolved.transports, (p, c) => file(p, c),
          diagnosticSelfTest: false),
      ...dataFiles.skip(1),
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
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/network-postgresql-monitor-implementation.json',
          const JsonEncoder.withIndent('  ').convert({
            'profile': networkPostgresqlMonitorProfileId,
            'transports': resolved.transports,
            'contract': networkPostgresqlMonitorContract,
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
        profileId: networkPostgresqlMonitorProfileId,
        files: List.unmodifiable(files));
  }
}

const networkPostgresqlMonitorReadme = r'''# 持久文档业务与认证JVM监控

Java21/Maven独立工程，精确network.handler-postgresql-monitor-v1。运行前通过环境提供
ZERO_POSTGRESQL_URL、ZERO_POSTGRES_USER、ZERO_POSTGRES_PASSWORD及可选ZERO_POSTGRESQL_TABLE（默认zero_data_object）。
需要已存在数据库及建表/CRUD权限。监控另需ZERO_MONITOR_BEARER_TOKEN（32–128位URL-safe ASCII）；秘密不写入工程、URL或命令。
在输出目录执行 `mvn -B -ntp -Pquality clean verify dependency:copy-dependencies`；真实数据库测试用随机表并只删除自己的表。
缺PG环境时外部测试明确跳过，完整验收必须检查无跳过，不以跳过或打包代替外部验证。
运行 `java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkPostgresqlMonitorMain 0`；POSIX用冒号分隔classpath。
唯一参数为监控端口，0自动分配；MONITOR_LISTEN/BUSINESS_READY给出实际回环端口，未选业务传输为-1。回车/EOF或Ctrl+C关闭。

/metrics、/health、/ready均强制Authorization: Bearer凭据。ready只表示JVM样本新鲜，数据库故障时可能仍为200；
业务READ_FAILED/WRITE_UNKNOWN与数据库恢复应通过真实业务请求确认。没有数据库探针、自动重试、内存回退或混合ready。
监控资产位于observability，不自动部署；用户覆盖prometheus示例中的token和实际端口。monitor-schema.json仅含非秘密采样/告警配置。

业务沿用910001/version1/flags0/无扩展，payload为大端int64关联号加严格UTF8；TCP四字节长度前缀，WS binary路径/business。
默认请求文本为JSON文档操作，例如：
`{"operation":"create","domain":"documents","id":"one","expectedVersion":"0","operationId":"create-one","document":{"message":"你好"}}`
查询 `{"operation":"read","domain":"documents","id":"one"}`；update/delete需当前expectedVersion及新operationId，delete无document。
响应ok/result或ok/errorCode；version为十进制字符串。单域documents/namespace postgresql-v1，共享持久bytea信封，重启保留数据/墓碑。
只保证单文档CAS，删除不复用id，只回放最后一次同operationId同意图；不同意图冲突，无历史收据或跨文档事务。
连接中断、超时或WRITE_UNKNOWN可能已提交，先查询原键，不自动重试写。协议文本4096/帧8192字节；默认请求额外限制2048 UTF8字节，超出返回INVALID_REQUEST且不执行。
默认业务对超4096字节响应保守返回WRITE_UNKNOWN；外部写入超大文档时不等于未提交，不能盲重试。

继续开发：新用户包通过
`new NetworkPostgresqlMonitorMain(HandlerServer.SELECTED, PostgresqlDriverSettings.fromSystemProperties(), api -> request -> NetworkPostgresqlDataMain.executeDocument(api, request), 0, token)`
注入线程安全GreetingService；工厂在启动线程一次调用，先于业务监听，借用同一JsonDocumentApi。自定义输出仍须遵守4096字节，业务自有资源由用户关闭，关闭后不得使用借用API。
不要创建重复池/线程池。外层根复用NetworkPostgresqlDataMain与MonitorService；仅一个8连接PG池、1接入/2网络IO线程、64受管业务在途。
等待连接3秒、驱动建连/读socket2秒、statement/lock_timeout2秒；TCP队列16帧/8192字节，超载关闭连接。无全局连接配额或空闲期限。
监控独有受管采样器及2HTTP线程/16队列，不复用业务执行域执行阻塞JDBC。
先校验全部参数，再启监控，继而实际连库/初始化表/探测信封列、创建业务并监听。失败反向清理，不撤销已提交数据。
关闭先停止业务准入并最多排空3秒，关网络/执行域/池，再关监控和监控执行器；聚合失败并保留中断。各资源另有期限，3秒不是进程硬退出期限。

PG组件与其原契约测试一起交付，NetworkPostgresqlDataMain是底层组件入口（独立运行不带监控），组合运行请使用上方MonitorMain。
SLF4J API/simple2.0.17单binding匹配Hikari7.1，默认WARN/stderr且关闭Hikari内部配置日志；入口/API只输出稳定错误码。自行开启第三方调试日志须核对秘密泄露。
quality保留Checkstyle/PMD/SpotBugs及胶合LINE≥60%、BRANCH≥50%。仅可信本机示例，无业务认证/TLS、GM/CSV/RPC或其他provider。
productionReady=false，无容量/长稳/生产SLO承诺。用户新增文件再生成保留，受管文件修改拒绝；显式切换按ownership移除旧文件。
''';
