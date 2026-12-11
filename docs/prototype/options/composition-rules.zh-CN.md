# 选择关系、补充实现与组合规则

## 2026-10-28 有主资源受限组合

ownership.kafka-static-v1 与 ownership.kafka-nacos-v1 使用 OwnerStatePlan 单一准入：唯一 confirmed 需求、精确 role.owned-state、受管 IO、资源预算及接收/事务双 fence、未知结果、重启、排空等全部策略，七类验收都必须存在。模块存在或选中 COMM.DISCOVERY/Kafka 不会自动产生该业务需求。

静态与 Nacos 的差异只有精确端点发现；owner 始终来自同一 PostgreSQL 权威域。发现歧义/缺失拒绝，不落回轮询或本地；租约/state/收据不能拆库。所有秘密在外部文件，来源不符、混合需求、额外配置及改写绑定拒绝生成。账号/房间迁移不包含在这两个组合中。


## 2026-10-28 账号/房间能力装配增量

账号/房间基座允许启动 CSV 与 JVM 监控各自开关，形成四种精确合法组合。
共享 `AccountRoomFeatures` 与 `AccountRoomCompositionPlan` 决定契约、来源、生成
和验收；不得仅在 UI 放开任意混装。新 core/config-only profile 复用同一业务模板，
关闭监控不生成指标桥接或观测资产，不取得执行器/监听或监控凭据；关闭配置不读
配置根。未知或被编辑的契约继续拒绝，不删除未支持需求。
完整矩阵、默认值和切换规则见[迁移契约](../../migrations/20261028-blueprint-account-room-assembly.zh-CN.md)。

状态：全面候选，尚未确定首版范围或机器 schema。[返回目录](README.md)。与[主清单](catalog-complete.zh-CN.md)、[配置字典](configuration-dictionary.zh-CN.md)、[策略表](policy-decisions.zh-CN.md)共同使用。

## 组合的基本单位

一个项目包含多个区服、职责、部署、端点、链路、数据域、配置集和任务。每个对象有独立 ID；一个“实现选项”绑定到具体对象，而不是覆盖整个项目。

| 关系 | 如何展示和保存 | 示例与约束 |
| --- | --- | --- |
| 单选 S | 对同一语义位置选一个值 | 同一网络通道使用一个传输；多个端点分别使用 TCP、WS、UDP |
| 多选 M | 独立能力集合，每项可以有配置 | 同一入口可同时做身份校验、限流和消息认证；集合不能包含互斥实现 |
| 重复对象 R(S) | 增删对象，每个对象单选一个 provider | 三个身份提供方、两个数据库、两条 HTTP 出站连接 |
| 重复对象 R(M) | 每个对象再包含多个特性 | 一个部署单元合并登录和大厅，另一个部署对局职责 |
| 流程图 G | 带顺序、分支、条件、失败出口 | 区域筛选→容量筛选→owner 路由；不是同时套用三个最终均衡算法 |
| 配置 V | 类型化字段、引用、单位、取值域 | 错误码结构、资源预算、CSV 头定义，不做成“选哪些状态”的复选框 |
| 派生 D | 只读计算结果或允许显式覆盖的建议 | 生成依赖、所需端点、连接预算；不得静默改变用户已经确认的架构 |

“不启用/不需要”“尚未决定”“没有实现”分别记录。前者是设计决策，中间是未知需求，后者是实现缺口。可选能力关闭时不输出其参数；已启用能力的必要生命周期、约束和资源回收不能随意关闭。

## 容易混淆的父子关系

| 主清单维度 | 内部选择方式 | 可组合关系 |
| --- | --- | --- |
| AUTH.SOURCE / AUTH.SERVER / AUTH.SESSION | 提供方各自单选认证方式；服务部署独立选；每类凭据独立定义 | OIDC + Redis 会话 + 接入票据 + 游戏网关可共存；mTLS 服务凭据不能冒充玩家凭据 |
| AUTH.ACCOUNT / ADMIN.ACCOUNT.CAPABILITY | 账户结构单选；GM 后台的游客升级、找回、合并、家庭组、组织成员、封禁、申诉、注销、数据导出分别启用 | 账号结构属于玩家认证；运营能力属于管理面。一个账户可绑定多个提供者；需指定冲突和撤销策略；家庭组和组织成员分别定义成员边界；封禁、申诉、注销和数据导出不是同一个开关 |
| REALM.MODEL / CHANNEL / MATCH | 逻辑世界、频道与对局池分别建对象 | 同一区服可有世界频道和临时副本；区服、频道、场景不能共享一个无语义 serverId |
| ROLE.TOPOLOGY / OWNER / DEPLOYMENT | 职责拓扑单选，状态归属和部署映射分开 | 拓扑选择后，Actor、中心、水平实例仍需在部署与状态边界中确认；同一状态归属域只允许明确的一套写入规则 |
| COMM.CALL / EVENT / SEMANTIC | 每链路选传输实现，每消息族声明语义 | gRPC 请求、Kafka 事件、自定义 TCP 推送可共存；broker 不自动提供请求响应契约 |
| NET.TRANSPORT / FRAMEWORK / IO | 端点→框架→平台 IO 后端条件展开 | Netty+TCP+NIO，Netty+WS+epoll 均为候选；AIO 不是所有框架通用插件 |
| CONN.HEARTBEAT / LIFECYCLE | 心跳手段可组合；连接状态机由协议定义 | 应用心跳、TCP keepalive 可同时启用；不得通过取消“关闭状态”破坏清理 |
| PROTO.SERIALIZATION / SYNC | 消息族各自选编码与同步语义 | 同端点可协商不同编码但需分发器；快照与输入消息可同时存在，不能混用同一无标签 payload |
| HOT.SCOPE / METHOD / APPLY | 每发布对象选机制，独立选生效时机和分发 | CSV 新快照可与插件升级并存；活动插件和数值表按依赖包联动 |
| CFG.SOURCE / MAPPING / CACHE | 每来源单选格式；映射、索引和 registry 可组合 | CSV→ItemConfig→只读索引→ConfigRegistry；不能把四者当互斥替代品 |
| DATA.STORE / WRITE / CONSISTENCY | 一个数据域可有主存储、读模型、缓存、日志各自绑定 | PostgreSQL 主库+Redis 缓存+outbox+搜索索引；多存储写入需指定事实来源及更新流程 |
| SCHED.LOCAL / PERSIST / DISTRIBUTED | 触发器、持久化、分配器独立选 | cron+数据库任务表+分片 worker；时间轮可以只负责本地到期触发 |
| EXEC.MODEL / POOL / CALLBACK | 执行域各自单选模型；池和执行域可多对一受管绑定 | 房间串行+RPC异步+数据库阻塞池+寻路池；串行执行不必绑定永远同一物理线程 |
| ERR.REPRESENTATION / ACTION | 领域 Result 与系统异常可共存；动作按分类有序选择 | 业务拒绝直接返回，依赖超时进入查询或有限重试，不能一键“所有错误重试” |
| LOG.FACADE / BACKEND / SINK | 系统与业务门面可组合；同日志框架绑定唯一后端；出口可多个 | SLF4J+Logback+控制台和文件+collector；不同时引入相互循环的日志桥接 |
| OBS.METRIC / TRACE / HEALTH | 度量、追踪、健康相互独立 | Micrometer 记录指标并导出 Prometheus；OTel追踪；避免重复采集和重复上下文桥接 |
| EXT.GM / PAY / BI | 每集成单独定义入站/出站/事件接口 | 同一个渠道可以承载身份与支付，但凭证、幂等键和授权用途分开 |
| BUILD.CONTAINER / WEB / MODULE | 应用容器、Web栈、模块布局分别选 | Spring Boot 基于 Spring；WebFlux 不等于必须全业务响应式；模块不等于进程 |
| TEST.DEPENDENCY / LEVEL | 测试套件可以使用不同替身/真实环境 | 单元测试用 fake，契约测试用真实 provider；报告不互相代替 |
| DEPLOY.MODE / RESOURCE.CATALOG | 每环境的部署组和每素材源独立选择 | 本地原生启动、联调 Compose、线上编排；目录源可合并但冲突和信任有规则 |

## 补充实现维度

下面覆盖主清单中需进一步拆开的分支。技术名称为代表性候选，可以增加自定义 provider；不以品牌列表代替能力契约。

| ID | 关系/作用域 | 实现选项及条件 |
| --- | --- | --- |
| `AUTH.FACTOR` | `M/P` | 密码、OTP、TOTP、Passkey、设备密钥、风险挑战、恢复码；按玩家/管理分域配置，找回不能绕过绑定证明 |
| `AUTH.BROWSER` | `R(S)/EP` | BFF+HttpOnly Cookie、浏览器授权码+PKCE、平台 SDK、匿名演示；Cookie 分支需 SameSite/CSRF，原生客户端另选安全凭据存储 |
| `AUTH.FEDERATION` | `R(S)/P` | Keycloak 等自托管 IdP、云身份服务、Apple/Google 等 OIDC、微信等渠道票据、Steam/EOS 等游戏平台；绑定准确验证协议及账号映射 |
| `REALM.PARTITION` | `R(S)/RL` | 静态地图、网格、四叉树/八叉树、区域树、玩家归属、哈希/范围、动态热点拆分；AOI 可单独实现，不能自动等同可迁移分区 |
| `REALM.CROSSPLAY` | `V/RL` | 跨平台/跨渠道开关、输入设备分组、地区/版本池、跨区组队、赛季/赛区和新手保护；公平性与等待时间冲突需定义 |
| `ROLE.AUTHORITY` | `S/RO` | 服务端权威、客户端权威但结果验证、混合权威、可信 dedicated host、玩家 listen host、P2P协调/中继；主机可信度、作弊边界和迁移另行确定 |
| `ROLE.SERVICEFORM` | `S/DU` | 常驻 JVM、按局临时实例、按需 worker、函数/serverless、托管后端集成、自建服务；长连接、冷启动、时限、状态存活按目标核验 |
| `COMM.BROKER` | `R(S)/LK` | Kafka、RabbitMQ、NATS/JetStream、Redis Streams、Pulsar、RocketMQ、云队列、数据库 outbox；持久化、顺序/延迟队列/事务分别配置；Redis Pub/Sub 是易失通知分支 |
| `COMM.REGISTRY` | `R(S)/LK` | 静态清单、DNS/SRV、Nacos、Consul、etcd、ZooKeeper、Kubernetes Service/Endpoint、自建目录；只使用适配器明确提供的能力 |
| `COMM.COORDINATOR` | `R(S)/RO` | 外部一致性存储、数据库条件写、分片分配器、显式单节点；lease、选主、锁和 fencing 不合成一个“分布式锁”开关 |
| `NET.BROWSER` | `R(S)/EP` | HTTP/WS、SSE、长轮询、WebTransport、WebRTC DataChannel；后两者需目标浏览器/平台和服务端适配评估 |
| `NET.PEER` | `G/EP` | 信令、ICE/STUN、TURN/relay、端口映射、直连探测、中继降级、主机迁移；服务端可仅生成协调/验证部分，客户端部分另列缺口 |
| `NET.UDPSECURITY` | `R(S)/EP` | DTLS、QUIC 安全传输、受审查的应用安全通道；KCP 自身不提供加密；密钥协商、nonce/序列与防重放不可省略 |
| `CONN.DELIVERY` | `R(S)/LK` | 可靠有序、可靠无序、不可靠序列化、最新状态覆盖、消息族优先级、独立通道；TCP 上层丢弃不能消除底层队头阻塞 |
| `PROTO.REALTIME` | `M/LK` | Tick 输入、状态差量、快照基线、量化/压缩、兴趣过滤、输入冗余、确认窗口、客户端预测/校正、回滚重演；每能力标明客户端配套要求 |
| `PROTO.FRAMESYNC` | `G/LK` | 固定输入延迟、动态缓冲、输入超时占位、断线托管、校验哈希、回放、rollback；跨端确定性不因选 codec 自动成立 |
| `HOT.ENGINE` | `R(S)/TK` | Lua、JavaScript、Wasm、规则解释器、ClassLoader 插件、Instrumentation、代理替换、增强 JVM；语言运行时、依赖、沙箱和状态转移需独立验证 |
| `CFG.CENTER` | `R(S)/DA` | Nacos、Apollo、Consul KV、etcd、云配置、对象存储版本包、自建发布接口；业务整包发布和运行参数订阅不可混用 |
| `CFG.RELATION` | `M/DA` | 单主键/复合键、多索引、枚举引用、跨表引用、继承/覆盖、本地化、分级/区服变体、表达式、二进制预编译；表达式执行受限且可复现 |
| `DATA.PROVIDER` | `R(S)/DA` | PostgreSQL/MySQL/MariaDB、SQLite/H2、MongoDB、Redis/兼容实现、Cassandra/ScyllaDB、DynamoDB 类托管 KV、对象存储；能力与运维成本按数据域选择 |
| `DATA.READMODEL` | `R(S)/DA` | 数据库索引、Redis 结构、Elasticsearch/OpenSearch、ClickHouse、对象湖、图/时序库按需；异步投影须定义延迟和重建 |
| `DATA.CACHEPROVIDER` | `R(S)/DA` | 有界内存 map、Caffeine、Redis、Memcached、provider 自带缓存；TTL、max-size/weight、淘汰/失效语义需统一 |
| `DATA.TRANSACTION` | `R(S)/DA` | 单库事务、版本 CAS、单 owner 命令、Saga/补偿、outbox/inbox；XA/两阶段提交为受限候选，需明确 coordinator 和阻塞恢复成本 |
| `DATA.CHANGEFEED` | `R(S)/DA` | 应用事件、outbox轮询、CDC/变更流、定期增量、全量重建；游标持久性、重复和 schema 演进独立配置 |
| `SCHED.WORKFLOW` | `R(S)/TK` | 本地状态机、持久任务表、Quartz、外部工作流引擎（如 Temporal）、定时平台；长业务恢复与毫秒 Tick 使用不同契约 |
| `EXEC.ORDER` | `S/RO` | FIFO、按实体顺序、分区顺序、优先级、公平轮转、按 deadline；同一状态的正确性优先于优先级插队 |
| `EXEC.CPU` | `R(S)/DU` | ForkJoin/工作窃取、固定计算池、批并行、原生库/独立计算服务；共享状态必须用快照与结果提交，不跨线程直接改玩家 |
| `BIZ.WORLD` | `M/RO` | AOI、空间索引、场景切换、跨区传送、导航、天气/时间、世界事件、兴趣订阅、动态实体、驻留/卸载 |
| `BIZ.MATCHMAKING` | `G/RO` | FIFO、MMR/Elo/Glicko 类评分、组队匹配、延迟/地区、平台/输入方式、逐步放宽、机器人补位、自建房间；目标权重和超时冲突需可解释 |
| `BIZ.SOCIAL` | `M/DA` | 好友/屏蔽、在线状态、私聊/群聊、公会、队伍、聊天审核、举报、语音供应商；聊天/语音数据面可由外部平台提供 |
| `BIZ.PROGRESSION` | `M/DA` | 任务、成就、等级、赛季、通行证、签到、离线收益、抽取/掉落、库存/装备、商店/交易、用户内容目录；每项有规则输入和结果耐久边界 |
| `BIZ.SPECTATOR` | `M/RO` | 实时观战、延时观战、回放、赛事裁判、广播出口、断线机器人托管；信息权限/延迟和回放版本独立配置 |
| `ERR.SUPERVISION` | `G/RO` | 单任务失败、重启实体、暂停分片、隔离插件、进程 fail-fast；重启预算及状态可恢复性决定动作 |
| `LOG.SCHEMA` | `V/DA` | 事件定义、必填/可空、schema版本、公共上下文、PII分类、去重键、敏感字段遮蔽、事件生成代码 |
| `OBS.BACKEND` | `R(S)/ENV` | Prometheus/Grafana、OTel Collector、Jaeger/Tempo、Loki/OpenSearch、云监控、JMX/JFR；采集 API 与存储后端分别绑定 |
| `EXT.ADMIN` | `M/EP` | 只读查询、批命令、命令进度、审批、导入导出、回滚/补偿、公告、封禁、资产修复；不承诺自动生成完整运营 Web 产品 |
| `EXT.LIVEOPS` | `M/LK` | feature flag、实验分组、活动运营、推送、客服/举报、内容审核、语音/聊天平台；分组一致性与玩法配置版本联动 |
| `DEF.PROFILE` | `R(M)/ENV` | 按玩法、资源等级、网络、耐久、部署平台组合预设；冲突显式展示，不按“最后一个选中项”偷偷覆盖 |
| `BUILD.PACKAGE` | `S/DU` | 普通 JAR+依赖目录、fat JAR、Boot JAR、jlink运行时、容器；native-image 为条件候选，反射/动态加载/热更须检查 |
| `BUILD.CODEGEN` | `R(S)/P` | Dart 预生成文本源码、输出工程构建插件、外部编译器任务；所有输入/版本/产物声明，工具规划不执行 Java |
| `TEST.MODEL` | `M/P` | 性质测试、状态机/模型测试、模糊协议、竞态重复执行、网络虚拟化、快照测试、影子流量脱敏、回放对账；mock 不证明并发/分布式语义 |
| `TEST.ORACLE` | `V/P` | 不变量、资产守恒、单 owner、顺序、幂等、延迟窗口、最终状态、资源释放、独立构建、客户端互操作 |
| `DEPLOY.PLACEMENT` | `R(M)/ENV` | 地区/可用区、亲和/反亲和、故障域、宿主资源限制、进程守护、Windows服务/systemd、对局实例分配器、托管游戏服务器 |
| `TOOL.EXTENSION` | `R(S)/P` | 声明式选项包、模板包、契约适配包、自定义 Dart 扩展（单独评估加载方式）；目录元数据不等于任意代码执行授权 |

## 能力、放置与消息：一等组合单位

业务能力是用户输入，其余对象是推导结果。中心、登录、核心节点只是部署位置，不携带固定职责；一个中心部署可以承载 0..N 个角色，空白中心是合法状态。

| 关系 | 基数 | 规则 |
| --- | --- | --- |
| 能力 → 角色 | N:1 | 多个能力可以落到同一角色（例如区服目录 + 区服状态），角色仍只有一个状态 owner 和一份放置 |
| 角色 ↔ 部署 | M:N | 通过 `RolePlacement` 表达；一个角色可放在多个区域/分片，一个部署可承载多个角色；资源预算按部署计一次 |
| 角色 ↔ 执行域 | 1:N | 一个角色可以有多个执行域（分片 actor、工作池、调度器）；执行域描述“怎么执行”，不定义业务语义 |
| 角色 ↔ 数据域 | 1:N | 每个状态 scope 只有一个活跃写 owner；读模型、缓存和审计副本不是写 owner |
| 消息 ↔ 角色 | M:N | 一条消息可以有多个生产者和消费者，语义 owner 唯一 |
| 消息 ↔ 链路 | M:N | 一条消息可以绑定多条链路，一条链路可以承载多个消息族；链路只负责传输、发现、连接池、TLS、限流和断路 |

状态 owner 的声明是双向核对：数据域的 `ownerRef` 是写事实，角色 `stateOwnerFor` 是角色侧声明。角色声明某域时，该域 `ownerRef` 必须是它（`OWNER-02` 阻断）；数据域的 `ownerRef` 指向某角色时，该角色必须声明该域（`OWNER-04` 阻断）。只写一侧会让“谁拥有这份写事实”取决于读哪份数据。若已有别的角色声明该域，方向一已经报出冲突，方向二不再重复报。形态模板和能力模板都会给同一角色带来数据域时，生成器把两边合并成一次完整声明，不会因为能力已经声明了 `data.session` 就漏掉形态模板的 `data.account`。

发行渠道与游戏内频道是两套语义：`DIST.CHANNEL`、`DIST.CHANNEL.VISIBILITY`、`DIST.CHANNEL.ACCOUNT` 描述包体、平台、账号映射和区服可见性；`REALM.CHANNEL`、`REALM.CHANNEL.PARTITION` 继续描述游戏内频道与分线。渠道可见性只过滤目录读模型，不写回区服事实；渠道适配器默认内嵌登录/网关，独立部署是高级选项。

推导顺序固定为：业务能力 → 角色束 → placement → 执行域 → 数据域 → 消息契约 → 链路绑定 → 选择 → 需求与验收。未知能力保留为缺口，不替换成相近角色，也不因部署定位反推职责。

消息治理默认值：

- 命令按业务键有序、按命令 ID 幂等；超时进入未知结果，按幂等键查询，不自动重复。
- 事件至少一次 + 消费端去重 + 死信；广播报告部分成功。
- `exactly-once` 只在明确边界内声明，需要同时给出边界、去重键和失败动作。
- 每条消息族只能有一个重试 owner；重试 owner 来自生产者、消费者或显式的 producer/consumer/none。

装配图追踪：装配端口来自能力契约（能力需求 `port.capability.<能力>`，基线需求 `port.core.gameplay`、`port.identity.access`、`port.admin.operations`），只有同时声明 `sourcePortRef` 和 `targetPortRef` 的链路才成为装配边，边上用 `messageRefs` 记录承载的消息族。承载消息但缺少成对端口的链路不会被补造端口，而是报告 `MESSAGE-07` 缺口；没有放置的角色报告 `PLACEMENT-06` 缺口。两类缺口只阻止“装配已闭合/可运行”的声称，不删除需求、角色或消息。

入口接入边界与“忘记建模端口”分开表达：缺端口且端点含入口角色（`role.gateway`/`role.api`）的链路写 `externalIngress=true` 与 `externalIngressRef=<入口角色>`，`MESSAGE-07` 采用“对外接入边界”的表述，不再列出不存在的缺失端点。客户端接入是外部边界，不是内部能力之间的契约端口，因此不为它伪造 `core.ingress` 需求或契约；入口消息仍然不进装配图。

链路按消息端点派生，一条链路只表达一个方向：生产者与消费者不同时，复用已有同向链路（例如管理→账号复用 `link.admin-account`），没有同向链路才新建 `link.<生产者>-<消费者>`；生产者与消费者相同时（Actor 自己读写的快照）落在 `link.<角色>-local` 的本地执行域链路上，不伪装成跨进程传输。消息族的权威方向是消息契约的 `linkRefs`，链路的 `messageRefs` 只是反向引用；两者不一致或指向不存在的消息时报 `MESSAGE-08`。同一消息族被多个能力声明时只保留一个契约：归属数据 owner 的声明胜出，其余能力只贡献生产者/消费者（例如 `AuditEvent` 归审计写 owner，管理面只是生产者）。

手写消息契约：除了能力派生，消息也可以在“服务器间通信”步骤手写。创建时必须一次选定语义 owner、至少一个生产者、至少一个消费者和至少一条承载链路，并声明语义、交付、`deadlineMs`、唯一重试 owner 与 `schemaRef`；缺任一项时表单拒绝创建并逐条说明，而不是存出一条立刻被 `MESSAGE-02..06` 阻断的契约。手写契约不带 `capabilityRef`，用 `manual=true` 标记来源；ID 形如 `message.<family>`（小写字母、数字、下划线），与任何既有对象 ID 冲突时拒绝创建，不自动改号。创建、改绑和删除都会同时写回契约的 `linkRefs` 和所绑定链路的 `messageRefs`（反向索引按消息 ID 排序）：只写一侧会让同一条关系出现两个来源，或留下指向已删除契约的悬空引用。能力派生契约在编辑器里只允许改 `deadlineMs` 与重试 owner；删除只对手写契约开放，因为派生契约由能力选择决定。

区域作用域：每个数据域显式声明 `regionScope`（`regional` 每区自写 / `global` 单一写区域）、`regions` 和 `writeRegion`。`regions` 是“这份数据出现的区域”，不是“可以写入的区域”：多区域部署下全局数据同样覆盖全部区域，`writeRegion` 只是其中唯一能写的那个，其余区域靠 `replication` 声明的只读副本读取——只列写区域会让同一对象的 `regions` 与 `replication` 互相矛盾，也让跨区读取无处可查。区域作用域只声明写 owner 的分布，不改变业务契约、消息语义和验收。

数据域 runtime 生成绑定必须给出 `generationMode=runtime`、已注册 `implementationRef`、存储 provider 和真实 `componentRef`；provider/module/component 依赖进入组合计划。未绑定实现的 plan 数据域保留 gap。当前通用实现包括 `zero-data-json` 有界内存 JSON CRUD、`zero-data-postgresql` bytea envelope JSON CRUD 和 `zero-data-mongo` BSON envelope JSON CRUD；新增 Redis envelope JSON CRUD profile；仅同一 Redis 组件、无 TTL、持久墓碑、最后 operationId 回放；混合 provider 继续阻断。不能根据目录候选或已有钱包专用实现推断全部策略完成。

数据域区域作用域编辑：`regional`/`global`、覆盖区域、写区域和复制/读取策略集中在“数据与持久化”步骤的“数据域区域作用域”区，不再只能手写对象属性 JSON。区域作用域下拉在后、覆盖区域用勾选、写区域下拉只列出已勾选的区域；从 `regional` 切到 `global` 时不替用户默认一个写区域（`per-region` 不是真实区域，会被清掉），由 `REGION-01` 阻断直到选定真实区域；卡片同时显示写 owner 与所属服务器，避免把“数据在哪个区域写”和“数据在哪台服务器上”混为一谈。控件只写声明值，判定仍由校验器给出。配置值的 `scopeRef` 指向它覆盖的作用域对象（例如 `auth.sessions[].ttl` → `data.session`），为空表示该作用域全部对象共用的默认值；编辑配置值不会丢掉 `scopeRef`。

配置解析链：每条配置路径按覆盖位置从具体到全局排序——具体落位 → 对象覆盖（角色/执行域/数据域/消息/链路/端点）→ 部署覆盖 → 区域覆盖 → 对象作用域默认值 → 部署默认值 → 区域默认值 → 工程/环境默认值。带 `scopeRef` 的显式覆盖优先于任何不带 `scopeRef` 的同族默认值；同一层有多个值且值不同时工具不按定义顺序挑一个，而是阻断（`CONFIG-05`）。解析链随计划导出（`configurationScopes`），只记录覆盖位置与来源，不复制值。运行时按区域/部署分层加载、热更新生效顺序与缓存回退仍未实现，属 gap，不要假设运行时会自动回落。

放置编辑器的保存前拦截：对话框在保存前拦下两类“落盘即错误”的输入——重复放置标识（同一角色 + 部署 + 作用域，再保存会覆盖既有放置）与重复活跃写 owner（`OWNER-03`）。提示在改动生效时立即出现或消失，不需要先点一次保存；保存被拒时对话框留在原地并说明原因，不写入任何对象。拦截只解释冲突、点名既有放置的 ID，不替用户合并、改 `stateOwnerMode` 或换作用域。判定与校验器共用 `prototype-domain` 的 `placement_owners.dart`（`placementIdentityKey`/`placementOwnerKey`、`placementIdentityConflicts`/`placementOwnerConflicts`），不另写一套拼接规则；校验器仍是权威，导入或手改的蓝图照旧报 `PLACEMENT-03`/`OWNER-03`。对话框只拦截这条放置自身的冲突，其他诊断不在保存时阻断。

服务器配置：每台服务器声明暴露方式（外部可达 / 仅内部 / 仅本机）、对外协议与端口、访问限制、职能（游戏逻辑、战斗与房间、匹配、中心、区服目录、排行与世界 Boss、协调、全局 Actor、发行渠道、GM 管理、审计、定时任务、观测）以及是否参与热更。部署对象写入 `exposure`、`externalProtocol`、`externalPort`、`restriction`、`logicRole`、`logicRoles`、`hotUpdate`、`listeners` 和 `endpointRefs`；`listeners` 同时包含对外/本机入口与内部监听（协议 + 端口 + 暴露方式 + 限制）。端口是服务器独占资源：同一服务器内任意两条监听占用同一端口即阻断（`SERVER-03`），与监听类别无关——两条同类内部监听抢同一端口同样会在启动时失败。架构总览的服务器卡片列出该服务器的完整监听清单（类别 + 协议:端口），内部与管理监听不再只能从某条链路的端口上间接推断。默认值只作为起点：入口进程对外、管理面仅本机、其余仅内部；对外可达必须带访问限制，否则阻断。

模块归属：数据域、定时任务、配置集、消息契约和链路都显式写出所属服务器——数据域/任务/配置集写 `deploymentRef`，消息契约写 `producerDeploymentRefs`/`consumerDeploymentRefs`，热更任务写 `targetDeploymentRefs`。不再让“这个模块跑在哪台服务器上”只能靠角色链反推；引用悬空时报 `SERVER-04`。

服务器模块组件与服务器间关系：架构总览的“服务器模块组件”从同一份蓝图投影角色/放置、数据域、任务、配置集和消息契约：组件只读、按部署聚合，消息在生产者/消费者服务器各出现一次并标注“产出/消费”；没有解析到部署的对象进入“未归属模块”，不静默回落到其它服务器。这里的“模块”仍是已有归属对象，不是新的构建单元，也不把 `BUILD.MODULE` 或 `ProviderBinding.moduleId` 当作部署模块。服务器间关系只定义四类：①**调用**——`kind=server` 且两端部署不同的链路，带传输、验证和端口；②**消息路由**——消息生产者与消费者部署不同，可能复用调用链路，不是额外物理连接；未绑定链路时显示“未绑定传输链路”，不伪造网络边；③**数据依赖**——`kind=data` 且两端部署不同，只表示数据 owner 在另一台服务器，不是网络调用；④**热更分发**——热更任务 owner 部署到 `targetDeploymentRefs` 中不同服务器的控制面关系，不是业务调用。客户端接入、外部集成、同部署链路和同部署消息不进入服务器间关系；连接矩阵仍是链路视图，模块组件回答“这台服务器上有什么”，关系回答“跨服务器靠什么连”。

连接矩阵：链路按两端解析出 `kind`（client / server / data / integration）、`sourceDeploymentRef`/`targetDeploymentRef`、`transport`、`security`、`exposure` 与 `targetPort`。客户端接入是对外边界（来源留空，`externalClient=true`）；服务器间调用使用目标服务器的内部监听协议和端口；同一部署内是 `同进程调用`；数据访问与外部集成单独分类，不混进服务器连接矩阵。目标服务器没有声明对应内部监听时报告 `SERVER-08` 缺口：同一服务器需要对不同来源使用不同协议时，必须补第二个内部监听，而不是让链路自己编造协议。

组件边界：数据库、缓存、消息代理、对象存储、配置中心、观测后端、API 网关和支付网关是独立的 `component` 对象，不是角色属性或存储名称。自托管组件写 `runtime=selfHosted` 与 `deploymentRef`，必须声明 `health`、`port`、`security` 和依赖；托管/外部组件写 `runtime=managed|external`，不得伪造项目内 `deploymentRef`。持久化数据域通过 `componentRef` 指向存储组件；可靠事件通过 `brokerComponentRef` 指向消息代理；外部集成通过 `componentRef` 指向支付/平台组件。组件依赖不自动补全，缺失时保留 `COMPONENT-*` 缺口；组件对象也不代表真实 provider 已部署。

| 关系 | 基数 | 规则 |
| --- | --- | --- |
| 组件 → 部署 | N:1（自托管） | 一个自托管组件只归属一个部署；托管/外部组件不占项目内部署 |
| 组件 ↔ 数据域 | 1:N | 一个存储组件可以承载多个数据域；每个持久化数据域必须有可解析的 `componentRef` |
| 组件 ↔ 消息 | 1:N | 可靠事件、死信和重放绑定消息代理组件；没有代理时保留缺口，不伪造异步链路 |
| 组件 ↔ 集成 | 1:N | 支付/平台/推送等外部集成绑定外部组件，声明出口、密钥引用和回调验签边界 |
| 组件依赖 | DAG | 依赖必须存在于同一蓝图；缺失依赖不自动补全，环依赖应阻断（后续 `COMPONENT-07`） |

多协议与逐链路选择：同一台服务器可以声明多条内部监听（例如 `gRPC:10020` 与 `HTTP/REST:8080`），快速开局在服务器卡片里用“添加协议”声明；生成器只在显式监听没有覆盖默认内部传输时才追加派生的自动监听——显式声明 `gRPC:12011` 而默认传输也是 gRPC 时，不会再多出一条 `gRPC:10010`，否则同一协议会出现两条监听、端口解析还会取到派生值而不是用户声明值。链路协议不再只能继承目标服务器的默认内部传输：架构编辑器里的“链路协议”区按目标服务器分组，为每条服务器链路单独选择协议，端口取目标服务器上该协议对应的监听，并写入 `transportOverride=true`。因此 A→C 可以走 HTTP、B→C 可以走自定义 RPC，只要 C 同时监听这两种协议。组头显示该目标已声明的监听与组内链路数；组内两条以上时提供“整组设为”，把该组全部服务器链路一次写成同一个监听（一次写回，不产生逐条中间态），同进程调用的链路不参与整组设置。协议重复（`SERVER-11`）与端口与监听不一致（`SERVER-12`）是缺口而不是静默修正：工具不替用户猜“应该连哪个端口”。同一协议在目标服务器上开了多个端口时，链路必须自己指定端口：编辑器下拉按“协议 · :端口”逐条列出监听，选中即写入 `targetPort`；未指定、或指定了不在该协议监听中的端口，都会报 `SERVER-13`，直到选定其中一条为止。

热更目标：每台服务器有 `hotUpdate` 开关，`task.hot-update` 写 `targetScope`（`all`/`selected`）与 `targetDeploymentRefs`。所有服务器都参与时是 `all`；有服务器退出热更时是 `selected` 并列出目标。目标为空、指向不存在的服务器、包含未开启热更的服务器，或 `all` 没有覆盖全部服务器，都报告 `SERVER-06`，不在执行阶段才失败。

游戏逻辑服务器：由 `logicRoles` 中的“游戏逻辑”识别，不由定位标签推断；可以有多台（按世界、区服或房间分片）。没有任何服务器承担游戏逻辑时报告 `SERVER-07` 缺口；空白中心、纯后台或观测拓扑不因此被阻断。

诊断编码（阻断项必须修复后才能声称设计闭合；缺口与警告保留在设计里，但阻止“装配/运行已闭合”的声称）：

| 编码 | 触发条件 | 级别 | 修复动作 |
| --- | --- | --- | --- |
| `PLACEMENT-01` | 自定义拓扑缺少必需部署节点（gateway/login/game） | error，阻断 | 补必需节点，或关闭对应能力开关后重新生成 |
| `PLACEMENT-02` | 顶层放置引用的角色/部署/作用域不存在 | error，阻断 | 创建被引用对象，或删除该放置 |
| `PLACEMENT-03` | 同一角色在同一部署和作用域上重复放置 | error，阻断（编辑器保存前即拦截） | 合并重复放置，或改用不同 `scopeRef` 表达分片 |
| `PLACEMENT-04` | 角色兼容字段 `deploymentRef` 与顶层放置不一致 | error，阻断 | 以顶层 `placements` 为准修正兼容字段 |
| `PLACEMENT-05` | 放置对象的 `scope` 不是 `placement` | error，阻断 | 修正 `scope`，或把对象移出放置集合 |
| `PLACEMENT-06` | 角色没有可解析的放置（无顶层放置、部署未列出、`deploymentRef` 为空） | gap，不阻断 | 生成顶层 `rolePlacement`；否则不能声称部署闭合 |
| `PLACEMENT-07` | 角色内联 `placements` 指向不存在的放置，或指向别的角色的放置 | error，阻断 | 以顶层放置重建内联引用，或删除过期引用 |
| `OWNER-02` | 同一状态作用域出现两个写 owner，或角色声明与数据域 owner 不一致 | error，阻断 | 保留唯一写 owner，其余改为读模型或副本 |
| `OWNER-03` | 同一角色在同一作用域上有两个活跃写 owner | error，阻断（编辑器保存前即拦截） | 把非活跃放置改为 `stateOwnerMode=passive`，或改用不同作用域 |
| `OWNER-04` | 数据域的 `ownerRef` 指向某角色，但没有任何角色在 `stateOwnerFor` 声明该域 | error，阻断 | 在 owner 角色的 `stateOwnerFor` 声明该域，或把 `ownerRef` 改为真正声明它的角色；读模型、缓存和副本不要占用写 owner |
| `MESSAGE-02` | 消息缺 owner/生产者/消费者/链路绑定，或引用不存在、端点类型不符 | error，阻断 | 补唯一语义 owner、至少一个生产者和消费者，并绑定承载链路 |
| `MESSAGE-03` | 消息缺少唯一合法重试 owner | error，阻断 | 指定生产者/消费者之一，或显式 `producer`/`consumer`/`none` |
| `MESSAGE-04` | 消息语义缺失或不在允许集合 | error，阻断 | 使用 `command`/`event`/`query`/`request-response`/`broadcast`/`snapshot`/`stream` |
| `MESSAGE-05` | 消息交付保证缺失或不在允许集合 | error，阻断 | 声明 `at-least-once`/`at-most-once`/`exactly-once`/`best-effort` |
| `MESSAGE-06` | 消息缺少 schema 引用 | error，阻断 | 绑定协议/schema 对象，或声明 schema 版本 |
| `MESSAGE-07` | 消息绑定的链路没有成对装配端口（含入口对外接入边界） | gap，不阻断 | 补契约端口；入口边则确认它属于外部边界，不装配 |
| `MESSAGE-08` | 链路 `messageRefs` 与消息 `linkRefs` 不一致，或指向不存在的消息 | error，阻断 | 以消息 `linkRefs` 为权威修正链路反向引用 |
| `COMPONENT-00` | 选择/引用了未登记的组件 ID | gap，不阻断 | 在组件目录登记，或移除选择 |
| `COMPONENT-01` | 持久化数据域没有绑定可解析的存储组件 | gap，不阻断 | 绑定 PostgreSQL/Redis/MongoDB 等组件，或声明外部存储 |
| `COMPONENT-02` | 声明死信的可靠事件没有绑定消息代理组件 | gap，不阻断 | 绑定 Kafka 等组件，或声明 direct delivery |
| `COMPONENT-03` | 支付/平台等外部集成没有绑定外部组件 | gap，不阻断 | 绑定支付/平台组件，或声明 managed external |
| `COMPONENT-04` | 组件缺少运行方式或健康检查 | gap，不阻断 | 补 `runtime` 与 `health` |
| `COMPONENT-05` | 自托管组件没有归属部署，或外部组件伪造内部部署 | gap，不阻断 | 绑定真实部署，或改为 managed/external |
| `COMPONENT-06` | 组件依赖不存在 | gap，不阻断 | 补依赖组件，或修正依赖声明 |
| `REGION-01` | `regionScope` 非法、`regions` 为空或含未知区域、`global` 缺 `writeRegion` 或写区域不在 `regions` 内 | error，阻断 | 写 `regional`/`global`、列出真实区域；全局数据的唯一写区域必须是覆盖区域之一 |
| `REGION-02` | 多区域部署下区域数据未覆盖全部区域 | gap，不阻断 | 补齐区域覆盖，或改为 `global` 并声明复制策略 |
| `REGION-03` | 多区域部署下全局数据没有声明复制/读取策略 | gap，不阻断 | 声明主区写入与只读副本，或改为 `regional` |
| `CONFIG-01` | 配置值的 `scopeRef` 指向不存在的对象 | error，阻断 | 创建被覆盖的区域/部署/数据域，或去掉 `scopeRef` |
| `CONFIG-02` | 同一 `scope` + `scopeRef` + 路径出现两个不同值 | error，阻断 | 保留一个值，或把其中一个改到别的覆盖对象 |
| `CONFIG-03` | `scopeRef` 指向的对象作用域种类与配置 `scope` 不一致 | error，阻断 | 修正 `scope`，或改指向同作用域的对象 |
| `CONFIG-04` | 该作用域有多个实例，但配置没写 `scopeRef` | gap，不阻断 | 补 `scopeRef`；确认它是全部对象共用的默认值也可保留 |
| `CONFIG-05` | 同一路径在同一层级有多个值不同、无法排序的覆盖位置 | error，阻断 | 把值调整到更具体或更全局的作用域，或删除重复覆盖 |
| `SERVER-01` | 暴露方式非法；声明对外可达却没有可用的外部监听；非对外服务器却存在外部监听 | error，阻断 | 补协议和端口，或统一暴露方式与监听 |
| `SERVER-02` | 外部监听或外部客户端链路没有访问限制 | error，阻断 | 声明 TLS+鉴权、IP 白名单、mTLS 或服务 Token；仅本机访问则改为仅本机 |
| `SERVER-03` | 同一服务器上的两个监听占用同一端口（含两条同类内部监听） | error，阻断 | 为不同监听分配不同端口 |
| `SERVER-04` | 数据域、任务、配置集、消息或链路引用了不存在的服务器 | error，阻断 | 改到已定义的服务器，或先创建该服务器 |
| `SERVER-05` | 链路两端在同一服务器却声明跨进程传输，或跨服务器却声明同进程调用 | error，阻断 | 同一部署用同进程调用，跨部署声明真实协议 |
| `SERVER-06` | 热更目标为空/悬空/包含未开启热更的服务器，或 `all` 未覆盖全部服务器 | error，阻断 | 补全目标，或把范围改为 `selected` 并列出真实目标 |
| `SERVER-07` | 没有任何服务器声明“游戏逻辑”职能 | gap，不阻断 | 把承载业务命令的服务器职能设为游戏逻辑 |
| `SERVER-08` | 链路缺少传输或服务间验证方式；目标服务器没有对应内部监听 | gap，不阻断 | 补传输/验证；同一目标需要多种协议时补第二个内部监听 |
| `SERVER-09` | 服务器没有声明职能，无法判断是否为游戏逻辑服务器 | gap，不阻断 | 在服务器配置中选择职能 |
| `SERVER-10` | 服务器对外可达，但没有任何职责角色（空监听） | gap，不阻断 | 为它选择业务能力，或改为仅内部 |
| `SERVER-11` | 同一服务器有多条内部监听使用同一协议，链路只写协议时无法确定端口 | gap，不阻断 | 合并监听，或给不同来源的链路分别指定端口（链路侧报 `SERVER-13`） |
| `SERVER-12` | 链路声明的 `targetPort` 与该协议在目标服务器上的监听端口不一致 | gap，不阻断 | 把 `targetPort` 改为监听端口，或在目标服务器补该端口的监听 |
| `SERVER-13` | 链路协议匹配目标服务器的多条内部监听，且未声明端口或端口不在其中 | gap，不阻断 | 在链路协议里选定其中一个端口，或合并同协议监听 |
| `CAPABILITY-00` | 选择了未知能力 | gap，不阻断 | 在能力目录登记该能力，或移除选择 |
| `CAPABILITY-01` | 能力需要的中心/管理部署位置不存在 | gap，不阻断 | 补节点，或接受共同部署并复核容量与故障语义 |
| `CAPABILITY-02` | 全局 Actor 只有一个分片 | warning，不阻断 | 提高分片数，或确认单分片容量可覆盖设计峰值 |

界面渐进披露：每个选项先显示一句业务结果；选中后在该选项卡片内展开流程关系、场景、技术细节、派生消息和运行时缺口。未选中项保持一行，避免把技术细节堆在选项列表本身，也避免用折叠隐藏关键约束。

## 规则表达与诊断级别

| 规则 ID | 条件及诊断 | 处理 |
| --- | --- | --- |
| `RULE-01` | 对象引用悬空、重复 ID、选择数超出基数 | 错误；保存草稿可允许，但禁止标记蓝图有效 |
| `RULE-02` | 互斥 provider 争用同端点/同状态/同生命周期 | 错误；拆对象或选唯一所有者 |
| `RULE-03` | 缺必需子配置、凭证引用、失败/关闭策略 | 未完成；指出具体字段和启用它的选择 |
| `RULE-04` | 合法设计缺实现绑定 | 缺口；保留蓝图，生成补全任务；不能声称可运行交付 |
| `RULE-05` | 客户端平台不支持传输/codec/依赖版本 | 冲突或待研究；允许改平台或添加桥接，不删需求 |
| `RULE-06` | 路由无法定位状态所有者，或旧 owner 未隔离 | 错误；增加 owner/epoch 或改为明确并发事务模型 |
| `RULE-07` | 队列、线程、连接、文件句柄、磁盘预算总额超限 | 错误或容量警告；给出汇总公式和对象贡献 |
| `RULE-08` | 请求重试窗口小于去重保留窗口的要求未满足 | 错误；对齐重试/恢复/去重生命周期，不能自动无限延长 |
| `RULE-09` | 自动热更与反射限制、native-image、协议/状态升级冲突 | 条件冲突；限定范围或改滚动/重启迁移 |
| `RULE-10` | 多区域隔离与跨区强一致/交易目标冲突 | 需要用户决策；列出写入主区域、延迟和分区时可用性取舍 |
| `RULE-11` | 关键资产耐久与异步缓存、丢日志策略冲突 | 错误；先耐久提交/可恢复日志，或显式降低原型耐久承诺 |
| `RULE-12` | 配置集跨表引用但分批生效没有版本一致性 | 错误；整包快照或兼容版本约束 |
| `RULE-13` | provider 缺目标平台/版本/许可或实际验证信息 | 待评估；不能由品牌名直接变为实现支持 |
| `RULE-14` | 场景预设覆盖已确认值 | 冲突预览；要求逐项保留或替换，不静默自动修复 |
| `RULE-15` | 用户内容与生成器文件发生所有权冲突 | 阻止覆盖；生成预览、冲突清单和候选合并方案 |
| `RULE-16` | 新依赖形成启动/调用/配置依赖环 | 错误或设计提示；分别判断合法事件环与不可启动依赖环 |
| `RULE-17` | 端到端预算小于池等待、下游调用和恢复预算总和 | 错误；显示预算消耗，按剩余期限执行 |
| `RULE-18` | 超时被当作未执行，自动再次发奖/提交支付 | 错误；进入幂等查询、对账或人工恢复 |

规则输出至少包含对象路径、字段、触发的候选、关联对象、级别、原因、处理建议和是否阻塞哪一阶段。不能只显示“组合不兼容”。候选目录不需要事先枚举全部笛卡尔积，按能力、约束和契约组合校验；新实现可通过同一契约接入。

## B3a 固定钱包配方（2026-10-24）

钱包需求必须具备已确认账号身份和房间配方；MongoDB standalone 启动失败。DATA.STORE 工程级单项约束能识别 PostgreSQL/Redis/MongoDB，不允许把候选选择视为任意架构替换。

完整字段、API 和验证边界见 [钱包迁移契约](../../migrations/20261024-wallet-ledger.zh-CN.md)。

## B3b 显式钱包投递配方（2026-10-24）

`economy.wallet.delivery` 明确绑定 `account-wallet-outbox-kafka-v1`：独立 Kafka dispatcher/非资产观察 consumer、Mongo inbox 事务、持久重试/隔离和本地审计重放；普通钱包配方不自动启动消息链。配置、来源闭包、指标/日志和 0.x 离线迁移见 [B3b 契约](../../migrations/20261024-wallet-outbox-delivery.zh-CN.md)。这不是通用数据域或所有 Kafka 候选已实现的声明。


### 服务身份 HTTP 数据域切片（2026-10-24）

通用内存 JSON、PostgreSQL、MongoDB、Redis 数据域可显式绑定 `httpApiRef=zero-data-json-http` 与 `httpAuthentication=service-bearer`。引导工具的数据域页提供统一开关；所有域需为 runtime 并绑定同一存储组件，不支持与账号/房间/钱包固定配方隐式混装。默认关闭。

生成同一 `POST /v1/documents/execute` 适配层、loopback 启动入口和真实 HttpClient 验收程序。外部摘要凭据文件经 `ZERO_DOCUMENT_HTTP_AUTH_FILE` 注入，按域 × CRUD 精确授权，不包含玩家/租户所有权；不得在蓝图写 token、URI 或凭据。缺配置、未知配置及不支持的鉴权类型阻断。

执行上限 64、期限 3 秒；写开始后超时返回结果未知，实际操作退出前不归还名额。版本、CAS、最后 operationId 回放和墓碑语义不变。完整配置、错误映射、轮换和验证边界见[迁移契约](../../migrations/20261024-data-domain-http-auth.zh-CN.md)。这只完成服务身份数据域 HTTP 切片，不代表整个 AUTH/NET/API 候选族已完成。

## 独立诊断组合规则（2026-10-24）

network.loopback-probe-v1 只接受一个已确认诊断需求、固定无状态资源 owner 和显式契约。TCP/WebSocket 可各自或同时启用；混入业务需求、数据域、额外架构或未支持配置会阻断。协议 ID 900001/900002 仅属于局部注册表，不覆盖已有声明。

## UDP 诊断进展（2026-10-24）

network.loopback-probe-v1 允许 TCP/WebSocket/UDP 任意非空集合；重复、未知传输和业务混合仍阻断。选择 UDP 必须同时使用包含 UDP 预算和交付规则的显式 contract；不能只修改 transports 而保留不匹配契约。

## KCP 诊断切片（2026-10-24）

network.loopback-probe-v1 支持 TCP/WebSocket/UDP/KCP 十五种非空组合。KCP 默认关闭，启用时必须附带 TLS 服务身份控制面，短期票据只在 TLS 内传递；数据面 ChaCha20-Poly1305。外部证书/信任及 token 文件通过环境变量注入，不写入蓝图和生成报告。3 秒业务总期限，无应用重试/自动重连/回退；它不是玩家业务网络或通用公网入口。字段、资源预算、局部 ID、生成迁移及验收见 [KCP 契约](../../migrations/20261024-network-kcp-generation.zh-CN.md)。其他 codec、业务会话/重连、TLS/WSS 通用监听及 GUI 客户端继续保留候选状态。

## 认证 Kafka RPC 查询生成（2026-10-24）

`rpc.kafka-query-v1` 只接受一个已确认的无状态需求和 role.rpc-query owner；混合业务、未知选项、额外架构/配置或来源均阻断，不能忽略。

见 [迁移契约](../../migrations/20261024-rpc-query-generation.zh-CN.md)与 [历史RPC/配置/监控台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。

## 独立配置集合组合（2026-10-24）

`config.csv-startup-v1` 只接受唯一已确认需求、`role.config-reader` 和显式 configSet 清单；未知选项、额外架构/状态/绑定或跨 profile 业务阻断。字段引用仅指向同次集合的相同类型主键，允许自引用和环，无递归对象装配。固定源码闭包含 hot-update 及 core/log/monitor/runtime/runtime-bootstrap；monitor 的依赖存在不代表监控生成。见 [配置契约](../../migrations/20261024-config-csv-generation.zh-CN.md)。

## 本机 JVM 监控切片（2026-10-24）

`monitor.jvm-local-v1` 只接受唯一confirmed需求、stateless `role.monitor-local`、observability component及固定六验收；额外对象/选择/配置/策略/混合profile写前阻断。源码闭包core/monitor/runtime/runtime-bootstrap，不引入log/starter/net/RPC；旧runtime provider不会自动启用。

见[使用指南](../../guides/monitor-generation.zh-CN.md)、[迁移](../../migrations/20261024-monitor-generation.zh-CN.md)及[历史状态台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。
