# 服务端原型生成完整选项、策略与配置清单

版本：讨论稿 1，2026-10-18；当前目录版本 `2026.10.21.4`。本文是 01–22 的完整候选库存，供 Flutter/Dart 引导工具建立蓝图、校验规则和配置表单使用。它不表示首版全部实现，也不把当前 `zero-*` 模块、旧 Java 向导或已有模板当成需求边界。候选标签只表达一个可判断的选择，适用边界写入说明列。

## 目录语法

每个条目使用语义 ID，供讨论和跨页引用。正式目录/schema 确认前可直接整理 ID 和结构；已经保存到用户工程的格式变更再提供迁移说明，不预先维护多代兼容层。

| 标记 | 含义 |
| --- | --- |
| `S` | 同一作用域单选；可以在不同对象分别选择 |
| `M` | 同一作用域多选；每个子项可以带独立配置 |
| `R` | 可重复对象；例如多个监听端点、多个数据域、多个第三方接口 |
| `R(S)` / `R(M)` | 可以创建多个对象，每个对象内部单选或多选；不表示多个 provider 同时控制一个资源 |
| `G` | 有顺序、分支或依赖边的流程/策略图；不是无序多选 |
| `V` | 数值、文本、引用或字段结构；不是候选实现单选 |
| `D` | 派生值；由其他选择计算，用户只能查看或在允许范围覆盖 |
| `P/RL/RO/DU/EP/LK/DA/TK/ENV` | 项目、区服、逻辑职责、部署单元、端点、通信链路、数据域、任务、环境作用域 |

主清单中的行是选项族，族内仍可包含不同子维度。具体选择关系以[组合与规则清单](composition-rules.zh-CN.md)为准；可编辑字段见[配置字典](configuration-dictionary.zh-CN.md)，失败与恢复行为见[策略决策表](policy-decisions.zh-CN.md)，完整组合见[方案配方](solution-recipes.zh-CN.md)。这些页面共同构成完整文档包。

目录覆盖常见架构、特殊玩法和可扩展实现入口；未列出的 provider 通过自定义能力绑定保留。列举库名代表评估候选，不代表其许可、维护状态、版本或所有组合已验证。

每个选择同时保存 `decision`、`tool`、`implementation`、`verification` 四种状态。`decision=confirmed` 只说明用户认可设计；只有生成工程经过场景验证后才能进入 `verification=passed`。

统一字段模板：

```text
optionId / label / relation / candidateKind / scope / scenarioTags
choices / defaultCandidate / requires / excludes / implies
normalStrategy / timeoutStrategy / duplicateStrategy / failureStrategy
configFields(type, unit, range, secret, defaultSource, overrideScope)
contractInputs / contractOutputs / generatedArtifacts / acceptanceCases
decisionStatus / toolStatus / implementationStatus / verificationStatus
```

场景标签：`offline` 单人/离线成长，`turn` 回合/卡牌，`room` 休闲房间，`realtime` 实时对局，`frame` 帧同步，`mmo` MMO/常驻世界，`slg` 持续世界/策略，`social` 社交大厅，多玩法，`global` 全球多区域，`browser` 浏览器，`mobile` 移动端，`console` 主机，`admin` 运营后台，`batch` 批处理，`recovery` 恢复迁移。

## 01 登录流程

**选择对象：**身份来源、账号结构、认证步骤、登录/认证服务、会话凭据、接入网关、登录实例组、区服选择步骤可分别选择；同一项目可以有多渠道、多入口和多种凭据。账号运营能力属于 GM 后台，在第 17 节单独选择。

### 选项库存

| ID | 关系/作用域 | 候选实现与子选项 | 适用场景与限制 |
| --- | --- | --- | --- |
| `AUTH.SOURCE` | `M/P` | 本地模拟（无账号）、LAN（无账号）、demo、guest、账号密码、邮箱 OTP、手机 OTP、Passkey/WebAuthn、设备密钥证明、渠道 SDK、OIDC、OAuth 票据兑换、平台游戏票据、SAML、企业 SSO、服务账号/mTLS | 可同时启用多个身份提供者；每个提供者内部只选一种验证机制。设备 ID 不是凭据；无账号不等于允许伪造联网资产身份 |
| `AUTH.ACCOUNT` | `S/P` | 单身份账户；多身份账户 | 单选账户结构。单身份只绑定一个登录身份，换渠道需迁移或新建；多身份需定义主身份、绑定验证、解绑和冲突规则。账号运营能力在 `ADMIN.ACCOUNT.CAPABILITY` 中多选 |
| `AUTH.STEP` | `G/P` | 凭据验证、账号映射、风险挑战、区服列表、选服、选角、接入票据、连接绑定 | 默认顺序为凭据验证→账号映射→风险挑战→区服列表→选服/选角→接入票据→连接绑定；允许跳过不需要的步骤。`global/admin` 可能需要区域/租户选择；步骤必须有可观察失败状态 |
| `AUTH.SERVER` | `R(S)/DU` | 同进程、独立 Login、公共 Identity、渠道适配层、外部 IdP + 本地映射、无服务器验证函数 | 无状态认证可水平扩展；本地会话需共享状态或粘性 |
| `AUTH.SESSION` | `R(S)/DA` | 内存 opaque、Redis opaque、关系库 opaque、短期签名 Token、访问+刷新双 Token、混合 session index | 选择撤销、轮换、密钥版本、跨实例校验；签名 Token 不自动支持立即撤销 |
| `AUTH.GATEWAY` | `S/EP` | 直连逻辑、L4、L7 HTTP、游戏长连接网关、控制面/数据面双网关、边缘接入 | 每个接入端点选一种网关形态；网关可只转发，也可拥有连接状态；必须定义可信代理与源地址 |
| `AUTH.BALANCE` | `S/LK` | 轮询、加权、最少连接、最少负载、账号哈希 | 每个登录链路选一种主要分配算法；范围约束在 `AUTH.BALANCE.SCOPE` 中多选 |
| `AUTH.BALANCE.SCOPE` | `M/LK` | 按区域、最低延迟、owner 定向、租户隔离 | 与分配算法同时使用；owner 定向用于有状态 session |
| `AUTH.REPEAT` | `S/RL` | 拒绝后来者、踢旧连接、多端共存 | 每个账号选一种重复登录策略；设备/渠道额度在 `AUTH.REPEAT.LIMIT` 中多选 |
| `AUTH.REPEAT.LIMIT` | `M/RL` | 按设备限额、按渠道限额 | 多端共存时限制同时在线数量；设备标识不能单独作为封禁依据 |
| `AUTH.TICKET` | `R(S)/EP` | 一次性接入票据、短期连接票据、设备证明、恢复票据、服务间票据 | 需原子消费、audience、nonce、过期和重放检测 |
| `AUTH.ADMISSION` | `M/EP` | IP 限流、账号限流、设备限流、登录队列、验证码 | 认证前只能使用可信输入；限流存储失败时放行/拒绝必须明确 |
| `AUTH.ADMISSION.CONTROL` | `M/EP` | 封禁、维护准入、区域黑白名单、风险评分、管理端强制下线 | 每项控制需要定义范围、证据、到期和审计；封禁账号与强制下线连接分别处理 |

### 策略清单

`AUTH-P01` 凭据错误直接业务拒绝；`AUTH-P02` 外部身份超时与无效身份分开；`AUTH-P03` 重复兑换票据只允许一个成功；`AUTH-P04` 刷新 Token 轮换并拒绝旧代际；`AUTH-P05` 旧连接关闭不能清理新绑定；`AUTH-P06` 身份服务不可用时不降级为匿名；`AUTH-P07` 登录风暴使用队列/退避；`AUTH-P08` 账号注销保留审计和数据生命周期；`AUTH-P09` 多区域选择主身份区域和故障转移语义；`AUTH-P10` 服务账号与玩家账号分离。

### 配置字段族

`AUTH-C01` issuer/audience/clientId/回调地址/渠道；`AUTH-C02` password/OTP 策略、密码哈希、验证码窗口；`AUTH-C03` access TTL、refresh TTL、滑动续期、最大代际、撤销方式；`AUTH-C04` signing key 引用、密钥版本、轮换窗口；`AUTH-C05` session store 地址、命名空间、连接/超时；`AUTH-C06` ticket TTL、nonce、一次性消费、绑定字段；`AUTH-C07` gateway route、可信代理、TLS、源地址；`AUTH-C08` login/账号/IP/设备限流窗口、突发和失败动作；`AUTH-C09` 重连窗口、快照版本、恢复票据和席位；`AUTH-C10` 脱敏、审计、追踪和风险事件出口。

## 02 区服类型

**选择对象：**逻辑区服模型、区域、频道、世界分片、房间/副本实例、目录、数据隔离和迁移映射可组合。

| ID | 关系/作用域 | 选项与子选项 | 典型场景 |
| --- | --- | --- | --- |
| `REALM.MODEL` | `R(S)/RL` | 单逻辑世界；大区+独立逻辑服；大区大服+频道；区域接入+全球账号；按局分配；副本；混合常驻+副本；租户/社区独立世界 | 所有；`mmo/slg` 常驻，`realtime/room` 按局，`global` 区域接入 |
| `REALM.REGION` | `R(S)/RL` | 单区域、主写+只读区域、按地理区域 | 每个区服选一种区域拓扑；隔离约束在 `REALM.REGION.ISOLATION` 中多选 |
| `REALM.REGION.ISOLATION` | `R(M)/RL` | 按延迟、合规隔离、租户隔离 | `global/mobile/console`；复制延迟和主写归属必须显式 |
| `REALM.CHANNEL` | `R(S)/RL` | 无频道、固定频道、动态频道 | 每个区服选一种频道模式；分片方式在 `REALM.CHANNEL.PARTITION` 中多选 |
| `REALM.CHANNEL.PARTITION` | `R(M)/RL` | 地图分片、场景分片、兴趣区域、实例池 | `mmo/realtime/slg`；频道不等于逻辑服 |
| `REALM.MATCH` | `R(S)/RO` | 无匹配、队列匹配、房间匹配 | 每个区服选一种匹配模式；实例类型在 `REALM.MATCH.INSTANCE` 中多选 |
| `REALM.MATCH.INSTANCE` | `R(M)/RO` | 专用对局实例、临时副本、赛事实例 | `room/realtime/frame`；需要定义容量、回收和观战 |
| `REALM.CATALOG` | `R(S)/RO` | 本地清单、数据库、注册中心、编排服务、配置中心、边缘缓存 | 目录可见性与实例健康分离 |
| `REALM.STATE` | `S/DA` | 字段租户、schema、独立库、分库分表 | 每个数据域选一种隔离边界；复制手段在 `REALM.STATE.REPLICATION` 中多选 |
| `REALM.STATE.REPLICATION` | `R(M)/DA` | 世界分片、复制、快照 | `recovery/global/slg`；合服不能只改路由 |
| `REALM.ROUTE` | `G/LK` | 静态、目录查询、按区域、最低延迟、队伍亲和、owner、容量、哈希、活动规则 | 选服、组队和重连可用不同规则 |
| `REALM.LIFECYCLE` | `G/RL` | 准备、开放、满载排队、维护、排空、关闭、迁移中、只读 | 所有；状态转移需审计和通知 |
| `REALM.MERGE` | `M/RL` | 不合服、映射合服、数据合并、角色迁移 | `mmo/slg/social`；ID/排行/社交/交易冲突需计划 |
| `REALM.CROSS` | `M/RL` | 跨服活动、临时跨服 | 定义目标区服、数据复制和结算归属；临时跨服不改变永久归属 |

策略：目录先于路由；满服排队而非随机失败；排空禁止新进入并保留恢复；实例代际阻止旧实例写入；跨区调用声明最终一致性；迁移先冻结/复制/校验/切换/回滚或人工对账。

配置族：区域、区服、频道、容量、权重、健康阈值、推荐规则、排队长度、租约 TTL、实例代际、迁移映射、数据主区域、复制延迟、维护公告、跨服白名单。

## 03 服务器职责

职责是可重复逻辑角色，部署是独立对象；不能把“单逻辑、Actor、分布式、水平扩展”做成互斥单选。

| ID | 关系 | 角色/架构候选 | 必要配置 |
| --- | --- | --- | --- |
| `ROLE.CORE` | `M/P` | 单逻辑、网关、认证、区服目录、中心协调、大厅、玩家、匹配、房间、场景、世界、副本、社交、公会、经济、排行、调度、GM、BI、回放、聊天、推送、邮件、任务、成就、支付 | 可同时选择多个逻辑职责；每个职责定义状态 owner、入口、生命周期、容量、数据域 |
| `ROLE.TOPOLOGY` | `S/P` | 单进程合并、网关+逻辑、中心+实例、按业务拆分、Actor 分区、无状态 API、状态实例水平扩展、混合 | 项目选一种主要职责拓扑；合并矩阵、边界、路由、扩缩容仍需确认 |
| `ROLE.OWNER` | `S/DA` | 单 owner、租约 owner、分片 owner、房间 owner、玩家 owner、共享不可变快照、无状态 | owner key、epoch/fencing、迁移、激活/卸载 |
| `ROLE.SCALE` | `S/RO` | 静态实例、手动扩容、自动扩容 | 每个逻辑职责选一种扩缩容策略；维度在 `ROLE.SCALE.DIMENSION` 中多选 |
| `ROLE.SCALE.DIMENSION` | `M/RO` | 按区服、按房间、按热点、按队伍亲和 | 容量、权重、排空、再均衡 |
| `ROLE.COORDINATION` | `S/RO` | 无中心、单 leader、选主、外部协调、中心只维护目录、中心分配任务、事件协调 | 选主、租约、失联语义、恢复 |
| `ROLE.DEPLOYMENT` | `R(M)/DU` | 同 JVM 多职责、每角色进程、每实例独立工程、sidecar/代理、外部托管 | 端口、资源、关闭顺序、制品 |
| `ROLE.CAPABILITY` | `M/P` | 全局用户 Actor、匹配队列、房间分配、房间状态、实例注册表、租约、容量分配、区服目录、区服状态上报、排行读模型、世界 Boss、管理账号运营、发行渠道适配、会话签发、审计写入、玩家档案、背包与物品、货币账本、邮件、聊天、好友与公会、任务与成就、商店结算 | 能力决定职责：选择业务结果后派生角色、放置、执行域、数据 owner、消息契约和验收；中心/登录/核心节点只是部署位置 |
| `ROLE.PLACEMENT` | `S/PL` | 游戏服、中心、独立核心节点、边缘节点、管理面、按区域分片 | 放置声明副本、主备、租约、epoch、故障域；同一状态作用域只能有一个活跃写 owner；放置变化不改变业务契约 |
| `COMPONENT.CATALOG` | `M/P` | PostgreSQL、MySQL、MongoDB、Redis、对象存储、Kafka、配置中心、API 网关、Prometheus、日志后端、追踪后端、支付网关 | 组件是设计对象，不是已部署 provider；自托管组件必须归属服务器、声明健康检查/端口/资源，外部组件声明 provider 与出口 |

执行/状态策略：`ROLE-P01` 状态只能由 owner 修改；`ROLE-P02` 跨 owner 用消息；`ROLE-P03` 旧 epoch 写入拒绝；`ROLE-P04` 扩容先注册再接流；`ROLE-P05` 缩容先摘流、排空、保存、注销；`ROLE-P06` 中心失联区分已有对局和新分配；`ROLE-P07` 单进程与拆分共享业务契约；`ROLE-P08` 能力选择不因部署定位产生职责，空白中心保持空白；`ROLE-P09` 一个角色可有多个放置，一个部署可承载多个角色，资源按部署计一次；`ROLE-P10` 读模型、缓存和审计副本不得成为隐式写 owner，数据域 `ownerRef` 与角色 `stateOwnerFor` 必须双向一致；`ROLE-P11` 服务器配置必须同时声明暴露方式、对外协议、端口、访问限制和职能，不能只写定位；`ROLE-P12` 模块（数据域、任务、配置集、消息、链路）必须显式指向服务器，引用悬空阻断；`ROLE-P13` 游戏逻辑服务器由职能识别，可有零到多台，零台按缺口报告；`ROLE-P14` 热更必须声明“全部服务器”或“选中服务器”，目标只能包含开启热更的服务器。

服务器配置维度（部署对象的一等字段，不是目录选项）：

| 维度 | 取值 | 影响 |
| --- | --- | --- |
| 暴露方式 | 外部可达、仅内部、仅本机 | 决定是否生成对外端点与外部监听；对外可达必须有协议、端口和访问限制 |
| 对外协议 / 端口 | 跟随接入协议、WebSocket、TCP、KCP、HTTP/1.1、gRPC；端口显式或自动 | 写入 `externalProtocol`/`externalPort` 与 `listeners`；同一服务器端口唯一 |
| 访问限制 | 无限制、IP 白名单、TLS+鉴权、mTLS、服务 Token、仅本机访问、网络隔离 | 对外监听的准入条件；`无限制` 对外时阻断 |
| 服务器职能 | 游戏逻辑、战斗与房间、匹配、中心、区服目录、排行与世界 Boss、协调、全局 Actor、发行渠道、GM 管理、审计、定时任务、观测 | 写入 `logicRole`/`logicRoles`；游戏逻辑服务器据此识别，不由定位标签推断 |
| 热更参与 | 参与 / 不参与 | 决定 `task.hot-update` 的目标集合与 `all`/`selected` 范围 |
| 内部监听 | 自动（仅在显式监听未覆盖默认内部传输时派生）+ 显式声明的协议/端口（可多条） | 同一服务器可同时接受 gRPC、HTTP、自定义 RPC；链路按“协议 + 端口”选监听，编辑器按目标服务器分组、组内两条以上可整组设为同一监听；协议重复报 `SERVER-11`，端口与唯一监听不符报 `SERVER-12`，同协议多端口未锁定报 `SERVER-13` |
| 模块归属 | 数据域/任务/配置集 `deploymentRef`，消息 `producerDeploymentRefs`/`consumerDeploymentRefs`，热更 `targetDeploymentRefs` | 模块跑在哪台服务器不再靠角色链反推；悬空引用阻断 |

能力派生链（选择顺序即评审顺序）：

```text
业务能力 → 角色束 → placement（部署/区域/副本/epoch）→ 组件绑定（存储/消息/观测/集成）
        → 执行域（模型/分片键/mailbox/状态后端/背压/fencing）
        → 数据域（唯一写 owner）→ 消息契约（语义/交付/顺序/幂等/期限/重试/死信/schema）
        → 链路绑定（传输/发现/连接池/TLS/限流/断路）→ 选择 → 需求与验收
```

## 04 服务器间通信

| ID | 关系/作用域 | 方案族 | 组合项 |
| --- | --- | --- | --- |
| `COMM.CALL` | `R(S)/LK` | 同进程调用、同进程消息、HTTP/REST、gRPC、Dubbo、Thrift、GraphQL 内部接口、自定义 RPC、函数调用 | unary/stream、同步/异步、鉴权、deadline、取消 |
| `COMM.EVENT` | `R(S)/LK` | Kafka、RabbitMQ、NATS/JetStream、Redis Streams、数据库 outbox、内存总线、文件/批消息 | topic/queue、分区、顺序、确认、重投、死信 |
| `COMM.SCHEMA` | `S/LK` | 无 schema 契约、JSON Schema、Protobuf descriptor、Avro schema registry、OpenAPI schema | schema 与传输协议分开；声明版本、兼容策略、注册/校验和回放边界 |
| `COMM.SEMANTIC` | `S/LK` | request-response、oneway、通知、广播、发布订阅、流、批量、工作队列、补偿查询 | 仅用于没有消息契约的链路；correlation、reply、幂等、未知结果 |
| `COMM.DISCOVERY` | `G/LK` | 静态、DNS、注册中心、配置中心、编排 API、目录服务 | 注册、健康、权重、租约、版本 |
| `COMM.GOVERNANCE` | `M/LK` | 超时、重试、断路、舱壁、限流、优先级、背压、灰度 | 链路级治理；每项定义作用链路、预算和失败动作 |
| `COMM.SECURITY` | `M/LK` | mTLS、服务 Token、签名消息、网络隔离、ACL、租户身份 | 密钥引用、轮换、审计、重放 |
| `COMM.MESSAGE.SEMANTIC` | `S/MSG` | command、event、query、broadcast、snapshot、stream | 语义属于消息族；命令超时进入未知结果，事件至少一次，广播报告部分成功，快照声明恢复边界 |
| `COMM.MESSAGE.DELIVERY` | `S/MSG` | at-least-once、at-most-once、exactly-once、best-effort | 每个消息族一种交付保证；同时声明顺序键、幂等键、期限、重试 owner 和死信 |
| `COMM.MESSAGE.GOVERNANCE` | `M/MSG` | 超时、重试、死信、去重、背压、部分成功 | 治理挂在消息族上、执行时绑定链路；重试 owner 唯一，超时进入未知结果 |

通信策略：重试只由一个层级拥有；超时不代表未执行；广播定义部分成功；exactly-once 只在明确边界内声明；可靠事件采用 outbox/inbox/去重/补偿组合。消息契约拥有语义、交付、顺序、幂等、期限、重试 owner、死信和 schema；链路只承担传输、发现、连接池、TLS、限流和断路；一个消息可以有多个生产者和消费者，并绑定多条链路；一条链路可以承载多个消息族。

模块组件投影：架构总览按部署汇总角色/放置、数据域、任务、配置集和消息契约，消息在生产者/消费者服务器各出现一次并标注“产出/消费”；没有解析到部署的对象进入“未归属模块”，不静默回落。服务器间关系只列四类跨服务器事实：调用（`kind=server` 链路）、消息路由（消息端点跨部署，是否走网络由承载链路决定）、数据依赖（`kind=data`，只表示 owner 在另一台服务器）和热更分发（控制面，不是业务调用）。客户端接入、外部集成、同部署链路与同部署消息不在服务器间关系中重复。

连接矩阵：每条链路只表达一对服务器之间的一个方向，写出 `kind`（client/server/data/integration）、`sourceDeploymentRef`/`targetDeploymentRef`、`transport`、`security`、`exposure` 与 `targetPort`。A→C 用 HTTP、A→B 用 TCP、B→C 用自定义 RPC 是三行独立事实，不共享一个“全局协议”。服务器间调用使用目标服务器的内部监听协议与端口；同一目标需要对不同来源使用不同协议时，目标服务器必须声明多条 `internal` 监听，链路协议必须命中其中一条，否则报告 `SERVER-08` 缺口。架构编辑器的“链路协议”区按目标服务器分组，组头列出该目标的监听与组内链路数，组内两条以上时可“整组设为”同一监听（一次写回）；选中后写 `transport`、`targetPort` 与 `transportOverride`；协议重复报 `SERVER-11`，端口与该协议唯一监听不符报 `SERVER-12`，同协议多端口未锁定报 `SERVER-13`，不在生成时静默改协议。客户端接入的来源留空并标记 `externalClient`；数据访问与外部集成不进入服务器矩阵。

配置补充：每条链路必须记录 source/target、用途、同步语义、优先级、预算、鉴权、追踪、关闭顺序和实现绑定；`COMM-P12` 链路传输必须与目标服务器的内部监听一致；`COMM-P13` 客户端接入与服务器间调用分开统计，不能把对外暴露方式当作内部传输。

配置族：地址发现、目标选择、连接池、deadline、连接超时、最大在途、队列、重试次数/退避/jitter、断路窗口、批量、消息大小、顺序键、消费者组、offset、死信、TLS、trace、租户。


适用场景：同进程快速原型、HTTP/管理接口、内部强类型调用、异步削峰、跨服务通知、跨区/跨进程通信、低延迟游戏专用链路。

策略清单：`COMM-P01` 每条链路独立声明语义；`COMM-P02` deadline 包含排队和调用；`COMM-P03` 重试仅由幂等层拥有；`COMM-P04` 超时进入未知结果查询；`COMM-P05` 事件使用去重/outbox/inbox/死信按需组合；`COMM-P06` 广播报告部分成功；`COMM-P07` 排空先拒绝新请求再处理在途；`COMM-P08` 外部依赖不可用时按链路降级、暂停或拒绝；`COMM-P09` 有消息契约的链路不再固定 `request-response`，语义以消息为准；`COMM-P10` 每条消息族只有一个重试 owner；`COMM-P11` 消息必须声明生产者、消费者和至少一条链路绑定。

配置补充：每条链路必须记录 source/target、用途、同步语义、优先级、预算、鉴权、追踪、关闭顺序和实现绑定。

## 05 网络实现

| ID | 关系 | 候选 | 组合注意 |
| --- | --- | --- | --- |
| `NET.TRANSPORT` | `R(S)/EP` | TCP、UDP、KCP、WebSocket、HTTP/1.1、HTTP/2、QUIC/HTTP3、Unix domain、命名管道、loopback | 传输与协议编码分开；浏览器不能直连原生 TCP/KCP |
| `NET.FRAMEWORK` | `S/EP` | Netty、JDK Channel/Selector、Vert.x、Spring MVC、Spring WebFlux、Jetty、Undertow、原生阻塞、虚拟线程 | 框架不等于 IO 后端；监听所有权唯一 |
| `NET.IO` | `S/EP` | NIO Selector、AIO、epoll、kqueue、io_uring（研究）、阻塞线程、虚拟线程 | 平台能力、关闭和调度需验证 |
| `NET.ROLE` | `M/EP` | 控制面、游戏数据面、管理面、指标面、内部面、边缘面 | TLS、认证、限流和暴露范围分别配置 |
| `NET.SECURITY` | `M/EP` | TLS/WSS、mTLS、UDP 握手票据、消息 MAC、代理信任、Origin/Host 校验 | 控制面加密不代表 UDP 数据面安全 |
| `NET.CODEC` | `G/EP` | 长度帧、分隔符、固定头、压缩、分片、批量、流控 | 最大帧、半包/粘包和异常关闭 |

配置族：bind/address family/port/backlog、SO_KEEPALIVE、NODELAY、缓冲区、最大帧、压缩阈值、WS path/origin、UDP MTU、KCP 窗口/重传、TLS 证书引用、代理头、读写超时、连接上限。


适用场景：移动/PC/主机长连接、浏览器、实时对局、控制面 HTTP、服务间 loopback、代理/边缘接入、管理和指标隔离。

策略清单：`NET-P01` 一个端点只有一个监听所有者；`NET-P02` 传输、框架、IO 后端分别验证；`NET-P03` 超限帧先拒绝并记录再关闭；`NET-P04` 半包/粘包按 codec 处理；`NET-P05` TLS/认证/源地址按端点单独声明；`NET-P06` 端口冲突、平台不支持和关闭泄漏在生成前阻止。

配置补充：每个端点记录客户端类型、网络暴露级别、协议、连接形态、证书来源、资源上限和 smoke 验收命令。

## 06 连接管理

| ID | 关系 | 选项 | 说明 |
| --- | --- | --- | --- |
| `CONN.SHAPE` | `S/EP` | 短连接、keepalive、玩家长连接、服务连接池、UDP 无连接+逻辑会话、流、批连接 | 每个端点只选一种主要连接形态 |
| `CONN.LIFECYCLE` | `G/EP` | new、handshake、authenticated、online、paused、draining、closed、quarantined |
| `CONN.BINDING` | `S/EP` | 单端绑定、多端绑定、设备绑定 | 每个端点选一种绑定模式；连接代际是必需机制，不是绑定模式；绑定链为 connection→session→account→role→player |
| `CONN.HEARTBEAT` | `M/EP` | 应用 ping、传输 keepalive、空闲超时、读写超时、服务探针、无心跳协议 |
| `CONN.RECONNECT` | `G/EP` | 重新登录、恢复票据、快照、增量、重放、重建房间、连接迁移、重连重选、拒绝恢复 |
| `CONN.FLOW` | `M/EP` | IP 限流、账号限流、会话限流、最大在途、出站队列 | 这些是流量上限；超限动作在 `CONN.FLOW.OVERFLOW` 中多选 |
| `CONN.FLOW.OVERFLOW` | `M/EP` | 丢弃、合并、断开、优先级 | 每种动作需要定义适用消息、队列上限和可观察计数 |
| `CONN.STICKY` | `S/LK` | 网关粘性、owner 路由、无状态均衡 | 每个链路选一种粘性策略；连接迁移和重连重选属于断线恢复 |
| `CONN.ABNORMAL` | `M/EP` | 慢读、半开、畸形、重复、NAT 改变、重连风暴、代理断开 |

配置族：握手/认证/空闲/心跳/恢复期限、连接和消息上限、并发请求、队列字节/条数、丢弃优先级、重连票据、快照大小、清理超时、连接标签和审计。


适用场景：无状态请求、玩家长连接、房间/场景连接、服务连接池、UDP 逻辑会话、断线重连和大批量重连。

策略清单：`CONN-P01` 连接状态单向迁移；`CONN-P02` 认证前与认证后使用不同限流；`CONN-P03` 旧代际关闭不得解绑新代际；`CONN-P04` 队列满按消息优先级丢弃/合并/断开；`CONN-P05` 恢复票据一次性或版本化消费；`CONN-P06` 排空停止新连接并有界等待；`CONN-P07` 重连风暴使用准入、退避和恢复预算。

配置补充：连接字段必须区分 wall/idle/handshake/read/write/heartbeat/reconnect 期限，消息字段必须区分可靠、可合并和可丢弃类别。

## 07 协议

| ID | 关系/作用域 | 方案 | 子项 |
| --- | --- | --- | --- |
| `PROTO.SERIALIZATION` | `S/LK` | 自定义二进制、自定义文本、JSON、Protobuf、MessagePack、FlatBuffers、CBOR、Avro、XML、表单编码 | schema、字段 ID、版本、未知字段、枚举、null、精度；SQL 属于查询语言，不作为通用网络 codec |
| `PROTO.MESSAGE` | `M/LK` | command、response、push、event、snapshot、delta、input frame、replay、batch、stream | correlation、幂等键、优先级、压缩 |
| `PROTO.SYNC` | `S/LK` | 请求响应、状态快照、增量、事件流、帧同步、锁步、客户端预测/服务器校正、回放 | 编码格式不能代替同步语义 |
| `PROTO.VERSION` | `G/LK` | 开发破坏式、字段向后兼容、双读、双写、版本协商、能力探测、灰度 | 协议 ID、弃用窗口、回滚 |
| `PROTO.GEN` | `S/P` | 构建期生成、运行时反射、手写映射 | 每个协议只选一种生成方式；目标语言在 `PROTO.GEN.TARGET` 中多选 |
| `PROTO.GEN.TARGET` | `M/P` | Java、C#、Dart、TypeScript、Go、Rust | 可同时生成多个目标语言；每种语言确认生成目录、编译器版本和产物所有权 |
| `PROTO.ERROR` | `M/LK` | 统一 envelope、稳定错误码、字段错误、重试提示、未知提交标记、trace 关联 | 可同时启用多个错误字段；客户端可见和内部诊断分开；字段是否可空和何时出现分别定义 |


适用场景：HTTP 调试/后台、跨端强类型、游戏命令与推送、状态快照、增量同步、帧同步、回放、批量导入和流式通知。

策略清单：`PROTO-P01` schema、传输封装和同步语义分别确认；`PROTO-P02` 未发布开发协议允许破坏式调整；`PROTO-P03` 已发布协议使用字段编号/版本协商/能力探测；`PROTO-P04` 畸形、超限、未知字段和非法 ID 进入稳定错误；`PROTO-P05` 生成代码和手写业务映射分离；`PROTO-P06` 锁步额外校验时钟、种子、序列和确定性。

配置补充：每个消息族记录 schema 版本、兼容窗口、生成语言、源文件所有权、最大大小、压缩和错误 envelope。

消息契约与协议的分层：`messageContract.schemaRef` 绑定协议/schema（当前生成值 `protocol.internal@1`），交互语义与交付由消息契约拥有（`COMM.MESSAGE.SEMANTIC`/`DELIVERY`/`GOVERNANCE`），编码、字段 ID、版本协商和生成方式由 `PROTO.SERIALIZATION`/`PROTO.VERSION`/`PROTO.GEN` 拥有。协议在链路上单选，消息可以绑定多条链路，所以不为每个消息族复制一份协议选择；`PROTO.MESSAGE` 描述载荷形态（command/response/push/event/snapshot），`COMM.MESSAGE.SEMANTIC` 描述交互语义（command/event/broadcast/…），两者不能互相替代。

## 08 热更

| ID | 关系 | 选项 |
| --- | --- | --- |
| `HOT.SCOPE` | `R(M)/ENV` | 数值配置、运行参数、活动、脚本、插件、服务 handler、代理方法、协议、数据 schema、资源 | 可同时选择多个热更范围；协议/字段结构通常需要重启或迁移，每个范围需要独立生效与回滚策略 |
| `HOT.METHOD` | `S/TK` | 快照切换、ClassLoader 插件、脚本引擎、Instrumentation/代理替换、滚动/重启 | 每个变更对象只选一种机制；核心代码和状态结构需要限制。配置中心、管理 API 和制品仓库属于发布分发渠道 |
| `HOT.APPLY` | `G/TK` | 立即、Tick、安全点、下一局、逐服灰度、滚动、维护窗口；对局固定版本或动态版本 |
| `HOT.DISTRIBUTE` | `G/TK` | 本地 watch、通知拉取、轮询、中心发布、节点确认、制品分发；通知丢失要补偿 |
| `HOT.FAIL` | `G/TK` | 保旧、回滚、停止推进、隔离节点、暂停进入、人工修复、重启；不可逆数据变更不能假设自动回滚 |
| `HOT.AUDIT` | `M/TK` | 权限、审批、dry-run、摘要、签名、操作者/IP、前后版本、影响范围；关键变更需耐久审计 |

配置族：版本、摘要、schema、依赖、准备期限、生效安全点、灰度批次、节点确认、失败阈值、回滚版本、脚本权限、CPU/内存预算、ClassLoader 释放、审计。


适用场景：数值配置、活动、脚本/规则、插件、方法修复、滚动发布、停机维护、集群灰度和跨区发布。

策略清单：`HOT-P01` 配置先校验再原子发布；`HOT-P02` 新对局可固定版本；`HOT-P03` 节点部分失败停止推进并可查询；`HOT-P04` 旧版本和 ClassLoader 资源有界保留；`HOT-P05` 结构/协议/数据变更默认转迁移或重启；`HOT-P06` 关键操作要求授权、审批、摘要和审计；`HOT-P07` 回滚前检查状态和 schema 兼容性。

配置补充：每个变更包记录 scope、依赖、准备/生效阶段、版本、摘要、灰度批次、回滚点和不可逆说明。

## 09 游戏业务配置

| ID | 关系/作用域 | 候选 |
| --- | --- | --- |
| `CFG.SOURCE` | `R(S)/DA` | CSV、JSON、YAML/TOML、SQL 表/视图、Excel 导出、classpath、对象存储、HTTP、配置中心、远程 Git、内嵌资源 |
| `CFG.CSV` | `S/DA` | 单字段头、多行头（字段/类型/可见性/说明）、外部 schema | 表头模式单选；每张表可以选择不同的表头模式 |
| `CFG.CSV.PARSER` | `M/DA` | 自定义分隔符、引号转义、BOM、多行单元格、完整 CSV 解析 | 可同时启用多项解析能力；不允许用简单 split 代替完整 CSV 解析 |
| `CFG.MAPPING` | `M/DA` | 强类型 record/POJO、不可变快照、动态 map、生成 cache、统一 registry、领域聚合视图、每表索引、引用完整性、版本不可变 | 可同时启用多项映射能力；每张表需要确认键、引用和版本边界 |
| `CFG.LOAD` | `G/DA` | 启动全量、分组、首次访问、预热、手动刷新、按依赖拓扑加载 | 必需表缺失和加载预算需要显式处理 |
| `CFG.DISCOVERY` | `M/DA` | 显式 manifest、目录扫描、版本目录、通知、轮询、watch、配置中心订阅 | 需要检测版本倒退和丢通知；可同时启用多个发现方式 |
| `CFG.PUBLISH` | `G/DA` | 单表原子、配置包原子、跨表快照、按区服、按节点、按对局固定版本 | 发布前必须完成解析和引用校验；不同范围可以组合 |
| `CFG.CACHE` | `M/DA` | `ItemConfigCache`、`ConfigRegistry<T>`、本地只读索引、共享缓存、快照句柄 | 配置缓存不等于玩家业务缓存；需要定义失效、版本和内存上限 |

配置字段族：编码、schema 版本、manifest、字段类型/单位/默认值、可见范围、主键/唯一键、外键、加载顺序、版本、来源摘要、刷新方式、快照保留、局内版本、敏感值引用。


适用场景：策划 CSV、强类型 JSON、SQL 发布表、远程配置中心、本地开发 watch、全量启动、按需加载和按对局固定版本。

策略清单：`CFG-P01` 先获取完整配置集再解析；`CFG-P02` 类型/唯一键/外键/业务约束失败保旧；`CFG-P03` 首次缺必需表启动失败；`CFG-P04` 跨表更新按包原子发布；`CFG-P05` 通知丢失用版本轮询补偿；`CFG-P06` 读者持有不可变快照；`CFG-P07` 版本倒退、并发发布和部分下载拒绝。

配置补充：每张表记录 source、schema、主键、索引、依赖、可见范围、版本、发布门槛、局内版本和回滚保留数。

## 10 缓存/数据库/持久化

| ID | 关系/作用域 | 选项 | 说明 |
| --- | --- | --- | --- |
| `DATA.DOMAIN` | `R(S)/P` | 账号、角色、玩家档案、背包、货币、任务、对局、房间、世界、社交、公会、排行、聊天、审计、配置、指标、回放 | 每个数据域分别确认事实来源和 owner |
| `DATA.STORE` | `R(S)/DA` | 内存、SQLite、H2、PostgreSQL、MySQL、MongoDB、Redis、对象存储、时序库、搜索库、事件日志 | 每个数据域可以不同，不默认全项目单库；需要确认事实来源、耐久性和恢复边界 |
| `DATA.ACCESS` | `R(S)/DA` | JDBC/SQL、MyBatis、JPA、文档映射、Repository、事件存储、手写查询、批接口 | 每个数据域只选一种主要访问方式；事务和线程边界另行确认 |
| `DATA.DISTRIBUTION` | `M/DA` | 单库、多 schema、按租户、按区服、按玩家、分库分表、读写分离、主从、区域主写 | 需要定义路由、迁移和跨分片查询；可同时启用多个分布维度 |
| `DATA.CACHE` | `G/DA` | 无缓存、L1、本地+Redis L2、Redis 结构、负缓存、只读索引、热 key 分片 | 需要定义 TTL、失效、版本和容量；可同时组合多个缓存层 |
| `DATA.WRITE` | `G/DA` | 事务提交、cache-aside、read/write-through、write-behind、事件追加+快照、CQRS/outbox | 需要说明事实来源和丢失窗口；多个写入策略组合时必须定义顺序与补偿 |
| `DATA.CONSISTENCY` | `M/DA` | 单 owner、乐观版本 CAS、悲观锁、事务、幂等键、补偿、对账 | 需要处理旧 owner、未知提交和重复副作用；可同时启用多个一致性手段 |
| `DATA.FAILURE` | `G/DA` | 直接失败、有限退避、断路、只读、暂停玩法、内存保留、有界持久队列、人工对账 | 不允许无限重试或无限攒内存；需要定义退出条件和恢复入口 |
| `DATA.RECOVERY` | `G/DA` | 备份恢复、快照、重放、检查点、迁移、重建缓存、数据修复 | RPO/RTO 由场景确认；可组合多种恢复手段，但需要定义恢复顺序 |
| `DATA.BACKUP` | `S/DA` | 无备份、快照、PITR、跨区副本、备份演练、恢复编排、删除合规 | 每个数据域声明备份位置、保留、RPO/RTO、恢复演练和删除边界；备份不是“有存储”即成立 |

区域作用域由数据域属性表达，不新增目录选项：`regionScope=regional` 表示每个区域各自写入（会话、房间、对局、Actor 状态、匹配队列、租约、分配），`regionScope=global` 表示只有一个写区域、其余区域只读或复制（账号、档案、排行、世界 Boss、审计、渠道映射）。`regions` 记录这份数据出现的区域：多区域部署下两种作用域都覆盖全部区域，`global` 的 `writeRegion` 必须是其中之一，其余区域靠 `replication` 声明的只读副本读取；写区域不在覆盖区域内时按 `REGION-01` 阻断。多区域部署下全局数据必须声明复制/读取策略，区域数据未覆盖全部区域按 `REGION-02` 缺口报告；区域作用域只改变写 owner 的分布，不改变业务契约、消息语义和验收。

数据域写 owner 必须双向一致：`DATA.DOMAIN` 的 `ownerRef` 是写事实，角色 `stateOwnerFor` 是角色侧声明。数据域 owner 指向的角色必须声明该域，否则按 `OWNER-04` 阻断；角色声明某域时，该域 `ownerRef` 必须是它，否则按 `OWNER-02` 阻断。读模型、缓存和审计副本不是写 owner，不得占用 `ownerRef`。形态模板与能力模板命中同一角色时，生成器把两边的数据域合并成一次完整声明，不留下“数据域指向它、它只声明了另一个域”的半声明。

策略覆盖：脏 generation、保存中再次变脏、连接池耗尽、慢查询、死锁、读副本延迟、缓存穿透/击穿/雪崩/热 key、写入超时未知结果、部分批量失败、进程重启。

## 11 定时任务

| ID | 关系 | 选项 |
| --- | --- | --- |
| `SCHED.CLOCK` | `R(S)/ENV` | wall clock、monotonic、业务日历、UTC、区域时区、可控假时钟 |
| `SCHED.LOCAL` | `R(S)/TK` | fixed-rate、fixed-delay、一次性、延迟队列、时间轮、cron、业务 Tick |
| `SCHED.PERSIST` | `S/TK` | 内存、数据库、事件日志 |
| `SCHED.DISTRIBUTED` | `S/TK` | leader、租约抢占、分片、队列 worker |
| `SCHED.PRODUCT` | `S/TK` | Quartz、XXL-JOB、ElasticJob、Kubernetes CronJob、外部调度器 |
| `SCHED.OVERLAP` | `S/TK` | 禁止重叠、合并、跳过、排队、并行、按 key 串行 |
| `SCHED.RETRY` | `G/TK` | 不重试、有限退避、死信、人工重跑、补偿任务、结果对账 |

配置：任务 ID、cron/间隔、时区、截止时间、最大执行时长、并发数、错过触发、租约/ fencing、分片、重试、幂等键、审计、取消和关闭行为。


适用场景：短期超时、玩家/房间 Tick、活动结算、离线推进、批处理、跨服作业、运营 cron 和恢复型任务。

策略清单：`SCHED-P01` monotonic 处理间隔，业务日历单独处理；`SCHED-P02` 触发线程只投递不执行长 IO；`SCHED-P03` 任务按 owner 回归状态执行域；`SCHED-P04` 分布式任务使用租约/fencing；`SCHED-P05` 副作用有幂等键和结果查询；`SCHED-P06` 过期触发按任务声明跳过、补跑或排队；`SCHED-P07` 关闭先停止触发再取消/排空。

配置补充：任务字段区分触发器、执行目标、时区、截止、重叠、重试、租约、分片、审计和关闭行为。

任务与执行域、区域作用域的关系：任务不单独拥有线程，由执行域承载（`EXEC.MODEL`/`EXEC.OWNER`），触发器只投递、不执行长 IO；世界 Boss 这类业务调度是角色能力（`role.worldBoss`，`archetype=scheduler`，按世界/分区分片），与 `SCHED.DISTRIBUTED` 的租约抢占属于不同层次——前者是业务节奏，后者是同一任务在集群里由谁触发。任务数据域按 `regionScope` 决定写入范围：`regional` 每区各自触发和写入，`global` 只有一个写区域，其余区域只读或消费事件。

## 12 线程模型与线程池

| ID | 关系/作用域 | 选项 |
| --- | --- | --- |
| `EXEC.MODEL` | `R(S)/RO` | 统一单线程、key/lane、Actor mailbox、共享并发、请求池、虚拟线程、事件循环、计算池、数据流 |
| `EXEC.DOMAIN` | `R(S)/RO` | Net IO、业务 owner、RPC 回调、阻塞 IO、数据库、计算、定时触发、日志/监控、管理 |
| `EXEC.BOUND` | `S/RO` | 玩家、房间、场景、区服、服务、请求、分片、无状态；key 到执行域和迁移 |
| `EXEC.POOL` | `R(S)/DU` | 固定大小池、弹性池、虚拟线程池 |
| `EXEC.CALLBACK` | `S/LK` | 回原 owner、专用 callback、消息投递 |
| `EXEC.CANCEL` | `S/LK` | 可中断取消、不可中断取消 |
| `EXEC.BUDGET` | `M/RO` | CPU、任务数、队列、内存、阻塞时长、最大在途、数据库连接 |

策略：IO 线程不阻塞；Actor 不直接等待远程 IO；CallerRuns 不作为 IO 线程默认；跨域回调可追踪；关闭先停止入口再排空执行域和外部资源。


适用场景：单线程小原型、玩家/房间/场景串行、无状态 HTTP、阻塞外部 IO、AI/寻路计算、RPC 回调和高并发连接。

策略清单：`EXEC-P01` 所有线程池由框架统一拥有；`EXEC-P02` IO 线程不执行不可控阻塞；`EXEC-P03` owner 线程不等待自身完成回调；`EXEC-P04` 队列和在途有界，满载可诊断；`EXEC-P05` 回调携带 owner/epoch，旧结果拒绝；`EXEC-P06` 池隔离按资源和优先级选择；`EXEC-P07` 关闭按入口、队列、执行域、外部资源顺序完成。

配置补充：数据库连接数、线程数、队列数、虚拟线程并发和 CPU 数分别建模，不用一个 workers 字段代替全部资源。

执行域对象字段（角色 ↔ 执行域 1:N）：`model`（`singleThreadMailbox`/`workerPool`/`eventLoop`/`scheduler`/`virtualThread` 等）、`shardKey`、`mailbox`（`memory`/`persistent`）、`stateBacking`（`snapshotLog` 等）、`backpressure`（`bounded` 等）、`fencing`（`lease+epoch` 等）。两个容易混淆的点：**单线程指“每个分片一条执行通道”，不等于单进程**，多个分片可以分布在多个实例；`persistent` mailbox 是设计语义，原型运行时可以映射到内存队列，但恢复、重放和旧 epoch 拦截的断言不变。执行域只描述“怎么执行”，业务代码仍不得自行创建线程池，线程池由框架统一拥有。

## 13 常见业务支撑

| ID | 关系 | 能力库存 |
| --- | --- | --- |
| `BIZ.IDENTITY` | `M/RL` | session/账号/角色/玩家绑定、在线目录、多端、generation、踢旧、离线生命周期 |
| `BIZ.PROTECTION` | `M/EP` | IP 限流、账号限流、设备限流、玩家限流、协议限流、并发、报文预算 |
| `BIZ.PROTECTION.RISK` | `M/EP` | 验证码、封禁、异常行为探测、反作弊接口 |
| `BIZ.RECONNECT` | `G/RL` | 无恢复、重进、快照、增量、有限重放、房间席位保留、世界迁移 |
| `BIZ.PLAYER` | `M/RL` | 注册、建角、选角、资料、加载、保存、登出、删除、合规导出 |
| `BIZ.MATCH` | `M/RO` | 房间、组队、匹配、准备、开始、超时、取消、结算、重赛、赛事 |
| `BIZ.ECONOMY` | `M/DA` | 背包、货币、邮件、交易、支付、奖励、排行榜、活动 |
| `BIZ.SOCIAL` | `M/RO` | 好友、私聊、频道聊天、公会、邮件社交、举报与屏蔽 |
| `BIZ.GAMEPLAY` | `M/RO` | 状态机、技能、战斗、AI、掉落、任务、成就、回放、观战 |

策略覆盖重复发奖、越权玩家 ID、断线清理、跳步骤、状态版本、限流公平性、资产幂等、跨 owner 消息和对局结果补偿。


适用场景：所有有账号/角色/玩家的游戏；房间、匹配、经济、社交、重连、运营、反滥用和离线流程。

策略清单：`BIZ-P01` 生命周期状态机拒绝跳步；`BIZ-P02` 认证前保护与玩家级保护分开；`BIZ-P03` 玩家/房间/场景状态按 owner 修改；`BIZ-P04` 奖励/货币/支付使用幂等和耐久记录；`BIZ-P05` 断线清理与新连接代际隔离；`BIZ-P06` 监测结果进入隔离/告警/人工复核，不直接等同反作弊结论；`BIZ-P07` 可选业务能力逐项启用，不生成“常见业务全家桶”。

配置补充：每项业务能力要有启用条件、数据域、事件、错误、审计、限流和测试场景。

## 14 异常体系

| ID | 关系 | 候选 |
| --- | --- | --- |
| `ERR.REPRESENTATION` | `M/P` | typed Result、业务异常、系统异常、统一 envelope、批量 partial result |
| `ERR.CLASS` | `M/P` | 输入、业务拒绝、认证失败、权限拒绝、协议、资源耗尽、依赖不可用、超时、取消、冲突、未知提交、内部故障、数据损坏 |
| `ERR.BOUNDARY` | `R(S)/P` | 客户端、RPC、任务、持久化、插件、启动、关闭、管理、外部回调 |
| `ERR.ACTION` | `G/P` | 返回、重试、断路、降级、排队、拒绝、断连、隔离、停止节点、人工对账 |
| `ERR.EXPOSURE` | `M/P` | 公开消息、脱敏诊断、内部栈、trace 关联、错误帮助链接 |
| `ERR.CODE` | `M/P` | 领域段、稳定 code、用户文案键、可重试标志、未知结果标志、版本 |

策略：副作用只允许一个层级自动重试；取消/超时/业务拒绝分开统计；异步失败必须进入任务结果/死信/告警；启动强依赖失败应 fail-fast。


适用场景：客户端请求、RPC、消息、定时任务、数据库、插件、启动关闭、GM、第三方回调和批量作业。

策略清单：`ERR-P01` 错误在边界分类一次并映射；`ERR-P02` 业务拒绝不自动重试；`ERR-P03` 未知结果进入查询/对账；`ERR-P04` 异步失败不生吞并进入报告/死信；`ERR-P05` 敏感细节只进受控诊断；`ERR-P06` 同一副作用只允许一个重试所有者；`ERR-P07` 部分成功必须携带逐项结果。

配置补充：ErrorCode 段、公开文案、重试标志、敏感字段、关联 ID、告警级别和恢复动作必须可配置但不能任意覆盖业务语义。

## 15 日志与业务埋点

| ID | 关系 | 候选 |
| --- | --- | --- |
| `LOG.FACADE` | `M/P` | SLF4J、领域日志门面、结构化事件 API |
| `LOG.BACKEND` | `S/DU` | Logback、Log4j2、JUL |
| `LOG.EVENT` | `M/P` | 业务事件、玩家行为、经济、战斗、性能、错误、安全、审计、变更 |
| `LOG.SINK` | `M/ENV` | 本地文件、stdout collector、OTel、Fluent Bit/Vector、Kafka、对象存储、分析仓库 |
| `LOG.DURABILITY` | `G/DA` | 可丢调试、有限采样、可靠队列、耐久审计后执行、磁盘缓冲、阻塞拒绝 |
| `LOG.CONTEXT` | `M/P` | service/instance/region/realm、trace、request、player/account（脱敏）、任务/协议 |
| `LOG.RETENTION` | `M/ENV` | 按时间、按大小、按事件 |
| `LOG.RETENTION.ACTION` | `M/ENV` | 冷热分层、删除、合规保留、访问审计 |

配置：级别、格式、采样、队列条数/字节、滚动、压缩、保留、脱敏字段、上下文传播、出口重试、磁盘满、collector 不可用策略。


适用场景：本地调试、线上运行、经济/战斗埋点、玩家行为、审计、性能、异常、安全、BI 数据流和合规留存。

策略清单：`LOG-P01` 系统日志与类型化业务事件分开入口；`LOG-P02` Trace 上下文跨线程/链路传递；`LOG-P03` 调试允许采样，关键审计不可静默丢弃；`LOG-P04` 队列满按类别处理；`LOG-P05` Token/密码/完整敏感报文不记录；`LOG-P06` 重复事件用 eventId 去重；`LOG-P07` 出口不可用时按类别选择缓冲、降级或拒绝。

配置补充：事件 schema、版本、保留、脱敏、字段基数、队列/字节预算、出口、压缩、传输安全和访问审计。

## 16 系统监控

| ID | 关系 | 候选 | 说明 |
| --- | --- | --- | --- |
| `OBS.METRIC` | `R(M)/DU` | Prometheus/Micrometer、OTel metrics、JMX | 每个部署单元选一种主要指标实现 |
| `OBS.METRIC.SCOPE` | `R(M)/DU` | 运行时/JVM、业务/玩法、队列/池/数据 | 指标覆盖范围可以组合 |
| `OBS.TRACE` | `R(M)/DU` | 手动 span、库集成、agent | 每个部署单元选一种主要埋点方式 |
| `OBS.TRACE.EXPORT` | `R(M)/DU` | OTLP、头部采样、尾采样、跨 RPC/DB/MQ 关联 | 导出、采样和跨组件关联可以组合 |
| `OBS.HEALTH` | `M/DU` | liveness、readiness、startup | 每个部署单元选择需要暴露的健康探针 |
| `OBS.HEALTH.OPERATIONAL` | `M/DU` | 依赖健康、排空、维护、容量、配置版本 | 运行状态检查可以组合 |
| `OBS.ALERT` | `R(M)/ENV` | 阈值、错误率、延迟、积压、资源、业务异常 | 这些是告警信号 |
| `OBS.ALERT.BEHAVIOR` | `R(M)/ENV` | 恢复通知、抑制、合并 | 告警行为可以组合；需要定义窗口和升级路径 |
| `OBS.INCIDENT` | `M/P` | 值班轮换、状态页、事故时间线、升级策略、复盘行动项 | 告警之后的事故响应；需要定义值班、沟通、升级和复盘证据 |
| `OBS.DIAG` | `M/ENV` | JFR、线程 dump、堆 dump、慢任务、火焰图、请求采样、运行画像 |
| `OBS.SLO` | `M/ENV` | 延迟、成功率、在线人数、结算时限、数据保存目标 | 可同时定义多个服务目标；仅在有负载证据后确认具体阈值 |

监控配置包括端点认证、采集周期、标签基数、采样预算、导出批量、保留、告警窗口/严重度/渠道、诊断权限和开销上限。玩家 ID/request ID 不作常规指标标签。


适用场景：本地原型诊断、集成联调、生产运行、容量评估、依赖健康、玩法 Tick、队列积压、恢复和告警。

策略清单：`OBS-P01` readiness 与 liveness 分离；`OBS-P02` 可恢复依赖失败不自动反复杀进程；`OBS-P03` 指标标签保持低基数；`OBS-P04` trace/diagnostic 采样受预算控制；`OBS-P05` 告警按窗口抑制合并并有恢复通知；`OBS-P06` 诊断操作需要授权并记录开销；`OBS-P07` 没有负载证据不生成生产 SLO 承诺。

配置补充：端点、认证、采集周期、标签白名单、采样、导出、保留、告警窗口和诊断权限。

## 17 对外第三方接口

| ID | 关系/作用域 | 方案 | 说明 |
| --- | --- | --- | --- |
| `EXT.GM` | `R(M)/EP` | 独立 GM、同进程管理端点、内部 RPC、CLI | 可同时启用多个管理入口；访问控制在 `EXT.GM.CONTROL` 中多选 |
| `EXT.GM.CONTROL` | `M/EP` | 审批流、dry-run、RBAC、IP 白名单 | 适用于所有 GM 入口；高风险操作需要审批和审计 |
| `ADMIN.ACCOUNT.CAPABILITY` | `M/P` | 游客升级；账号找回；账号合并；家庭组；组织成员；封禁；申诉；账号注销；数据导出 | GM 后台的账号运营能力，不是玩家登录方式。可同时启用多项；每项需定义触发条件、所有权证明、审批/审计和数据生命周期 |
| `EXT.BI` | `R(S)/LK` | 事件流、HTTP、批文件、数据仓库、对象存储、实时分析、离线分析 |
| `EXT.PAY` | `R(M)/LK` | 渠道回调、主动查询、补单、对账、退款、订单状态机 | 同一支付渠道可以同时启用多种能力 |
| `EXT.PLATFORM` | `R(M)/LK` | 登录、成就、排行榜、社交、推送、应用商店、主机服务 | 同一平台可以同时提供多种能力 |
| `EXT.WEBHOOK` | `R(S)/LK` | 入站订阅、出站通知 | 每个端点选一个方向；校验与投递在 `EXT.WEBHOOK.DELIVERY` 中多选 |
| `EXT.WEBHOOK.DELIVERY` | `M/LK` | 签名、时间窗、重试、死信 | 入站和出站可以分别配置；死信需要人工重放入口和保留期 |
| `EXT.SECRET` | `R(S)/ENV` | 环境变量、文件引用、密钥服务、证书文件 | 轮换、最小权限和访问审计在 `SECRET.GOVERNANCE` 中定义 |
| `EXT.IDEMPOTENCY` | `M/LK` | request key、订单号、事件 ID、去重表、状态查询、人工补偿 | 可同时使用多种幂等手段；需要定义键作用域、保留期和未知结果查询 |
| `DIST.CHANNEL` | `S/P` | 无发行渠道、单渠道发行、多渠道发行、平台托管 | 发行渠道描述包体、平台、账号映射和区服可见性；游戏内频道与分线仍由 `REALM.CHANNEL` 表达，两者不共用开关。多渠道发行要求账号多身份映射；适配器默认内嵌登录/网关 |
| `DIST.CHANNEL.VISIBILITY` | `M/P` | 按渠道包体、按平台、按区服白名单、按区域、按账号身份 | 可见性是区服目录读模型的派生过滤，不写回区服事实；规则变化通过目录变更事件刷新，已有会话按 TTL 继续 |
| `DIST.CHANNEL.ACCOUNT` | `S/P` | 单身份映射、多身份映射、平台账号绑定 | 渠道账号到游戏账号的映射；与玩家登录方式（`AUTH.SOURCE`）分开；多身份需定义冲突、绑定与解绑策略 |

策略：管理身份与玩家身份分开；资产操作必须审计和幂等；外部超时进入未知结果查询；BI 可异步积压，支付不能照搬丢弃策略；第三方配额耗尽要降级/排队；发行渠道与游戏内频道分栏，渠道可见性只过滤目录读模型。


适用场景：GM/运营、BI、支付、渠道、平台、Webhook、数据修复、批量导入和跨系统通知。

策略清单：`EXT-P01` 管理身份与玩家身份隔离；`EXT-P02` GM 命令经过应用用例、目标范围和 owner；`EXT-P03` 支付/资产回调验签、幂等和对账；`EXT-P04` 出站接口按配额、deadline、重试和死信处理；`EXT-P05` 未知提交走查询而非盲重放；`EXT-P06` BI 可异步积压但关键审计/资产不静默丢弃；`EXT-P07` Webhook 校验时间窗、签名和重复。

配置补充：凭证引用、权限、目标范围、回调路由、签名算法、配额、超时、重试、死信、审计和数据脱敏。

## 18 详细默认参数

默认值不是单一全局配置，而是按 `profile × role × endpoint × dataDomain × environment` 计算的候选。可选择：`local-demo`、`local-room`、`local-realtime`、`local-mmo-sim`、`integration`、`staging`、`production-template`。生产模板必须要求用户填写规模、耐久和安全策略。

### 默认字段族

| ID | 关系 | 建议默认 | 覆盖与约束 |
| --- | --- | --- | --- |
| `DEF.PROJECT` | `M/ENV` | Java 21、Maven Wrapper、包名 com.example.game | 工程名/目录必填；这些是建议默认项，实际值在配置页确认 |
| `DEF.ENDPOINT` | `M/ENV` | 监听地址 127.0.0.1、API 8080、TCP 7000、WS 7001、KCP 7002、admin 9000、metrics 9090 | 仅生成已选端点；按地址族和传输检查冲突 |
| `DEF.AUTH` | `M/ENV` | 会话 15min、票据 30s、握手 5s、心跳间隔 10s、心跳超时 30s、重连 60s | 仅在对应能力启用；撤销与多端另配 |
| `DEF.FLOW` | `M/ENV` | 1000 连接、32 在途、64KiB 消息、出站队列 256 条、出站字节 1MiB | 保护起点，不是容量证明；总字节预算必须校验 |
| `DEF.RPC` | `M/ENV` | deadline 3s、连接 1s、关闭重试、幂等时最多 3 次、每目标在途 128 | 预算不能超过总期限；单层重试 |
| `DEF.EXEC` | `M/ENV` | lane 1–4、队列 1024、阻塞 IO 核心 8、阻塞 IO 最大 64、虚拟线程关闭 | 由模型和 CPU/连接预算推导 |
| `DEF.DATA` | `M/ENV` | SQL 连接 8、普通查询 2s、本地缓存 10000 条、本地缓存 TTL 300s、保存 5s | 每数据域确认；关键资产不能默认 write-behind |
| `DEF.SCHED` | `M/ENV` | 触发线程 1、禁止重叠、优雅关闭 10s | 结算任务必须持久/幂等 |
| `DEF.OBS` | `M/ENV` | INFO、结构化控制台、指标 15s、local 全采样 | 敏感脱敏；无 exporter 不生成假配置 |
| `DEF.SECURITY` | `M/ENV` | GM 关闭、热更关闭、远程调试关闭 | 开启必须有身份、授权、审计和关闭策略 |


适用场景：local-demo、房间原型、实时原型、常驻世界模拟、集成环境、预发布模板和生产参数评审。

策略清单：`DEF-P01` 默认值只在字段声明允许时覆盖；`DEF-P02` 环境覆盖不得静默改变协议/身份/区服模型；`DEF-P03` 资源总预算优先于单项默认；`DEF-P04` 未启用能力不生成无效参数；`DEF-P05` 每个最终值显示来源、作用域、单位和影响；`DEF-P06` 生产模板强制填写规模、耐久、安全和故障行为；`DEF-P07` 默认值不能作为容量证明。

配置补充：字段类型、单位、来源链、敏感性、覆盖范围、派生公式、校验错误、重启要求和生成文件位置。

## 19 项目构建组织

| ID | 关系 | 候选 | 说明 |
| --- | --- | --- | --- |
| `BUILD.CONTAINER` | `S/DU` | 原生 Java 显式组合、Spring Context、Spring Boot、Micronaut、Quarkus | 是否包含 Web 容器在 `BUILD.WEB` 独立决定 |
| `BUILD.WEB` | `S/EP` | 无 HTTP、Servlet/MVC、WebFlux、Netty HTTP | 项目选一种 Web 运行时；独立管理服务属于 GM/运营入口 |
| `BUILD.SYSTEM` | `S/P` | Maven、Gradle | 构建工具单选；可复现措施在 `BUILD.REPRODUCIBILITY` 中选择 |
| `BUILD.REPRODUCIBILITY` | `M/P` | Wrapper、离线镜像、依赖锁定、可重复构建 | 可同时启用多项可复现措施；记录工具版本、仓库和校验摘要 |
| `BUILD.MODULE` | `S/P` | 单模块分包、多模块契约/业务/适配/启动、按服务独立工程、共享 BOM | 项目选一种主要模块结构；模块划分和依赖方向仍需确认 |
| `BUILD.PROCESS` | `R(S)/DU` | 单 main、多入口、每职责进程、sidecar、测试替身进程 |
| `BUILD.OWNERSHIP` | `M/P` | 生成文件、用户文件、模板文件、手写区域、合并标记、冲突保护 | 可同时声明多类文件所有权 |
| `BUILD.QUALITY` | `M/P` | JUnit、Checkstyle、PMD、SpotBugs、JaCoCo、依赖检查、格式化、JMH |
| `BUILD.DEPENDENCY` | `M/P` | Maven Central、私服、随工程源码、锁定摘要、许可证清单、SBOM | 仓库来源和供应链证据可以同时启用 |
| `BUILD.CICD` | `M/P` | 仅 CI、CI+CD、GitOps、制品签名、环境晋级、回滚流水线 | 交付链是组件层之外的独立边界；需要声明环境、凭据、制品和回滚 |

Spring、Boot、Netty、运行时不能重复拥有监听、配置、线程池和关闭顺序。工具应生成依赖来源、版本、启动图和独立构建说明。


适用场景：最小单工程、企业多模块、多个进程、Spring 管理、原生低依赖、独立输出工程、CI 和离线构建。

策略清单：`BUILD-P01` 输出工程在仓库外可解析依赖并构建；`BUILD-P02` 框架只保留一个生命周期/监听/池所有者；`BUILD-P03` 生成文件与用户文件分区；`BUILD-P04` 重生成检测冲突而不是覆盖；`BUILD-P05` 依赖、插件、版本和制品摘要可追踪；`BUILD-P06` 选择多模块不等于每个能力都生成一个模块；`BUILD-P07` 质量门禁按本次选择生成并记录未执行项。

配置补充：group/package、模块图、入口、依赖、插件、Java/构建版本、制品源、文件所有权和 CI 命令。

## 20 测试、模拟与开发支持

| ID | 关系 | 候选 |
| --- | --- | --- |
| `TEST.LEVEL` | `M/P` | 单元、组件、协议契约、集成、端到端、场景、回归、性能、长稳、恢复 |
| `TEST.CONTRACT` | `M/P` | 无契约测试、消费者驱动、提供方验证、schema 兼容、消息回放 | 跨服务/消息契约的测试策略；需要定义版本、样本、兼容窗口和失败门禁 |
| `TEST.CLIENT` | `M/P` | CLI、脚本、机器人、浏览器、移动/主机替身、协议回放 |
| `TEST.DETERMINISM` | `M/P` | 假时钟、固定随机、单步 Tick、事件记录/回放、快照比较 |
| `TEST.DEPENDENCY` | `M/P` | fake、mock、stub、Testcontainers、Docker、本地受控服务、共享测试环境 |
| `TEST.FAULT` | `M/P` | 延迟、断连、超时、重复、乱序、丢包、数据库故障、进程退出、磁盘满 |
| `TEST.PERF` | `M/P` | 微基准、协议吞吐、并发机器人、长稳 |
| `TEST.PERF.METRIC` | `M/P` | p95/p99、内存、队列、GC |
| `TEST.CONSOLE` | `R(S)/EP` | stdin、CLI、独立调试服务、管理端点、受控命令 DSL |
| `TEST.DELIVERY` | `M/P` | smoke、自检、失败复现包、启动指南、命令退出码、未执行清单 |

测试配置：场景 ID、种子、时钟、客户端数量、速率、持续时间、断言、环境变量、随机端口、数据隔离、清理、超时、产物路径、失败退出码。远程控制台不得默认开启任意反射执行。


适用场景：协议开发、玩法单测、跨服务契约、客户端模拟、故障复现、性能容量、长稳、恢复演练和本地控制台。

策略清单：`TEST-P01` 测试区分连接可达、进程启动、业务成功和状态恢复；`TEST-P02` 测试输入可复现；`TEST-P03` fake/mock 与真实依赖证据分开；`TEST-P04` 故障注入有边界、恢复条件和退出码；`TEST-P05` 性能结果记录环境、预热、负载和错误率；`TEST-P06` 控制台调度到正确执行域；`TEST-P07` 结束后清理进程、端口、容器和临时数据。

配置补充：场景、种子、时钟、客户端数、速率、断言、超时、故障、端口、环境和产物。

## 21 补充候选

| ID | 关系 | 选项与配置 |
| --- | --- | --- |
| `DEPLOY.MODE` | `R(S)/ENV` | 本地进程、Compose、容器、Kubernetes、VM、托管服务 |
| `DEPLOY.STRATEGY` | `S/ENV` | 一次性替换、滚动更新、蓝绿切换、金丝雀发布 |
| `RECOVERY.MODE` | `G/ENV` | 检查点、备份、快照、重放、租约/fencing、合服、迁服、schema 升级、演练 |
| `IDENTIFIER.SUBJECT` | `M/P` | 账号 ID、玩家 ID、角色 ID、会话 ID、服务器 ID、房间 ID、订单 ID、事件 ID |
| `IDENTIFIER.MODE` | `S/P` | 雪花、UUID、数据库序列、租户前缀 |
| `IDENTIFIER.DETERMINISM` | `M/P` | 时钟、时区、随机种子 |
| `SECRET.MODE` | `R(S)/ENV` | 环境变量、文件引用、密钥服务、证书文件 |
| `SECRET.GOVERNANCE` | `M/ENV` | 证书轮换、脱敏、最小权限、访问审计 |
| `TOOL.PROJECT` | `M/P` | 蓝图、草稿、导入导出、目录版本、离线目录、决策记录、变更历史 |
| `GEN.LIFECYCLE` | `G/P` | 预览、staging、事务写入、重生成、用户文件保护、冲突、回滚、清理 |
| `RESOURCE.SOURCE` | `R(S)/P` | 内置素材、本地素材、远程素材 |
| `RESOURCE.CATALOG` | `M/P` | schema、摘要、版本、许可、适配器、扩展包 |
| `GAME.RULES` | `R(M)/RO` | 状态机、规则 DSL、脚本、玩法配方 |


适用场景：本地进程、容器化、滚动发布、跨版本升级、合服迁服、密钥轮换、工具项目协作和扩展素材管理。

策略清单：`EXT21-P01` 部署模式与职责/状态模型分开；`EXT21-P02` 恢复目标先于备份实现；`EXT21-P03` ID/时间/凭证策略在跨项引用处统一；`EXT21-P04` 生成写盘可预览、可回滚、可恢复；`EXT21-P05` 素材目录校验版本、摘要、许可证和来源；`EXT21-P06` 玩法规则扩展必须连接需求和验收；`EXT21-P07` 新一级主题先进入补充候选，经确认后再升级。

配置补充：部署资源、恢复点、迁移版本、ID 算法、时钟、密钥引用、目录版本、许可和所有权。

## 22 未命名扩展槽

第22项保留为用户后续命名的一级分类。可记录待讨论需求，但不预先定义实现选项、模块或字段；自定义能力扩展归入21，不占用这个空位。

适用场景：用户后续提出无法归入 01–21 的跨领域需求。

策略清单：`EXT22-P01` 未命名前只能保存草稿；`EXT22-P02` 不自动生成模块或默认配置；`EXT22-P03` 命名后建立稳定 ID、作用域、依赖和验收；`EXT22-P04` 与既有主题重叠时引用既有契约；`EXT22-P05` 首次纳入需记录迁移说明。

配置补充：名称、说明、提出者、适用场景、候选项、策略、配置字段、依赖、状态和确认记录。

## 跨项兼容与组合清单

| 组合条件 | 校验结果/处理 |
| --- | --- |
| 浏览器 + 原生 TCP/KCP | 阻止生成浏览器入口，要求 WS/HTTP/桥接端点 |
| 多登录实例 + 进程内 session | 要求粘性、共享 session 或签名凭据，并提示撤销语义 |
| 多逻辑实例共享玩家状态 | 要求 owner、租约、路由、epoch/fencing；共享数据库不足以证明安全 |
| 房间/玩家 Actor + 同步数据库调用 | 要求外部 IO 执行域及回 owner；阻止 owner 线程阻塞等待自身回调 |
| KCP/UDP + 仅控制面 TLS | 单独要求数据面认证/加密/票据；不能显示为全链路安全 |
| Protobuf + 帧同步 | 追加帧时钟、输入序列、确定性、迟到/补帧、回放和重连选择 |
| write-behind + 货币/支付/关键资产 | 要求耐久日志/事务/幂等；只允许在明确丢失窗口后生成 |
| 配置中心更新 + 进行中对局 | 必须选择固定版本、安全点或明确立即更新语义 |
| 分布式调度 + 非幂等副作用 | 要求租约 fencing、幂等键、结果查询和补偿 |
| 自动扩容 + 本地状态/session | 要求状态恢复、路由、排空和迁移；否则只允许无状态扩容 |
| Spring Boot + 自定义 Netty/池 | 指定监听、配置、线程池、关闭的唯一所有者 |
| GM/热更/调试端点 + public 网络 | 要求独立管理面、身份、RBAC、审计、IP/网络限制 |
| 多区域主写 + 强一致跨区业务 | 提示延迟和故障代价，要求明确主写/冲突处理；不自动承诺全球强一致 |
| 旧协议 + 新字段结构热更 | 要求版本协商/双读双写或重启迁移，禁止普通配置热更伪装兼容 |

## 场景覆盖矩阵

| 场景 | 必选关注 | 可选扩展 |
| --- | --- | --- |
| 单人联网/离线成长 | 01、10、13、14、20；可信时间、重复结算、跨设备冲突 | 02 单服、17 支付/BI、09 远程配置 |
| 卡牌/回合 | 01、02、03、06、07、11、13；房间 owner、回合超时、重连快照、结算幂等 | 匹配、回放、观战、赛事 |
| 休闲/派对房间 | 03、05、06、07、11、12、13；慢客户端、有限恢复、房间销毁 | KCP、区域匹配、机器人 |
| MOBA/FPS | 01、02、03、05、06、07、12、13；控制/数据面、UDP/KCP、权威 Tick、容量 | 赛事、观战、回放、反作弊、专用实例 |
| 帧同步/锁步 | 03、07、11、12、14、20；固定时钟、输入帧、确定性、补帧/回放 | 校验、录像、跨平台一致性 |
| MMO/RPG | 01、02、03、04、05、06、10、11、12、13、16、21；玩家/场景 owner、AOI、热点分片、迁移 | 社交、公会、聊天、跨服活动、合服 |
| SLG/持续世界 | 02、03、09、10、11、12、13、17、21；长时任务、离线推进、跨实体补偿、合服 | 区域主写、活动热更、批处理 |
| 社交大厅+多玩法 | 01、02、03、04、07、10、13、17；共享资产、统一身份、跨玩法结果幂等 | 多区域、多渠道、推荐、内容配置 |
| 全球多区域 | 01、02、04、10、16、17、21；区域接入、主写、复制、合规、故障切换 | 边缘网关、区域缓存、跨区匹配 |
| 浏览器游戏 | 01、05、06、07、17、20；HTTP/WS、Origin、浏览器凭据和代理限制 | WebRTC/QUIC 需单独研究 |
| 运营/后台作业 | 01、04、11、14、15、16、17、20；RBAC、审批、审计、幂等、dry-run | 批量导入、对账、数据修复 |

## 目录维护规则

新增候选必须先归入现有维度；无法归入时进入 21 或经用户命名进入 22。每个新增项必须说明是否可多选、是否可重复、作用域、配置字段、失败和关闭策略、场景标签、依赖/互斥和验收。实现目录只能提供 `ImplementationBinding`，不得通过删除候选项来隐藏缺口。

该清单完成的是“可表达和可讨论”的范围。下一阶段先审查整个目录的覆盖和组合表达，再按场景确认正式字段、接口、实现批次和验证。实施先后不删减目录表达范围。

## B3a 固定钱包配方（2026-10-24）

economy.wallet 固定配方已绑定 zero-game-persistence + zero-data-mongo；目录中 MongoDB 其他策略、任意数据域装配、跨服投递仍未验收。

完整字段、API 和验证边界见 [钱包迁移契约](../../migrations/20261024-wallet-ledger.zh-CN.md)。

## B3b 显式钱包投递配方（2026-10-24）

`economy.wallet.delivery` 明确绑定 `account-wallet-outbox-kafka-v1`：独立 Kafka dispatcher/非资产观察 consumer、Mongo inbox 事务、持久重试/隔离和本地审计重放；普通钱包配方不自动启动消息链。配置、来源闭包、指标/日志和 0.x 离线迁移见 [B3b 契约](../../migrations/20261024-wallet-outbox-delivery.zh-CN.md)。这不是通用数据域或所有 Kafka 候选已实现的声明。

## 通用数据域生成状态（2026-10-24）

新增 `zero-data-json` 与 `data-domain.json-crud`，覆盖有界内存 JSON 文档 CRUD（create/read/update/delete、版本 CAS、operationId 幂等）；新增 `zero-data-postgresql` 与 `data-domain.postgresql-json-crud`，复用 bytea envelope/CAS 存储；新增 `zero-data-mongo` 与 `data-domain.mongo-json-crud`，复用 BSON envelope/CAS 存储。PostgreSQL/Mongo 连接均从环境变量读取，runtime 蓝图必须精确绑定对应 `implementationRef`、有效 `componentRef` 和区域边界；未绑定实现保留为 gap。HTTP/鉴权、故障切换、查询能力和跨文档事务仍需逐项推进；B3a/B3b 钱包不等于通用 provider 支持。

Redis 通用 profile `data-domain.redis-json-crud` 已接入；复用 zero-data-json + zero-data-redis，具体主存储、幂等窗口、墓碑和连接边界见 [Redis 迁移说明](../../migrations/20261024-generic-redis-data-domain.zh-CN.md)。


### 服务身份 HTTP 数据域切片（2026-10-24）

通用内存 JSON、PostgreSQL、MongoDB、Redis 数据域可显式绑定 `httpApiRef=zero-data-json-http` 与 `httpAuthentication=service-bearer`。引导工具的数据域页提供统一开关；所有域需为 runtime 并绑定同一存储组件，不支持与账号/房间/钱包固定配方隐式混装。默认关闭。

生成同一 `POST /v1/documents/execute` 适配层、loopback 启动入口和真实 HttpClient 验收程序。外部摘要凭据文件经 `ZERO_DOCUMENT_HTTP_AUTH_FILE` 注入，按域 × CRUD 精确授权，不包含玩家/租户所有权；不得在蓝图写 token、URI 或凭据。缺配置、未知配置及不支持的鉴权类型阻断。

执行上限 64、期限 3 秒；写开始后超时返回结果未知，实际操作退出前不归还名额。版本、CAS、最后 operationId 回放和墓碑语义不变。完整配置、错误映射、轮换和验证边界见[迁移契约](../../migrations/20261024-data-domain-http-auth.zh-CN.md)。这只完成服务身份数据域 HTTP 切片，不代表整个 AUTH/NET/API 候选族已完成。

## 网络候选实现边界（2026-10-24）

TCP/WebSocket 当前可绑定 network.loopback-probe-v1：仅本机诊断、JSON payload、二进制帧和 Java 客户端。NET/PROTO/TEST 整族仍非完成；候选目录中的 UDP/KCP、protobuf、自定义 codec、重连、完整客户端不因本切片完成而获得运行实现。

## UDP 诊断进展（2026-10-24）

UDP 已绑定本机诊断实现，包含报文预算、Java 客户端和异常验收；只表示诊断切片可生成，不表示生产可靠消息、会话恢复或全部 NET/PROTO/TEST 候选完成。KCP 仍为后续独立控制面接入。

## KCP 诊断切片（2026-10-24）

network.loopback-probe-v1 支持 TCP/WebSocket/UDP/KCP 十五种非空组合。KCP 默认关闭，启用时必须附带 TLS 服务身份控制面，短期票据只在 TLS 内传递；数据面 ChaCha20-Poly1305。外部证书/信任及 token 文件通过环境变量注入，不写入蓝图和生成报告。3 秒业务总期限，无应用重试/自动重连/回退；它不是玩家业务网络或通用公网入口。字段、资源预算、局部 ID、生成迁移及验收见 [KCP 契约](../../migrations/20261024-network-kcp-generation.zh-CN.md)。其他 codec、业务会话/重连、TLS/WSS 通用监听及 GUI 客户端继续保留候选状态。

## 认证 Kafka RPC 查询生成（2026-10-24）

COMM Kafka/request-response/静态路由仅在受限查询 profile 中可生成；CFG/OBS 和其他 RPC 候选不自动完成。

见 [迁移契约](../../migrations/20261024-rpc-query-generation.zh-CN.md)与 [历史RPC/配置/监控台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。

## CFG 已实现边界（2026-10-24）

CFG.SOURCE/CSV/MAPPING/LOAD 的本地显式 schema/record/启动全量校验，以及 CFG.PUBLISH/DISCOVERY/CACHE 的显式清单/不可变启动快照子集已接入 `config.csv-startup-v1`。其他来源、字段映射、在线发布、权限、配置包、集群版本和组合业务继续保留候选；OBS独立JVM子集见下节。详情见 [指南](../../guides/csv-config-generation.zh-CN.md)和[历史状态台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。

## 本机 JVM 监控切片（2026-10-24）

OBS.METRIC的固定Prometheus JVM子集、OBS.HEALTH的认证liveness/readiness、OBS.ALERT的四条外部规则已接入 `monitor.jvm-local-v1`；不直接把任意目录OBS设计映射到该独立需求。Trace/OTel、业务指标、抑制/恢复通知、诊断、SLO及部署仍为候选。

见[使用指南](../../guides/monitor-generation.zh-CN.md)、[迁移](../../migrations/20261024-monitor-generation.zh-CN.md)及[历史状态台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。
