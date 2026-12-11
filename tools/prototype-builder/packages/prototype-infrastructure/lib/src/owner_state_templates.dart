import 'repository_source_snapshot.dart';
import 'rpc_query_templates.dart';
import 'generated_project_quality.dart';
import 'generated_diagnostic_logging.dart';

/// 共用已固定的 vendor 构建，再装配本 profile 的质量和诊断依赖。
String ownerStatePom(RepositorySourceSnapshot snapshot) =>
    withGeneratedQualityProfile(withDiagnosticLogging(rpcQueryPom(snapshot)
        .replaceFirst('<artifactId>rpc-query</artifactId>',
            '<artifactId>owned-state</artifactId>')));

/// 发现组合由生成时固定，外部配置不能改写已确认契约。
String ownerStateMain(bool nacos) => '''package group.zn.zero.prototype;

import group.zn.zero.ownership.prototype.OwnerPrototypeMain;
${nacos ? 'import group.zn.zero.ownership.nacos.NacosOwnerPrototypeDirectory;\nimport group.zn.zero.discovery.nacos.NacosDiscoveryTuning;' : ''}

/** 独立有主资源工程入口；安全材料保留在外部文件。 @author zn */
public final class OwnerStateMain {
    private OwnerStateMain() { }

    /**
     * 同步启动/关闭组合根；失败返回非零进程状态，超时不能证明没有提交。
     * @param args provider 或 commit requestId expectedVersion value。
     * @throws IllegalStateException 配置、调用或清理失败。
     */
    public static void main(final String[] args) {
        if (run(args) != 0) throw new IllegalStateException("owner prototype failed; inspect OWNER_FAILED code");
    }

    /** 同步入口；帮助与配置查询不取得外部资源，运行失败不伪装成成功。 */
    public static int run(final String[] args) {
        if (args.length == 1 && "--help".equals(args[0])) {
            System.out.println("Set ZERO_OWNER_CONFIG_FILE to an external configuration file.");
            System.out.println("Commands: provider | commit requestId expectedVersion value");
            return 0;
        }
${nacos ? '''        if (args.length == 1 && "--configuration".equals(args[0])) {
            System.out.println(NacosDiscoveryTuning.loadResource("/discovery-runtime.properties"));
            System.out.println("discoveryRequestRetries=0");
            return 0;
        }
''' : ''}
        return OwnerPrototypeMain.run(args, "${nacos ? 'nacos' : 'static'}",
                ${nacos ? 'config -> new NacosOwnerPrototypeDirectory(config,\n                        NacosDiscoveryTuning.loadResource("/discovery-runtime.properties"))' : 'config -> null'});
    }
}
''';

/// 配置查询直接经过正式入口并读取生成资源，不需要外部凭据或中间件。
const ownerDiscoveryConfigurationTest = r'''package group.zn.zero.prototype;

import static org.junit.jupiter.api.Assertions.assertEquals;
import group.zn.zero.discovery.nacos.NacosDiscoveryTuning;
import org.junit.jupiter.api.Test;

/** 确认配置资源可由独立工程入口读取。 @author zn */
class DiscoveryConfigurationTest {
    @Test void configurationQueryRequiresNoExternalResources() {
        assertEquals(0, OwnerStateMain.run(new String[]{"--configuration"}));
        var tuning = NacosDiscoveryTuning.loadResource("/discovery-runtime.properties");
        assertEquals(tuning, NacosDiscoveryTuning.parse("runtime.discovery.requestTimeoutMillis="
                + tuning.requestTimeoutMillis() + "\nruntime.discovery.notificationCapacity=" + tuning.notificationCapacity()));
    }
}
''';

const ownerDiscoveryConfigurationReadme = '''
## 服务发现运行参数

工具中的“服务参数”支持项目默认→服务覆盖；参数与来源详情保留完整覆盖链。
最终值见 reports/discovery-runtime-configuration.json，实际启动读取
src/main/resources/discovery-runtime.properties。修改设计后重新生成；不要编辑受管文件。
Java直接接入可向NacosOwnerPrototypeDirectory传入NacosDiscoveryTuning，无需修改秘密材料。

requestTimeoutMillis是Naming gRPC单次请求及适配器就绪/停止观察的毫秒预算，默认3000，范围1..300000。
它不是SDK初始化、内部重连、同步清理或旧HTTP持久实例路径的总期限。
本工程登记临时实例并使用Naming gRPC；SDK请求重发固定为0，显式要求非零将拒绝启动。
SDK恢复注册/订阅不意味着重试业务写入、接管状态owner或自动HA；提交结果未知时按原查询/恢复契约处理。

notificationCapacity默认1024，范围1..65536；订阅与本地通知共用名额。
满额在SDK操作前拒绝，每个订阅合并为最新待处理快照；不是逐事件可靠消息队列。
取消等待不提前释放正在执行的回调名额。首次关闭失败保留，后续清理不会将其改写为成功。

构建后使用原运行classpath与OwnerStateMain --configuration可读取最终两项值和固定重发次数，
不读取外部身份文件，不连接Nacos、Kafka或PostgreSQL。默认与覆盖均不包含秘密。
''';

/// 独立工程可离线执行的事务语义与格式边界；真实中间件另行验收。
const ownerStateTest = r'''package group.zn.zero.prototype;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ownership.InMemoryOwnershipStore;
import group.zn.zero.ownership.InMemoryFencedStateStore;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.StateVersion;
import group.zn.zero.ownership.StateCommitRequest;
import group.zn.zero.ownership.rpc.OwnedStateCommand;
import group.zn.zero.ownership.rpc.OwnerRpcCodec;
import group.zn.zero.ownership.rpc.OwnerRpcEnvelope;
import java.time.Duration;
import java.util.Arrays;
import org.junit.jupiter.api.Test;

/** 无外部环境也可复现的契约拒绝与幂等边界。 @author zn */
class OwnedStateContractTest {
    /** 缺少显式命令不可启动，错误码与 CLI 失败状态保持一致。 */
    @Test void invalidEntrypointFails() {
        assertEquals(1, OwnerStateMain.run(new String[0]));
        assertThrows(IllegalStateException.class, () -> OwnerStateMain.main(new String[0]));
        assertEquals(0, OwnerStateMain.run(new String[]{"--help"}));
        OwnerStateMain.main(new String[]{"--help"});
    }

    /** 已确认协议保留 Unicode，拒绝非法序列和尾随字节。 */
    @Test void strictEnvelope() {
        var resource = new OwnershipResource("document", "one", 1);
        var owners = new InMemoryOwnershipStore();
        var lease = owners.acquire(resource, new ProcessIncarnation("node-a", "boot-a"), Duration.ofMinutes(1));
        var command = new OwnedStateCommand(resource, "request-1", new StateVersion(0), "中文😀");
        var envelope = new OwnerRpcEnvelope(lease, command);
        byte[] encoded = OwnerRpcCodec.encode(envelope);
        assertEquals(envelope, OwnerRpcCodec.decode(encoded));
        assertThrows(ZeroException.class, () -> OwnerRpcCodec.decode(Arrays.copyOf(encoded, encoded.length + 1)));
        assertThrows(IllegalArgumentException.class, () -> new OwnedStateCommand(resource, "id", new StateVersion(0), "\uD800"));
        assertThrows(IllegalArgumentException.class, () -> new OwnedStateCommand(resource, "id", new StateVersion(0), "中".repeat(2000)));
    }

    /** 重放不重复提交，交接后旧 token 无写权限，状态继续增长。 */
    @Test void replayAndStorageFence() {
        var resource = new OwnershipResource("document", "one", 1);
        var owners = new InMemoryOwnershipStore();
        var states = new InMemoryFencedStateStore<String>(owners);
        var lease = owners.acquire(resource, new ProcessIncarnation("node-a", "boot-a"), Duration.ofMinutes(1));
        var request = new StateCommitRequest<>(resource, lease, new StateVersion(0), "request-1", "one");
        var first = states.commit(request);
        assertTrue(first.committed());
        assertTrue(states.commit(request).replayed());
        assertThrows(OwnershipException.class, () -> states.commit(new StateCommitRequest<>(resource,
                lease, new StateVersion(0), "request-1", "different")));
        owners.release(lease);
        var next = owners.acquire(resource, new ProcessIncarnation("node-b", "boot-b"), Duration.ofMinutes(1));
        assertThrows(OwnershipException.class, () -> states.commit(new StateCommitRequest<>(resource,
                lease, first.newVersion(), "late", "stale")));
        assertEquals(2, states.commit(new StateCommitRequest<>(resource,
                next, first.newVersion(), "request-2", "two")).newVersion().value());
        assertEquals("two", states.read(resource).orElseThrow().value());
    }
}
''';

/// 字段说明不携带本机路径或凭据，继续开发在未受管的新源文件中进行。
String ownerStateReadme(bool nacos) =>
    '''# 有主资源状态原型（${nacos ? 'Nacos 精确发现' : '静态精确端点'}）

Java 21 / Maven。运行 `mvn -Pquality clean verify dependency:copy-dependencies -DincludeScope=runtime`。
vendor 生产源码、固定第三方依赖及 SHA-256 来源见 reports/repository-source.json；工程可脱离原仓库构建。
质量门禁：Checkstyle、PMD、SpotBugs High，生成胶水 LINE≥60% / BRANCH≥50%；报告包含所有源码，阈值不宣称覆盖 vendor。

在 provider/caller 各自终端设置 ZERO_OWNER_CONFIG_FILE 为外部 UTF-8 properties 绝对路径：

```powershell
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.OwnerStateMain provider
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.OwnerStateMain commit request-1 0 "状态"
```

provider 通过 stdin 的 stop 或 EOF 正常关闭；OWNER_READY 包含本次 incarnation 及恢复版本。
caller 输出 OWNER_COMMITTED version / replayed / valueBase64；回执只在事务提交后产生。
同一资源的期望版本从 0 开始；同 requestId、期望版本、内容可显式重放，冲突拒绝。
超时/取消/断连接收结果未知。检查业务记录或重放原命令收敛，不要自动重发新 requestId。
强杀没有优雅关闭承诺，必须等租约过期后显式 claim=true；新 incarnation 恢复状态后才发布权威路由。
部署期限或续约失败停止准入，需要人工处理并重启；没有自动 HA。

## 外部配置

必需且仅允许以下字段（重复键拒绝）：

| 字段 | 规则 |
| --- | --- |
| bootstrap | 本机 Kafka localhost/127.0.0.1:port，SASL_SSL + PLAIN |
| namespace | zero.owner. 加 1–32 位小写数字连字符；部署独占 |
| role / processId | provider 或 caller；processId 1–32 位字母数字连字符 |
| processes | 最多 16 个不同的 provider processId，逗号分隔；静态精确白名单 |
| databaseUrl / databaseUser | jdbc:postgresql://127.0.0.1:port/database；专用应用账户 |
| databasePasswordFile | 外部密码文件绝对路径 |
| tablePrefix | 专用表前缀；字母开头，最多 32 位字母数字下划线 |
| kafkaPropertiesFile | 外部 Kafka 客户端安全属性绝对路径 |
| hmacKeyFile | 外部 32 随机字节 HMAC 文件绝对路径 |
| subject / allowedSubject | 1–64 位字母数字连字符；caller 与 provider 授权主体对应 |
| expiresAt | UTC ISO 时间；启动时在未来 24 小时内，材料不自动续期 |
| resourceType / resourceId / generation | 精确资源类型、标识、非负代际；相同资源需一致配置 |
| leaseMillis / requestMillis | 5000..300000 / 100..30000 |
| discovery / claim | 固定 ${nacos ? 'nacos' : 'static'}；显式 true/false 接管过期租约 |
${nacos ? '| nacosPropertiesFile | 外部精确字段 serverAddr、namespace、username、passwordFile；仅本机地址，命名空间需预置 |' : ''}

路径建议正斜线。配置、密码、HMAC、CA 必须留在输出工程外并保护 ACL，不要提交仓库。
Kafka 文件必需 security.protocol=SASL_SSL、sasl.mechanism=PLAIN、sasl.jaas.config、ssl.endpoint.identification.algorithm=https、ssl.truststore.type=PEM、ssl.truststore.location；仅另允许 request.timeout.ms/default.api.timeout.ms（预算由运行时固定）。

## 环境与权限

Kafka、PostgreSQL${nacos ? '、认证 Nacos' : ''} 必须由环境管理者先准备，应用不授予 cluster admin。
provider 只可创建/读自己的 <namespace>.request.<processId>. 前缀、读 <namespace>.group.<processId>. 组、写 caller reply；caller 可写 request 前缀、创建/读自身 reply 和组。
双方自己的 <namespace>.reply.<role>. 前缀需 Create/Describe/Read；topic 需 Describe，provider 请求前缀需 Create/Describe。
每 incarnation 独占请求 topic 和 consumer group；旧 topic 不再复用。由环境管理员清理遗留 topic，程序不删除数据。
PostgreSQL 应用在专用数据库/模式中有建表与读写权限，租约、路由、状态、requestId 回执必须位于同一数据库。
${nacos ? 'Nacos 仅提供端点快照；host 127.0.0.1:6200 是逻辑发现坐标，不是 HTTP 服务。独立 incarnation cluster 防止重启覆盖其他实例。' : '静态配置仅白名单 processId；新 incarnation 和 endpoint 每次取自权威数据库，不预存旧进程代际。'}

## 语义和继续开发

精确 resource/generation/process/incarnation/epoch → 实例专属 topic → 接收校验 → PostgreSQL 同事务锁租约、CAS 与回执 → 返回提交结果。
客户端不轮询随机 provider、不回退、不自动重试；发现丢失或歧义直接失败。消息可能重投且无业务 FIFO 保证。
requestMillis从提交入口起覆盖排队、路由与发送，不在路由后重置。上游入口可用OwnerPrototypeRuntime.commit(command, remainingBudget)传入当前剩余Duration，取两者较小值；零表示已过期，负数非法。墙钟回退不刷新本机单调预算，发送携带原剩余绝对期限。这里不能硬中断同步路由/数据库IO，provider预算仍独立生效；超时和取消仍需查询原操作结果。
HMAC 身份委托绑定具体写入请求的路由、载荷、期限与关联；接收门验证后才进入owner/CAS边界。响应未作应用层签名，受信 broker/管理员与 topic ACL 仍属于本地测试信任边界。
本切片不含账号/房间迁移、在线 schema 升级、全局顺序、硬取消、生产容量与公网部署保证。

新增自有 Java 类可组合 OwnerPrototypeSettings 与 OwnerPrototypeRuntime.commit(OwnedStateCommand)，在提交前校验/转换业务值；不要编辑受管生成文件。
未知结果可执行同一主类的 receipt <原requestId>，或使用公开OwnerPrototypeReceipts.lookup(settings, requestId)。该路径仅查询已存在的PostgreSQL收据，不连接Kafka/Nacos、不建表、不申请租约、不重发写入；活owner不是前置。CONFIRMED是历史已提交结果，可能不是当前版本；UNOBSERVED仅表示未观察到，可能仍在途或已归档，不能解释为未执行。数据库故障仍非零失败，不返回UNOBSERVED。配置仍引用受保护caller材料；数据库权限是实际授权边界，不代表玩家权限。提交/查询ID统一最多512字符。
再生成读取 blueprint.json 并验证来源；保留未受管文件，受管文件被手改或来源漂移时明确拒绝覆盖。
先运行生成的契约测试，再用真实服务验证两实例路由、交接恢复、重复/冲突、权限与故障；内存测试不替代事务竞争证据。
''';
