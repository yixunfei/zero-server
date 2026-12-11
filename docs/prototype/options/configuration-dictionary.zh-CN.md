# 配置字段与参数字典

## 有主资源原型的运行配置（2026-10-28）

两种 ownership.kafka-* profile 的蓝图只保存已确认业务契约和发现选择，不保存运行凭据。ZERO_OWNER_CONFIG_FILE 指向独立绝对路径 UTF-8 properties；重复/未知键拒绝。
必需字段：bootstrap、namespace、role、processId、processes、databaseUrl、databaseUser、databasePasswordFile、tablePrefix、kafkaPropertiesFile、hmacKeyFile、subject、allowedSubject、expiresAt、resourceType、resourceId、generation、leaseMillis、requestMillis、discovery、claim。Nacos 组合额外且必须有 nacosPropertiesFile；其内容只允许 serverAddr、namespace、username、passwordFile。
leaseMillis=5000..300000，requestMillis=100..30000；discovery 只能匹配生成的 static/nacos，claim 显式 true/false；状态 UTF-8≤4096、信封≤8192、在途≤64。端点限定本机；安全材料格式、TLS/ACL 与信任边界见[指南](../../guides/owner-state-generation.zh-CN.md)及生成 README。这不是通用配置中心或全局租约参数的新默认值。


2026-10-23 已实现映射：三个固定运行配方中的身份配方消费工程级 startup auth.sessions[].ttl（带单位 duration，默认 15min，1ms–24h），进入可执行默认值和契约。PostgreSQL/Redis 凭据从生成工程运行环境读取；其他显式配置未完成适配时阻断运行生成。下表其余路径仍是候选契约，不表示均已生效。

状态：设计候选，字段路径是语义命名，尚非现有 REST 参数或正式 Dart schema。[目录](README.md) · [选项](catalog-complete.zh-CN.md) · [组合](composition-rules.zh-CN.md) · [策略](policy-decisions.zh-CN.md)。

## 字段约定与通用配置

每张表的键均相对某个对象，`[]` 表示可重复对象或列表；`ref` 指向蓝图内对象，`secretRef` 指向凭证来源而非真实值。`duration` 要显式单位（ms/s/min 等），`bytes` 使用字节并可显示 KiB/MiB，`rate` 明确单位和计数域。`enum` 的允许值来自对应选项族/策略表。省略、显式空值、禁用和采用默认值分开表达。

“必填”指对应能力启用后必填；“候选”可以自动给建议但需要预览；“推导”必须显示公式及来源。未给数值的字段是需 provider 或业务决策，不能偷偷当作零、无限或实现自带默认。详细本地数值见[默认参数](defaults.zh-CN.md)，本表集中维护结构与约束。

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `objects[].id` | string | 必填/工具生成建议 | 蓝图内唯一，不依赖 UI 显示名称 |
| `objects[].scopeRef` | ref | 必填 | 区服/职责/端点/链路/数据域/任务/环境必须存在 |
| `objects[].enabled` | bool | 显式决策 | 禁用对象的必需依赖仍要诊断，不能偷偷转为启用 |
| `objects[].implementationRef` | ref 可空 | 实现阶段绑定 | 无绑定代表缺口；不阻止合理设计保存 |
| `objects[].policyRefs[]` | ref[] | 必需策略/用户选择 | 按触发器和顺序解释；不能有两个冲突终态 |
| `objects[].labels` | map<string,string> | 可选 | 基数、敏感性、是否参与路由需声明 |
| `fields[].type` | enum/schema | 目录定义 | 数值精度、集合元素、可空、引用目标类型明确 |
| `fields[].constraints` | object | 目录定义 | min/max、枚举、正则、跨字段和图约束 |
| `fields[].source` | enum+ref | 推导 | 默认→预设→对象→环境→启动值；每层合法覆盖范围明确 |
| `fields[].changeMode` | enum | 必填 | 只读/启动读取/热改/下一局/需重启/需数据迁移 |
| `fields[].sensitivity` | enum | 必填 | 普通/个人信息/凭证引用；展示、日志、导出策略一致 |
| `budgets.processBytes` | bytes >0 | 环境必填或建议 | 包含连接、队列、缓存、快照、运行时保留及余量 |
| `budgets.shutdownTimeout` | duration >0 | 本地候选10s | 所有关闭阶段共享累计预算；不能各自再次获得10s |

## 作用域与回退

配置值带 `scope`（作用域种类）与 `scopeRef`（覆盖对象）。`scopeRef` 为空表示该作用域全部对象共用的默认值；指向具体对象时只作用于该对象。覆盖顺序由工具生成，不按字段在蓝图里的定义顺序：

| 顺序 | 层级 | 说明 |
| --- | --- | --- |
| 1 | 具体落位 | 角色落在某部署/某区域的配置，最具体 |
| 2 | 对象覆盖 | 带 `scopeRef` 的角色、执行域、数据域、消息、链路、端点 |
| 3 | 部署覆盖 | 带 `scopeRef` 的部署/实例组 |
| 4 | 区域覆盖 | 带 `scopeRef` 的区域 |
| 5 | 对象默认 | 不带 `scopeRef` 的对象作用域值（该类型全部对象共用） |
| 6 | 部署默认 | 不带 `scopeRef` 的部署作用域值 |
| 7 | 区域默认 | 不带 `scopeRef` 的区域作用域值 |
| 8 | 工程/环境默认 | 全局值，最后回落 |

显式覆盖（1–4）优先于任何默认值（5–8）：写了具体区域的值胜过没写对象的同类默认值。同一层出现两个值且值不同时，工具不挑一个，而是按 `CONFIG-05` 阻断。同一覆盖位置（`scope` + `scopeRef` + 路径）出现两个不同值是 `CONFIG-02`；`scopeRef` 指向的对象种类与 `scope` 不一致是 `CONFIG-03`；作用域有多个实例而值没写 `scopeRef` 是缺口 `CONFIG-04`。解析链随计划导出为 `configurationScopes`，只记录覆盖位置与来源，不复制值。

运行时按区域/部署分层加载、热更新生效顺序与缓存回退尚未实现，属 gap；这里生成的是设计级顺序与冲突校验，不是运行时配置中心。

## 01 身份与登录

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `auth.providers[].kind` | enum | 多提供方各自必填 | guest/password/OTP/OIDC/channel/platform/passkey/SAML/service 等 |
| `auth.providers[].issuer` | URI/string | OIDC/SAML | 与认证结果严格绑定，不接受令牌自报 issuer 自动建立信任 |
| `auth.providers[].clientId` | string | 对应提供方 | 与 audience、redirectUri、环境对应 |
| `auth.providers[].credentialRef` | secretRef | 需要密钥的提供方 | 不写进蓝图和生成仓库 |
| `auth.providers[].redirectUris[]` | URI[] | 浏览器跳转 | 精确允许列表，回调路径与端点一致 |
| `auth.providers[].validation` | object | 必填 | audience/签名算法/claims/nonce/state/PKCE按协议展开 |
| `auth.providers[].timeout` | duration | 外部调用 | 包含在登录总期限内，明确未知结果与不可用行为 |
| `auth.password.hashProfile` | enum+params | 密码分支 | Argon2id/scrypt/bcrypt/PBKDF2等候选，工作因子需部署测量；只存hash |
| `auth.otp.window` | duration | OTP | 有效期、发送冷却、尝试次数、一次性消费独立字段 |
| `auth.accounts.identityKey` | fields[] | 多身份绑定 | issuer+subject/渠道+外部ID等命名空间，不以昵称当唯一身份 |
| `auth.accounts.linkPolicyRef` | ref | 游客升级/渠道绑定 | 绑定证明、冲突、解绑和合并资产需策略 |
| `auth.sessions[].credentialKind` | enum | 每凭据类型 | opaque/签名访问/refresh/access-ticket/reconnect-ticket分开 |
| `auth.sessions[].storeRef` | ref | 有状态凭据 | 共享范围、TTL、原子消费与撤销能力匹配 |
| `auth.sessions[].ttl` | duration >0 | 访问凭据候选15min | 第三方期限受提供方限制；不等同已认证连接存活时间 |
| `auth.sessions[].refresh` | object | 显式启用 | 轮换、重用检测、最大寿命、撤销链、失败行为 |
| `auth.sessions[].keyRef` | secretRef | 签名凭据 | algorithm/kid/轮换/时钟容差，不能接受任意算法 |
| `auth.sessions[].duplicatePolicyRef` | ref | 重复登录 | 拒绝/踢旧/共存及设备上限；generation和旧连接回调一致 |
| `auth.tickets[].targetRefs[]` | ref[] | 接入/恢复票据 | audience/区服/角色/连接绑定及一次性规则 |
| `auth.admission.rules[]` | policy对象 | 入口防护 | IP、账号、设备、队列和风险挑战；认证前不信任自报玩家ID |

## 02 区服与路由

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `realms[].model` | enum | 必填 | 世界/频道/副本/按局对象分别建模 |
| `realms[].regionRef` | ref | 有区域划分 | 地理接入与数据主区域分开 |
| `realms[].logicalId` | string | 必填 | 对外稳定标识与实例代际分离 |
| `realms[].catalogRef` | ref | 可选目录provider | 玩家可见列表与实例发现分别声明 |
| `realms[].capacity` | object | 有限准入 | 在线、角色、房间、队列各自单位；软/硬上限 |
| `realms[].selectionPolicyRef` | ref | 选服 | 手选/推荐/队伍亲和/平台/延迟/区域的优先顺序 |
| `realms[].isolation` | enum+ref | 存储分隔 | 租户字段/schema/独立库/集群；所有查询携带隔离上下文 |
| `realms[].calendarZone` | IANA zone | 日历玩法必填 | 不隐式采用宿主时区；夏令时按任务定义 |
| `realms[].partition` | object | 分片世界 | key/范围/空间结构、容量、边界实体、迁移触发 |
| `realms[].mergePlanRef` | ref | 合服迁服 | 源目标、ID映射、昵称/排行/社交冲突、切换与恢复 |

## 03 职责、状态归属与部署

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `roles[].kind` | enum/custom | 必填 | 职责定义独立于进程和具体模块 |
| `roles[].authorityMode` | enum | 有玩法状态 | 服务端/客户端结果验证/主机/混合；明确可信范围 |
| `roles[].stateDomainRefs[]` | ref[] | 有状态 | 每写入域指定owner或显式并发事务模型 |
| `roles[].ownership` | object | owner模型 | key、目录、lease、epoch、旧写拒绝、激活卸载 |
| `roles[].placement` | object | 分布式 | 区服/地区/故障域/队伍亲和，容量满时的候选动作 |
| `roles[].routingPolicyRef` | ref | 请求路由 | owner定向与无状态负载选择分开 |
| `roles[].replication` | object | 高可用 | 副本、主写、同步点、故障切换、状态恢复；副本存在不等于可自动接管 |
| `deployments[].roleRefs[]` | ref[] | 必填 | 同进程合并检查监听、生命周期和状态边界 |
| `deployments[].replicas` | int或min/max | 环境建议 | 状态恢复和缩容排空满足后允许自动扩缩 |
| `deployments[].runtimeBudget` | object | 环境必填 | CPU/heap/direct memory/磁盘/端口，计入宿主总预算 |

## 04 通信链路

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `links[].sourceRef` | ref | 必填 | 来源职责/端点存在 |
| `links[].targetRef` | ref | 必填 | 目标职责/端点/外部集成存在 |
| `links[].purpose` | enum+text | 必填 | 请求、事件、广播、流、控制、数据等用途 |
| `links[].provider` | enum/ref | 待绑定可空 | HTTP/gRPC/broker/custom/local等，缺实现单列 |
| `links[].discovery` | object | 非本地 | 静态/DNS/目录、健康、更新/缓存期限、无目标策略 |
| `links[].loadPolicyRef` | ref | 多目标 | 过滤→owner/亲和→负载评分→最终选择 |
| `links[].deadline` | duration | 普通RPC候选3s | 排队、连接、重试、服务执行共享剩余期限 |
| `links[].connectTimeout` | duration | 候选1s | 不大于总期限；连接复用时不重复连接阶段 |
| `links[].retryPolicyRef` | ref | 默认关闭 | attempt上限、退避、幂等和重试所有者 |
| `links[].maxInflight` | int >0 | 候选128/目标 | 还需链路和进程全局限额 |
| `links[].delivery` | object | MQ/事件 | topic、partitionKey、消费者组、确认点、offset、重投/死信 |
| `links[].security` | object | 非本地 | service identity、TLS、ACL、签名、secretRef和轮换 |

## 05 网络端点

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `endpoints[].transport` | enum | 必填 | TCP/UDP/WS/HTTP/KCP/QUIC/WebRTC等；框架后端条件展开 |
| `endpoints[].framework` | enum | Java服务端 | Netty/JDK/Vert.x/HTTP容器/custom等 |
| `endpoints[].ioBackend` | enum | provider条件 | NIO/AIO/native/阻塞/虚拟线程；目标平台支持矩阵 |
| `endpoints[].bind` | address+port | local候选loopback | 地址族/传输/网络命名空间、通配及双栈冲突；端口0仅明确动态分配 |
| `endpoints[].socketOptions` | object | 传输适用 | backlog/recv/send buffer/keepalive/NODELAY、重用策略 |
| `endpoints[].frame` | object | 流协议 | 定长/长度字段/分隔/现成协议、字节序、最大长度、压缩边界 |
| `endpoints[].websocket` | object | WS | path、subprotocol、Origin、fragment聚合、ping与应用心跳 |
| `endpoints[].udp` | object | UDP/KCP | MTU、分片、会话索引、路径变化、报文速率、握手/防放大 |
| `endpoints[].kcp` | object | KCP | snd/rcv window、更新间隔、重传/拥塞参数及具体库单位 |
| `endpoints[].tls` | object+secretRef | TLS/WSS/mTLS | trust/cert/key、协议/算法、证书轮换与失败策略 |
| `endpoints[].proxyTrust` | object | L4/L7代理 | 可信网络、源地址头/PROXY protocol、TLS终止与回源 |
| `endpoints[].peerTraversal` | object | P2P/WebRTC | signaling、STUN/TURN/relay、ICE超时、凭据期限；不能直接继承登录Token |

## 06 连接与恢复

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `connections[].endpointRef` | ref | 必填 | 连接策略归属端点 |
| `connections[].maxConnections` | int >0 | 候选1000/监听 | 只代表保护限额，不是在线容量验收 |
| `connections[].handshakeTimeout` | duration | 候选5s | 与认证阶段分别计时 |
| `connections[].authenticationTimeout` | duration | 候选5s | 失败/未完成连接清理 |
| `connections[].heartbeat` | object | 长连接 | 周期、无响应阈值、抖动、暂停读取处理；候选10s/30s |
| `connections[].requestBudget` | object | 请求响应 | rate/burst/inflight/认证前后配额，按消息族覆盖 |
| `connections[].outboundBudget` | messages+bytes | 候选256条/1MiB | 两限额先到生效，同时受全进程上限约束 |
| `connections[].overflowPolicyRef` | ref | 有队列必填 | 可靠结果、可合并状态、可丢通知分别处理 |
| `connections[].recovery` | object | 开启恢复 | 窗口、票据、owner、席位、快照、seq/ack、补发字节限额 |
| `connections[].drain` | object | 关闭/缩容 | 停止准入、通知、在途、deadline、身份解绑generation |

## 07 协议与同步

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `protocols[].linkRefs[]` | ref[] | 必填 | 每链路或消息族绑定；多编码需协商/标签 |
| `protocols[].schemaSource` | path/ref | SI/proto等 | 路径归属、版本、引用和生成所有权 |
| `protocols[].codec` | enum | 必填 | 自定义/JSON/Protobuf等；库和版本独立绑定 |
| `protocols[].messageIds` | object | 有编号体系 | 唯一性、保留号、响应/通知映射、开发期变更策略 |
| `protocols[].valueMapping` | object | 跨语言 | 64位整数/小数/null/枚举/时间/bytes/集合顺序，尤其JS精度 |
| `protocols[].envelope` | object | 自定义协议 | request/trace/idempotency/version/deadline/error字段 |
| `protocols[].limits` | bytes/depth/count | 必填 | 解码前大小、解压后大小、嵌套深度、集合和字符串长度 |
| `protocols[].compatibility` | object | 已发布时 | 未知字段、版本协商、弃用；未发布开发默认直接修改 |
| `protocols[].codegenTargets[]` | enum+version | 跨端生成 | Java/C#/Dart/TS等，编译器位置与输出工程任务声明 |
| `sync[].tickRate` | Hz >0 | 实时/帧同步必填 | 周期与CPU预算、网络频率分开 |
| `sync[].snapshot` | object | 状态同步 | 全量/增量、基线、压缩、频率、兴趣过滤、丢包重建 |
| `sync[].inputTimeline` | object | 帧/回滚 | buffer、输入延迟、迟到、序列、rollback窗口、确定性/种子 |
| `sync[].prediction` | object | 预测校正 | 服务端权威、历史窗口、反作弊边界、客户端配套契约 |

## 08 更新与热更

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `updates[].targetRefs[]` | ref[] | 必填 | 配置/脚本/插件/参数/代码的明确范围 |
| `updates[].mechanism` | enum | 必填 | snapshot/script/plugin/redefine/rolling/restart等 |
| `updates[].artifact` | URI+version+digest | 发布包 | 来源、签名/信任、依赖、准备阶段预算 |
| `updates[].activation` | enum+object | 必填 | 立即/安全点/下Tick/下局/维护；对局快照版本 |
| `updates[].rollout` | object | 多节点 | 批次、目标、并发、观察窗口、通过/失败阈值 |
| `updates[].timeout` | duration | 准备/生效各填 | 超时未确认与失败区分，允许查询节点状态 |
| `updates[].rollback` | object | 可回退时 | 旧制品、状态兼容、不可逆步骤、人工恢复 |
| `updates[].sandbox` | object | 脚本/插件 | API白名单、时间/内存/IO限制、状态持有、资源释放 |
| `updates[].auditPolicyRef` | ref | 有影响操作 | 授权、审批、操作者、摘要、前后版本与结果 |

## 09 配置内容、解析与发布

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `configSets[].sources[]` | object[] | 必填 | format/location/reader/provider/credentialRef与显式优先级 |
| `configSets[].manifest` | path/ref | 包/多表 | 表清单、文件摘要、版本、依赖，防止扫描半成品 |
| `configSets[].encoding` | enum | UTF-8候选 | BOM、换行、转义和非法字符策略 |
| `configSets[].csv.headerRows[]` | ordered enum[] | CSV | field/type/visibility/description/default等位置；是否可选 |
| `configSets[].csv.dialect` | object | CSV | delimiter/quote/escape/comment/null/数组字典单元格语法 |
| `configSets[].schema` | ref/object | 必填 | 字段类型、默认、枚举、范围、客户端/服务端可见性 |
| `configSets[].keys` | object | 表数据 | 主键/复合键、唯一、多索引、重复/空值策略 |
| `configSets[].references[]` | ref+constraint[] | 跨表 | 外键、延迟解析、可空/必需、循环引用校验 |
| `configSets[].mapping` | object | 必填 | POJO/record/dynamic、每表Cache、registry和命名/包位置 |
| `configSets[].loadPolicyRef` | ref | 必填 | 全量/按需/分组、预热、首次缺表、加载预算 |
| `configSets[].discovery` | object | 刷新开启 | watch/通知/轮询、debounce、来源失联、版本倒退 |
| `configSets[].publication` | object | 更新开启 | 整包原子快照、局内固定版本、安全点、节点确认 |
| `configSets[].retention` | count+bytes | 版本快照 | 被活跃对局引用的旧版本不能直接删除 |

## 10 数据与缓存

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `dataDomains[].truthSourceRef` | ref | 必填 | 明确事实来源；缓存、投影和日志各自角色 |
| `dataDomains[].ownerRef` | ref或并发模型 | 必填 | actor/lane/事务/CAS；旧owner拒绝机制 |
| `stores[].provider` | enum+version | 绑定时 | 事务、查询、批处理、耐久能力和实际证据 |
| `stores[].connection` | URI+secretRef | 外部数据库 | namespace/schema、凭证和TLS引用 |
| `stores[].pool` | object | 连接型driver | max/min/获取等待/idle/maxLifetime；连接池不等于线程池 |
| `stores[].timeouts` | durations | 操作级 | connect/query/transaction/bulk总预算，driver支持性 |
| `stores[].durability` | object | 耐久数据 | 同步提交/副本确认/日志刷盘、允许丢失窗口与恢复证据 |
| `dataDomains[].partitioning` | object | 分库分片 | key、路由表、ID、跨分片查询/交易与迁移 |
| `dataDomains[].persistence` | object | 必填 | 即时事务/日志+快照/脏保存，ack点、幂等键、版本 |
| `dataDomains[].dirtyFlush` | object | 异步保存 | 周期、batch、并发、generation、重试、积压条数/字节、关闭行为 |
| `dataDomains[].concurrency` | object | 必填 | CAS版本/锁范围/事务隔离、冲突重读、旧写拒绝 |
| `caches[].layers[]` | object[] | 缓存启用 | L1/L2、provider、load/evict/expire、读写顺序 |
| `caches[].capacity` | count/weight/bytes | 必填 | 不能只声明对象数却假定固定内存 |
| `caches[].ttl` | duration+jitter | 派生数据 | 负缓存、空值、访问/写入过期分别配置 |
| `caches[].invalidation` | object | 多节点 | version/通知/TTL兜底、失联和新建对象可见性 |
| `dataDomains[].recovery` | object | 耐久/长状态 | backup/checkpoint/replay、RPO/RTO、未知写查询和对账 |

## 11 调度与工作流

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `tasks[].trigger` | enum+params | 必填 | once/delay/rate/cron/Tick/event；触发器可重复建对象 |
| `tasks[].clockRef` | ref | 必填 | monotonic用于持续时间，日历使用明确时区 |
| `tasks[].calendar` | cron+zone | 日历任务 | DST重复/缺失、本地日期、节假日规则 |
| `tasks[].targetRef` | ref | 必填 | owner执行域或worker；触发线程只投递 |
| `tasks[].overlapPolicyRef` | ref | 必填 | 跳过/合并/排队/并行/按key；业务结算不能随意跳过 |
| `tasks[].misfirePolicyRef` | ref | 可恢复任务 | 重启后补跑数量、合并范围、过期任务决策 |
| `tasks[].lease` | object | 分布式 | TTL、续租周期、fencing、分片键；租约不保证副作用恰好一次 |
| `tasks[].executionBudget` | duration+count | 必填 | 最大执行时长、并发、排队和重试总期限 |
| `tasks[].deduplication` | object | 副作用 | task-run ID、幂等键、结果保存、未知执行查询 |
| `tasks[].persistenceRef` | ref | 持久任务 | 触发和执行状态保存，进程故障恢复 |

## 12 执行域和池

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `executionDomains[].model` | enum | 必填 | single/lane/actor/shared/request/virtual/compute |
| `executionDomains[].bindingKey` | fields/ref | 串行模型 | 玩家/房间/场景key、分片、迁移和顺序范围 |
| `executionDomains[].poolRef` | ref | 必填 | 池的唯一生命周期所有者，可共享需明确隔离限制 |
| `pools[].kind` | enum | 必填 | fixed/elastic/virtual/ForkJoin/eventLoop等 |
| `pools[].workers` | int或formula | 本地候选 | CPU/IO不同公式；线程数不代表actor数 |
| `pools[].queue` | object | 排队池 | count/bytes、FIFO/priority/fairness、拒绝和取消 |
| `pools[].concurrencyLimit` | int >0 | 含虚拟线程 | 底层连接/外部配额上限；虚拟线程也要准入 |
| `executionDomains[].callbackTarget` | ref | 异步完成 | 回owner/专用域；携带generation拒绝旧结果 |
| `executionDomains[].taskBudget` | duration | Tick/业务 | 慢任务诊断、CPU隔离，不能强制不安全中止状态修改 |
| `executionDomains[].contextPropagation` | fields[] | 必填 | trace/身份/租户/deadline；执行后清理上下文 |

## 13 通用业务和玩法支撑

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `features[].kind` | enum/custom | 按需启用 | 每业务独立规则、数据域、契约和验收 |
| `players.lifecycle` | graph | 有玩家 | 加载/上线/离线保留/保存/卸载及失败状态 |
| `players.sessionBinding` | object | 多连接 | account/role/player/generation，重登清理竞争 |
| `protection.rules[]` | object[] | 入口/业务 | 计数域、rate/window/burst、误报处理、封禁有效期 |
| `rooms.rules` | object | 房间 | min/max成员、准备、开始、席位、退出、断线托管和结束 |
| `matchmaking.rules` | graph | 匹配 | rating/region/latency/team/platform、放宽步长、等待和取消竞态 |
| `worlds.spatial` | object | 世界/场景 | 坐标、分区、AOI、tick、热点迁移、跨区实体引用 |
| `economy.operations` | object[] | 资产 | 幂等键、金额类型、舍入、事务边界、负余额/重复结算 |
| `progression.rulesRef` | ref | 任务/成长 | 配置版本、时钟、离线时间上限、发奖和补偿 |
| `social.channels` | object[] | 社交 | 权限、成员、内容限制、审核/举报、保留、离线消息 |
| `replays.policy` | object | 回放观战 | schema/版本、输入/快照、种子、保留、隐私/观战延迟 |

## 14 错误体系

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `errors.codes[]` | typed object[] | 必填 | code、领域、类别、公开文案键、严重度、未知结果标志 |
| `errors.boundaries[]` | ref+mapping | 必填 | client/RPC/task/data/plugin/start/stop/thirdParty |
| `errors.publicDetails` | field allowlist | 对外响应 | 不泄露栈/凭据/内部地址，保留correlation |
| `errors.retryOwnership` | ref | 可重试副作用 | 只能一个层级；错误类型和幂等性联合判定 |
| `errors.cancellation` | enum | 异步任务 | 请求取消、执行中断、结果未知分别表达 |
| `errors.partialResult` | schema | 批量/广播 | 每项状态、已提交/待恢复、继续或停止规则 |
| `errors.supervisionPolicyRef` | ref | 后台/actor/plugin | 重启预算、恢复快照、隔离范围、人工介入 |
| `errors.reporting` | object | 必填 | 去重打印、日志/指标/告警、重复风暴抑制 |

## 15 日志与埋点

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `logging.systemBackend` | enum | 每进程 | 唯一有效绑定及桥接依赖检查 |
| `logging.levels` | map | 本地INFO候选 | 分类/包级覆盖，变更权限与到期 |
| `events.schemas[]` | schema | 业务埋点 | eventId/type/version/time/source、必需字段和可空 |
| `logging.contextFields[]` | field[] | 必填 | service/instance/realm/trace等，身份字段脱敏 |
| `logging.sinks[]` | object[] | 输出启用 | console/file/broker/collector/store，队列与故障独立 |
| `logging.queueBudget` | count+bytes | 异步 | 候选8192条/8MiB；不可无限制；按类别overflow |
| `logging.rotation` | object | 文件 | size/time/compress/retention、磁盘配额和满盘行为 |
| `logging.redaction` | rules[] | 敏感内容 | 字段白名单/遮蔽、采样、访问和保留范围 |
| `audit.commitPolicyRef` | ref | 关键审计 | 允许操作的确认点、落地不可用时阻止或耐久缓冲 |

## 16 观测、健康和诊断

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `observability.metrics` | object | 指标启用 | API/provider、pull/push、周期、endpoint/exporter |
| `observability.labels` | allowlist+limit | 必填 | 标签值/组合上限；禁止玩家/请求ID无界增长 |
| `observability.traces` | object | trace启用 | propagation、head/tail采样、span限额、脱敏、导出预算 |
| `health.checks[]` | object[] | 必填 | startup/readiness/liveness/capacity/dependency，超时/阈值 |
| `health.dependencyPolicy` | object | 有外部依赖 | 必需/可选/可降级；可恢复依赖失败不循环重启 |
| `alerts.rules[]` | object[] | 告警启用 | 指标/事件、窗口、阈值、分组、抑制、恢复和通知出口 |
| `diagnostics.permissions` | object | JFR/dump/控制 | 操作者、采样时间、开销/大小、存储、到期清理 |
| `serviceObjectives[]` | objective+evidence | 有负载需求 | p95/p99、错误率、结算和保存期限；非默认生产承诺 |

## 17 第三方集成

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `integrations[].direction` | enum | 必填 | inbound/outbound/event，可拆多个接口对象 |
| `integrations[].contractRef` | ref/schema | 必填 | 请求/响应/事件、版本、平台限制 |
| `integrations[].credentials` | secretRef[] | 鉴权需要 | 玩家、管理、服务和支付凭据不能互换 |
| `integrations[].authorization` | object | GM等 | RBAC/目标范围/审批/dry-run/audit，命令回正确owner |
| `integrations[].quota` | rate+burst | 外部限制 | 配额窗口、队列、退避及不可用策略 |
| `integrations[].requestBudget` | duration | 外部调用 | deadline/取消/重试，未知结果查询 |
| `integrations[].webhookValidation` | object | 回调 | 签名、时间窗、nonce/eventId、body大小、去重期限 |
| `payments.orderLifecycle` | graph | 支付 | created/pending/paid/credited/refunded等映射、对账和部分失败 |
| `integrations[].delivery` | object | BI/Webhook输出 | batch、flush、重复、死信/人工补发、敏感数据保留 |

## 18 默认参数与来源

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `profiles[].id` | string | 多预设 | 玩法、网络、耐久、资源、环境可分别建模板 |
| `profiles[].assignments` | typed map | 候选建议 | 必须符合目标字段类型和允许作用域 |
| `profiles[].conflicts` | policy | 多预设 | 展示冲突来源；用户明确选择，不按选中顺序覆盖 |
| `environmentOverrides[]` | object[] | 环境 | 只覆盖允许字段；模型/协议变化需变更设计 |
| `derivedValues[].formula` | typed expression | 目录定义 | 输入缺失时不能生成貌似确定的数字 |
| `resolvedValues[].provenance` | source chain | 推导只读 | 展示实际值/单位/来源/覆盖路径/重启影响 |
| `budgets.sizingInputs` | object | 容量规划 | CCU、峰值QPS、包大小、Tick、留存、读写、延迟、损失容忍 |
| `budgets.validation` | constraints[] | 必填 | 进程/宿主/集群累积，连接×队列×实例，重试与deadline |

## 19 工程与构建

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `project.coordinates` | object | 必填 | 工程名、groupId/artifactId/package、合法标识与路径 |
| `build.toolchain` | object | Java21/Maven建议 | JDK/vendor、target OS/arch、wrapper、构建来源 |
| `build.containers[]` | object[] | 每部署单元 | native/Spring/Boot/其他；DI、扫描、启动关闭所有权 |
| `build.modules[]` | object[] | 模块化 | 路径、职责、依赖图、公开契约、循环检查 |
| `build.repositories[]` | URI+secretRef | 外部依赖 | 可信制品源、镜像、离线/代理、凭据不入库 |
| `build.dependencies[]` | coordinates+version | 实现绑定 | 对应契约、版本、摘要/许可、传递依赖和冲突 |
| `build.generators[]` | object[] | 协议/配置生成 | 工具侧Dart写文件，输出工程插件单独声明；输入、输出、版本 |
| `build.packaging` | enum+params | 每产物 | thin/fat/Boot/jlink/container/native条件；资源/反射检查 |
| `build.fileOwnership[]` | pattern+mode | 必填 | user/generated/shared；冲突处理和重生成规则 |
| `build.qualityGates[]` | object[] | 所选检查 | 命令、工作目录、超时、阈值、CI和未执行报告 |

## 20 测试与开发支持

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `verification.scenarios[]` | object[] | 必填 | 需求ID、前置条件、步骤、断言、失败/恢复路径 |
| `verification.environmentRef` | ref | 执行测试 | fake/真实/Docker/隔离环境；报告分别记录 |
| `verification.clockAndSeed` | object | 可重复场景 | 假时钟、种子、时区、序列、版本 |
| `verification.clients[]` | object[] | 模拟请求 | 协议、登录、速率、人数、设备/平台、重连/断言 |
| `verification.faults[]` | object[] | 故障演练 | 注入点、延迟/丢包/重复/退出、持续时间和恢复条件 |
| `verification.load` | object | 性能 | ramp、并发、持续、预热、p95/p99、错误率、内存/队列/GC |
| `verification.oracles[]` | invariants[] | 必填 | 资产守恒、顺序、幂等、单owner、状态恢复等可判定条件 |
| `verification.artifacts` | path+retention | 执行后 | 日志、报告、回放、环境快照、脱敏和未执行项 |
| `debugConsole` | object | 显式启用 | local/remote、命令schema、权限、owner、审计、关闭 |
| `verification.cleanup` | object | 执行外部进程 | 自有进程/容器/临时数据清理，不结束用户预先存在服务 |

## 21 补充能力与工具本身

| 字段路径 | 类型/单位 | 启用或来源 | 校验和影响 |
| --- | --- | --- | --- |
| `deploymentTargets[]` | object[] | 环境 | native/VM/Compose/K8s/hosted、资源、区域/故障域、制品 |
| `releasePlans[]` | graph | 升级 | 排空、滚动/蓝绿/灰度、确认、回退、数据迁移先后 |
| `recoveryPlans[]` | object[] | 耐久/可用性 | RPO/RTO、备份、校验、恢复演练、对账、负责人 |
| `idNamespaces[]` | object[] | 跨实体/分布式 | UUID/序列/雪花等、位宽、节点分配、时钟回拨和冲突 |
| `secrets.sources[]` | object[] | secretRef解析 | 文件/环境/托管密钥、访问和轮换；导出只保留引用 |
| `blueprint.catalogVersion` | string | 保存设计 | 目录/规则版本、输入决策、未决项，不绑定当前Java模型 |
| `blueprint.requirementRefs[]` | ref[] | 必填 | 需求→选项→契约→生成文件→验收双向追踪 |
| `resources.sources[]` | object[] | 素材目录 | 内置/本地/远程、版本、摘要、信任、许可、离线缓存 |
| `generation.output` | path+policy | 写盘前必填 | 输出根、符号链接/路径逃逸、目标存在、staging和冲突 |
| `generation.tasks[]` | object[] | 任务编排 | 步骤依赖、进度、取消、失败恢复、写入清单/所有权 |
| `generation.processes[]` | object[] | 构建/测试/运行 | JDK/Maven命令与参数分离、工作目录、环境、输出上限、取消清理 |
| `customCapabilities[]` | contract+fields | 未收录方案 | 用户需求保留；要求配置schema、能力约束、实现状态与验收 |

## 22 未命名项

不预先定义功能参数。可以保存“待讨论项”的标题、需求、来源、关联已有主题与决策状态；只有用户定义该分类后才建立正式选项和配置字段。通用自定义能力扩展属于21，不把空位自动变成一个功能模块。

## 字典的交付边界

本表是需要支持的字段语义清单。具体 provider 的完整原生参数通过有命名空间的配置对象接入，声明类型、单位、范围、平台、版本和是否影响契约；扩展参数不能绕过路径、状态归属、资源预算、鉴权和文件所有权约束。遇到未知参数可以保存草稿，但不能默认解释成功或直接透传为已经验证的实现。

## 通用 MongoDB 数据域 profile（2026-10-24）

`data-domain.mongo-json-crud` 读取 `ZERO_MONGO_URI` 和 `ZERO_MONGO_DATABASE`。生成配置只保存环境变量名；不把 URI、用户名或密码写入蓝图、工程报告或日志。该 profile 复用 BSON envelope、单文档 CAS、operationId 幂等和删除墓碑，不自动启用钱包跨文档事务。

## B3a 固定钱包配方（2026-10-24）

钱包 profile 实际读取 ZERO_MONGO_URI、ZERO_MONGO_DATABASE、ZERO_WALLET_CURRENCIES。后者是启动逗号白名单，默认 gold；realm 固定 realm.primary。密码只由环境/secret 注入；通用 stores[] 配置没有自动映射到此固定配方。

完整字段、API 和验证边界见 [钱包迁移契约](../../migrations/20261024-wallet-ledger.zh-CN.md)。

## B3b 显式钱包投递配方（2026-10-24）

`economy.wallet.delivery` 明确绑定 `account-wallet-outbox-kafka-v1`：独立 Kafka dispatcher/非资产观察 consumer、Mongo inbox 事务、持久重试/隔离和本地审计重放；普通钱包配方不自动启动消息链。配置、来源闭包、指标/日志和 0.x 离线迁移见 [B3b 契约](../../migrations/20261024-wallet-outbox-delivery.zh-CN.md)。这不是通用数据域或所有 Kafka 候选已实现的声明。

## Redis 通用 JSON CRUD（2026-10-24）

`data-domain.redis-json-crud` 复用现有 Redis envelope store 与 JSON API；单组件 standalone 主存储、无 TTL、CAS、最后一次 operationId 回放和持久墓碑。生成服务只读 `ZERO_REDIS_URI`，缺失即失败，凭据不入蓝图/报告；混合 provider、HTTP/鉴权、HA 和 RPO/RTO 不在本阶段。详见 [迁移契约](../../migrations/20261024-generic-redis-data-domain.zh-CN.md)。


### 服务身份 HTTP 数据域切片（2026-10-24）

通用内存 JSON、PostgreSQL、MongoDB、Redis 数据域可显式绑定 `httpApiRef=zero-data-json-http` 与 `httpAuthentication=service-bearer`。引导工具的数据域页提供统一开关；所有域需为 runtime 并绑定同一存储组件，不支持与账号/房间/钱包固定配方隐式混装。默认关闭。

生成同一 `POST /v1/documents/execute` 适配层、loopback 启动入口和真实 HttpClient 验收程序。外部摘要凭据文件经 `ZERO_DOCUMENT_HTTP_AUTH_FILE` 注入，按域 × CRUD 精确授权，不包含玩家/租户所有权；不得在蓝图写 token、URI 或凭据。缺配置、未知配置及不支持的鉴权类型阻断。

执行上限 64、期限 3 秒；写开始后超时返回结果未知，实际操作退出前不归还名额。版本、CAS、最后 operationId 回放和墓碑语义不变。完整配置、错误映射、轮换和验证边界见[迁移契约](../../migrations/20261024-data-domain-http-auth.zh-CN.md)。这只完成服务身份数据域 HTTP 切片，不代表整个 AUTH/NET/API 候选族已完成。

## 网络诊断配置（2026-10-24）

需求 attributes 使用 runtimeProfile=network.loopback-probe-v1、transports=[tcp/websocket]、host=127.0.0.1、frameCodec=zero-binary-v1、payloadCodec=json-gson 和固定显式 contract。生成运行端口为 0；WS 路径 /probe。客户端端口从 READY 输出读取，期限固定 3 秒，不携带凭据或业务域。未知属性阻断生成。

## UDP 诊断进展（2026-10-24）

新增 transports=udp。对应 contract resourceBudget：udpDatagramBytes=1200、udpPeerContexts=256、udpIdleMs=30000、udpInFlight=64；客户端仍为 3000ms 总期限。端口 0/loopback 不变，配置中无票据或密钥。

## KCP 诊断切片（2026-10-24）

network.loopback-probe-v1 支持 TCP/WebSocket/UDP/KCP 十五种非空组合。KCP 默认关闭，启用时必须附带 TLS 服务身份控制面，短期票据只在 TLS 内传递；数据面 ChaCha20-Poly1305。外部证书/信任及 token 文件通过环境变量注入，不写入蓝图和生成报告。3 秒业务总期限，无应用重试/自动重连/回退；它不是玩家业务网络或通用公网入口。字段、资源预算、局部 ID、生成迁移及验收见 [KCP 契约](../../migrations/20261024-network-kcp-generation.zh-CN.md)。其他 codec、业务会话/重连、TLS/WSS 通用监听及 GUI 客户端继续保留候选状态。

## 认证 Kafka RPC 查询生成（2026-10-24）

运行参数从 ZERO_RPC_CONFIG_FILE 外部读取；bootstrap/namespace/role、账户、PEM 信任、32 字节 HMAC、expiresAt、subject/allowedSubject/permission 为严格键集合。密码和路径材料不进入蓝图；具体约束见迁移。

见 [迁移契约](../../migrations/20261024-rpc-query-generation.zh-CN.md)与 [历史RPC/配置/监控台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。

## CSV 配置启动字段（2026-10-24）

`runtimeProfile=config.csv-startup-v1`，需求 `config.csv-startup`，owner `role.config-reader`。`architecture.configSets` 声明 `sources/encoding/csv/schema/keys/references/mapping/loadPolicyRef/discovery/publication/retention`；固定值分别约束 UTF-8/RFC4180、java-record、startup-full、explicit-manifest、startup-snapshot、process-lifetime。需求属性中的 `configSetRefs` 按声明顺序关联全部表。

四种字段类型、主键/引用形状及固定预算见 [schema 指南](../../guides/csv-config-generation.zh-CN.md)。根目录由启动 CLI 参数提供，不写入蓝图；运行时不从 schema 文件动态修改映射或策略。

## 本机 JVM 监控切片（2026-10-24）

独立schema最多16KiB，只有sampleIntervalMillis整数1000–10000（默认1000）、heapWarningRatio有限数0.5–0.95（默认0.8）、alertHoldSeconds整数5–300（默认30）。未知键/类型/非有限数拒绝；token仅运行时env，禁止进入schema/蓝图/源码/报告。固定JDK21 HTTP预算只适用于独立入口。

见[使用指南](../../guides/monitor-generation.zh-CN.md)、[迁移](../../migrations/20261024-monitor-generation.zh-CN.md)及[历史状态台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。
