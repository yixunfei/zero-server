import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'network_document_project.dart';
import 'network_postgresql_data_java.dart';
import 'network_postgresql_data_test_java.dart';
import 'repository_source_snapshot.dart';
import 'snapshot_validation.dart';

/// 只装配明确所选的业务传输和PostgreSQL文档；不引入诊断/KCP或其他运行能力。
class NetworkPostgresqlDataProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const NetworkPostgresqlDataProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final resolved = NetworkPostgresqlDataPlan.resolve(blueprint);
    if (resolved.blockers.isNotEmpty) {
      throw ProjectGenerationException(resolved.blockers.first);
    }
    return renderNetworkDocumentProject(
      snapshot: snapshot,
      blueprint: blueprint,
      plan: plan,
      catalog: catalog,
      profileId: networkPostgresqlDataProfileId,
      transports: resolved.transports,
      contract: networkPostgresqlDataContract,
      artifactId: 'network-handler-postgresql-data',
      readme: networkPostgresqlDataReadme,
      implementationPath: 'reports/network-postgresql-data-implementation.json',
      loggingDependencies: postgresqlLoggingDependencies,
      runtimeDependencies: const [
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
      providerFiles: networkPostgresqlDataFiles,
    );
  }
}

const networkPostgresqlDataReadme = r'''# TCP/WebSocket业务与PostgreSQL JSON文档

Java21/Maven独立工程。先提供外部配置再构建/测试：
- ZERO_POSTGRESQL_URL=jdbc:postgresql://127.0.0.1:5432/your_database
- ZERO_POSTGRES_USER / ZERO_POSTGRES_PASSWORD：测试专用账户及强密码，仅放进程环境。
- ZERO_POSTGRESQL_TABLE：SQL标识符，建议专用新表；默认zero_data_object。namespace固定postgresql-v1，collection固定documents。
不要在URL嵌入凭据或写入命令/工程。需要已有数据库与建表/CRUD权限；组合根不会创建数据库/用户。
`mvn -B -ntp -Pquality clean verify dependency:copy-dependencies`；测试使用唯一随机表名，测试结束删自己的表。
未配置PG时数据库契约测试跳过，覆盖率仍受原门槛约束；完整验收必须提供真实PG并检查无跳过。
运行 `java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkPostgresqlDataMain`。
POSIX classpath用冒号。BUSINESS_READY输出实际端口，未选为-1；回车/EOF或Ctrl+C关闭。

默认业务在既有910001/version1/flags0/无扩展帧的文本字段执行JsonDocumentApi请求：
`{"operation":"create","domain":"documents","id":"one","expectedVersion":"0","operationId":"create-one","document":{"message":"你好"}}`
查询 `{"operation":"read","domain":"documents","id":"one"}`。update/delete需expectedVersion与新operationId；delete无document。
返回ok/result或ok/errorCode；version为十进制字符串。TCP四字节长度，WS binary路径/business；载荷为大端8字节关联号+严格UTF8。
完整帧8192、文本输入输出各4096字节；默认文档业务额外限制请求2048 UTF8字节，超出返回INVALID_REQUEST且不执行。
成功响应通常小于4096；外部写入或用户扩展产生超大结果时默认返回WRITE_UNKNOWN，不把结果未知当成未写入。

单域documents跨连接/TCP/WS共享同一API和池；相同数据库/表/namespace的多个进程共享持久状态。
重启保留数据/墓碑，单文档CAS，不保证跨文档事务；删除不复用id，仅回放最后一次相同operationId与相同意图。
同ID不同意图冲突。连接中断/超时/WRITE_UNKNOWN可能已经提交，先查询原键，不自动重试或回退内存。
存储使用原PostgresqlDriverEnvelopeStore bytea信封格式，无数据库格式迁移。

继续开发：在自己的包和入口使用
`new NetworkPostgresqlDataMain(HandlerServer.SELECTED, PostgresqlDriverSettings.fromSystemProperties(), api -> request -> NetworkPostgresqlDataMain.executeDocument(api, request))`，
可把工厂替换为自己的GreetingService实现。工厂先于监听调用一次，借用线程安全JsonDocumentApi；不要在工厂中创建重复连接池或线程池。
自定义业务须遵守4096字节响应及资源预算；借用API不得在关闭后使用。用户业务自有资源由用户关闭。
生成器提供唯一池owner，最多8连接、等待连接3秒、建连/读socket2秒、statement/lock_timeout2秒；不自动重发SQL。
业务JDBC运行在既有受管虚拟线程域，整个应用64在途，共享1接入/2网络IO线程；TCP队列16帧/8192字节，过载关闭连接。
先实际连库、初始化表并验证信封列可读，再创建业务和监听。配置/连接/工厂/绑定失败反向释放资源；已提交业务数据不因启动失败回滚。
关闭先封准入并最多排空3秒，再关监听/网络IO/执行域，最后关闭池；汇总错误并保留中断。
关闭超时可能取消尚未完成JDBC，提交结果未知；资源各有独立期限，3秒不是进程硬退出期限。

SLF4J API/simple 2.0.17与Hikari7.1匹配且仅一个binding；默认WARN/stderr，Hikari内部日志关闭，稳定失败码由入口/API返回。
不输出配置或原始连接异常；如自行开启第三方调试日志，须自行控制秘密暴露。
未选择监控/GM/CSV/RPC/其他provider，不取得相关资源。仅可信本机示例，无业务认证/TLS/全局连接配额/空闲期限。
productionReady=false，不承诺容量或生产SLO。
新增用户文件再生成保留；受管文件被修改时拒绝。显式切换profile会移除旧受管文件。
quality保持Checkstyle/PMD/SpotBugs及生成胶合LINE≥60%、BRANCH≥50%。
''';

/// Hikari7.1使用SLF4J2；显式绑定，避免无日志实现或传递版本漂移。
const postgresqlLoggingDependencies =
    '''<dependency><groupId>org.slf4j</groupId><artifactId>slf4j-api</artifactId><version>2.0.17</version></dependency>
<dependency><groupId>org.slf4j</groupId><artifactId>slf4j-simple</artifactId><version>2.0.17</version><scope>runtime</scope></dependency>''';

/// 入口/API输出稳定错误码；避免驱动配置/原始异常进入默认日志。
const postgresqlLoggingProperties =
    '''org.slf4j.simpleLogger.defaultLogLevel=warn
org.slf4j.simpleLogger.log.com.zaxxer.hikari=off
org.slf4j.simpleLogger.logFile=System.err
''';

/// 两种真实组合共享同一PG组件、测试与日志文件，不创建运行资源。
List<GeneratedProjectFile> networkPostgresqlDataFiles(
        GeneratedProjectFile Function(String, String) file) =>
    [
      file('src/main/resources/simplelogger.properties',
          postgresqlLoggingProperties),
      file(
          'src/main/java/group/zn/zero/prototype/NetworkPostgresqlDataMain.java',
          networkPostgresqlDataMainJava),
      file(
          'src/test/java/group/zn/zero/prototype/NetworkPostgresqlDataContractTest.java',
          networkPostgresqlDataTestJava),
    ];
