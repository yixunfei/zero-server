import 'repository_source_snapshot.dart';

/// 独立 Maven 编译复用 vendor 源码；插件和第三方版本显式固定。
String rpcQueryPom(RepositorySourceSnapshot snapshot) {
  final roots = snapshot.modules
      .map((m) => '<source>vendor/${m.id}/src/main/java</source>')
      .join();
  final deps = snapshot.externalDependencies
      .map((d) => '<dependency><groupId>${d.group}</groupId>'
          '<artifactId>${d.artifact}</artifactId><version>${d.version}</version></dependency>')
      .join();
  return '''<project xmlns="http://maven.apache.org/POM/4.0.0">
  <modelVersion>4.0.0</modelVersion><groupId>group.zn.zero.prototype</groupId><artifactId>rpc-query</artifactId><version>0.1.0-SNAPSHOT</version>
  <properties><maven.compiler.release>21</maven.compiler.release><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties>
  <dependencies>$deps<dependency><groupId>org.junit.jupiter</groupId><artifactId>junit-jupiter</artifactId><version>5.11.4</version><scope>test</scope></dependency></dependencies>
  <build><plugins>
    <plugin><groupId>org.codehaus.mojo</groupId><artifactId>build-helper-maven-plugin</artifactId><version>3.6.1</version>
      <executions><execution><id>vendor</id><phase>generate-sources</phase><goals><goal>add-source</goal></goals><configuration><sources>$roots</sources></configuration></execution></executions></plugin>
    <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-compiler-plugin</artifactId><version>3.14.0</version></plugin>
    <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-surefire-plugin</artifactId><version>3.2.5</version></plugin>
    <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-dependency-plugin</artifactId><version>3.8.1</version></plugin>
  </plugins></build>
</project>
''';
}

/// 入口只委托已审查组合模块，不复制业务实现。
const rpcQueryMain = '''package group.zn.zero.prototype;
/** 独立工程入口；安全材料由外部文件提供。 @author zn */
public final class RpcQueryMain {
    private RpcQueryMain() { }
    /** @param args provider 或 caller 文本文件。 @throws Exception 启动失败。 */
    public static void main(String[] args) throws Exception {
        group.zn.zero.rpc.query.QueryMain.main(args, new EchoQueryService(), "/rpc-runtime.properties");
    }
}
''';

/// 业务只依赖 common 契约；线程、认证、期限和消息关联由 runtime 管理。
const rpcQueryService = '''package group.zn.zero.prototype;
import group.zn.zero.rpc.query.EchoRequest;
import group.zn.zero.rpc.query.EchoResponse;
import group.zn.zero.rpc.query.QueryService;
import group.zn.zero.rpc.common.RpcResult;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
/** 无状态只读业务样本。新建用户文件实现 QueryService 并从自有入口注入。 @author zn */
public final class EchoQueryService implements QueryService {
    /**
     * 线程安全、无 IO；不创建线程或持有 broker。返回阶段不能为 null。
     * @param request 严格 UTF-8 请求，不可为空。
     * @return 新的独立完成阶段；只读调用允许重复执行。
     */
    @Override public CompletionStage<RpcResult<EchoResponse>> echo(final EchoRequest request) {
        Objects.requireNonNull(request, "request");
        String text = request.text();
        EchoResponse response = new EchoResponse(text);
        RpcResult<EchoResponse> result = RpcResult.success(response);
        return CompletableFuture.completedFuture(result);
    }
}
''';

/// 生成后验证字节边界与 Unicode，不替代真实 broker 验收。
const rpcQueryTest = r'''package group.zn.zero.prototype;
import group.zn.zero.rpc.query.EchoRequest;
import group.zn.zero.rpc.query.QueryCodecs;
import group.zn.zero.rpc.query.QueryService;
import group.zn.zero.rpc.query.EchoResponse;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.client.RpcClientFactory;
import group.zn.zero.rpc.server.RpcServiceBinder;
import group.zn.zero.rpc.local.InMemoryRpcTransport;
import java.util.concurrent.CompletableFuture;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
/** 独立构建的严格 codec 边界。 @author zn */
class QueryContractTest {
    /** 本地契约测试与真实 Kafka 验收分开；同一接口注入替换实现。 */
    @Test void businessReplacementUsesCommonContract() {
        var service = new EchoQueryService();
        assertThrows(NullPointerException.class, () -> service.echo(null));
        for (String text : new String[]{"", "中文😀", "a".repeat(4096)}) {
            assertEquals(text, service.echo(new EchoRequest(text)).toCompletableFuture().join().orThrow().text());
        }
        var transport = new InMemoryRpcTransport();
        var codecs = QueryCodecs.create();
        QueryService custom = request -> CompletableFuture.completedFuture(
                RpcResult.success(new EchoResponse("custom:" + request.text())));
        try (var binding = new RpcServiceBinder(transport, codecs).bind(QueryService.class, custom)) {
            assertTrue(binding.bound());
            var client = new RpcClientFactory(transport, codecs).create(QueryService.class);
            assertEquals("custom:中文", client.echo(new EchoRequest("中文")).toCompletableFuture().join().orThrow().text());
            assertFalse(client.echo(null).toCompletableFuture().join().success());
        }
    }
    /** UTF-8 字节预算与尾随数据必须严格处理。 */
    @Test void strictCodec() {
        var codec = QueryCodecs.create().require(EchoRequest.class);
        for (String text : new String[]{"", "中文😀", "a".repeat(4096)}) {
            assertEquals(text, codec.decode(codec.encode(new EchoRequest(text))).text());
        }
        assertThrows(RuntimeException.class, () -> new EchoRequest("中".repeat(1366)));
        assertThrows(RuntimeException.class, () -> new EchoRequest("\uD800"));
        assertThrows(RuntimeException.class, () -> codec.decode(new byte[]{1, (byte) 0xff}));
        assertThrows(RuntimeException.class, () -> codec.decode(new byte[]{0, 1}));
    }
}
''';

/// 只记录配置字段和运行方法，绝不生成凭据或默认密码。
const rpcQueryReadme = r'''# 认证 Kafka 跨服务只读查询

Java 21 / Maven。构建：`mvn -Pquality clean verify dependency:copy-dependencies -DincludeScope=runtime`。
Checkstyle/PMD/SpotBugs 检查全部源码；JaCoCo 对生成组合代码使用共享 60% 行、50% 分支门槛。
生成测试是本地契约测试；真实调用须下面的认证 broker 与两个独立 JVM，不能用本地测试替代。
源码来自 vendor；来源 POM、SHA-256 与固定依赖见 reports/repository-source.json，不依赖原 checkout/SNAPSHOT 制品。

第三方Kafka诊断固定使用SLF4J API/simple 1.7.36，默认WARN写stderr，无独立文件、线程、日志服务器或额外关闭资源。
受管配置在src/main/resources/simplelogger.properties，runtime依赖及诊断范围见reports/rpc-implementation.json。
默认不输出Kafka完整配置；不要添加第二个binding或开启DEBUG/TRACE打印认证材料。JVM系统属性可覆盖配置，覆盖后的日志安全由操作者复核。
slf4j-simple不是脱敏器；诊断不自动携带框架TraceId或映射为ZERO错误码，稳定QUERY_FAILED ZERO-RPC-*仍由原CLI负责。
不要将password/JAAS/HMAC或业务payload写入自定义日志。更换日志实现须在新目录审阅POM与配置，不能修改vendor绕过来源校验。

在两个终端分别设置 `ZERO_RPC_CONFIG_FILE` 为外部绝对路径，再运行：

```powershell
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.RpcQueryMain provider
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.RpcQueryMain caller L:/inputs/echo.txt
```

provider 在 stdin 任意输入或 EOF 后关闭。`QUERY_REGISTERED` 仅表示本地注册，真实 caller 成功才证明链路可用。
业务扩展：在 `src/main/java/example/` 新建实现 `QueryService` 的用户文件和自有 main，调用
`QueryMain.main(args, new CustomQueryService(), "/rpc-runtime.properties")`。也可由自有组合根持有
`new QueryRuntime(providerSettings, service)`，caller 使用 `new QueryRuntime(callerSettings)` 后调用 `echo(text)`。
参考 `EchoQueryService`；不要编辑受管样本/vendor。再生成保留自有文件，受管修改明确拒绝。
实现必须线程安全、只读、允许重复执行、快速返回非空阶段；不自行创建线程，不能从 handler 同步关闭 runtime。
实现及借用资源仍由用户组合根拥有，在 runtime 关闭后释放。异常通过原 RPC 错误结果传播，不自动业务重试。
caller 输出 `QUERY_OK <base64 UTF-8>`，以避免换行/控制字符污染结果。输入允许空、中文和 emoji，最多 4096 字节。

外部 UTF-8 properties 必须且仅包含：bootstrap、namespace、role、username、password、trustCertificate、hmacKeyFile、expiresAt、subject、allowedSubject、permission。
路径使用正斜线；不要在聊天/日志/命令行填写密码。bootstrap 仅 localhost/127.0.0.1 加端口；namespace 为 zero.rpc.query. 加 1–32 字符小写数字连字符标识。
role 为 caller/provider；password 为 32–128 字符安全随机 base64url；trustCertificate 是绝对 PEM CA 路径；hmacKeyFile 是绝对路径的 32 随机字节文件。
expiresAt 是 UTC ISO 时间，启动时须在未来 24 小时内；subject/allowedSubject 为 1–64 字符字母数字下划线连字符，permission 固定 prototype.query#1。
这些材料为启动快照，需保护本地 ACL；没有在线轮换/撤销。

broker 必须 SASL_SSL + PLAIN over TLS，校验证书和主机名，caller/provider/admin 独立账户。预置 `<namespace>.request.prototype.query.v1`，建议 4 分区、1 副本（仅本地实验）。
caller 仅能写 request，读取/创建 `<namespace>.reply.caller.` 前缀并读 `<namespace>.group.caller` consumer group 前缀；provider 仅能读 request、写 caller reply、创建/读自身 reply，读 `<namespace>.group.provider` 前缀。
应用没有 cluster admin 权限。请求 topic 必须对双方授予 Describe，reply prefix 需要 Describe/DescribeConfigs/Create，创建时不允许任意配置管理员授权。
reply 每进程唯一，代码显式设置 retention.ms=600000/max.message.bytes=16384；记录到期不删除 topic，topic 清理由环境管理员维护，程序不自动删除。

本切片信任 broker/管理员。HMAC 仅签名身份元数据，不是完整请求/响应签名，topic ACL 保护写入来源。同一 caller 账户不提供进程/租户隔离。
业务期限默认 3 秒、pending/handler 默认上限 64；最终值、覆盖来源和修改方式见 RUNTIME-CONFIGURATION.md。Kafka 至少一次投递，无应用自动重试。取消和超时不证明远端未执行；重复只读调用允许独立执行。
启动 topic 操作等待最多两次 5 秒，admin 关闭 1 秒；provider 先停止准入并按配置等待真实业务（默认最多 5 秒），
随后 adapter 和受管线程各有配置的关闭预算（默认 5 秒）。排空超时/中断仍清理资源并报告原因；没有硬取消远端业务。
caller 关闭使未决本地请求失败；超时、断开、取消与关闭后的远端结果可能未知。provider 返回阶段取消不提前释放真实业务额度。
这些分阶段预算不是单一的总关闭期限，也不是业务调用期限。
Kafka fetch 为软限制，payload 和 pending 限制不代表总堆上限。尚无 Nacos、状态命令、oneway、完整配置表/监控、公网或生产容量保证。
''';
