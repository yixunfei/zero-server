import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'network_document_project.dart';
import 'network_mongo_data_java.dart';
import 'network_mongo_data_test_java.dart';
import 'repository_source_snapshot.dart';
import 'snapshot_validation.dart';

/// 中立Mongo文档到已选择业务网络的精确装配，来源与共享规则必须先通过。
class NetworkMongoDataProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const NetworkMongoDataProjectRenderer(this.snapshot);

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final resolved = NetworkMongoDataPlan.resolve(blueprint);
    if (resolved.blockers.isNotEmpty) {
      throw ProjectGenerationException(resolved.blockers.first);
    }
    return renderNetworkDocumentProject(
      snapshot: snapshot,
      blueprint: blueprint,
      plan: plan,
      catalog: catalog,
      profileId: networkMongoDataProfileId,
      transports: resolved.transports,
      contract: networkMongoDataContract,
      artifactId: 'network-handler-mongo-data',
      readme: networkMongoDataReadme,
      implementationPath: 'reports/network-mongo-data-implementation.json',
      loggingDependencies: _loggingDependencies,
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
      providerFiles: (file) => [
        file('src/main/resources/simplelogger.properties', _loggingProperties),
        file('src/main/java/group/zn/zero/prototype/NetworkMongoDataMain.java',
            networkMongoDataMainJava),
        file(
            'src/test/java/group/zn/zero/prototype/NetworkMongoDataContractTest.java',
            networkMongoDataTestJava),
      ],
    );
  }
}

const _loggingDependencies =
    '''<dependency><groupId>org.slf4j</groupId><artifactId>slf4j-api</artifactId><version>2.0.17</version></dependency>
<dependency><groupId>org.slf4j</groupId><artifactId>slf4j-simple</artifactId><version>2.0.17</version><scope>runtime</scope></dependency>''';
const _loggingProperties = '''org.slf4j.simpleLogger.defaultLogLevel=warn
org.slf4j.simpleLogger.log.org.mongodb.driver=off
org.slf4j.simpleLogger.logFile=System.err
''';

const networkMongoDataReadme = r'''# TCP/WebSocket业务与Mongo JSON文档

Java21/Maven独立工程。显式配置 ZERO_MONGO_URI 和 ZERO_MONGO_DATABASE 后执行
`mvn -B -ntp -Pquality clean verify dependency:copy-dependencies`。
测试要求真实Mongo和该库的collection读写/创建/删除权限，不会跳过缺失环境；每项使用独有随机collection，仅删除其自己的collection。
URI只放受保护配置文件/进程环境，不写命令参数、蓝图、源码或日志。不会创建数据库账户，不使用默认本机库。
数据库名限定1..63个ASCII字母/数字/_/-，首位字母或数字；Mongo原生未支持的名称不自动转换。
运行 `java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkMongoDataMain`（POSIX分隔符为冒号）。
无CLI参数；BUSINESS_READY打印实际TCP/WS端口，未选择为-1；回车/EOF或Ctrl+C有序关闭。

默认domain=documents、namespace=mongo-v1，物理集合使用原MongoDriverEnvelopeStore编码，信封格式不变。
默认请求示例：
`{"operation":"create","domain":"documents","id":"one","expectedVersion":"0","operationId":"create-one","document":{"text":"你好"}}`
读 `{"operation":"read","domain":"documents","id":"one"}`；update/delete提供当前expectedVersion和新operationId。
复用单文档CAS、最后一次相同operationId/意图回放、墓碑禁止复用ID；同ID不同意图冲突。无跨文档事务。
重启保留数据。远端写超时/断连/WRITE_UNKNOWN可能已经提交，查询原键，不自动重试、回退内存或换provider。

协议910001/version1/flags0/无扩展：大端8字节关联号+严格UTF8文本；TCP四字节帧长，WS binary路径/business。
完整帧8192字节，文本输入/输出≤4096；默认文档业务额外限制请求2048 UTF8字节，超出返回INVALID_REQUEST且不执行。
默认响应超4096保守返回WRITE_UNKNOWN，不能把未知当作未执行。

继续开发时在用户包实现GreetingService，并使用
`new NetworkMongoDataMain(HandlerServer.SELECTED, NetworkMongoDataMain.readSettings(), api -> request -> NetworkMongoDataMain.executeDocument(api, request))`。
工厂在启动线程调用一次，得到线程安全的同一JsonDocumentApi；所有连接/所选传输共享client和API。
高级构造器还可显式传入一个1..48个ASCII标识字符的逻辑domain（字母起首、其余字母数字_.-）；该域同时作为API域与隔离collection，默认仍documents。
用户工厂借用API，不拥有client，不创建驱动/线程池；自有资源由用户关闭，应用关闭后不得使用借用API。

唯一client业务池每服务端最多8连接、min=0、maxConnecting=2；驱动监控连接另计，拓扑节点数来自显式URI。
单操作CSOT总期限2秒，同时覆盖selection/pool等待/IO；各selection/connect/socket/pool等待亦≤2秒。
driver retryReads/retryWrites均关闭；保留URI认证/TLS/拓扑及确认写策略，拒绝w=0。无隐式写重发。
等待者数量由跨连接/传输共享64在途约束；业务在受管虚拟线程IO执行，1接入/2网络IO线程，TCP队列16帧/8192字节，超载关闭。
先校验全部参数、创建client并真实认证读取所选collection，再创建工厂/监听；任何失败逆序关闭已取得资源。
停止先封准入、最多排空3秒，再关闭监听/IO/业务域，最后关闭client；幂等、聚合失败且保留中断。
期限后取消不等于写未执行；3秒不是整个进程硬退出保证。

SLF4J API/simple 2.0.17且单一binding；默认WARN/stderr、driver内部日志关闭，入口/API输出稳定ZERO错误码，不输出URI/原始异常。
自行修改第三方日志级别后须重验秘密暴露。MongoDB真实故障由业务查询验证，不以连接端口或容器healthy代替。
不引入HTTP/CSV/监控/PG/Redis/Kafka/GM/钱包。不含业务鉴权/TLS、全局连接数/空闲期限或容量/SLO承诺，productionReady=false。
新增用户文件再生成保留；受管修改拒绝覆盖；显式切换移除失选受管贡献，不能通过删除ownership绕过。
quality保留Checkstyle/PMD/SpotBugs及生成胶合LINE≥60%、BRANCH≥50%。
''';
