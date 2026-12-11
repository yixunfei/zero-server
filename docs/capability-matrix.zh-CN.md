# zeroServer 能力矩阵

当前核对（2026-11-07）：[plan027](../plans/plan027-需求驱动架构与运行闭环.md)总体未完成，productionReady=false。通用状态调用的同进程与 Kafka/PG 精确 owner、真实默认入口与纯 Mutation 替换、独立再生均有限通过。M19 自定义 Service 已用真实 Kafka/PG 验证签名父子链、异步续段、用户扩展、有界内存观察与未采样跨进程传播。原收据、owner 定位和消息传输阶段也已在独立工程复验。外部 OTLP 和有限性能仍开放。较早证据见[进度报告](reports/20261107-goal027-progress-and-continuation.zh-CN.md)。

**M26 可视化架构编辑画板**已在 Windows 从空白直接添加服务器、配置 TCP 与 PostgreSQL 状态、拖线配置同进程调用，随后拆进程并切 Kafka。外部数据库与服务内状态访问分开，画板、表单和 CLI 共用蓝图及准入。仓库外默认与用户扩展、真实运行、再生保留用户文件及拒绝覆盖受管修改均有限通过。已有双玩家房间样例已通过桌面移除房间、独立 TCP 和保留用户规则的切换。按需本地缓存通过容量、到期和服务隔离验证。通用 Nacos 发现通过真实 TCP 端点发布、查询、摘除和响应排空验证。M15 无状态 Kafka 只读重试已通过 Windows 配置和仓库外双 JVM，状态链路实际按单次运行。M17 在真实 Kafka 复核了关闭后仅释放当前实例拥有的回复主题。所选部署材料的非秘密键可从画板编辑，两份独立工程通过 TCP 身份及 Kafka 材料别名的仓库外运行、配置拒绝和再生。通用 Kafka 服务可按角色接入本机 OTLP/HTTP，CLI 与 Windows 已用官方 Collector 核对真实跨进程父子链。商业快速开局的回合制草案、正式性能和最终验收仍开放。详见 [plan027](../plans/plan027-需求驱动架构与运行闭环.md)。下列增量保留原时点。

2026-11-07 C06-C状态增量：通用Service可独立选有主持久状态，不依赖房间或游戏业务能力。共享编辑/准入/来源/预算/组合根已接线，固定服务进程的PostgreSQL状态与原响应、并发栅栏、未知收据查询、租约生命周期可运行；正式CLI单状态与混合工程原quality分别12/28通过，单状态用户纯Mutation、真实TCP/PG、回滚/重启/关闭与再生保护通过。原生从空白创建、预算错误恢复、生成及独立输出真实TCP/PG、用户纯Mutation和再生保护均有有限证据。Kafka权威owner路由、持久空间治理、完整追踪/性能及最终候选未完成。证据state-editor/result.md及唯一plan027，不扩张为全部状态/跨节点已交付。

2026-11-07增量：Netty WebSocket已接可选服务端TLS、双握手就绪/共同初始化期限与实际关闭；共享有界PKCS12预检由probe复用。服务装配新增端点安全选择、固定生成声明及所选进程材料预检，仓库外TLS TCP/WSS混合工程原quality27项有限通过。证据plan027/M04/tls-entry；CLI与实际Windows从空白生成的两份独立工程、用户扩展/再生、TLS认证/信任/名称/坏材料及关闭已通过。完整工具唯一旧Flutter文字断言修复后全Flutter286通过，末次说明另有匹配检查；见tls-entry/result.md。这不是全传输安全、跨服务装配或最终交付通过。

当前增量（2026-11-06）：[plan027](../plans/plan027-需求驱动架构与运行闭环.md)进行中。五步骤、独立边界和类型化职责已接入；六在线能力可单选/组合，原生空白town数据/推送与game六能力均已有独立运行、业务扩展、草稿/导入导出和再生成的有限证据。新文字需求计划桌面已保存导出，实际恢复案例仍待运行；单次明确职责分配与精确问题定位正在改善。共享连接准入、初始化参数接线、TLS时序、生成混合工程原quality及两容量恢复通过，短期限变化和全流程期限仍待补验。76个实际Maven条目首轮源码审计见[报告](reports/20261105-goal027-module-audit.zh-CN.md)，逐模块缺陷/性能尚未收敛。LocalRankingService为服务锁保护的线程安全同步实现，新增有界Limits已接生成；跨进程父子trace、完整策略和最终候选未完成。下方旧证据不能作为本轮通过。


2026-11-01：通用Mongo文档已显式接通TCP/WS业务工厂，当前36个精确profile；有界client、来源绑定、实际启动探测、排空及用户扩展见[指南](guides/network-mongo-data-generation.zh-CN.md)。[plan026](../plans/plan026-prototype-builder交付候选收敛.md)有限矩阵的实现/功能层与完整1266工具门禁已验；[候选说明](releases/20261101-prototype-builder-candidate.zh-CN.md)索引Windows实际两流程、源码恢复、最终封包与集中报告。本页“有实现”仍不能替代具体profile的运行证据。上一批历史见[plan025](../plans/plan025-配置先行的异步RPC与JVM监控组合.md)。

2026-11-01：异步网络RPC与CSV启动配置精确组合接通TCP/WS/双传输，caller/provider工厂借用各进程同一不可变快照；完整CSV先于Kafka/监听，原角色资源与协议保持。实际验证及边界见[plan024](../plans/plan024-异步网络RPC与CSV启动配置组合.md)。

2026-11-01：异步网络RPC与认证JVM监控精确组合接通TCP/WS/双传输，caller唯一RPC/网络、provider无业务网络，先角色预检、失败反向回滚、先排空释放RPC再关闭监控。ready仍仅JVM新鲜，不代表broker可用；旧输出/实际验证与边界见[plan023](../plans/plan023-异步网络RPC与JVM监控组合.md)。
2026-11-01：业务网络到认证Kafka只读查询精确组合接入TCP/WS/双传输，直接复用异步QueryService、唯一caller及有序关闭，provider无业务监听。原Kafka计时漂移修复涉及来源摘要，不自动升级绑定或旧归档；当前证据/边界见[plan022](../plans/plan022-业务网络接入认证RPC只读查询.md)。
2026-11-01：配置、持久业务与认证JVM监控精确组合已接入TCP/WS/双传输；完整CSV先于监听/PG，唯一快照/池/业务网络、双参数工厂与有序回滚关闭，ready保持JVM语义。实际验证与限制见[plan021](../plans/plan021-配置持久数据与监控生命周期组合.md)，不升级任意能力混装或生产就绪为已完成。
2026-11-01：持久文档业务与CSV启动配置精确组合接入TCP/WS/双传输，完整配置先于PG资源与业务工厂，类型化快照及数据API同时注入，不启用监控；当前证据和限制见[plan020](../plans/plan020-持久数据业务与CSV启动配置组合.md)。不升级任意能力混装为已完成。

2026-11-01：新增持久数据业务与JVM监控精确组合，TCP/WS/双传输复用单池PG业务与认证监控，明确ready仅JVM新鲜、统一失败回滚及先业务/池后监控关闭。范围与当前证据见[plan019](../plans/plan019-持久数据业务与JVM监控组合.md)；不升级整个provider或任意组合为已完成。

2026-11-01：业务网络与PostgreSQL文档精确组合已接入TCP/WS/双传输，复用JSON CRUD/CAS/最后操作回放/墓碑，明确单池owner、受管IO、启动探测与关闭。当前验证与限制见[plan018](../plans/plan018-业务网络与PostgreSQL文档组合.md)；不升级整个数据provider候选为已完成。

2026-11-01：新增业务网络与有界内存JSON文档精确组合，支持TCP/WS/双传输，业务工厂注入单域共享API，复用CRUD/CAS/最后操作回放/墓碑。单实例隔离、重启丢失；具体证据见[plan017](../plans/plan017-业务网络与有界内存文档组合.md)。不含外部provider、持久性、业务认证/TLS或生产容量承诺。

2026-11-01：新增业务网络与CSV启动配置精确组合，支持TCP/WS/双传输；完整加载后通过工厂向业务注入同一强类型不可变快照，配置/工厂失败不取得监听，关闭复用既有资源owner。三个仓库外quality、18组独立进程场景、用户扩展/再生成证据见[plan016](../plans/plan016-业务网络与CSV启动配置组合.md)。不含在线重载、数据/RPC/监控组合或生产容量承诺。

2026-10-31：新增TCP/WebSocket业务接入与JVM监控精确组合（TCP/WS/双传输），复用业务handler、监控及统一生命周期。三个仓库外工程quality、真实进程、用户扩展和再生成保护见[plan015](../plans/plan015-TCP与WebSocket业务监控组合.md)；无业务认证/TLS、全局连接配额或生产容量承诺。

2026-10-31：认证 Kafka 查询与 JVM 监控的精确生成组合已实现，双进程真实运行、用户扩展和再生成验证见 [plan010](../plans/plan010-认证RPC查询与JVM监控组合.md)。该组合不代表任意 profile 混装或生产 HA 已支持。

2026-10-30 整理：本页保留逐模块能力与历史证据，当前优先级仅见[主路线](planning/prototype-roadmap.zh-CN.md)。本轮验证见[VERIFY](../tasks/archive/20261030-scaffold-realignment/VERIFY.md)。房间恢复仍未完整接通生成生产链路，不能按局部测试标为已交付；通用任意组合仍未实现。

2026-10-18 的产品转向记录是历史起点。当前工具为 `tools/prototype-builder` 的 Flutter/Dart 实现；[引导工具候选目录](prototype/options/README.md)负责表达选项，精确运行范围由[生成契约](prototype/generation-contract.zh-CN.md)定义，目录存在不代表运行能力。

## 引导工具交付状态（2026-11-01，plan026候选冻结）

| 交付环节 | 当前状态 | 边界 |
| --- | --- | --- |
| 分层与共享规则 | 已验，完整15步/1266工具测试通过 | domain/catalog/application/infrastructure与Flutter/CLI共享准入、计划及来源规则 |
| 需求、架构与蓝图 | 已验实际桌面与共享测试 | 18步建模、需求保留、schema与引用、独立草稿；未实现的目录候选保留缺口 |
| 方案、诊断与计划资料包 | 已验，实际plan-only无Java | 精确支持/拒绝，不把资料包描述成运行工程 |
| 独立Java运行工程 | 36个精确profile/55样本角色有分层实证 | 生成、构建、真实provider、用户扩展与保护分别记录；不承诺任意混装 |
| Windows及源码交付候选 | Windows最终两流程及新缓存源码预验通过 | 最终源码包新目录使用、样本包及资源结果以[候选说明](releases/20261101-prototype-builder-candidate.zh-CN.md)所指集中报告/摘要为准 |

下方模块条目保留各自盘点范围与证据日期。本轮没有重新验收全部运行时，也未提升 `productionReady`。

本文用于 `0.1.2-SNAPSHOT`。2026-10-14 增量核对玩家异步链路、保存配方、NPC、World/Ranking、缓存选项与公开示例；其余条目沿用各自标注的盘点日期。状态只描述当前仓库代码与测试，不等同于生产容量或稳定性承诺；`productionReady=false`。

2026-10-14：D01–D08 已修复；Java 生成 Async BO/类型化帧端点、可信请求范围到 Actor/第二跳 signed RPC、玩家档案具名 Repository 与 Actor 周期保存已验证。每日奖励 local/认证 TCP 使用同一 BO，真实 PostgreSQL runtime 重建后恢复库存并重放待通知。取消只影响交付，通知至少一次，跨进程玩家 owner 恢复尚未贯通；详见[本轮报告](reports/20261014-product-goal-remediation.zh-CN.md)。

2026-09-28 报告核实补充：TCP 默认工厂要求显式 production lifecycle；Redis 本地实现仅可通过显式 prototype 入口使用；Nacos/Kafka 已有真实 adapter 但外部集群证据仍需项目提供。KCP 后续在本分支补齐服务端接入闭环，见 [KCP 迁移与验证](migrations/20260928-kcp-support.md)；普通 UDP 的可靠性、跨节点 replay、可靠房间事件日志和跨进程 world ownership 仍是明确缺口。其他逐项源码、证据见[报告核实迁移说明](migrations/20260928-report-audit-remediation.md)。

2026-09-30 灵活性增量：`zero-ownership` 提供与业务类型无关的 ownership lease/epoch fencing、可选 owner 路由、状态版本 CAS、requestId 幂等、带 checkpoint 元数据的可恢复迁移状态和有界容量预算；独立可选的 `zero-ownership-postgresql` 已通过隔离 PostgreSQL 单实例双 JVM 外部测试。World/Room 只是可选下游消费示例；Kafka、Nacos、监控和数据库复制集故障转移仍需应用显式选择/实现 Adapter 并单独验证，`productionReady=false`。

2026-09-26 增量复核了全仓质量基线、Production 按需装配与 `local + net` 入口，见[质量报告](reports/quality-baseline-20260926.zh-CN.md)。其余能力条目沿用上述盘点日期，不表示本轮逐项重新验收。

## 状态定义

| 状态 | 定义 |
| --- | --- |
| `implemented` | 已有运行时实现和自动测试，可用于当前声明范围 |
| `minimum-slice` | 已实现最小语义与 focused tests，但生产范围仍有限 |
| `prototype` | 可在本地示例/脚手架中运行，公共契约尚未冻结 |
| `design-boundary` | 已有 SPI 或设计文档，完整实现尚未交付 |
| `not-proven` | 没有足够证据，禁止对外承诺 |

## 核心运行时

| 能力 | 状态 | 已有 | 主要缺口 |
| --- | --- | --- | --- |
| 生命周期与配置 | implemented | 状态、启动/停止、逆序回滚、配置快照、外部 properties、SPI | 集群配置发布与完整动态治理 |
| ErrorCode/异常 | implemented | 分类 ErrorCode、统一异常、错误日志绑定 | 业务项目仍需定义自己的稳定错误码空间 |
| 事件总线 | implemented | 优先级、拦截器、失败后继续派发并汇总异常、有界内存死信、TraceId；默认不自动重试 | 分布式事件总线、持久死信和全局顺序 |
| Actor 调度 | implemented | lane、同 lane 串行、跨 lane 并行、外部执行器 | 集群再平衡、迁移、持久邮箱和容量结论 |
| 跨进程 ownership 与迁移恢复 | minimum-slice | 可选 `zero-ownership` 通用 lease/epoch fencing、generation、owner 路由、状态 CAS/requestId 幂等、checkpoint 元数据、恢复入口与容量预算；可选 PostgreSQL Adapter 经真实单实例双 JVM 集成测试 | 多数据库节点故障转移、消息通知编排、跨机房、业务状态 codec/快照策略、生产容量和长稳未证明 |
| 受管 Scheduler | minimum-slice | once、fixed-delay、fixed-rate、取消、失败策略、观察器 | cron、持久任务、集群唯一执行、生产高频 tick |

## 协议、网络与 RPC

| 能力 | 状态 | 已有 | 主要缺口 |
| --- | --- | --- | --- |
| Zero Binary Protocol | implemented | Reader/Writer、Buffer、Frame、nullable、集合、注册表 | 完整跨版本演进工具和更多语言性能证据 |
| 协议 DSL/Codegen | implemented | Java/C#/TypeScript/GDScript、DTO/Codec/EventBO/Dispatcher/ErrorCode/测试/文档 | 更多 IDE 集成、正式制品发布和兼容 diff 工具 |
| Netty TCP/UDP/HTTP/WebSocket | minimum-slice | 最小服务器、连接、Frame 桥、TCP 粘包拆包；WebSocket 握手、路径校验、分片聚合、帧预算、异步失败和关闭回收 | 认证、TLS、完整网关、容量和长稳证据 |
| JSON 应用协议 | minimum-slice | 独立 `zero-protocol-json` Gson adapter；`.si` codec 注解、JSON codec、同步/异步 handler 与 dispatcher 映射；local WebSocket/TCP 组合可生成并构建 | 外部格式兼容、生产体积、跨语言互通和容量证据 |
| Protobuf 生成工程 | minimum-slice | local 版本化 .proto、固定 protoc、Java/C# DTO/descriptor、业务映射与 TCP 回包 | C# 运行互通、协议演进和其他业务模板映射 |
| 多进程生成工程 | minimum-slice | 角色/拓扑/adapter 契约及双/三 JVM 本地验证 | 应用装配真实 RPC/discovery/ownership 与跨服业务，不声称生产故障接管 |
| KCP Adapter | minimum-slice | java-Kcp 可靠收发、五场景预设、受管 Java 客户端/恢复、可选 runtime 配置/监控、TLS 授权、背压、弱网矩阵和独立示例 | 公网容量/长稳、多语言客户端、加密 UDP、NAT 漂移、跨节点会话恢复 |
| 生产 TCP 生命周期 | minimum-slice | 状态机、握手、异步鉴权端口、显式心跳检查、预算、可注入限流/安全链/重连/observer | observer 队列容量、容量/长稳证据；账号鉴权、玩家限流与网关防护属于按需策略，不强制提供默认实现 |
| RPC 抽象 | implemented | request/response、oneway、broadcast、代理、路由、超时 | 完整重试策略、流式 RPC、跨集群治理 |
| Kafka RPC | minimum-slice | producer/consumer、reply、pending、超时轮、资源回收、遥测 SPI | 完整重平衡、跨机房、故障注入、容量和长稳 |
| Nacos discovery | minimum-slice | 注册、查询、订阅、健康更新、RPC metadata | Nacos 集群/鉴权规模验证、订阅背压和灾备 |

## 游戏业务

| 能力 | 状态 | 已有 | 主要缺口 |
| --- | --- | --- | --- |
| 游戏执行域 | implemented | RequestExecution 可信身份/trace/deadline/取消、ContextualActorScheduler、类型化 ActorRequestExecutor；真实 Actor 到 signed RPC 回归 | 任意业务自建异步回调需显式恢复 scope，正式多项目业务模块规范仍需实践验证 |
| Player | prototype | 登录、会话、加载、查询、Repository/Cache 接入 | 真实鉴权、断线恢复、跨服迁移、在线数据长稳 |
| Scene | prototype | 进入、移动、离开、实体状态和快照 | AOI、广播、tick、跨场景/跨服迁移 |
| Room | minimum-slice | `zero-room` 本地内存房间、容量、幂等、重连窗口、快照与统计；状态写入绑定 room lane | 生产持久化、跨服、匹配、容量与长稳未证明 |
| AOI/状态同步 | minimum-slice | `zero-aoi` 单 owner 内存 AOI、可见性事件、`zero-state-sync` snapshot/delta baseline 校验、focused tests、local example 与 capacity marker；生产就绪为 false | 广播扇出、跨服迁移、带宽/容量压测、协议冻结与长稳未证明 |
| 帧同步 | minimum-slice | `zero-frame-sync` 固定帧 runtime、输入幂等与迟到策略、focused tests、`examples/frame-sync` 本地示例、广播顺序和容量边界；生产就绪为 false | rollback/回放、确定性跨端验证、真实传输、生产容量与长稳 |
| NPC tick | minimum-slice | `zero-npc` Actor-owned zone 生命周期、bounded tick budget、行为失败隔离、focused tests、local example 与容量边界；生产就绪为 false | 完整行为树/寻路/战斗 AI、持久化、跨服、生产容量与长稳 |
| 排行榜/赛季 | minimum-slice | `zero-ranking` Actor-lane-owned 本地榜单、显式 `SET/MAX/ADD` 合并、稳定排序、有界 Top、赛季状态机、快照与幂等结算；生产就绪为 false | Redis sorted set、跨服榜、奖励资产发放、持久化归档、补偿、生产容量与长稳 |
| 开放世界分片 | minimum-slice | `zero-world` 本地 world/shard、实体归属、迁移状态机、不可变快照和幂等测试；可选 `zero-ownership` 提供通用 resource/generation/epoch fencing、迁移记录与容量预算绑定 | 真实跨进程 Adapter、可靠交接、数据库/消息故障转移、再平衡和生产容量 |

## 数据与缓存

| 能力 | 状态 | 已有 | 主要缺口 |
| --- | --- | --- | --- |
| Repository/DataService | implemented | CRUD、分页、版本、mapping、envelope、本地实现 | 完整 dirty tracking、批量和事务抽象 |
| MongoDB Adapter | minimum-slice | envelope store、driver timeout、健康检查、安全文本 | 集群/分片、批量、网络分区和长稳 |
| Redis Data Adapter | minimum-slice | snapshot、追加日志、真实 Redis store、超时和健康 | Redis Cluster、恢复演练、磁盘日志生产治理 |
| PostgreSQL Adapter | minimum-slice | envelope table、连接 timeout、健康检查 | 连接池策略、迁移、批量和关系模型工具 |
| L1/L2 Cache | implemented | cache-aside、single-flight、负缓存、版本、Redis L2、统计 | 热点倾斜、集群失效、网络分区和容量 |
| Actor 在线状态保存 | minimum-slice | 不可变 BoundPersistentEntity、脏代际、lane 快照与成功版本确认、确认失败重试、完成感知周期 flush 与关闭排空 | 接受内存更新不等于耐久确认；回调须幂等；自定义取消阻塞与进程宕机恢复需应用另行验证 |
| 玩家奖励可靠通知配方 | minimum-slice | 单聚合库存/领取日期/待通知 CAS，稳定事件 ID、受管分页重放；认证 TCP 及 PostgreSQL runtime 重建回归 | 至少一次，消费者去重；未实现分布式 outbox claim 或跨进程 owner 恢复 |

## 运营与可观测性

| 能力 | 状态 | 已有 | 主要缺口 |
| --- | --- | --- | --- |
| 结构化日志 | minimum-slice | 固定字段、Appender/Sink 隔离、双安全门、脱敏、ErrorCode | 生产 file/Kafka Sink、批量、背压、重试和归档 |
| 指标/告警 | minimum-slice | 内存注册表、低基数约束、Prometheus 文本、JDK 嵌入式 HTTP Endpoint（显式 bind/stop、`/metrics`、`/health`）和规则 | 认证/TLS、远程写、真实告警通道和容量 |
| GM DSL/审计 | minimum-slice | 命令、dry-run、授权/CIDR/审批事实门控、标准入口、审计查询/幂等/break-glass 端口及内存实现；独立 `zero-gm-rest` 请求处理适配 | 真实 HTTP 监听/身份、Kafka RPC 接线、持久 RBAC/审批/审计/幂等和解析失败全链路审计 |
| 入口安全 | minimum-slice | `zero-security` 认证/重放/TLS 材料/可信来源契约；TCP 安全策略和上下文传播 | 真实证书装载与轮换、全传输安全接线、分布式限流和公网验证 |
| Adapter 恢复 | minimum-slice | `RuntimeAdapterHealth/Recovery/Budget`、状态机、有界恢复编排和注入测试 | 各真实驱动的周期健康、连接重建、恢复对账和故障演练 |
| CSV 配置热更 | minimum-slice | 解析、校验、不可变快照、原子替换、失败保旧、WatchService | 多文件事务、远程发布、审批、集群同步 |
| 活动 ClassLoader 热更 | minimum-slice | 独立 JAR 加载/替换/关闭、失败补偿、入口来源检查及可注入信任策略 | 制品签名服务、发布平台、持久历史、集群协调 |
| 受管 CGLIB 修复 | minimum-slice | 受管对象边界、结构变化拒绝、审批/备份/审计端口及失败恢复编排 | 实际代理引擎、持久备份与审计需应用绑定 |
| 远程配置 | minimum-slice | 单 key provider、订阅、超时隔离、失败保留/禁用和关闭 | provider 传输/认证、版本顺序和业务发布 |
| 集群配置发布 | minimum-slice | prepare/apply/完整逆序补偿、有界幂等历史与异常保留 | 节点 transport 硬超时、持久历史、网络分区一致性 |
| OIDC | minimum-slice | issuer/audience/nonce/state/时间约束、token verifier 端口与默认拒绝 | 真实 HTTP/密钥/签名 verifier、受信 state 存储及业务会话 |
| Trace 导出 | minimum-slice | context/span、传播、OTLP transport 端口及可观察异步导出结果 | 实际 OTLP transport、全链路埋点、容量与告警 |

## Starter 与部署

| 能力 | 状态 | 已有 | 主要缺口 |
| --- | --- | --- | --- |
| 阶段 0 本地开箱验收 | implemented | quick/full 统一入口、确定性摘要、独立日志、首错停止、示例与七类脚手架黑盒验证 | 不覆盖真实中间件、容量、长稳或生产就绪 |
| 本地 Starter | implemented | 无 Docker 默认装配、Builder 覆盖、执行域、诊断、生命周期；`ZeroServerTcpApplication` 管理显式 TCP 启停；local 模板消费 players Repository 并返回生成 loginResult/sceneResult，真实 TCP 测试通过 | local 模板固定 UID、仅 loopback；正式认证、安全策略与容量需应用落实，认证示例见 business-slice |
| Production Starter | minimum-slice | 按需显式 Adapter 选择、严格 selector、必填配置、启动健康/预算、逆序资源事务、安全异常；外部组件失败禁止本地回退 | 未启用的能力可使用本地实现，项目必须显式选择需要的持久/分布式能力；周期健康、自动恢复、完整熔断、硬 wall-clock 取消 |
| 模块化运行时装配 | minimum-slice | 中立 `zero-runtime`、显式 catalog/preset/profile、typed config、最小依赖图、事务回滚、独立 assembly/startup deadline、启动健康、single-use、安全诊断、共享能力模型、Local Starter 与生成器迁移；Kafka RPC、MongoDB data、Redis shared resource/data/cache、PostgreSQL data、Nacos discovery/RPC resolver 和 network lifecycle provider 已正式接入；Production 门面直接实现 `GameRuntime` | 周期健康、自动恢复、每组件独立预算、完整 production policy 和真实中间件故障验证仍待后续阶段 |
| Docker/编排 | minimum-slice | `deploy/docker-compose.yml` 提供可运行的 Compose 基线：环境变量、非 root、只读根文件系统、healthcheck、内部网络、资源上限、可选 Redis/PostgreSQL 和 secret 路径占位 | app 镜像必须由项目提供；不含 TLS/WAF/DDoS、滚动发布、自动恢复、跨主机灾备、容量或生产就绪证明 |
| 备份与恢复流程 | design-boundary | 提供中文部署基线和备份恢复 Runbook 模板，覆盖 PostgreSQL/Redis 边界、外部依赖、校验与恢复演练清单 | 各项目仍需实现并演练实际备份、PITR、RPO/RTO、加密保留、权限和灾备方案 |

## 性能证据

| 方向 | 状态 | 证据 |
| --- | --- | --- |
| 协议 Codec | implemented | Java 21 下 zero-proto/Protobuf/FlatBuffers 同 DTO 横向微基准 |
| 日志/指标/脱敏/observer | implemented | opt-in `zero-benchmarks` JMH 1.37 |
| Actor、Net Frame、RPC Pending、Repository、Cache、Scene | not-proven | 有实现和测试基础，没有可承诺的隔离容量结果 |
| 生产容量、p99、长稳、SLA | not-proven | 当前禁止宣称 |

这些基准为指定版本和环境下的历史证据，不是本轮重测。完整数字和方法见[性能设计与基准](operations/performance.zh-CN.md)。

## 最近交付与验证边界

- 2026-09-26：全仓质量与本地集成构建通过，修复 production 过度限制 LOCAL 造成的装配阻塞；新生成 `local + net` 完成编译、测试与真实 TCP 回显，见[质量报告](reports/quality-baseline-20260926.zh-CN.md)。
- 2026-09-18 报告中的 net 生成装配编译错误已于 9 月 23 日修复，见[依赖与入口修复记录](migrations/20260923-dependency-upgrades.md)。默认业务模板与 `local + net` 仍分别验收，TCP 回显不代表生产安全链完整。

- 脚手架已有 ownership manifest、plan/diff、升级事务与回滚；流程见[迁移说明](migrations/20260914-scaffold-ownership-manifest.md)。
- Kafka 中心—逻辑三模块及双 JVM 脚本在 2026-10-14 补齐签验，真实 broker 注册、三次调用、注销及退出通过。历史 blocked 记录仍保留，当前证据见[本轮报告](reports/20261014-product-goal-remediation.zh-CN.md)，不外推为集群故障或容量证明。
- 缓存、事件、持久化、帧同步、房间、状态同步、榜单、AOI、协议和 RPC 的 9 月 17 日修复已在当前工作区实现，行为变化见[修复迁移说明](migrations/20260917-bug-report-verification.md)。
- 平台 gate 的历史 CI job 结论与 artifact 内容审查分开记录，见[平台验证说明](migrations/20260915-platform-and-production-gates.md)；不推定后续代码已通过三平台验证。

## 使用判断

- 适合：学习框架设计、构建本地游戏原型、验证事件/Actor/协议/代码生成、作为自有项目的二次开发底座。
- 谨慎：用 minimum-slice Adapter 进入受控测试环境，必须补齐项目自己的安全、监控、容量和故障验证。
- 不建议：未经专项工程化和压测直接承载公网生产流量，或把当前 SNAPSHOT 当作稳定兼容发行版。
