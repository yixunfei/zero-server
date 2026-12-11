# RPC 设计

`RpcWorkScope` 将执行器排队和返回的实际工作阶段纳入同一有界名额，借用执行器，不创建线程。`submit` 返回独立观察阶段，观察者取消或提前 complete 不释放仍在执行的工作；`stop` 关闭新准入并给出真实排空屏障，不硬取消远端提交。调用方负责把路由、签名、发送及必要查询放进同一实际阶段，并在各阶段检查原总期限，不能以观察超时的 future 代替实际工作完成。捕获的可信身份只在 action 调用期间恢复，异步续段仍须显式传递上下文。

默认停止/满额分别返回 `ZERO-RPC-CLOSED` / `ZERO-RPC-OVERLOADED`；既有 OwnerRpcClient/Receiver 显式保留原 ownership 错误码，包内 OwnerRpcWork 已由共用实现替代。生成 ServiceRemoteRuntime 按来源服务共用 `runtime.rpc.maxInflight`，请求期限从进入该范围前起算，排队不会重新获得完整期限；入站验证/实际业务预算仍分别由既有接收门和服务执行域承担。此接线不表示自定义有主状态调用已经接通，验收边界见 plan027。

owner未知结果可用公开OwnerPrototypeReceipts.lookup或生成主类receipt命令只读核对；只查询已有PG收据，不重发命令、不依赖活owner/Kafka/发现，不建表。CONFIRMED为历史已提交；UNOBSERVED可能仍在途或已归档，不能解释为未执行。DB故障明确失败，调用方仍须授权资源代际。迁移/范围见20261105说明，实际证据commit-receipts。

C06-C owner请求现在由RpcRequestAssertion绑定精确路由/载荷/期限，OwnerPrototypeRuntime通过RpcRequestGate验证并保留原单调预算到实际提交。旧仅身份签名的客户端须同步升级；原quality、独立工程及真实Kafka/PostgreSQL有限复验已通过；迁移和精确错误码变化见20261105迁移，证据owner-boundary/result.md。不能将此修复当作自定义owner生成完成。

## 2026-11-07 owner调用总期限

`OwnerRpcClient` 的配置timeout从commit入口起算，包含执行器排队、权威路由和发送；原签名保留，0.x计时语义收紧。`commit(command, traceId, remainingBudget)` 取上游剩余预算与配置较小值，生成入口 `OwnerPrototypeRuntime.commit(command, remainingBudget)` 同步透传。零剩余是已过期，负数非法。排队执行前及路由后检查单调剩余时间，RpcRequest携带不续期的绝对截止；本机墙钟回退不刷新预算。不会硬中断正在执行的同步路由IO，provider仍须有自己的连接/请求预算；不创建计时线程、不取消实际工作、不自动重试。超时/取消仍保留原操作查询责任。相关原quality和独立输出证据见plan027 C06-C，不等于完整自定义owner装配已完成。

## 2026-11-06 查询启动参数（Goal027实施中）

查询运行参数由不可变`QueryRuntimeOptions`表达。默认请求3000ms、caller等待与provider实际业务各64、排空5000ms、每资源关闭5000ms；原构造/加载重载仍取默认值。新生成入口必须先读`/rpc-runtime.properties`，严格验证完整键集/范围后才取得Kafka资源。外部`QuerySettings`身份材料格式不变。蓝图项目默认和服务覆盖、单位/来源、有效计划预算共用一个解析器，网络handler预算与RPC实际业务额度分别计算。

调用入口本地等待与远端总期限交汇仍是结果可能未知，默认不自动重试，不隐式回退；本地等待先到期明确报告REQUEST_TIMEOUT，中断恢复标记供清理观察。取消等待不保证远端未执行。重复close保留首次失败，自动追踪出口在晚业务完成后可通过后续显式close补清理，不能以第二次close无声成功掩盖首次失败。

显式选择 `runtime.rpc.retry.enabled` 后，共享客户端只对声明可安全重复的请求响应方法进行有限重试；最大尝试数包含首次，单次期限/指数退避/抖动都受逻辑调用总期限约束。等待退避占用逻辑名额，实际提交尚未返回时，取消不会提前释放名额。owner借用受管IO与计时器，关闭阻止新尝试。`RpcResult.attempts()` 保留尝试数和未知结果次数，成功也不清除此前未知结果；已选追踪记录固定有界计数，不输出业务载荷。

重试只接受REQUEST_TIMEOUT或传输明确分类的TRANSIENT_TRANSPORT_FAILURE；通用TRANSPORT_UNAVAILABLE可能是预算拒绝、关闭或永久故障，不自动重发。Kafka只在原生producer发送边界分类暂时错误，认证和过载保持单次。幂等标记不产生去重记录，业务写仍需稳定操作键、幂等存储和提交查询责任；当前QueryService示例为只读。Kafka自身发布预算/协议级重试和应用尝试不是同一层，调用方取消不保证已提交的producer任务停止；接收方继续拒绝过期请求。真实Kafka交汇和剩余连接/发布预算仍在本轮矩阵内。

可选有界诊断按当前启动快照取得资源，默认不创建出口或额外线程。生成配置/独立构建/本进程扩展已验，真实Kafka双JVM和全部固定连接预算仍待验；默认值不是生产容量/SLO。具体范围、迁移与证据见[本轮迁移](migrations/20261105-demand-driven-architecture.zh-CN.md)及plan027/M19。


## 2026-10-31 查询业务装配与排空

`zero-rpc-query` 允许 `QueryRuntime(config, QueryService)` 和 `QueryMain.main(args, service)` 注入只读异步实现。默认回显、身份/ACL、关联、3 秒期限和静态路由保持；业务不接触 broker/执行器。provider 关闭停止准入，最多等待真实业务 5 秒，再释放传输与线程；超时/中断保留因果并继续清理。caller 关闭终结本地等待，远端结果可能未知。取消 provider 观察阶段不提前释放或泄漏真实容量。

生成样本、资源所有权、质量门禁和迁移方式见[查询装配迁移](migrations/20261031-service-query-assembly.zh-CN.md)，实际验证见[plan004](../plans/plan004-多服务调用与来源装配.md)。普通查询不获得 owner 写权限，也不强制发现服务。

## 可选有主资源命令（2026-10-28）

zero-ownership-rpc 是独立的 request/response 写命令桥接，不修改既有轮询 Actor 路由或 oneway 语义。OwnerRpcRouteResolver 先读权威资源路由，再从服务快照精确选择 processId/incarnation；缺失、歧义、endpoint 不符或共享请求 topic 均拒绝。静态规则与 Nacos 发现只负责端点，不能授权 owner。

请求携带 resourceType/id/generation、process/incarnation/epoch、requestId、CAS 和 UTF-8 状态。每 incarnation 独占 request topic；接收端重新校验资源、身份、权限/期限与权威 lease，存储仍在同一 PostgreSQL 事务锁租约、校验 fence、CAS 和保存收据。提交后才返回 CommitResult；同请求可显式重放原结果，旧 fence 先于重放被拒绝。

OwnerRpcClient/Receiver 使用借用的受管 IO 执行器与有界在途，副本取消不释放真实工作容量；超时结果未知，没有自动重试、fallback、跨调用 FIFO 或硬取消。OwnerLeaseSession 显式 acquire/claim，恢复后发布；失租关闭准入。组合与精确限制见[生成指南](guides/owner-state-generation.zh-CN.md)和[0.x 迁移](migrations/20261028-owner-routing-generation.zh-CN.md)。


## 2026-10-28 受管异步游戏网关

`zero-game/ManagedGameActorGateway` 为需要同步远程发现的组合提供显式入口。
构造注入 scheduler、resolver、remote gateway、dispatch options、非内联受管
executor 和正 maxInFlight。典型组合复用 `RpcActorRouteResolver`、
`ServiceDiscoveryRpcServiceResolver` 和 `RpcRemoteActorGateway`，执行器由
组合根的 `ZeroRuntimeExecutors.remoteIoExecutor()` 提供；网关不创建线程。

入口只检查参数、捕获身份和取得名额；解析/发送准备进入受管域。满载与关闭不排队，
拒绝/非法路由/空完成/异步故障以既有 Actor/System/RPC ErrorCode 明确失败。
身份为空时显式清空工作线程作用域，结束后恢复原 scope；不伪造身份、不改变签名协议。

名额在真实阶段完成时归还，调用方转换副本取消不提前归还；回调注册故障明确终止，
不承诺撤回已开始的业务。close 非阻塞、幂等，只拒绝新准入；已准入继续完成，
资源排空与关闭由原 runtime 负责。旧 `GameActorGateway` 本地快速路径不变。

并发发现可能重排消息，不提供跨调用 FIFO；传输超时仍从发送阶段计时，发现耗时
由 provider 自身超时约束。本入口不将 service round-robin 变成唯一 owner 路由，
未解决 generation/incarnation/epoch 的端到端 fencing。详见[迁移说明](migrations/20261028-managed-game-actor-gateway.zh-CN.md)。

## 2026-10-10 运行时恢复边界

Production Kafka RPC 的异步请求/oneway 参与运行时准入，槽位在完成阶段释放；远程故障触发降级，健康探测成功才恢复。请求超时或断连后的发送结果可能未知，不透明重发，既有 pending、至少一次消费与业务幂等要求不变。Production Nacos 注册、查询与订阅参与同一状态监测；订阅句柄关闭仍可在降级时清理。Nacos 公共接口是同步的，监测不负责把调用自动切换到 IO 线程，调用方仍须避免在 Actor/Netty 线程直接执行。

## 2026-10-09 生命周期边界

Kafka RPC 的创建、注册、注销和关闭不再在内部状态锁中执行外部调用，生命周期事务仍以串行队列保持顺序。Nacos 在关闭时以 request timeout 为 SDK 在途操作的等待上限；超时会报告不可用并保留 client，防止关闭仍被调用的资源。详见 [迁移说明](migrations/20261009-audit-round2.zh-CN.md)。

## 2026-10-05 独占 reply 与成功计数

production `zero.rpc.kafka.reply-topic` 包括显式配置在内，现为实例 topic 前缀：每次 runtime 添加随机 UUID 后缀。Lifecycle 对 request/response 实际重写 replyTopic 为该实例所属 topic，保留 payload、超时、路由及安全签名字段，oneway 保持原样。多个独占 consumer group 不再订阅同一共享 reply topic。部署需准备前缀 ACL、动态 topic provisioning、retention 与清理；直接 `KafkaRpcAdapter` 仍由调用方负责唯一 replyTopic。

production 遥测在记录创建前省略 STARTED/SUCCESS，使用已有 transport snapshot 计数；失败、超时、拒绝与降级继续同步经过安全日志。没有新增异步 appender。两 runtime 同配置的真实 broker 测试覆盖独占响应路由与失败日志，未测集群容量；见[迁移说明](migrations/20261005-performance-issues.zh-CN.md)和[报告](reports/performance-issues-20261005.zh-CN.md)。

## 2026-10-04 反馈专项边界

Kafka consumer 的 poll 线程现在只负责消费生命周期、解码和投递；业务 listener、用户回调及响应完成在注入的应用执行器中运行。`KafkaRpcConsumerExecution` 可选择是否按 partition 保序，关闭后允许同一分区并发以换取吞吐；开启后只限制该分区，不把整个 topic 串行化。`max.poll.records` 默认 100，`max.poll.interval.ms` 默认 300000，批次完成预算从 poll 间隔预留并可通过 consumer 属性调整。预算超限或失败会放弃提交并重建 consumer，未提交消息按至少一次语义重投。

reply poll 线程不再同步执行反序列化后的用户回调；第三方 `CompletionStage` 通过 `whenComplete` 桥接，避免要求实现暴露 `CompletableFuture`。关闭和重平衡不会等待用户阶段无限完成，但业务必须处理重复投递和未决远程副作用。

Nacos 注册/注销的 SDK 网络调用在生命周期锁外执行，lookup 默认使用 1 秒本地缓存；需要强实时查询时可将 `zero.discovery.nacos.lookup-cache-ttl-millis=0`，代价是每次查询穿透 SDK。详细迁移和验证见[反馈专项迁移说明](migrations/20261004-feedback-hardening.zh-CN.md)。

2026-10-03：Kafka pending 完成、取消、失败及关闭立即回收对应时间轮记录，按登记令牌隔离 correlationId 重用；资源占用不再随已完成请求的历史吞吐积累。RPC 客户端 codec 抛 Error 时也终结独立结果并保留统一错误码，避免等待者永久挂起。协议与 offset 语义保持，见[专项迁移](migrations/20261003-concurrency-async-performance.zh-CN.md)。

## 2026-09-28 报告核实补充

Kafka RPC 已使用真实 producer/consumer、响应 ack、pending 超时和重启回收；旧版“只有 pending 表”的描述已过时。Kafka 不可用、认证缺失或外部集群未提供时仍 fail-closed，不会退回本地传输。

Nacos adapter 已接入真实 SDK，提供注册、查询、订阅和健康更新。集群规模、鉴权、重平衡和跨机房容灾尚未由本轮单测证明，生产项目必须显式启用 external-test 和自身故障演练。跨进程 RPC 仍是至少一次语义，业务必须使用幂等键、版本 fencing 或补偿。

## 1. 目标

zeroServer RPC 偏向服务接口调用，首版可调用契约支持 request/response 和 oneway；broadcast 仍是规划能力，不在当前 common 接口枚举中暴露。

RPC 编解码优先使用自研协议，但必须抽象 SPI，支持未来平滑替换 Cap'n Proto。

## 2. Kafka RPC

接收端默认 fail-closed，必须配置安全元数据验证器；runtime 入口为 `KafkaRuntime.module(properties, verifier)`。
消费确认等待异步 handler 和响应 producer ack，pause 期间继续 poll 心跳；失败/停机/重平衡允许重投。
默认 earliest 和实例独立 consumer group；竞争消费和跨重启恢复须显式设置共享或稳定组名。
这是至少一次语义，业务需要幂等。具体错误处理、配置和迁移见[安全与确认迁移](migrations/20260922-security-storage-concurrency.md)。

zeroServer 支持同步 RPC 通过 Kafka，但默认鼓励异步回调通知。

同步 RPC 默认超时：

```text
3 秒，可配置
```

Kafka 不可用时：

- 同步 RPC 默认失败。
- 直到心跳监听到 Kafka 恢复可用。
- 不进行无限排队。

当前 `zero-rpc-kafka` 以 `KafkaRpcAdapter` 实现 `RpcTransport` 和 `RpcHandlerRegistry`：

- 调用方 common 接口代理仍只依赖 `zero-rpc` 抽象。
- 服务方 common 接口实现通过 `RpcServiceBinder` 绑定到 Kafka adapter。
- request topic 按服务路由生成，reply topic 按调用方实例路由。
- `@RpcService.topic` 可覆盖 request topic，`@RpcService.group` 可覆盖 provider consumer group。
- `@RpcMethod.partitionKey` 在代理创建阶段校验并缓存访问器，调用时作为 Kafka message key。
- `correlationId` 由 pending 请求表映射响应，pending 有容量限制和超时清理。
- `RpcClientFactory` 默认复用相同接口与相同 `RpcCallOptions` 的客户端代理；每次调用变化的 `traceId`、`replyTopic` 和超时应通过 `RpcCallContext` 覆盖。
- `correlationId` 默认由 `DefaultRpcCorrelationIdGenerator` 生成，避免在调用热路径使用 `UUID.randomUUID()`。
- `KafkaRpcPendingRequests` 使用内部时间轮管理 pending 超时，避免为每个请求创建独立 `ScheduledFuture`。
- 消费端收到超过 `timeoutAt` 的请求会拒绝执行业务 handler，并对 request/response 返回错误响应。
- oneway 只等待 Kafka send 完成，不等待业务响应。
- `zero-rpc` 提供 `RpcTransportObserver`、`RpcTransportEvent`、`RpcTransportEventType` 和 `RpcTransportSnapshot` 作为传输观测 SPI，不绑定日志、指标或具体中间件。
- `KafkaRpcAdapter` 会在 request/response、oneway、pending 注册/拒绝/完成/失败/超时、消费端拒绝、handler 执行、响应发送和 consumer 重启路径发出观测事件，并暴露只读传输快照；pending 失败和超时事件保留 traceId、serviceName 与 methodName，便于生产排障。
- broadcast 首版暂不提升到 `RpcTransport` 公共 SPI。

## 3. RPC 标准字段

RPC 必须包含：

- correlationId。
- replyTopic。
- serviceName。
- methodName。
- traceId。
- timeoutAt。

建议包含：

- sourceServerId。
- targetServerId。
- group。
- version。
- payloadCodec。
- retryPolicy。

## 3.1 common 接口 RPC 调用面

RPC 的业务调用面以 common 接口为管理边界，而不是新增 `.si server_to_server:` 或独立
`rpc:` 方法区。RPC 双端依赖同一套 `zero-*-rpc-common-interfaces` 契约模块，调用方拿接口代理，
远端实现该接口。

推荐形态：

- common 接口使用 `@RpcService` 标识服务名和版本。
- common 接口方法使用 `@RpcMethod` 标识稳定 methodId、超时、调用模式和幂等标记。
- 调用方使用 `RpcClientFactory` 创建接口代理。
- 服务方实现同一个 common 接口，并通过 `RpcServiceBinder` 绑定到 `RpcTransport`。
- 业务代码不直接拼 `serviceName`、`methodName`、`byte[]` 或 `RpcRequest`。
- DTO 与 payload 的转换在 RPC runtime 内部完成，编解码复用 proto 模板生成的 `ProtocolCodec` / `ZeroPayloadCodec`。
- Kafka、内存传输或后续其他中间件只实现 `RpcTransport`，不泄漏到 common 接口。

`RpcTransport` 保持字节级传输 SPI；强类型 RPC 由 `zero-rpc-common` 契约 API 和 `zero-rpc` 运行时组合提供。

首版接口返回值只支持：

- `RpcResult<T>`
- `CompletionStage<RpcResult<T>>`

直接返回 `T`、复杂泛型、可变参数和无 timeout 同步调用暂不作为默认能力。

## 4. 超时与执行语义

默认语义：

- 请求超过 `timeoutAt` 后，消费端应拒绝执行。
- 调用方超时后不等待响应。
- 调用方 pending 超时由时间轮触发，精度以 tick 为边界；超时任务与完成/失败操作按 pending 表幂等删除。
- 业务仍应具备幂等意识，因为分布式系统存在边界竞争。

`RpcCallContext` 使用 ThreadLocal 保存当前调用线程上下文，适合在入口请求、消息消费、GM 指令等边界包裹单次 RPC 调用：

```java
RpcCallContext.with(
        RpcCallContext.empty().withTraceId(traceId).withReplyTopic(replyTopic),
        () -> client.queryPlayer(request));
```

跨线程或异步回调中不会自动继承该上下文；需要跨线程发起 RPC 时，应显式捕获并在目标线程重新包裹。

如果业务需要“超时后仍可执行”，必须使用高度辨识的专用接口，并在接口命名和注释中明确说明。

## 5. Broadcast

Broadcast RPC 支持两种筛选：

- 业务逻辑层传入目标集合。
- 基于中间件分组订阅筛选节点。

二者必须在 API 上明确区分，避免误广播。

## 6. 服务发现

服务发现是 RPC 的可选协作输入，不改变 `RpcTransport` 的 request/response、oneway 和后续 broadcast 请求语义。

当前服务发现边界采用同一套 `ServiceDiscovery` API 支持本地注册表、配置文件派生注册表和 Nacos Adapter。Nacos 面向 3.x，必须显式配置 namespace；group、cluster、ephemeral、enabled、weight 和健康状态属于服务发现实例或查询语义，不能塞入 RPC 请求字段。

`zero-rpc` 不依赖 `zero-discovery-nacos`，提供中立 RPC discovery 模型和 resolver：

- `RpcServiceInstance`
- `RpcServiceQuery`
- `RpcServiceSnapshot`
- `RpcServiceSelection`
- `RpcServiceResolver`
- `RoundRobinRpcServiceResolver`

这些模型只描述“可调用实例”和“如何选择实例”，不连接 Nacos，不发送 RPC 请求，不改变 Kafka envelope。
轮询仅适用于任一候选均可处理的服务职责；每个完整查询（服务、版本、传输、分组、集群、健康条件）独立轮转，不能拿来决定唯一状态owner。两种resolver共享`RoundRobinRpcSelector`：默认只保留1024个查询的位置，高级构造可设1..65536，LRU淘汰只重置冷查询的位置，绝不缓存/回退旧端点。它不创建线程或连接；该预算是框架高级API参数，当前工具没有单独显示或覆盖它，不视为已完成UI参数接线。正权重只参与准入，不表示按权重分流；权重及中立发现的负载因子必须非负且有限。没有可用候选时明确失败。

`OwnerRpcRouteResolver`继续从当前发现快照精确匹配权威processId/incarnation/epoch，不调用轮询选择，不因其他健康实例存在而改投写命令。发现摘除只影响之后取得的快照，不能撤销已发出的调用或证明写入未执行；超时/未知结果仍按提交查询契约恢复。

`RpcDiscoveryMetadata` 约定 RPC provider 可写入服务实例 metadata 的轻量字段：

- `zero.rpc.serviceName`
- `zero.rpc.serviceVersion`
- `zero.rpc.transport`
- `zero.rpc.requestTopic`
- `zero.rpc.consumerGroup`
- `zero.rpc.instanceId`
- `zero.rpc.protocolVersion`
- `zero.rpc.zone`

旧版 `zero.rpc.version`、`zero.rpc.topic`、`zero.rpc.group` 和 `zero.rpc.protocol` 保留兼容读取和写入。

`zero-rpc-discovery` 提供 `NacosRpcMetadataMapper` 和 `ServiceDiscoveryRpcServiceResolver`，负责把 `zero-discovery` 的中立实例映射为 RPC 模型，不引入 Nacos SDK。`zero-runtime-nacos` 在显式启用 Nacos discovery 时绑定 `RpcRuntime.RPC_SERVICE_RESOLVER`，调用方通过 `GameRuntime.require(...)` 取得中立接口；默认 local 路径仍不连接 Nacos。

consumer 侧默认调用路径仍由 `RpcClientFactory`、`RpcRoute` 和具体 transport 决定。本阶段先提供显式 resolver 协作入口，不把服务发现自动接入所有 RPC 调用，避免改变现有调用语义。

## 6.1 Actor gateway RPC 桥接

分布式 Actor gateway 第一版复用 RPC transport 作为远程投递通道，但不把 Kafka、Nacos 或具体服务发现细节引入 `zero-game`：

- `zero-actor` 定义 `ActorAddress`、`ActorRoute`、`ActorDispatchOptions`、`ActorRouteResolver` 和 `RemoteActorGateway` 中立模型。
- `zero-game` 的 `GameActorGateway` 保持既有 `dispatch(context, laneKey, command)` 语义；默认构造仍只投递本地 scheduler，远程 route 必须显式装配。
- `zero-rpc` 提供 `RpcActorMessageCodec`，把 `ActorMessage` 的 messageId、laneKey、traceId、payload 类型和 payload 字节编码成 RPC payload；业务 payload 仍由 `RpcCodecRegistry` 中注册的 `ProtocolCodec` 编解码。
- `RpcRemoteActorGateway` 使用 oneway `RpcTransport` 发送远程 Actor 消息；send 完成只表示消息交给传输层，不表示接收端 Actor handler 已完成状态修改。
- `RpcRemoteActorReceiver` 在接收端通过 `RpcHandlerRegistry` 注册 dispatch handler，解码后投递到本地 `ActorScheduler`。
- `RpcActorRouteResolver` 可把 `RpcServiceResolver` 选择出的 `RpcServiceInstance` 转为远程 `ActorRoute`，从而复用 Nacos RPC metadata 中的 request topic、consumer group、transport、instanceId 和 zone。

边界规则：

- `LaneKey.value` 不保存远程地址、topic、实例 ID 或服务发现字段。
- 远程 Actor 状态不可直接引用，跨 Actor 修改仍必须通过消息。
- Actor handler 内不得同步等待远程 RPC。
- 远程状态修改消息默认不自动重试；如果业务允许重试，必须显式设计幂等键、去重窗口和补偿策略。
- Kafka RPC envelope 不因 Actor gateway 改变；Actor 信封只是 RPC payload 内部格式。

## 7. 当前实现快照

- `zero-rpc-common` 当前提供 `RpcService`、`RpcMethod`、`RpcCallMode` 和 `RpcResult`，用于业务 common 接口契约。
- `zero-rpc` 当前提供 `RpcRequest`、`RpcResponse`、`RpcMode`、`RpcCallOptions`、`RpcCallContext`、`RpcCorrelationIdGenerator`、`DefaultRpcCorrelationIdGenerator`、`RpcHandler`、`RpcRoute`、`RpcTransport`、`InMemoryRpcTransport`、`RpcClientFactory`、`RpcServiceBinder`、`RpcCodecRegistry`、`RpcServiceIntrospector`、`RpcDiscoveryMetadata`、`RpcServiceInstance`、`RpcServiceQuery`、`RpcServiceResolver`、`RoundRobinRpcServiceResolver`、`RpcTransportObserver`、`RpcTransportEvent`、`RpcTransportSnapshot` 以及 `group.zn.zero.rpc.actor` 下的 RPC Actor gateway 桥接组件。
- common 接口本地闭环已按 `接口代理 -> ProtocolCodec 编码 -> RpcRequest -> 远端实现 -> RpcResponse -> ProtocolCodec 解码` 形态落地。
- `InMemoryRpcTransport` 支持 request/response 和 oneway，并在本地链路里校验 `timeoutAt`、`correlationId` 和 `traceId`。
- `zero-rpc-kafka` 当前提供 `KafkaRpcAdapter`、`KafkaRpcSettings`、`KafkaRpcEnvelopeCodec`、`KafkaRpcTopicResolver`、`KafkaRpcPendingRequests` 和内部 `KafkaRpcTimeoutWheel`，已接入 Apache Kafka producer/consumer gateway，并支持默认单元测试使用内存 gateway 验证；Kafka adapter 已发出 RPC 观测事件并暴露 pending、发送、拒绝和 consumer 重启计数快照。
- `docs/operations/evidence/rpc-pending-performance-evidence.zh-CN.md` 已整理 pending 注册/完成、并发容量、时间轮误差、observer、fail-all 和发送失败的 benchmark 前置口径；该入口不启动时间轮、不连接 Kafka，也不证明生产容量。
- 当前 `replyTopic`、`serviceName`、`methodName`、`traceId`、`timeoutAt`、`topic`、`group` 和 `partitionKey` 已进入 RPC/Kafka 路由链路；RPC discovery 模型只描述服务发现实例 metadata 和显式选择结果，不改变 RPC/Kafka envelope 和 transport 请求语义。Kafka/Nacos 多 JVM external-test 已覆盖远程 Actor caller JVM 通过 Nacos 解析 Kafka route 后向 provider JVM 投递 Actor 消息的最小闭环。


## 2026-09-17 报告核实修订

同步客户端从调用入口计算一次超时预算，构造请求的 deadline 与本地剩余等待共用该预算；无法抢占同步阻塞的第三方 SPI。Kafka envelope 拒绝尾随字节及超出剩余载荷的声明长度，时间轮在取得桶锁后重验 tick，避免任务落入刚扫描完的桶。

## 2026-09-26 RPC 取消与分布式边界补充

调用方取消 request/response RPC 时，本地 pending request、超时计时器和 transport response 必须一并结束；取消不会声称远端业务已回滚。Kafka/Nacos 外部 Actor 路径默认要求显式认证配置和 `external-tests` 开关，缺少真实中间件或认证材料时测试应 fail-closed，而不能伪造成功。服务发现解析使用快照和轮询 fencing，旧实例或旧路由不能覆盖新结果。

同步 RPC 仍受 timeout budget、`timeoutAt` 和至少一次投递语义约束。跨进程业务必须自行提供幂等键、版本检查或补偿；Actor handler 不得阻塞等待远程结果。详见[专项审查报告](reports/concurrency-distributed-audit-20260926.zh-CN.md)。


## 2026-10-01 Kafka 计时资源接入

`KafkaRpcAdapter` / `KafkaRpcPendingRequests` 构造现在必须显式接收 `ScheduledExecutorService`。生产 Provider 依赖 `RuntimeBasics.EXECUTORS` 并注入 `scheduledExecutor("kafka-rpc")`；时间轮不再创建裸线程。Adapter close 取消自身周期句柄，运行时统一关闭执行器。自定义组合根必须管理相同的关闭顺序；请求超时/完成语义不变。详见 [0.x 迁移](migrations/20261001-audit-reliability.zh-CN.md)。

## Kafka consumer 默认预算（2026-10-07）

`ApacheKafkaRpcMessageGateway` 默认 `max.poll.records=16`、`fetch.max.bytes=33554432`、`max.partition.fetch.bytes=20971520`，应用通过 `KafkaRpcSettings.consumerProperties` 覆盖。fetch 预算是 Kafka 软限制，首个超大 record batch 为保证进展可以越界；poll 记录数不代表堆占用硬上限。部署须同时设置 codec payload、producer、broker/topic 和并发内存预算。配置工厂与覆盖回归不等同真实集群容量测试。

Metadata canonical 编码及本地签名帮助方法已升级，旧签名需重新签发，见 [迁移说明](migrations/20261007-full-code-audit-remediation.zh-CN.md)。

## B4 期限、整包预算与发现缓存（2026-10-08）

Kafka 发送/消费统一按 `timeoutAt <= now` 拒绝，HANDLER_STARTED observer 返回后、进入 handler 前再次检查；超时不能回滚已开始的业务。metadata、verifier、期限和缺失路由拒绝统一记录一次 REQUEST_REJECTED，oneway 不回包。pending 预算精度为毫秒，亚毫秒预算不隐式向上延长。

envelope 编解码增加 32MiB 总量预算，保留 16MiB payload、1MiB 字符串及更严格的安全字段限制，线版本不变。此预算在字段解析前生效，不能阻止 Kafka 已经分配原始 byte[]，fetch 仍是软限制。

Nacos 在途查询只有失效代际未变化时才回填 TTL 缓存，SDK IO 在缓存锁外；事件、注册/注销、健康及生命周期变化会阻止旧查询重新填充。监听失败只保留最近 256 条有序不可变快照，另提供累计/丢弃计数。详见 [B4 迁移](migrations/20261008-audit-b4.zh-CN.md)。

## 认证 Kafka RPC 查询生成（2026-10-24）

新增 opt-in `zero-rpc-query` 和 Dart `rpc.kafka-query-v1`。复用原有 request/response 与 envelope；只读异步 echo、4096 字节、3 秒、pending/handler 64、静态路由和独占 reply。

外部 SASL_SSL/证书主机名/ACL 与方法权限共同保护调用；SecurityMetadataAssertion 不签完整请求，不能据此宣称完整消息认证。无应用自动重试；超时和取消不证明远端未执行。接口、资源、材料及验证见 [迁移](migrations/20261024-rpc-query-generation.zh-CN.md)。

## 认证查询的专项验收入口（S6）

从prototype-infrastructure包执行 `dart run tool/prepare_rpc_acceptance.dart <仓库> <新provider目录> <新caller目录>`，准备独立工程和用户自有QueryService/caller；两端分别按README构建quality并复制runtime依赖。再以显式配置运行 `dart run tool/run_rpc_acceptance.dart <settings.json> <新证据目录>`。

工具只读外部材料，不初始化或续签账户，不自动启动Kafka。显式选择故障目标才校验本机context、完整容器ID及Compose身份并pause/unpause；正常和异常均记录来源、角色、命令、退出码及脱敏日志，未提供的场景保持未执行。慢请求证明caller超时后provider仍在途，恢复使用同一caller发起不同的新查询，未增加产品自动重试。取消只回收本次PID并恢复本次暂停目标。

本次不改变运行时/生成受管文件；完整参数、准备与失败/取消边界见[工具README](../tools/prototype-builder/README.md#认证rpc专项验收s6)、[迁移](migrations/20261031-rpc-acceptance-entry.zh-CN.md)及 [plan006](../plans/plan006-认证RPC专项验收入口复用.md)。生产负载/HA、全新缓存和未提供的hostname-mismatch材料不在此次新证据内。

## S7 第三方Kafka诊断

认证查询的新生成组合根固定SLF4J API/simple 1.7.36，WARN/stderr，受管资源在simplelogger.properties，运行坐标与范围记入rpc-implementation。它消除NOP回退，不引入日志服务/文件或新线程；ZERO-RPC应用错误码及原有TraceId边界不变，第三方binding不自动传播框架TraceId。

真实认证/TLS失败、断开恢复与原始输出安全按[S7迁移](migrations/20261031-rpc-diagnostic-logging.zh-CN.md)和 [plan007](../plans/plan007-RPC第三方诊断日志交付.md)验证。系统属性可覆盖级别，simple不承担任意用户日志脱敏；不要用DEBUG/TRACE或全量配置打印诊断秘密材料。其他profile没有因本批自动获得RPC日志依赖。

### 通用服务委托的请求绑定（C06-C前置）

组合层可使用zero-rpc的RpcRequestAssertion.sign/verify，将可信身份签名绑定到单个RPC请求的路由、关联、载荷、绝对期限和可选父追踪信息。摘要置于已有assertionReference，旧元数据格式不变；此入口拒绝无请求绑定的旧身份，不会自动修改已有RpcClientFactory或Kafka adapter行为。业务仍使用自己的服务接口，不能自行从客户端JSON构造可信身份。

验证器必须来自受信部署配置；签名验证不等于业务权限、幂等或防重放。异步验证保留入口的单调预算并在完成时检查原期限，观察取消不取消实际验证。当前为通用跨进程装配的框架前置，生成器运行接线仍在实施，不能据此宣称任意自定义服务已远程可用。

通用接收边界可使用RpcRequestGate：每服务共享验签/排队/实际工作预算，固定Route与可信主体、权限，返回显式身份及原剩余时间；stop/drained不取消实际工作，精确注册和adapter关闭由组合根拥有。KafkaRpcDeployment只负责受保护材料预检和绑定签名，不自动启动provider。KafkaRpcConnectionOptions位于zero-rpc-kafka，QueryRuntimeOptions复用该类型，0.x直接源码调用方迁移见20261105说明。Kafka消费会暂停仍有未完成批次的分区，同分区后续请求可能在broker排队至原期限；这与已经到达服务门的容量拒绝不同，不能将concurrent交付标记解释为跨批次无限并发。

显式状态域调用的内部装配已使用FencedRpcPayload保持路由取得的原lease并对完整载荷签名；状态提交仍由纯Mutation和存储CAS执行。KafkaRpcInstanceTopics只管理本次启动独占owner/reply主题，共享业务主题不删除，创建未知结果仍须核对。ServiceState.bind是工厂期注册入口，receipt在调用方只读provider查原意图；真实双进程内部证据见plan027，正式准入/生成验收仍在实施，不代表完整分布式追踪接通。
