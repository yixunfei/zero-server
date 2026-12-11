# 纯 Flutter 工具模型与接口草案

## 有主资源生成契约增量（2026-10-28）

OwnerStateRequirementUseCase 创建显式通用资源状态需求；OwnerStatePlan 对 static/Nacos 两个 profile 使用同一严格契约。RepositoryGenerationService 按计划选取完整生产源码闭包，OwnerStateProjectRenderer 输出唯一组合根、测试、配置说明、质量及来源归属。OwnerStateEditor 与 generate_owner_state.dart 均调用该链路，拒绝手改绑定路径/摘要及未知语义，不新增蓝图 schema 或第二套文件写入规则。
实际运行方法和不承诺范围见[指南](../../guides/owner-state-generation.zh-CN.md)，验收证据见[本轮记录](../../../tasks/archive/20261028-owner-routing-generation/VERIFY.md)。


## 2026-10-28 账号/房间能力装配增量

账号/房间基座允许启动 CSV 与 JVM 监控各自开关，形成四种精确合法组合。
共享 `AccountRoomFeatures` 与 `AccountRoomCompositionPlan` 决定契约、来源、生成
和验收；不得仅在 UI 放开任意混装。新 core/config-only profile 复用同一业务模板，
关闭监控不生成指标桥接或观测资产，不取得执行器/监听或监控凭据；关闭配置不读
配置根。未知或被编辑的契约继续拒绝，不删除未支持需求。
完整矩阵、默认值和切换规则见[迁移契约](../../migrations/20261028-blueprint-account-room-assembly.zh-CN.md)。

2026-10-23 运行实现补充：运行生成使用注册的 profile renderer，重新计算并核对组合计划；RepositoryGenerationService 读取用户选定的当前工作树快照后绑定受支持契约。输出包含来源 POM/许可证/摘要和受保护源码。账号配方新增双进程 PostgreSQL 账号/Redis token，未知选项与显式未映射架构仍阻断。详见 [迁移说明](../../migrations/20261023-repository-backed-generation.zh-CN.md)，不能把该固定配方覆盖范围外推到整个目录。

状态：设计讨论，不修改现有 Java API；新工具已采用版本化 JSON，并实现蓝图/catalog schema、组合计划和首批生成接口。通用 schema 扩展与更多 provider 仍按实现计划冻结，选项目录由游戏架构需求建立，目标代码实现映射后置。[返回目录](README.md)

建模依据包括[主清单](catalog-complete.zh-CN.md)、[选择关系与规则](composition-rules.zh-CN.md)、[字段字典](configuration-dictionary.zh-CN.md)、[策略](policy-decisions.zh-CN.md)和[方案配方](solution-recipes.zh-CN.md)。这些仍是人可审阅的语义清单；纯 Dart 已实现对应目录/蓝图/组合 schema 和首批代码生成接口，但未绑定的 provider 不会因接口存在而被标为完成。后续字段和规则应在同一目录模型中维护，UI 与生成器不各写一套。

选项和实现之间的组合边界见[原型创建工具组合层设计](../../planning/prototype-builder-composition-architecture.zh-CN.md)。该组合层是需求图、架构蓝图、装配图、能力契约、实现绑定和生成计划之间的唯一粘合层；UI 不直接拼接模块，现有 `zero-*` 库也不反向决定可选需求。

## 对象关系

```mermaid
flowchart TD
    P[项目蓝图] --> F[玩法流程与需求]
    P --> R[区服模型]
    P --> S[逻辑服务职责]
    S --> D[部署单元与实例组]
    S --> E[监听端点与通信链路]
    S --> A[状态与数据域]
    S --> X[执行域与任务]
    C0[业务能力选择] --> S
    S --> PL[角色放置]
    PL --> D
    D --> PL
    S --> MC[消息契约]
    MC --> E
    E --> MC
    E --> O[选项 配置 策略]
    A --> O
    X --> O
    P --> V[环境与明确覆盖]
    O --> C[规则校验与决策记录]
    C --> I[目标能力契约与实现计划]
    I --> G[Dart 工程生成与验证编排]
```

角色 ID、部署单元 ID、放置 ID、端点 ID、通信链路 ID、消息契约 ID、数据域 ID 和策略 ID 分开。多个对象可以引用同一策略模板，再显式覆盖允许的字段。业务流程约束这些对象的必要关系，例如“登录后进入选中区服”“同一房间命令路由到同一 owner”“同一状态作用域只有一个活跃写 owner”。

组合基数固定为：角色 ↔ 部署 M:N（经 placement）、角色 ↔ 执行域 1:N、消息 ↔ 角色 M:N、消息 ↔ 链路 M:N。业务能力是输入，角色束、放置、执行域、数据 owner、消息契约、链路和验收是推导结果；部署位置不携带职责。

## 领域信息模型

| 概念 | 最小职责 |
| --- | --- |
| 项目蓝图 | 项目元数据、需求/流程、对象关系、选择、环境、待确认问题和目录版本；顶层含 roles、deployments、placements、links、messageContracts、components、dataDomains、executionDomains 等列表；schemaVersion 当前为 `1.2.0` |
| 业务能力 | 稳定 ID、业务结果、适用场景、流程关系、技术细节、派生角色/数据/执行域/消息、失败语义、运行时缺口 |
| 角色放置 | 角色、部署、区域作用域、副本、状态所有权模式、epoch、是否活跃；同一作用域只允许一个活跃写 owner |
| 消息契约 | 语义 owner、生产者/消费者、语义、交付、顺序键、幂等键、期限、唯一重试 owner、死信、schema、绑定链路 |
| 选项定义 | ID、分类、标签、说明、适用作用域、选择方式、子项、配置与策略关联 |
| 配置字段 | 类型/单位、允许值与约束、默认值来源、是否必填/敏感、允许覆盖/热改范围 |
| 策略定义 | 触发条件、适用对象、正常/失败/超时/关闭行为、资源预算、对应契约 |
| 规则定义 | requires/excludes/implies、参数比较、图/循环/覆盖检查、诊断定位和修复建议 |
| 决策记录 | 候选、选择理由、用户确认状态、适用范围、未决项与后续变更影响 |
| 能力契约 | 输入输出、状态归属、执行语义、生命周期、失败、预算和契约验收 |
| 实现绑定 | 契约对应哪个 provider/模块/配方、版本、支持范围、未实现项与验证证据 |
| 生成计划 | 需求与契约追踪、文件/依赖/配置计划、未完成内容、冲突与验证命令 |
| 验证报告 | 环境、输入、资源版本、执行结果、未执行/失败范围及证据 |

规则不是任意脚本字符串。简单声明规则可数据化，复杂图校验由受控 Dart 规则实现。依赖推导需解释新增项、检测循环、支持用户拒绝；不能 silently auto-fix 改变已确认玩法。

## 结构版本与组合对象字段

当前工具结构：顶层蓝图 schema `1.2.0`，`BlueprintCodec` 接受主版本 1 的 `1.0.0`/`1.1.0`/`1.2.0` 并拒绝其他主版本；`quickStart` 扩展 `2.0.0`；目录快照版本由目录自身维护。`1.1.0` 增加 placements/messageContracts，`1.2.0` 增加 components；旧文档缺失的列表按空处理，但校验仍要求区域作用域完整（见下方诊断）。

| 对象 | 位置 | 字段与含义 |
| --- | --- | --- |
| `rolePlacement` | 顶层 `placements` | `roleRef`、`deploymentRef`、`scopeRef`（区域作用域）、`replicas`、`stateOwnerMode`（`active`/`lease`/`shard`/`readModel`/`passive`/`stateless`）、`epoch`、`active`、`failureSemantics`；全局 Actor 额外 `shardCount`、`mailbox` |
| 角色引用 | `role.attributes` | `placements`（放置 ID 列表）、`capabilities`、`executionDomainRefs`、`deploymentRef`（首个放置的兼容字段）、`stateOwnerFor`（必须列出 `ownerRef` 指向该角色的全部数据域）、`stateOwnerMode` |
| `messageContract` | 顶层 `messageContracts` | `ownerRef`、`producers`、`consumers`、`producerDeploymentRefs`、`consumerDeploymentRefs`、`semantic`、`delivery`、`orderingKey`、`idempotencyKey`、`deadlineMs`、`retryOwner`、`retryOwnerMode`、`dlq`、`schemaRef`、`linkRefs`、`unknownResult`；可靠事件额外带 `brokerComponentRef`；手写契约额外带 `manual=true`，且没有 `capabilityRef` |
| 部署 / 服务器 | `architecture.deployments` | `exposure`（外部可达/仅内部/仅本机）、`externalProtocol`、`externalPort`、`restriction`、`logicRole`、`logicRoles`、`hotUpdate`、`listeners`（`kind`/`protocol`/`port`/`exposure`/`restriction`）、`endpointRefs`，以及定位、内部传输、服务间验证、副本与资源字段 |
| 链路 | `architecture.links` | `sourceRef`/`targetRef`、`ownerRef`、`kind`（client/server/data/integration）、`sourceDeploymentRef`/`targetDeploymentRef`、`transport`、`transportOverride`（用户在编辑器里逐链路选过协议）、`security`、`exposure`、`targetPort`（链路固定的目标监听端口）、`externalClient`、`messageRefs`、成对的 `sourcePortRef`/`targetPortRef`、入口边界标记 `externalIngress`/`externalIngressRef` |
| 执行域 | `architecture.executionDomains` | `ownerRef`、`model`、`shardKey`、`mailbox`、`stateBacking`、`backpressure`、`fencing` |
| 数据域 | `architecture.dataDomains` | `ownerRef`（唯一写 owner，必须被该角色的 `stateOwnerFor` 声明）、`deploymentRef`/`deploymentRefs`、`deploymentScope`、`regionScope`、`regions`、`writeRegion`、`replication`，以及存储/缓存/写入/恢复策略；持久化数据域还应有 `componentRef` |
| 通用组件 | `architecture.components` | `kind=component`、`scope=component`、`category`、`runtime`（selfHosted/managed/external）、`deploymentRef`（仅自托管）、`port`、`security`、`health`、`dependencies`、`operationalCost`；数据域/消息/集成只写组件引用，不复制连接串或密钥 |
| 定时任务 | `architecture.tasks` | `ownerRef`、`executionDomainRef`、`deploymentRef`；热更任务额外 `targetScope`（all/selected）、`targetDeploymentRefs` |
| 配置集 | `architecture.configSets` | `ownerRef`、`deploymentRef`、`distribution`，以及发布方式 |
| 配置值 | `BlueprintDocument.configuration` | 类型化值 + 可选 `scopeRef`：指向被覆盖的区域/部署/数据域，为空表示该作用域全部对象共用的默认值 |
| 配置解析链 | `CompositionPlan.configurationScopes` | 每条路径的有序覆盖层（`scope`、`scopeRef`、`source`、`changeMode`、`allowOverride`、`rung`）与 `conflictRefs`；不保存值 |

配置解析链在应用层由 `ConfigurationScopeResolver` 生成：层级顺序是具体落位 → 对象覆盖 → 部署覆盖 → 区域覆盖 → 对象默认 → 部署默认 → 区域默认 → 工程/环境默认；`winningLayerFor(上下文)` 返回该上下文中生效的层。链只记录覆盖位置与来源，配置值仍留在 `resolvedConfiguration`（敏感值由计划渲染器抹除）。运行时分层加载与热更新生效顺序未实现，属 gap。

装配边与入口边界：装配端口由需求生成（一条需求对应一个 `CapabilityContract` 和一个 `port.<需求 ID>`），只有两侧都写入端口引用的链路才成为装配边；链路承载的消息族写在 `messageRefs`。入口角色方向且缺端口的链路标记为对外接入边界，`MESSAGE-07` 缺口会区分“外部边界”和“忘记建模端口”，语义与级别见[组合规则](composition-rules.zh-CN.md)。当前不为入口伪造 `core.ingress` 需求：`GenerationReadinessUseCase` 会把没有垂直能力的需求节点当作生成阻断，新增入口基线需求会改变已验收 room/identity profile 的门禁结论，因此保留为显式缺口。

消息契约的写入约定：`messageContract.linkRefs` 是权威方向，链路的 `messageRefs` 是反向索引。手写契约的创建、改绑和删除会同时写回两个集合（一次 `BlueprintEditing.replaceMany`），被绑定链路的索引按消息 ID 排序补齐；删除手写契约时同步移除反向引用，避免 `MESSAGE-08` 出现悬空消息。手写契约由 `message_vocabulary.dart` 的同一份语义/交付/重试 owner 词表校验，和领域校验器不各写一套允许集合。

放置的判定约定：`placement_owners.dart` 是“同一条放置”和“谁在争夺活跃写 owner”的唯一定义。`placementIdentityKey`（角色 + 部署 + 作用域）对应 `PLACEMENT-03`，`placementOwnerKey`（角色 + 作用域，仅 `active` 且 `stateOwnerMode=active`）对应 `OWNER-03`；引用缺失或空白时返回 null，交由 `PLACEMENT-02` 处理，不参与分组。领域校验器与放置对话框都调用它，冲突查询（`placementIdentityConflicts`/`placementOwnerConflicts`）是纯函数，支持排除正在编辑的放置。对话框在保存前用同一组函数拦截，避免“保存成功但立刻被阻断”，或同一标识覆盖既有放置。

状态 owner 的判定约定：`owner_validation.dart` 同时核对两个方向——角色 `stateOwnerFor` → 数据域 `ownerRef`（`OWNER-02`），以及数据域 `ownerRef` → 角色 `stateOwnerFor`（`OWNER-04`）。生成器把 `ownerRef` 同时写入数据域的 `refs`，悬空引用由 `RULE-01` 报；`OWNER-04` 只核对 owner 角色存在但未声明该域的情况，不替代引用核对。若已有别的角色声明该域，`OWNER-02` 已经报出冲突，`OWNER-04` 不再重复。生成器在形态模板与能力模板命中同一角色时合并数据域归属，保证生成结果不会带着半声明进入校验。

服务器配置的写入约定：快速开局把每台服务器的暴露方式、对外协议/端口、访问限制、职能和热更参与写进部署对象，并派生 `listeners` 与 `endpointRefs`；默认值是入口进程对外、管理面仅本机、其余仅内部，对外可达默认 `TLS+鉴权`。服务器配置在“网关+逻辑”“控制面+数据面”和“自定义拆分”下都可编辑，单进程拓扑不展示；切换拓扑保留同键节点编辑并按新拓扑补齐/移除节点。`ServerSlot.internalListeners` 保存用户显式声明的额外内部监听（协议 + 端口 + 限制），写入 `listeners` 时统一为 `kind=internal`、`exposure=仅内部`；按 `transport` 派生的自动监听只在显式监听没有覆盖该协议时追加——派生项只是“没有声明时的默认入口”，重复追加会让同一协议出现两条监听、并让端口解析取到派生值而不是用户声明值；协议或端口冲突不在生成时静默去重，仍由 `SERVER-03`/`SERVER-11` 报告。协议词表 `serverInternalTransports` 由快速开局的“内部传输”和“添加协议”共用。`server_topology.dart` 是服务器词汇与派生边的唯一定义：`ServerExposure`、`ServerRestriction`、`ServerLogicRole`、`ServerListener`、`ServerTopologyEdge`、`serverTopologyEdges()`、`serverListeners()`、`serverInternalListeners()`、`serverListenerLabel()`、`gameLogicDeployments()`；导入的蓝图即使没有生成器写回的 `kind`/`deploymentRef`，也能按角色/数据/端点的 `deploymentRef` 派生连接矩阵。`serverListenerLabel()` 是监听在界面与诊断里的统一写法（类别 + 协议:端口），端口冲突说明因此会点名具体两条监听，而不是只报监听类别。

模块组件与服务器间关系的读取约定：`server_module_topology.dart` 从现有蓝图派生 `ServerModuleComponent`/`ServerModuleGroup` 与 `ServerRelation`，不新增 schema 字段。组件按 `deploymentRef` 聚合角色/放置、数据域、任务、配置集和消息契约，消息用 `direction=produce/consume` 区分；无法解析部署的对象进入 `deploymentRef=null` 的“未归属模块”，不静默回落。关系只包含调用（`kind=server`）、消息路由（`producerDeploymentRefs` × `consumerDeploymentRefs`）、数据依赖（`kind=data`）和热更分发（`targetDeploymentRefs`），并显式排除同部署、客户端接入和外部集成；消息路由的 `linkRefs` 为空表示未绑定传输链路，不表示网络边已建立。新增对象必须保留稳定 `id`、来源 `ownerRef`/`scopeRef`、失败语义（未归属/未绑定）与验收；列表有序、只读、可能为空。

连接矩阵的写入约定：链路在生成末尾统一解析 `kind`、两端部署、传输、验证、暴露与目标端口。客户端接入的来源留空并标记 `externalClient=true`；服务器间调用取目标服务器的内部监听协议与端口；同一部署内写 `同进程调用`；数据访问与外部集成分别标成 `data`/`integration`，不进入服务器矩阵。同一目标服务器需要对不同来源使用不同协议时，在快速开局为它声明多条 `internal` 监听，再在架构编辑器的“链路协议”区逐条改链路协议；该区按目标部署分组（组头列出该目标的监听与组内链路数），组内两条以上时可用“整组设为”一次把全部服务器链路写成同一监听，写入仍是一次 `replaceObjects`，不逐条产生中间态。编辑器按目标服务器的监听解析端口并写 `transportOverride=true`，链路 `transport` 必须命中目标的一条内部监听，否则报 `SERVER-08` 缺口；协议重复报 `SERVER-11`，端口与该协议唯一监听不符报 `SERVER-12`，同协议多端口时链路未指定、或指定了不在其中的端口报 `SERVER-13`。`SERVER-13` 的消解方式是让链路固定其中一个端口：编辑器的下拉按“协议 · :端口”逐条列出目标服务器的监听，选中即写入 `targetPort`；生成器只对“协议唯一命中”的监听写端口，不做“回落到第一条内部监听”的兜底。

热更的写入约定：部署的 `hotUpdate=false` 表示该服务器不参与热更；`task.hot-update` 的 `targetScope` 只有在目标覆盖全部服务器时才是 `all`，否则是 `selected` 并逐项列出 `targetDeploymentRefs`。扩展 `quickStart.serverSlots[]` 同步记录解析后的 `exposure`、`externalProtocol`、`externalPort`、`restriction`、`logicRole`、`logicRoles`、`hotUpdate`、`listeners`，并新增 `hotUpdateTargets`；这些是生成结果的可审阅副本，权威来源仍是蓝图对象。

## 工具内接口职责

以下命名为占位，最终 Dart 签名、错误类型与同步/异步边界在选项确认后确定。

| 接口职责 | 输入 → 输出 | 效果边界 |
| --- | --- | --- |
| OptionCatalog | 目录来源/版本 → 已校验的选项定义 | 读取本地/受限远程元数据；无生成副作用 |
| BlueprintStore | 蓝图/路径 ↔ 本地文档 | 草稿、导入导出、原子保存；不包含真实密钥值 |
| SelectionResolver | 蓝图 + 目录 → 规范化选择及推导理由 | 纯 Dart 领域逻辑；不读取目标 Java 类来决定产品支持范围 |
| ConfigurationResolver | 对象选择 + 环境 → typed 值、来源、缺失与冲突 | 只解析声明字段和允许覆盖，不任意合并配置 |
| ConfigurationScopeResolver | 配置值 + 作用域对象 → 有序覆盖链、生效层与冲突 | 只推导顺序和冲突，不执行分层加载、不写值 |
| ArchitectureValidator | 规范化蓝图 → 诊断清单 | 规则/拓扑/预算/状态归属校验，无文件写入 |
| ContractPlanner | 合法蓝图 → 所需能力契约与验收 | 不以已有 provider 限制合法架构 |
| ImplementationResolver | 契约 + 实现目录 → 绑定和补全任务 | 缺实现明确可见，不能回写删除用户需求 |
| ProjectPlanner | 已确认蓝图 + 绑定 → 文件/构建/验证计划 | 可预览；明确哪些输出无法完成 |
| ProjectWriter | 固定计划 + 输出策略 → 文件结果/冲突 | Dart 写盘，路径安全、临时 staging、失败清理、用户文件保护 |
| VerificationRunner | 输出工程 + 明确任务 → 流式进度和结果 | 探测/调用 JDK/Maven 等输出工程工具链；有界日志、取消与进程清理 |

## 组合层职责接口

以下接口补齐“选择已经确认之后如何装配”的职责。它们属于纯 Dart 应用/领域边界，不能依赖 Flutter Widget、Java 进程或具体中间件：

| 接口职责 | 输入 → 输出 | 必须保持的事实 |
| --- | --- | --- |
| RequirementGraphBuilder | 需求、流程、约束 → 需求图 | 业务节点、状态 owner、验收和未决问题不能被实现库存删除 |
| ArchitectureAssembler | 需求图 + 规范化选择 → 架构蓝图/装配图 | 区服、职责、部署、端点、链路、数据域和执行域的关系可解释 |
| PortBinder | 装配端口 + 能力目录 → 端口候选绑定 | 协议、状态 owner、线程边界、资源和策略逐项匹配 |
| DependencyPlanner | 绑定 + 来源目录 → 依赖 DAG/许可证报告 | 本地、GitHub、Maven 来源、版本、摘要和 repository 可复现 |
| LifecyclePlanner | 部署节点 + 资源 → 启停/健康/排空/回滚图 | 启动拓扑、失败清理、共享资源 owner 和关闭顺序明确 |
| GapPlanner | 未绑定契约 + 诊断 → 缺口与补全任务 | 缺实现转任务，不能静默降级为相近实现或删除需求 |
| GenerationPlanBuilder | 装配图 + 依赖/生命周期/缺口 → 文件计划 | 文件 owner、来源、摘要、生成前置、验证命令和冲突状态确定 |

组合层输出必须能独立保存为版本化 JSON；同一蓝图、目录和实现版本应产生相同的规范化对象图、依赖顺序和文件计划。详细对象关系、端口绑定、Maven repository 预留、资源预算、生命周期和诊断规则见上述设计文档。

UI 调用应用用例，不直接编排依赖规则或写模板。规划/模型代码不依赖 Flutter Widget；文件系统、进程、时钟和网络由适配层注入，便于纯 Dart 测试。无需本地 HTTP 服务。

耗时解析/渲染在需要时使用 isolate；外部进程独立管理输出、失败和取消。取消不自动意味着所有文件都应删除，需按本次任务所有权处理。

## 对目标服务端的契约约束

每项能力契约除方法输入输出，还必须包含：

1. 数据与状态由谁拥有，允许在哪个执行域修改。
2. 同步/异步与阻塞边界、上下文/期限传播。
3. 创建、启动、就绪、排空、关闭与资源所有权。
4. 错误类型、重试所有者、幂等与未知结果。
5. 队列、连接、线程、内存、任务及存储预算。
6. 正向/负向验收及适配器必须提供的证据。

接口隔离按能力语义进行，不设计一个包含登录、缓存、网络和热更全部方法的万能 `ServerProvider`。重复的技术实现可共享库，业务语义不同的契约不为了 DRY 强行合并。

## 状态与门禁

| 状态维度 | 应表达的事实 |
| --- | --- |
| 设计决策 | 待讨论、已确认、明确延后、排除；用户确认具体范围 |
| 工具建模 | 可编辑/校验/保存，哪些选项尚未支持 |
| 目标实现 | 尚无实现、有适配契约、已绑定实现；不直接使用“模块存在”作通过依据 |
| 生成与验收 | 可规划、可生成、已构建、场景通过、需求验收通过；记录对象和版本 |

合理但缺实现的架构可以确认并保存，同时输出补全任务。架构冲突允许保存草稿但不能标记校验通过。是否允许导出不完整工程需用户显式选择，并列出缺口；它不能获得“原型验收通过”状态。

## 首轮契约验收

- 不安装 Java 仍能打开工具、查看全部确认目录、编辑/校验/保存蓝图、预览和执行纯文件生成。
- 同一职责可配置多监听，多链路用不同协议，多数据域使用不同保存策略。
- 同一蓝图在现有实现目录为空时仍保留完整设计，缺口可定位到契约。
- 相同蓝图、目录和实现版本产生确定性计划；UI 不持有另一套规则。
- 输出工程路径与依赖来源独立；重生成能识别用户修改并给出冲突。
- 工具直接执行输出工程任务时才需要目标工具链，失败/取消与实际执行范围可观察。

## B3a 固定钱包配方（2026-10-24）

account-wallet-mongo-replica-set-v1 已注册真实 renderer/provider，输出 wallet-ledger 合同、query/result 入口、可信 apply 端口、Mongo 事务和依赖来源。未选钱包不装配钱包协议，vendor 模块快照仍可能包含未启用钱包类。

完整字段、API 和验证边界见 [钱包迁移契约](../../migrations/20261024-wallet-ledger.zh-CN.md)。

## B3b 显式钱包投递配方（2026-10-24）

`economy.wallet.delivery` 明确绑定 `account-wallet-outbox-kafka-v1`：独立 Kafka dispatcher/非资产观察 consumer、Mongo inbox 事务、持久重试/隔离和本地审计重放；普通钱包配方不自动启动消息链。配置、来源闭包、指标/日志和 0.x 离线迁移见 [B3b 契约](../../migrations/20261024-wallet-outbox-delivery.zh-CN.md)。这不是通用数据域或所有 Kafka 候选已实现的声明。

## Redis 通用 JSON CRUD（2026-10-24）

`data-domain.redis-json-crud` 复用现有 Redis envelope store 与 JSON API；单组件 standalone 主存储、无 TTL、CAS、最后一次 operationId 回放和持久墓碑。生成服务只读 `ZERO_REDIS_URI`，缺失即失败，凭据不入蓝图/报告；混合 provider、HTTP/鉴权、HA 和 RPO/RTO 不在本阶段。详见 [迁移契约](../../migrations/20261024-generic-redis-data-domain.zh-CN.md)。


### 服务身份 HTTP 数据域切片（2026-10-24）

通用内存 JSON、PostgreSQL、MongoDB、Redis 数据域可显式绑定 `httpApiRef=zero-data-json-http` 与 `httpAuthentication=service-bearer`。引导工具的数据域页提供统一开关；所有域需为 runtime 并绑定同一存储组件，不支持与账号/房间/钱包固定配方隐式混装。默认关闭。

生成同一 `POST /v1/documents/execute` 适配层、loopback 启动入口和真实 HttpClient 验收程序。外部摘要凭据文件经 `ZERO_DOCUMENT_HTTP_AUTH_FILE` 注入，按域 × CRUD 精确授权，不包含玩家/租户所有权；不得在蓝图写 token、URI 或凭据。缺配置、未知配置及不支持的鉴权类型阻断。

执行上限 64、期限 3 秒；写开始后超时返回结果未知，实际操作退出前不归还名额。版本、CAS、最后 operationId 回放和墓碑语义不变。完整配置、错误映射、轮换和验证边界见[迁移契约](../../migrations/20261024-data-domain-http-auth.zh-CN.md)。这只完成服务身份数据域 HTTP 切片，不代表整个 AUTH/NET/API 候选族已完成。

## 网络诊断工具契约（2026-10-24）

NetworkProbeRequirementUseCase 保留原蓝图，更新诊断需求；NetworkProbePlan 和 GenerationReadinessUseCase 统一校验明确选择、协议冲突、独立范围与验收。RepositoryGenerationService 绑定 zero-net-probe、固定 NIO/JSON 源码闭包，由 NetworkProbeProjectRenderer 输出源码/报告/所有权。未知配置在 writer 前拒绝。

## UDP 诊断进展（2026-10-24）

networkProbeContractFor 根据 UDP 选择追加资源预算与失败策略；readiness 校验精确契约，report 仅在选中时声明 UDP。UI 不默认启用 UDP，也不清空原业务；混合不支持需求继续阻断。

## KCP 诊断切片（2026-10-24）

network.loopback-probe-v1 支持 TCP/WebSocket/UDP/KCP 十五种非空组合。KCP 默认关闭，启用时必须附带 TLS 服务身份控制面，短期票据只在 TLS 内传递；数据面 ChaCha20-Poly1305。外部证书/信任及 token 文件通过环境变量注入，不写入蓝图和生成报告。3 秒业务总期限，无应用重试/自动重连/回退；它不是玩家业务网络或通用公网入口。字段、资源预算、局部 ID、生成迁移及验收见 [KCP 契约](../../migrations/20261024-network-kcp-generation.zh-CN.md)。其他 codec、业务会话/重连、TLS/WSS 通用监听及 GUI 客户端继续保留候选状态。

## 认证 Kafka RPC 查询生成（2026-10-24）

RpcQueryRequirementUseCase/RpcQueryPlan 是同源需求与准入；RepositoryGenerationService 使用 rpc_query_sources 的固定闭包及 RpcQueryProjectRenderer。严格合约比对和 unsupported 拒绝先于 source IO/writer。

见 [迁移契约](../../migrations/20261024-rpc-query-generation.zh-CN.md)与 [历史RPC/配置/监控台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。

## CSV 配置工具契约（2026-10-24）

`ConfigCsvSchema` 是 UI/CLI/蓝图共用的解析边界；`ConfigCsvRequirementUseCase` 保留其他设计，仅更新本需求拥有的表；`ConfigCsvPlan` 和 readiness 精确检查独立需求、架构、策略及验收。未支持内容先于来源读取/写入阻断。

`RepositoryGenerationService` 绑定 `repository.zero-hot-update.csv-startup`，`ConfigCsvProjectRenderer` 输出 typed Java、CSV、报告和测试，`SafeProjectWriter` 执行摘要冲突保护。规范 schema、来源快照和文件所有权可互查；验收见 [配置 VERIFY](../../../tasks/archive/20261024-config-csv-generation/VERIFY.md)。

## 本机 JVM 监控切片（2026-10-24）

CLI `generate_monitor.dart <repository> <output> <schema.json>` 与Flutter共用MonitorSchema/MonitorPlan；domain原始字段守卫避免未知设计被反序列化静默丢弃。固定需求/owner/component/contract/验收/binding和来源摘要；renderer输出schema、Java/测试、观测资产与ownership，SafeProjectWriter拒绝覆盖手改。默认promtool lint两条_count gauge建议如实保留。

见[使用指南](../../guides/monitor-generation.zh-CN.md)、[迁移](../../migrations/20261024-monitor-generation.zh-CN.md)及[历史状态台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。

## 两个运维组合的质量贡献（2026-10-26）

`LocalOperationsProjectRenderer` 与 `ConfigOperationsProjectRenderer` 继续通过 `ProjectRendererPort` 和显式注册表装配，使用 `generated_project_quality.dart` 这一 infrastructure 内部贡献生成质量 POM 片段、Checkstyle/PMD 配置及 manifest 范围。`SafeProjectWriter` 维持文件摘要与冲突保护；质量文件也进入生成的 ownership 报告。

输出普通 `mvn clean verify` 保持编译/JUnit 流程（含新增 GM 契约用例）；`mvn -Pquality clean verify` 执行四质量插件，Checkstyle/PMD 包含测试源码，SpotBugs threshold/failThreshold 均为 High，检查主类。JaCoCo 全部编译源码报告与生成胶合 BUNDLE 聚合 LINE ≥60%、BRANCH ≥50% 门槛分离，check 输入限定 `group/zn/zero/prototype/**/*.class`。独立 CSV 使用共享 POM helper 时不默认附加质量 profile，以免本批边界扩散。契约与迁移见[0.x 说明](../../migrations/20261026-operations-generated-quality.zh-CN.md)。
