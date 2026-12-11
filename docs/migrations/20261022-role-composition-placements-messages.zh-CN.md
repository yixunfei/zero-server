# 服务端职责组合、放置矩阵与消息治理（2026-10-22）

状态：工具层已实现（设计对象与派生），运行时未实现。适用 `tools/prototype-builder`。父任务：[服务端职责组合、放置矩阵与消息治理](../../tasks/active/20261021-login-realm-admin-topology/PLAN.md)。

## 摘要

快速开局从“服务器定位决定职责”改为“业务能力决定职责，部署位置只是承载”。用户先选择业务能力（全局用户 Actor、匹配、房间分配、协调、排行、世界 Boss、管理运营、发行渠道等），工具再派生角色、放置、执行域、数据 owner、消息契约、链路和验收。

中心、登录、核心节点不再携带固定职责：空白中心合法，不生成 `role.center`、`link.center` 或 `ROLE.COORDINATION`。

## 用户可见变化

- 快速开局新增“中心职责与业务能力”选择，提供空白中心、全局 Actor、匹配与房间分配、协调、全局信息、混合六个预设，并允许逐项覆盖。
- 每个能力选中后在卡片内展开技术细节：场景、流程关系、消息族（语义/交付/重试 owner）、失败语义、运行时缺口和将派生的角色/数据域/执行域。
- 房间状态默认归游戏服；放到中心是显式高级选择，界面显示容量与故障代价。
- 全局 Actor 默认 `mailbox=persistent`、`shardKey=userId`、`stateBacking=snapshotLog`、`backpressure=bounded`、`fencing=lease+epoch`；原型运行时可以把持久 mailbox 映射到内存队列，但设计语义不变。
- 发行渠道（`channel.adapter`、`data.channelMap`、`DIST.CHANNEL` 族）与游戏内频道 `REALM.CHANNEL` 保持分栏，不共用开关。
- 架构总览按“角色/能力 + 放置 + 执行域 + 数据 owner + 消息契约 + 验收”判断覆盖；空白中心不再被误报为协调覆盖。

## 结构变化

| 对象 | 变化 |
| --- | --- |
| `BlueprintDocument.schemaVersion` | `1.0.0` → `1.1.0`（主版本仍为 1；旧 1.0.0 蓝图可读，缺少的新列表按空列表处理） |
| `ScopeKind` | 追加 `placement`、`message`；旧枚举值不变 |
| `ArchitectureBlueprint` | 新增顶层 `placements`、`messageContracts` |
| `Role` 属性 | 新增 `archetype`、`stateOwnerFor`、`stateOwnerMode`；`placements` 改为引用顶层放置 ID；`deploymentRef` 保留为首个放置的兼容字段 |
| `rolePlacement` 对象 | `id=placement.<role>.<deployment>.<scope>`；属性 `roleRef`、`deploymentRef`、`scopeRef`、`replicas`、`stateOwnerMode`、`epoch`、`active` |
| `messageContract` 对象 | `id=message.<family>`；属性 `ownerRef`、`producers`、`consumers`、`semantic`、`delivery`、`orderingKey`、`idempotencyKey`、`deadlineMs`、`retryOwner`、`retryOwnerMode`、`dlq`、`schemaRef`、`linkRefs` |
| 执行域属性 | 新增 `model`（singleThreadMailbox/workerPool/eventLoop/scheduler/virtualThread）、`shardKey`、`mailbox`、`stateBacking`、`backpressure`、`fencing` |
| 链路属性 | 承载消息的链路新增 `messageRefs`；`COMM.SEMANTIC` 只对没有消息契约的链路生成 |
| 目录 | 新增 `ROLE.CAPABILITY`、`ROLE.PLACEMENT`、`COMM.MESSAGE.SEMANTIC`、`COMM.MESSAGE.DELIVERY`、`COMM.MESSAGE.GOVERNANCE`、`DIST.CHANNEL`、`DIST.CHANNEL.VISIBILITY`、`DIST.CHANNEL.ACCOUNT`；目录选项 183 → 191；目录版本 `2026.10.22.2` |
| `quickStart` 扩展 | `1.1.0` → `2.0.0`（新增 `capabilities`、`roomStateOwner`、`actorShardCount`、`persistentActorMailbox`、`placementCount`、`messageContracts`） |

## 破坏性边界

- `quickStart` 2.0.0 **不承诺导入 1.1.0**（已确认）。旧扩展字段只作为历史记录；重新生成后写入 2.0.0。
- 顶层蓝图 schema 仍为 1.x：`BlueprintCodec` 接受 1.0.0 与 1.1.0，拒绝其他主版本。1.0.0 文档重新生成后写成 1.1.0。
- 旧蓝图里的 `role.deploymentRef` 继续可读；新生成物同时写 `placements`。两者不一致时以顶层放置为准并报 `PLACEMENT-04`。
- 已验收的 room/identity profile 协议与 Java 输出未改；`GenerationReadinessUseCase` 门禁未改。

## 迁移步骤

1. 读取旧蓝图：`BlueprintCodec().decode(...)` 仍接受 1.0.0；`architecture.placements` 与 `messageContracts` 为空。
2. 旧中心语义：不自动补 `role.center` 或协调职责。需要协调/全局能力的项目，在快速开局中显式选择能力，或手工添加角色与放置。
3. 旧 `deploymentRef`：保留；新增顶层放置后，把角色 `placements` 改为放置 ID，并同步 `deployment.roleRefs`。
4. 旧链路：承载消息时补 `messageRefs` 和消息契约；没有消息契约的链路继续使用 `COMM.SEMANTIC`。
5. 手工迁移后用 `BlueprintValidator` 或组合层检查阻断项：`PLACEMENT-02..05`、`OWNER-02/03/04`、`MESSAGE-02..06`。

## 本轮增量（同一 schema 1.1.0，不升版本）

同一任务后续补了消息路由、区域作用域和配置覆盖；这些是 1.1.0 内的增量属性，不改变顶层 schema 版本，也不承诺旧 `quickStart` 导入迁移。

| 对象 | 增量 |
| --- | --- |
| 链路 | 新增 `sourcePortRef`/`targetPortRef`（仅两侧端点都有契约端口时写入）；链路按消息端点派生，一条链路只表达一个方向；自环消息落在 `link.<角色>-local`；入口方向缺端口的链路写 `externalIngress=true` 与 `externalIngressRef=<入口角色>`，表示客户端接入属于外部边界 |
| 数据域 | 新增 `regionScope`（`regional`/`global`）、`regions`（这份数据出现的区域）、`writeRegion`（`global` 时必须是覆盖区域之一；`regional` 写 `per-region`）、`replication`；多区域部署下新增 `replication` |
| `ConfigValue` | 新增可选 `scopeRef`：指向覆盖的区域/部署/数据域；为空表示该作用域全部对象共用的默认值 |
| 计划 | 新增 `configurationScopes`：每条配置路径从具体到全局的覆盖层与 `conflictRefs`，不保存值 |
| 诊断 | 新增 `PLACEMENT-07`（内联放置不一致）、`REGION-01/02/03`（区域作用域）、`CONFIG-01`（覆盖对象不存在）、`CONFIG-02`（同一覆盖位置两个值）、`CONFIG-03`（覆盖对象作用域不符）、`CONFIG-04`（多实例作用域未写覆盖对象，缺口）、`CONFIG-05`（同层无法排序的覆盖） |
| 部署 / 服务器 | 新增 `exposure`（外部可达/仅内部/仅本机）、`externalProtocol`、`externalPort`、`restriction`、`logicRole`、`logicRoles`、`hotUpdate`、`listeners`（`kind`/`protocol`/`port`/`exposure`/`restriction`）、`endpointRefs`；对外可达且有职责时另有对外端点 |
| 模块归属 | 数据域、任务、配置集新增 `deploymentRef`（数据域另有 `deploymentRefs`/`deploymentScope`）；消息契约新增 `producerDeploymentRefs`/`consumerDeploymentRefs`；热更任务新增 `targetScope`/`targetDeploymentRefs` |
| 链路 | 新增 `kind`（client/server/data/integration）、`sourceDeploymentRef`/`targetDeploymentRef`、`transport`、`security`、`exposure`、`targetPort`、`externalClient`；`quickStart` 新增 `hotUpdateTargets`，`serverSlots[]` 记录解析后的服务器配置 |
| 诊断（服务器） | 新增 `SERVER-01`（暴露与监听矛盾/缺少外部监听）、`SERVER-02`（外部监听无访问限制）、`SERVER-03`（同服务器端口冲突）、`SERVER-04`（模块引用不存在的服务器）、`SERVER-05`（传输与两端部署矛盾）、`SERVER-06`（热更目标不一致）、`SERVER-07`（无游戏逻辑服务器，缺口）、`SERVER-08`（链路传输/验证缺失或目标无对应监听，缺口）、`SERVER-09`（无职能，缺口）、`SERVER-10`（对外但无职责，缺口）、`SERVER-11`（同协议多条内部监听，端口不确定，缺口）、`SERVER-12`（链路端口与该协议监听不一致，缺口）、`SERVER-13`（链路未锁定同协议多监听中的端口，缺口） |
| 链路（逐链路协议） | 新增 `transportOverride`：用户在“链路协议”区显式选择过协议；`targetPort` 按目标服务器该协议的内部监听解析 |
| 快速开局槽位 | `ServerSlot.internalListeners`：显式声明的额外内部监听，与按 `transport` 派生的自动监听合并后写入部署 `listeners` |

缺失属性的实际后果（按当前校验器的行为，不要按“向后兼容”理解）：

- 数据域没有 `regionScope` 时按 `global` 处理，但 `regions` 为空、`regions` 含未知区域、`global` 缺 `writeRegion`、或写区域不在 `regions` 内仍会报 `REGION-01` 阻断。旧 `1.0.0` 蓝图可以解码，但只要它带数据域又没有区域声明，校验就会阻断；补齐区域声明后才算设计闭合。
- 链路没有端口时不会被补造，由 `MESSAGE-07` 缺口表达；入口角色方向的边额外标记 `externalIngress`，缺口文案区分“外部接入边界”和“缺少契约端口”，两者都不阻断设计，都不进入装配图。
- 配置没有 `scopeRef` 时按该作用域全部对象共用的默认值处理；工具生成从具体到全局的覆盖链（`configurationScopes`），并校验同一覆盖位置的两个不同值（`CONFIG-02`）、覆盖对象作用域不符（`CONFIG-03`）、多实例作用域未写覆盖对象（`CONFIG-04` 缺口）、同层无法排序的覆盖（`CONFIG-05`）。运行时按区域/部署分层加载、热更新生效顺序与缓存回退仍未实现，属 gap，不要假设运行时会自动回落。
- 旧蓝图没有服务器字段时，`exposure`/`logicRoles`/`listeners` 缺失不会凭空补出服务器诊断；但链路一旦缺少 `transport`，会报 `SERVER-08` 缺口（不阻断）。旧蓝图不因新增服务器字段被阻断，也不会被自动补全为“对外可达”或“游戏逻辑服务器”。
- 旧蓝图的数据域/任务/配置集没有 `deploymentRef` 时按“未声明所属服务器”处理，不阻断草稿；但导入后不能在“模块跑在哪台服务器”上声称闭合，需补 `deploymentRef` 或重新生成。
- 链路没有 `transportOverride` 时按生成器解析的协议处理，不补造“用户已选择”的事实；同一服务器声明多条同协议内部监听时，链路必须写 `targetPort` 锁定其中一条，未锁定、或锁定值不在其中报 `SERVER-13` 缺口；链路 `targetPort` 与该协议唯一监听不一致时报 `SERVER-12` 缺口。生成器不再回落到第一条内部监听，协议对不上时不写端口并交由 `SERVER-08` 报缺口。三者都不阻断生成，但不能据此宣称连接矩阵已闭合。
- 同一服务器上任意两条监听占用同一端口都报 `SERVER-03` 阻断，**不区分监听类别**：旧蓝图或手写配置里两条同类内部监听（例如 `内部 gRPC:10000` 与 `内部 HTTP/REST:10000`）此前静默通过，现在会被阻断，必须改端口。快速开局生成的蓝图端口本就唯一，不受影响；快速开局“添加协议”对话框仍会直接拒绝重复端口。

## 区域作用域修正（2026-10-22，重新生成后生效）

- 全局数据域的 `regions` 从“只列写区域”改为“这份数据出现的全部区域”。多区域快速开局重新生成后，`data.account`/`data.audit` 一类全局数据域的 `regions` 会从 `['realm.primary']` 变成两个区域；`writeRegion` 仍是 `realm.primary`，`replication` 仍声明只读副本。之前的值让同一对象自相矛盾：既有只读副本，又声明数据只存在于写区域。
- `REGION-01` 收紧：`global` 的 `writeRegion` 必须属于该数据域的 `regions`。手写或旧蓝图里“写区域不在覆盖区域内”的声明现在被阻断，需要补覆盖或改写区域。
- 放置与部署的区域列表改为唯一来源（容量模型）。生成结果不变，但区域数量变化时不会再出现“部署覆盖两个区域、放置只生成一个区域”的分叉。
- 新增“数据与持久化”步骤的“数据域区域作用域”编辑区：区域作用域、覆盖区域、写区域与复制策略可在界面修改，写回同一批数据域属性；从 `regional` 切到 `global` 时清掉非真实区域的 `writeRegion`，不会默认编造一个写区域。

## 状态 owner 声明修正（2026-10-22，重新生成后生效）

- 形态模板与能力模板共同归属同一角色时，`stateOwnerFor` 现在合并两边，不再因为能力已经声明了 `data.session` 就漏掉形态模板的 `data.account`。默认身份蓝图重新生成后，`role.auth.stateOwnerFor` 从 `['data.session']` 变为 `['data.session', 'data.account']`；`data.account` 的写 owner 不再只存在于数据域一侧。
- 新增 `OWNER-04` 阻断：数据域的 `ownerRef` 指向某角色，但没有任何角色声明该域。手写/旧蓝图若只写数据域 owner、不写角色声明，需要补 `stateOwnerFor` 或改 `ownerRef`。生成器把 `ownerRef` 同时写入数据域 `refs`，悬空引用由 `RULE-01` 报；已有别的角色声明该域时只报 `OWNER-02`，不重复报 `OWNER-04`。
- schema `1.1.0` 与 `quickStart 2.0.0` 不变，无自动迁移器；重新生成即可得到完整声明。

## 边界一致性 P0–P2（2026-10-23，同一 schema 1.1.0）

- 消息端点：缺失生产者/消费者不再回退到入口或主业务角色；整条消息契约保留为 `CAPABILITY-03` 缺口。`match.queue` 未选 `room.allocate` 时不再生成投给 `role.arena` 的 `MatchFound`。
- 写 owner：`shard`/`lease` 放置参与 `OWNER-03`，缺分片/租约键报 `OWNER-05`；全局数据域新增 `writeOwner`/`writeMode`，纯全局角色只在 `writeRegion` 激活放置，`OWNER-06` 校验写区域。混合全局/区域数据的角色保留缺口，需拆角色或显式接受。
- 消息路由：`messageContract` 新增 `linkRoutes`；`MESSAGE-09` 校验每个生产者→消费者端点对与同向链路。旧/手写契约只有 `linkRefs` 时按缺口处理，不阻断手工创建。`retryOwnerMode=none` 写 `retryOwner=none`；`MESSAGE-10/11/12` 补重试模式、命令期限/顺序/幂等/未知结果、至少一次去重。
- 生命周期：有向服务器链路派生“被调用方先启动”；双向链路 `LIFECYCLE-02`，多部署无依赖 `LIFECYCLE-01`；总览只在存在部署启动边时标记覆盖。
- 数据/执行域：跨服务器持久化数据报 `DATA-01`；`EXEC-01..03` 校验执行域 owner、模型、分片/mailbox/fencing。
- 投影/状态：服务器关系保留数据域全部部署对；目录默认状态显示“未逐项核定”，无数据能力显示“无状态”。
- 旧蓝图可读；新属性可选。重新生成后 `schemaRef` 变为 `protocol.internal#message.<id>@1`，并写入 `linkRoutes`、`writeOwner`/`writeMode`、`shardKey`/`leaseKey`，全局数据的非写区域放置 `active=false`。

## 验证

```powershell
cd tools/prototype-builder/packages/prototype-domain; dart analyze; dart test
cd ../prototype-catalog; dart analyze; dart test
cd ../prototype-application; dart analyze; dart test
cd ../../app; flutter analyze; flutter test
```

本轮结果（2026-10-22 收口实测）：

- `prototype-domain`：analyze 无问题；54 项测试通过（含 1.0.0 读取、1.1.0 往返、重复活跃 owner、消息缺消费者/重试 owner 阻断、`scopeRef` 往返、服务器词汇/连接边/诊断、区域写区域核对、状态 owner 双向声明）。
- `prototype-catalog`：analyze 无问题；21 项测试通过。
- `prototype-application`：analyze 无问题；91 项测试通过（能力派生、渠道、消息路由/区域/配置作用域解析、入口边界缺口、服务器配置与连接矩阵、能力与形态归属合并）。
- `prototype-infrastructure`：analyze 无问题；16 项测试通过。
- `app`：flutter analyze 无问题；70 项测试通过；`flutter build windows --release` 构建成功。

2026-10-23 边界加固后实测：

- `prototype-domain`：analyze 无问题；84 项测试通过（新增 `OWNER-05/06`、`MESSAGE-09..12`、`LIFECYCLE` 派生、`DATA-01`、`EXEC-01..03` 与多部署数据投影）。
- `prototype-catalog`：analyze 无问题；21 项测试通过。
- `prototype-application`：analyze 无问题；102 项测试通过（新增端点缺口、`none` 重试模式、写区域激活、生命周期派生、消息路由与序列化往返）。
- `prototype-infrastructure`：analyze 无问题；16 项测试通过。
- `app`：flutter analyze 无问题；70 项测试通过。

## 未实现（运行时缺口）

- Actor、mailbox 持久化、快照重放、fencing 拦截。
- 匹配队列、房间租约、注册表、租约服务、容量分配。
- 排行读模型、世界 Boss 状态机、渠道 SDK 与账号映射。
- 管理面 RBAC、审批、dry-run 与审计存储。

这些缺口出现在 `openQuestions`（`runtime-gap:` 前缀）、能力需求和架构总览的“运行时缺口”列表里；它们不是“已实现但未测试”，而是未绑定运行时。

## 回滚

工具层的放置与消息对象是可选列表；恢复旧行为只需不选择业务能力，并把 `schemaVersion` 写回 1.0.0、移除顶层两个列表。旧消费者读取角色 `deploymentRef` 仍然可用。
