# 0.x：认证 Kafka 查询生成

2026-10-24，新增 opt-in profile `rpc.kafka-query-v1`。没有修改旧 Kafka envelope、common 注解或 transport 语义；既有生成工程不自动接入此 profile，不增加兼容层。新工程使用 Dart 生成，输出 Java 21/Maven；运行时和 POM 来源以当前工作树快照及 manifest 为准。

## 新接口与生成入口

`zero-rpc-query` 提供 `QueryService`、`EchoRequest`、`EchoResponse`、`QueryCodecs`、`QuerySettings`、`QueryRuntime`、`QueryMain`，仅为本机只读示例组合能力。接口为 `CompletionStage<RpcResult<EchoResponse>> echo(EchoRequest)`。

- service `prototype.query` version 1；common 路由为 `prototype.query:v1` / `1`。
- 局部输入/输出 ProtocolDefinition ID 为 1/2，版本 1；不是全局业务协议 ID。
- DTO 只有严格 UTF-8 `text`，允许空字符串，最多 4096 字节；payload 使用既有 unsigned 长度前缀和 RPC 参数 envelope；拒绝孤立代理项、非法 UTF-8、null、超限和尾随数据。
- 请求 topic 为 `<namespace>.request.prototype.query.v1`；provider group 稳定；reply 和 caller group 按进程随机独占。
- Flutter 需求页“添加 RPC 查询需求”，或 `prototype-infrastructure/tool/generate_rpc_query.dart repository output`。
- 该独立 profile 拒绝混入其他业务、未知配置、未审查来源、动态发现或权限弱化。可保留设计导出计划，但不静默压缩为该示例。

## 外部配置

`ZERO_RPC_CONFIG_FILE` 指向绝对路径的 UTF-8 properties；文件最大 16KiB，重复/未知字段拒绝。必须包含且仅包含：

| 字段 | 约束 |
| --- | --- |
| bootstrap | 仅 localhost/127.0.0.1:合法端口 |
| namespace | `zero.rpc.query.` + 1–32 位小写字母/数字/连字符 |
| role | caller 或 provider，必须匹配启动命令 |
| username/password | 账户名受限；密码为 32–128 字符安全随机 base64url；不得进入蓝图/命令行/源码 |
| trustCertificate | 外部绝对 PEM CA 路径；必须验证证书链及主机名 |
| hmacKeyFile | 外部绝对路径、恰好 32 随机字节 |
| expiresAt | ISO UTC，启动时未过期且不超过未来 24 小时 |
| subject/allowedSubject | 明确本进程主体和 provider 允许的 caller 主体 |
| permission | 精确 `prototype.query#1` |

材料为启动快照，无热轮换/热撤销。每次调用的身份最多 60 秒且不超过外部绝对期限，入口 trace 同时进入 RpcCallContext 与 SecurityContext。

Kafka 固定 SASL_SSL + PLAIN over TLS，禁止 arbitrary properties 覆盖或明文 fallback。caller/provider/admin 应分离；caller 只写 request、创建/读自身 reply 前缀及消费组，provider 只读 request、写 caller reply、创建/读自身内部 reply 和 group。应用只获精确 Describe/Create 等必要权限，不获集群管理权限。请求 topic 由管理员预置；实例 reply retention 10 分钟、消息预算 16KiB，过期记录不会自动删除 topic，清理责任归环境管理员。

签名对象是身份元数据，不含完整 RPC payload/method/reply。响应依靠可信 broker 和 topic 写 ACL，不提供抵御恶意 broker、共享密钥持有者或同账户 caller 之间的隔离。

## 期限、资源及错误

业务期限 3000ms；Kafka 至少一次投递。只读重复允许独立执行，无持久去重、应用自动重试或本地 fallback。超时/取消终结本地等待/pending，不能证明远端未执行。CLI 另设有限的等待保护，不扩大请求自身 deadline。

pending 与 handler 各 64。显式受管 virtual remote IO 和 scheduled executor，固定 partitionOrdered 交付；没有使用兼容 commonPool 构造。producer max.block 500ms、delivery 2000ms、缓冲 1MiB、max.request 16KiB；consumer poll 16、fetch 256KiB、单 partition 16KiB。这些 fetch 参数是软限制，不承诺总堆硬上限。

启动 topic describe/create 各最多 5 秒等待、admin 关闭 1 秒；adapter 与执行器各 5 秒关闭预算，独立于业务期限。关闭先拒绝准入，再释放绑定/transport/受管线程，部分启动失败按逆序回收。继续使用既有 RpcErrorCode，CLI 只输出稳定失败码，不回显原异常/凭据。

## 验证和限制

[VERIFY](../../tasks/archive/20261024-rpc-kafka-generation/VERIFY.md)记录实际自动检查、真实 Kafka 及独立工程证据；不能用单元测试替代双 JVM、TLS 或 ACL 证明。

本切片不交付状态命令/oneway/broadcast/流、Nacos、通用 IDL、持久幂等、游戏配置表、监控生成或 GM。运行中的 startup properties 不是游戏配置中心。后续状态见[历史台账](../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。
