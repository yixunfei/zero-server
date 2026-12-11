# 线程模型设计

## 2026-10-28 显式受管路由入口

`ManagedGameActorGateway` 将可阻塞 resolver 及发送准备放入组合根借用的非内联
remote IO 执行域，按 maxInFlight 有界准入，不创建线程池。可信 SecurityContext
在入口捕获、工作作用域恢复，结束清理并恢复先前身份。无入口身份不会继承工作
线程残留身份。实际 Actor 状态仍由 scheduler 修改。

该入口不提供跨调用 FIFO；需要顺序的入口应串行提交。close 只封闭新准入，
不等待或强杀业务，不关闭借用资源。超时仍为传输阶段预算；发现端需独立有限 IO
超时。原本地网关不增加线程切换。见[迁移](migrations/20261028-managed-game-actor-gateway.zh-CN.md)。

## 2026-10-14 请求范围与保存确认

zero-game 的 RequestExecution/ContextualActorScheduler 在可选组合层恢复可信身份、trace、deadline 与 RPC 配置，不改变 Actor/core 依赖。每次投递独立保存上下文，完成/拒绝即释放；取消交付不提前释放物理阶段的 lane。任意业务异步链不自动继承 scope。

zero-runtime-data 的 ActorPersistenceBindingExecutor 在所属 lane 捕获不可变快照并确认保存版本；BoundPersistentEntity 保留新业务状态。管理器和绑定器须在 Actor/IO 关闭前完成 drain。详细语义见[迁移说明](migrations/20261014-product-goal-remediation.zh-CN.md)。


2026-10-11：ProductionAssembly 默认在 build 时延迟创建受管 remote IO，诊断不创建执行资源；显式 direct IO 对真实 Adapter 返回 REMOTE_IO_EXECUTOR_REQUIRED。自定义 base 的执行器工厂保留延迟校验。各 Adapter 原生运行超时与启动预算分离，见[统一配置指南](guides/configuration-and-catalog.zh-CN.md)。

## 2026-10-09 超时隔离与停止预算

Actor handler 的异步执行由受管定时器观测。超时会隔离 lane 并拒绝后续消息，底层任务真实完成前保持原有串行许可，禁止通过强行释放许可恢复吞吐。运行时 start/probe/stop/close 共享单调截止预算；超时资源保持隔离，迟到完成不改变失败结论。Nacos SDK 和 Kafka 生命周期的外部调用不持有状态锁，仍按各自预算与串行关闭顺序处理。详见 [迁移说明](migrations/20261009-audit-round2.zh-CN.md)。

## 2026-10-05 同步驱动 IO 与 flush 并发

Envelope Repository 不持有全方法同步锁，实际 Store IO 提交到必填的受管 executor。保存实体和复合 ID 在所属调用域编码快照；解码和 completion 可能在 IO 域运行，写 Actor 状态必须回投。自定义 Store/codec 需要可并发使用，不能依赖 Repository 锁保护共享状态。

`ZeroProductionRuntimeFactory` 默认通过 `ZeroRuntimeExecutors.remoteIo(prefix)` 托管 Java 21 虚拟线程远程 IO，runtime 关闭这些资源；logic/actor/background 仍内联。底层 `ProductionAssembly` 组合根使用真实 provider 时须显式选择非内联执行器。虚拟线程不提供业务背压，仍应匹配连接池和在途请求预算。持久化默认最多 16 个独立脏键在途，flush 队列保持串行以保护同键；快照仍从绑定域捕获。迁移见[说明](migrations/20261005-performance-issues.zh-CN.md)。

## 2026-10-04 反馈专项边界

边界适配层不得把用户业务或阻塞驱动放在 poll、Netty EventLoop、Actor lane 或生命周期状态锁内。Kafka consumer、TCP replay、Nacos SDK、Redis/Envelope repository、runtime lifecycle 和 EventBus 均提供显式执行域或锁外调用路径；线程池大小、拒绝策略、partition 保序和 TCP 顺序保护由组合根配置。

TCP replay 判定在连接内按到达顺序推进，避免异步完成顺序改变业务帧顺序；TCP 业务 handler 的 per-connection 顺序保护仍是可选项，开启后会产生该连接的 head-of-line blocking。H1 未修改协议，当前序列只代表接收顺序，不能提供跨连接 authenticated nonce 的安全属性。

同步 API 的 NPC zone 仍通过短 monitor 保护 map，尚未改成异步 lane facade；调用方应从所属 zone 执行域进入。未注入受管执行器的旧兼容构造器仍可能保留直接调用语义，生产组合根必须显式注入执行器并在启动时检查线程角色。

## 2026-10-04 帧同步容量边界

帧对局仍由单 match lane 串行修改权威状态。`MissingInputPolicy.MARK` 与 `EMPTY` 消费最后一条待处理输入后移除该玩家的帧遍历条目；`REPEAT_LAST` 为后续缺失帧保留历史输入。非 `REPEAT_LAST` 策略不维护上一输入的逐帧副本。B3 增加会话序号水位后，三种策略都按尚未 leave 的水位条目计入 `maxParticipants`，只有 leave 才释放会话容量；不能以消费输入释放幂等保护。此前容量调整见[历史说明](migrations/20261004-frame-sync-capacity.zh-CN.md)。

## 2026-10-08 玩家会话与帧断线边界

`LocalPlayerService` 在一个短临界区同时维护 accountId 和 UID 的会话绑定，避免同一 UID 被并发登录到不同账号。登录返回的不透明 `sessionId` 必须在断线时回传给 `logout`；session lane 只删除仍匹配该身份的绑定，随后以消息进入 player lane 清理无会话的在线档案。不得在 session 临界区内直接修改 player map。

帧输入的最高 `inputSeq` 在活跃参与者生命周期内仅由 match lane 维护，重复或旧序号不重新入队。传输/房间层在玩家离开或连接关闭时必须调用 `FrameMatchRuntime.leave(uid)`，由 match lane 释放 pending、last input 和序号水位；框架不以猜测性超时擅自改变参与者生命周期。`tick(traceId)` 的 trace 属于帧推进命令，不能从玩家输入借用。

## 2026-10-03 异步与关闭边界

Actor 提交、Player 回投、RPC 解码及网络扩展抛错时必须终结独立结果，不得只让无人观察的衍生 stage 失败。KCP dispatch 只在短锁内管理队列与预算，执行器提交、响应发送及关闭在锁外调用，仍要求非内联执行器。Redis KCP 物理 IO 结束后先还准入配额，再通知调用方。

缓存写入取消只终止观察，同键物理完成屏障仍保留；内部写入预算每键 1024、总计 4096，同步完成队列非递归推进。Player 同 UID 的 cache-miss 仓库加载与回填合并为一个内部流程，最多 4096 个 UID；观察者取消不终止共享流程。并发 drain 共享一次关闭，配置 watcher 回调关闭自身不自等待。迁移与验证见[专项说明](migrations/20261003-concurrency-async-performance.zh-CN.md)。

## 2026-09-28 KCP 调度与客户端

单 socket/单会话仍绑定一个 EventLoop。服务端每会话一个截止记录、每服务一个等待计时器，每轮至多处理64个到期会话；空闲会话不更新算法，授权在250ms内复查。
业务双端复用有界异步队列，保持 open → frames → close。整帧引用释放回收发送预算，关闭不能提前释放在途 handler 数据。
可选 zero-runtime-kcp 复用框架执行器和 IO 所有权；监控最多一个在途后台采样。客户端无需业务自建 pump/定时线程；恢复不重放请求。详见[场景指南](guides/kcp-scenarios.zh-CN.md)。

## 2026-09-28 报告核实补充

- `ExecutorActorScheduler` 对每 lane 和全局未完成消息施加有界准入；同 lane 会等待前一条异步 stage 完成后再 drain，executor 拒绝、取消和异常都会释放预算。它仍使用组合根提供的 executor，不创建集群 mailbox 或持久邮箱。
- `DefaultPersistenceManager` 的定时 flush 只提交异步流程，不在调度线程 `join`；flush 请求按调用独立完成。达到 dirty limit 时登记失败，业务应通过统计做降级或告警。
- 网络握手、鉴权和 replay 检查仍必须在连接生命周期约束内完成；UDP peer 的地址上下文只提供会话生命周期，不把 datagram 变成可靠连接。
- `LocalWorldService.migrateAsync` 是跨 lane 编排入口；同步 `migrate` 仅作为兼容 facade，禁止在 Actor/Netty/IO 线程调用。

## 2026-09-26 并发边界补充

本轮专项审查确认并修复了几类容易被异步回调放大的竞态：Actor lane 的登记/注销必须按句柄身份 fencing，异步 handler 的取消、异常和 executor 拒绝必须释放当前 lane 的准入预算；运行时关闭必须先停止新提交，再以幂等方式清理已登记资源；事件总线、帧循环、网络连接和 World/Player/Room/NPC 状态只接受当前代际或当前版本的完成结果。完成回调不得在外部线程直接修改绑定状态，必须回到所属执行域。

这些规则不改变 lane 串行模型，也不把远程 IO 变成可撤销的分布式事务。调用方取消只保证本地等待和 transport response 的资源及时释放；远端已经开始的业务仍需依赖幂等键、版本 fencing 或业务补偿。详见[专项审查报告](reports/concurrency-distributed-audit-20260926.zh-CN.md)。

## 1. 目标

zeroServer 的线程模型必须同时满足极致性能、状态安全、业务开发简单和单进程/分布式平滑切换。

默认线程类型：

- Netty IO 线程。
- 逻辑 Actor 线程。
- 可异步远程 IO 线程。
- 定时任务线程。
- 低频后台/GM/远程 IO 虚拟线程。

## 2. 核心规则

- 业务代码绝不允许直接创建线程池。
- 所有线程池必须由框架统一管理。
- 玩家、实体、场景状态修改必须基于线程绑定安全修改。
- 跨 Actor 调用必须通过消息，不允许直接引用修改。
- IO 线程不允许执行业务阻塞逻辑。
- Actor 线程不允许执行不可控远程 IO。
- 线程安全 API 与非线程安全 API 必须在注释中明确标明。

## 2.1 Local scaffold 异步业务契约

`local-game-scaffold` 生成工程将 composition root、协议业务适配器、流程编排、服务 fixture 和观测 facade 分离。`LocalGameBO` 只把生成 DTO 转换为注入的 player/scene 业务端口调用，并通过 `CompletionStage.whenComplete` 传播成功或异常；它不调用 `join()`/`get()`、不创建线程池，也不关闭框架执行器。

`LocalGameFixture` 只负责服务订阅的装配和释放；执行域仍由 `RuntimeAssembly`/starter 注入。`LocalGameFlow` 负责协议 dispatch，`LocalGameObservation` 只记录完成/失败计数。生成的 `Application` 仅可在最外层 `runDemo` smoke 边界等待最终 stage；该单次等待不代表 handler、Actor 或 Netty IO 路径可以阻塞。超时、取消、重复请求和远程错误必须由业务端口显式定义，框架不隐式重试或改变幂等语义。

## 3. Actor 绑定

默认 lane key 包括：

- serverId。
- playerId。
- entityId。
- sceneId。
- sessionId。
- eventId。
- customKey。

默认模型：

- 玩家在线数据绑定 player actor。
- 场景状态绑定 scene actor。
- 跨玩家、跨场景大部分操作接受最终一致性。
- 充值订单、账号、货币等重要数据必须支持强一致策略。

当前阶段 1 已提供 `LocalActorScheduler` 作为本地确定性实现：

- 通过 `ActorScheduler.register` 按消息体类型注册处理器。
- 通过 `ActorScheduler.dispatch` 提交 `ActorMessage`。
- 同一 `LaneKey` 内消息按提交顺序串行执行。
- 本地实现不创建线程池，处理逻辑在调用线程中推进。
- `ActorContext` 会向处理器传递 lane key、messageId 和 traceId。

阶段 3 新增 `ExecutorActorScheduler` 作为 executor-backed Actor 调度实现：

- 调度器本身不创建线程池，只使用外部传入的 `Executor`。
- 同一 `LaneKey` 内消息按提交顺序串行执行。
- handler 返回异步 `CompletionStage` 时，后续同 lane 消息必须等待前一条完成后再执行。
- 未完成 stage 通过 completion continuation 恢复 lane drain；Actor 执行线程不得使用 `join()`/`get()` 等待远程或用户异步操作。`ExecutorActorScheduler` 只在 stage 已完成时读取结果。
- handler 的异常、取消和超时必须让当前 dispatch stage 结束并带有统一错误码；lane 不能因失败留下不可回收的 pending 队列。
- executor 拒绝新任务时，当前 lane 的排队消息必须失败并释放；关闭由外部执行器/运行时统一负责。
- 该实现用于阶段 3 原型执行域探索，不替代后续生产级 Actor 集群、背压、限流和队列监控设计。

WP-02 的 focused 契约测试覆盖 direct 调用线程归属、异步成功/异常/取消/超时、未完成 stage 的阻塞检测、executor 拒绝和受管执行器关闭。该测试证明的是本地执行边界，不代表生产容量、跨进程恢复或第三方 provider 的阻塞行为已验证。

`ExecutorActorScheduler` 使用 64 个固定锁段：同一 lane 的入队、出队、空闲回收和拒绝清理在所属段锁内完成，不同段独立推进。处理器使用写时复制的有序快照，精确类型优先，其次按注册顺序匹配父类型；已经入队的消息保留提交时选中的处理器。旧注销句柄不能移除后续重新注册的处理器，即使使用相同 handler 对象。

handler、Executor 提交和 completion 回调均在段锁外执行。异步完成与回调注册交错时通过执行权交接避免 direct executor 递归续调。同一段的不同 lane 仍可并行业务执行；哈希碰撞只影响短临界区竞争。默认每 Lane/全局未完成预算为 4096/65536，包含执行及异步挂起；每批 64 条后续调。超限明确失败，同 Lane 仍不并行。Local 使用直接执行器复用相同注册和准入算法。测量与边界见[本地优化报告](reports/performance-feedback-20260922.zh-CN.md)。

阶段 4B 新增分布式 Actor gateway 的第一版投递边界：

- `LaneKey` 仍只表示线程绑定对象，不承载远程地址、topic、consumer group、实例 ID 或服务发现细节。
- `ActorAddress` 表达 Actor 身份和远程归属服务；本地地址的 owner service 为空。
- `ActorRoute` 表达本地或远程投递决策，远程 route 可携带 transport、request topic、consumer group、partition key 和扩展 metadata。
- `ActorRouteResolver` 只做消息到 route 的选择，不读取或修改远程 Actor 状态。
- `RemoteActorGateway` 只负责远程消息投递，不暴露远程 Actor 状态引用。
- `GameActorGateway.dispatch(context, laneKey, command)` 既有语义保持：业务仍只提交消息，不直接修改其他 Actor 状态。
- `zero-rpc` 的 `RpcRemoteActorGateway` 第一版使用 oneway RPC 承载状态修改消息，发送完成不代表远端业务状态已经处理完成。
- `RpcRemoteActorReceiver` 在接收端把 RPC payload 解码为 `ActorMessage` 后投递到本地 `ActorScheduler`，状态修改仍发生在接收端 Actor handler 内。
- 远程状态修改消息默认不自动重试；需要幂等时应显式携带 messageId / idempotency key，并由业务处理重复投递风险。
- Actor handler 内仍不得同步等待远程 RPC；如需远程结果，应在远程 IO 完成后投递新的 Actor 消息。

阶段 2 技术债收口后，`zero-server-starter` 新增 `ZeroRuntimeExecutors` 作为统一线程管理的装配点；阶段 3 已扩展为：

- 默认本地装配使用 direct executor，不额外创建后台线程。
- 完整本地 demo 可以显式使用 starter 管理的单线程逻辑执行器，验证业务 handler 不运行在 Netty IO 线程中。
- `localPrototype` 可以创建 logic、actor、remote IO 和 background 执行域，供阶段 3 业务模块直接接入。
- `singleThreaded` 为避免自等待，Actor 执行仍使用 direct executor；需要独立 actor 线程池时应使用 `localPrototype`。
- 该装配点管理业务执行域；Netty IO 由 `NettyIoResources` 管理，runtime 通过可选 `NetworkRuntime.ioModule` 登记拥有权。Kafka consumer worker、Kafka pending 时间轮和持久化 flush 调度仍保留各自生命周期。

阶段 3 原型默认绑定：

- `zero-player` 登录会话写入 session lane。
- `zero-player` 玩家在线档案写入 player lane；玩家加载可通过 `CacheService` / `CrudRepository` 获取数据，真实远程实现接入前必须放入 remote IO 执行域。
- `zero-scene` 进入场景、实体坐标、移动、离开和实体列表快照写入或读取 scene lane。
- `docs/operations/evidence/scene-move-loop-performance-evidence.zh-CN.md` 已定义基础 SceneService、Local/Executor scheduler、generated scene-sync 和未来 AOI/广播的分层性能证据口径；该入口不运行场景服务，也不批准线程模型或移动语义变更。
- GM 查询首轮只读，通过 player lane 或 scene lane 获取快照，不直接跨 lane 修改状态。
- 远程 IO 必须先在 remote IO 执行域完成，再把结果投递回对应 actor lane。

### 3.1 本地受管定时任务边界

`zero-core` 已提供 `ManagedScheduler`、异步 `ScheduledTask`、句柄、快照、事件和 ErrorCode 中立契约，`zero-server-starter` 提供默认关闭的 `LocalManagedScheduler` minimum-slice：

- 单 timer thread 只做到期判断、状态 CAS、容量判断和一次性 worker 提交，不运行用户任务、observer、日志或指标。
- 用户任务和 observer 进入 Starter 受管且非内联的 background executor；`direct()` 和当前 `singleThreaded(...)` 在启用 scheduler 时会被工厂拒绝。
- `ScheduledTask.execute` 返回非空 `CompletionStage<Void>`；in-flight 预算覆盖已提交、执行中和未完成 stage 的完整生命周期。
- fixed-delay 从 stage 真正完成后计算下一次延迟。
- fixed-rate 以 monotonic deadline 和一次性 timer 自重排；运行中、容量不足或已经错过的节拍只聚合 skip，不排队、不补跑、不追赶。
- cancel 不 interrupt 已进入用户代码的任务，也不强制取消用户 stage，只阻止尚未开始和未来触发。
- 玩家、场景和实体状态仍必须把 `ScheduledTaskContext.traceId()` 显式传入 `ActorMessage`，在对应 lane 内修改。
- 远程 IO 只提交到受管 remote IO 执行域或异步客户端并返回 stage，禁止在 scheduler worker 上 `join()` / `get()`。

该实现不替换 Netty EventLoop timer、Kafka RPC pending 时间轮或 `PersistenceScheduler` 既有局部语义，也不适用于生产高频 tick、cron、持久化任务或分布式唯一执行。完整 API、配置、L1 生命周期、观测和非目标见 [本地受管定时任务运行时](guides/managed-scheduler.zh-CN.md)。

## 4. 强一致策略

强一致不采用单一方案，按场景选择：

- 单 Actor 串行。
- 数据库事务。
- 分布式锁。
- 乐观锁版本号。
- 补偿事务。
- 审计与人工修复。

## 5. 虚拟线程使用边界

Java 21 虚拟线程允许用于：

- 低频后台任务。
- GM 查询。
- 管理 API。
- 远程 IO 边缘适配。

不应默认用于：

- 核心 Actor 热路径。
- 高频协议处理。
- 高频广播。
- 场景 Tick。

## 6. 生产 TCP 生命周期线程边界

显式启用 `ProductionNetworkLifecycle` 后，单连接状态、握手等待队列、心跳计数和 in-flight 预算只允许在该连接的 Netty EventLoop 访问。线程边界如下：

- Netty IO 线程只执行状态推进、握手轻量校验、心跳识别、限流判断和有界队列操作。
- `ProductionNetworkPolicy.authenticate` 与 `coordinateReconnect` 必须由 starter 管理的非内联 remote IO executor 调用；production factory 会拒绝可能内联的执行器。
- 业务 `ServerFrameHandler` 仍使用调用方传入的业务 executor，不在 Netty IO 线程运行。
- 日志和指标 observer 复用 starter 管理的共享 background executor；每个连接通过私有有序 drain 最多提交一个活动排空任务，同一连接按会话提交顺序执行，不同连接仍可并发。该 drain 不创建线程池，也不要求共享 executor 自身为单线程。
- observer 失败通知必须回到连接 EventLoop 后再进入 `ConnectionListener`。每连接 observer 待执行队列最多保留 1024 个任务，超限只拒绝当前任务并保留已排队 drain；底层执行器首次提交失败时清空队列并恢复 drain 状态。该上限仍不等于容量、长稳或故障降级已经验证。
- 重连若涉及玩家在线状态，只允许由 `coordinateReconnect` 实现向 player actor 发送消息，不允许网络线程或 remote IO 线程直接修改玩家状态。
- observer、鉴权或业务完成回调必须先投递回 EventLoop，再修改连接生命周期状态或释放 in-flight 预算。

`zero-net` 不创建业务线程池。TCP/HTTP/UDP 共用 `NettyIoResources` 的 IO 创建/关闭实现，默认每服务独占，组合根可显式注入共享组。
服务器停止时先停止接入，再关闭自身连接并终结在途写，最后释放自有组；借用组由 runtime/组合根关闭。
同一共享组中的其他服务器不受单个 server.stop 影响。IO 线程发起停止不等待自身终止，外部调用者可通过资源的 `termination()` 等待。
标准实现和可选装配的 API、关闭期限及迁移见[第三轮迁移说明](migrations/20260923-performance-third.md)。

当前预算、取消/关闭释放规则、队列观察语义和内部消息 ID 的 0.x 变化见[迁移说明](migrations/20260923-performance-plan.md)。

受管 Scheduler 先发布单次 timer 登记，再提交一次性调度。零延迟回调可早于 `schedule` 返回，但只能清除自身登记；迟到 future 不得覆盖后续重排，取消先发生时也必须取消后来附加的 future。此控制只保护句柄归属，不在 timer 上执行用户代码，不增加线程或业务锁。

## 7. 本地 World 和 Ranking 提交边界

LocalWorldService 的进入、移动及迁移步骤统一使用 entity lane，同一实体交接直到源释放才解除排他。全局 stateLock 仍保护 world/shard/entity 目录；完成异步 future 时已经退出该锁，避免继续编排阶段在锁内重入。该锁和 lane 都只属于单进程，不替代分布式 ownership。

LocalRankingService 的状态写入仍由服务锁保护，事件和指标回调在锁外同步执行。回调可以查询已提交状态，失败不会撤销提交；并发通知没有全局顺序保证。有序业务应明确选择 Actor lane 或其他串行调用边界，不在服务内部新增线程池。


## 2026-10-01 异步状态入口与受管维护

World 所有实体修改/迁移入口使用 CompletionStage，同实体在 lane 串行。状态锁只保护内存提交，事件及 metrics 锁外调用；回调仍不得等待同 lane 的后续消息。Room 发布不可变查询视图。Player 的自定义后端和 UID 解析通过显式受管远程 IO Executor 发起，异步后续 IO 也派发回该域。

`ZeroRuntimeExecutors.scheduledExecutor(role)` 只供组合根按稳定职责获取计时器，统一关闭。Kafka 时间轮注入该资源，Adapter 只取消自己的 tick。`PeriodicAsyncTask` 仅计时、单次在途，实际工作派发到非内联 remote IO 域；stop 先取消后按执行器 closeTimeout 等待，默认 3 秒。生产 Redis 写回和耐久重放使用该生命周期。

耐久提交在绑定域捕获后进入串行 IO 链；Actor/Netty 不得同步等待刷盘 future。关闭在管理线程进行，必须先关闭维护任务及服务、后关闭 Store/Executor。详细边界见 [迁移说明](migrations/20261001-audit-reliability.zh-CN.md)。

## 启动与共享调度器契约（2026-10-07）

`GameRuntime.start()` 在控制线程同步执行，健康探针最多等待配置预算，不应从 Netty EventLoop 或 Actor lane 调用。Actor lifecycle 与资源账本共享一次物理关闭责任，成功关闭后不重复调用。

Room 共享 scheduler 时只安装一次无实例状态的处理器，消息显式绑定服务实例。HTTP metadata verifier 必须及时返回 CompletionStage，服务器使用独立截止时间（默认 3 秒）处理永不完成及晚到结果。细节与迁移见 [审计收尾](migrations/20261007-full-code-audit-remediation.zh-CN.md)。

## B4 异步物理屏障（2026-10-08）

TCP 顺序入站预算包含活动 handler 与未完成响应，队列与回收由所属 EventLoop 管理。KCP 响应以 trampoline 逐帧等待本地 send 阶段，busy 保留至批次结束；执行器、handler、listener 和 respond 均在调度锁外调用。接收元数据与 KCP 算法同属一个 EventLoop，不新增线程或跨机器状态。

CacheKeyOperations 使用 JDK CompletableFuture 延迟设施完成独立观察超时，不创建线程池；已准入写入的物理完成屏障和预算保持至真实完成。完成链采用 trampoline，用户回调仍不应阻塞完成线程。Nacos 缓存短锁仅保护代际/内存，不包围 SDK IO。详见 [B4 迁移](migrations/20261008-audit-b4.zh-CN.md)。

## B5 生命周期与业务 lane（2026-10-08）

AbstractLifecycle 用短锁申请状态，doStart/doStop 锁外执行；相反过渡快速拒绝，同向请求幂等，beforeStartRequest 仍在状态锁内。runtime 控制编排保持串行，健康探针不得依赖启动控制线程推进。自有执行器先停止并等待 timer，预算耗尽后请求中断，再停止 worker；所有等待共享单调累计预算。忽略中断的回调/驱动不能安全强杀。

Room 创建回调及 scheduler 转交锁外执行，创建屏障暂存最多 4096 条命令；CREATED 完成后按 FIFO 转交，旧代命令仍受 generation 拒绝。NPC 的 spawnAsync/despawnAsync/tickAsync 在 ZoneActor.laneKey 串行，与同 zone 其他消息排序；短状态锁不跨 adapter 或通知，回调提交修改在当前命令后执行，不得等待自身 lane。Logic 请求统计在同会话属性锁内组合提交；updater 不能阻塞、递归修改或跨容器/manager 构造锁环。详见 [B5 迁移](migrations/20261008-audit-b5.zh-CN.md)。


## 2026-10-08 Frame 异步关闭

FrameMatchRuntime 的清理始终在 match lane；使用 `closeAsync()` 观察完成/失败，失败可重试，不能在当前 lane 阻塞等待。共享 ActorScheduler 在全部对局清理完成后再关闭；同步 `close()` 仅在清理已完成时正常返回。见[迁移说明](migrations/20261008-audit-followup.zh-CN.md)。

## 独立 JVM 监控（2026-10-24）

`MonitoringExecutors` 构造不启线程，独立sampler1个fixed-delay任务，HTTP至多2线程/队列16/AbortPolicy；业务不建池，HTTP不读探针或等待采样。JDK dispatcher/timer和JVM线程另计。MonitorService借用池、close永久not-ready并拒绝迟到发布；组合根对全部自有池先shutdown，再按单调累计3秒await，超时shutdownNow并报告，不能强杀native探针。HTTP连接32、header32与秒级检查的JDK全局参数只在独立入口首次HttpServer前设置，不改变通用runtime线程模型。见[迁移](migrations/20261024-monitor-generation.zh-CN.md)。

本机运维固定组合 `ops.local-v1` 的生命周期为 GM 业务/审批/CAS 准入关闭 → monitor 采样/发布/监听和执行域关闭 → GM 网络和执行域关闭。Netty 5 秒、GM 3 秒、monitor 累计 3 秒为等待预算，不是进程硬退出期限；维护 ON 不改变 monitor ready。审计与进程内状态语义沿用独立 GM。见[组合指南](guides/local-operations-generation.zh-CN.md)。
