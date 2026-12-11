# 游戏场景与完整装配方案配方

## 2026-10-28 账号/房间能力装配增量

账号/房间基座允许启动 CSV 与 JVM 监控各自开关，形成四种精确合法组合。
共享 `AccountRoomFeatures` 与 `AccountRoomCompositionPlan` 决定契约、来源、生成
和验收；不得仅在 UI 放开任意混装。新 core/config-only profile 复用同一业务模板，
关闭监控不生成指标桥接或观测资产，不取得执行器/监听或监控凭据；关闭配置不读
配置根。未知或被编辑的契约继续拒绝，不删除未支持需求。
完整矩阵、默认值和切换规则见[迁移契约](../../migrations/20261028-blueprint-account-room-assembly.zh-CN.md)。

状态：候选方案，均未确认为首版实现。[目录](README.md) · [选项主清单](catalog-complete.zh-CN.md) · [配置字典](configuration-dictionary.zh-CN.md) · [策略表](policy-decisions.zh-CN.md)。

配方是一组带理由的默认选择，可以合并和覆盖；它不锁定数据库、框架或品牌。每个配方应保存玩家流程、权威状态、职责图、通信链路、持久化、执行域、故障与验收。标签只决定推荐，用户仍可以查看完整候选。

## 场景覆盖库存

| 配方 ID | 游戏流程/约束 | 架构、通信与执行候选 | 数据/失败重点与条件扩展 |
| --- | --- | --- | --- |
| `RECIPE-01` | 单人联网、离线成长、跨设备存档 | 认证+无状态HTTPS API；请求池/虚拟线程+事务；同进程或按需函数 | 可信时间、离线收益封顶、存档冲突、幂等领取；配置、支付可独立增加 |
| `RECIPE-02` | 异步回合、邮件棋、异步对战 | HTTP命令+可选推送；无常驻房间线程；持久回合状态+任务 | 数小时/天的deadline、重复提交、断线长时间恢复、对局存档 |
| `RECIPE-03` | 实时回合卡牌、棋牌、战棋 | 大厅/匹配/房间；TCP/WS；房间串行lane/Actor；回合定时 | 席位保留、超时托管、结算幂等、重连快照；公平性/审计按规则要求 |
| `RECIPE-04` | 休闲派对、小队合作、小型竞技 | WS/TCP/KCP可选；服务端房间权威；固定Tick或事件驱动 | 可合并状态、慢客户端隔离、断线重进；玩家主机模式另选RECIPE-08 |
| `RECIPE-05` | MOBA、动作竞技、竞速 | 认证/匹配控制面+专用对局实例；UDP/KCP；服务端Tick | 输入验证、状态快照/预测校正、区域延迟、结果耐久；客户端预测为配套任务 |
| `RECIPE-06` | FPS、大逃杀、高人数实时对局 | 专用权威模拟服务；UDP/QUIC评估、兴趣过滤；按局分配和容量上限 | 历史状态/延迟补偿、信息泄露边界、反作弊接口、观战；不默认提高人数即水平扩单局 |
| `RECIPE-07` | 确定性RTS/锁步、格斗回滚 | 服务端转发/验证或权威裁决；输入帧+回放；锁步或rollback分支 | 固定种子/时钟、跨端确定性、迟到输入、回滚窗口；转发端不等于完整权威模拟 |
| `RECIPE-08` | 玩家主机、P2P合作、局域网房间 | 服务端信令/票据/匹配，可选STUN/TURN/relay和结果验证；客户端托管模拟 | 主机可信度、迁移、中继费用、作弊容忍；LAN无账号与互联网认证分别配置 |
| `RECIPE-09` | dedicated server社区、私服、邀请制世界 | 服务目录+独立主机进程、社区管理、私有接入；可选中央账号 | 主机认证、版本分池、存档导入导出、封禁/白名单；社区状态不默认可信写官方经济 |
| `RECIPE-10` | MMO/RPG、常驻世界+副本 | 网关、玩家、场景、社交、匹配；owner路由、RPC/事件、AOI、实体串行 | 热点、场景迁移、重连、检查点；大区/频道/副本可同时存在 |
| `RECIPE-11` | 无缝开放世界、空间分区 | 区域/网格owner、边界订阅、跨区传送/交接；控制与实体同步分层 | 单实体写入归属、边界可见性、迁移冻结、负载偏斜；需专门空间模拟契约 |
| `RECIPE-12` | SLG、城建、行军、持续赛季世界 | 玩家/世界分片/联盟；长时持久任务、异步推送、领域事务/补偿 | 离线推进、行军重算、跨实体战斗、合服/赛季迁移；时间与日历策略显式 |
| `RECIPE-13` | 社交大厅+多个玩法共享资产 | 统一账号/社交/经济；多玩法独立房间池；每链路自选协议 | 共享资产写入归属、跨玩法结果幂等、功能版本；不能各玩法直接双写余额 |
| `RECIPE-14` | 沙盒、生存、UGC持续世界 | 常驻或玩家托管世界、实体分区、脚本/内容配置、快照+变更记录 | 世界保存体积、UGC权限/配额、脚本隔离、备份/恢复；完整编辑器不属自动交付 |
| `RECIPE-15` | 全球运营、多地区/平台/渠道 | 区域接入、区域对局池、公共身份映射、指定数据主区域 | 延迟、数据驻留、跨区一致性、配额/支付渠道、区域故障；不默认全球多主强一致 |
| `RECIPE-16` | 浏览器/H5/小游戏平台 | HTTPS/WS；平台票据/OIDC/guest；BFF Cookie或Token；WebTransport/WebRTC条件选 | 浏览器Origin、平台SDK限制、弱网/后台恢复；不能直接原生TCP/KCP |
| `RECIPE-17` | 移动弱网、间歇联网 | 连接恢复或短请求；幂等命令、消息序列、有界补发、离线队列输入 | 手机休眠、NAT变化、重复提交、恢复过期；客户端离线结果是否可信逐类验证 |
| `RECIPE-18` | 赛事、锦标赛、直播观战 | 赛事调度、专用对局、裁判接口、延迟观战、回放分发 | 权限、结果封存、重赛/取消规则、审计、隐藏信息与观战延迟 |
| `RECIPE-19` | 服务端模拟、机器人训练、玩法验证 | 单进程或多worker模拟；无玩家外网端点；假时钟/固定随机/批场景 | 可复现、不变量、快照比较、吞吐；未认证本地模拟不复用于公开入口 |
| `RECIPE-20` | GM、BI、对账、离线批处理 | 独立管理面、只读副本/事件流、持久工作流、审批和审计 | 权限、批量部分失败、断点续跑、补偿；不是玩家认证/网络栈的直接复制 |
| `RECIPE-21` | 极低流量、按需唤醒、serverless后端 | 无状态API/函数、托管身份/数据、消息worker；实时房间使用外部常驻实例 | 冷启动、时限、连接维持、定时限制、成本上限；需确认Java输出运行平台 |
| `RECIPE-22` | 与现成引擎headless服务器协作 | Java控制面/账号/经济，外部引擎负责物理和对局权威；RPC/消息桥 | 输出工程声明外部二进制/协议/许可；工具不能宣称自动生成引擎模拟代码 |

上述22个是方案编号，与用户未命名的功能第22项无关。一个游戏可以组合多个配方，例如RECIPE-10世界+RECIPE-03卡牌副本+RECIPE-15区域运营。

## 四个可审查的完整组合

这里的参数仍为候选，不是当前向导可直接导入的数据。凡未决定的字段保留“待确认”；不用虚构凭证、容量或实现状态补齐。

| 功能编号 | A：离线成长API | B：回合房间 | C：实时权威对局 | D：常驻世界+副本 |
| --- | --- | --- | --- | --- |
| 01 登录 | guest升级+可选OIDC；自有会话 | 渠道+guest；短期访问凭据+接入票据 | 平台/渠道验证；控制面会话+单局票据 | 账号/渠道绑定；共享会话+跨场景身份 |
| 02 区服 | 无手动选服；账户主区域 | 无固定服，按房间分配 | 按地区/延迟分配对局池 | 大区→逻辑世界→频道/场景→副本 |
| 03 职责 | 同进程账号/玩家API | 大厅/匹配/房间可合并 | 网关/匹配控制面+专用对局 | 网关、玩家、场景、社交、分配器 |
| 04 内部通信 | 本地调用，外部身份HTTPS | 合并时本地，拆分后RPC | gRPC/HTTP控制，结果事件 | owner定向RPC+异步领域事件 |
| 05 网络 | HTTPS；选中HTTP框架 | WS或TCP，单监听可先验证 | 控制HTTP/WS，游戏UDP/KCP | 玩家WS/TCP，副本端点独立 |
| 06 连接 | 短请求、幂等重试 | 长连接心跳+席位恢复 | 心跳/探测、快照重连、消息优先级 | 网关长连接、跨场景路由和排空 |
| 07 协议 | JSON或Protobuf，业务命令 | SI或Protobuf，命令/通知/快照 | 输入+快照差量，codec独立选 | 多消息族：玩家命令、场景状态、服务事件 |
| 08 更新 | 配置快照，代码重启 | 新房间固定新配置 | 当前局固定版本，实例滚动 | 活动/配置灰度，跨节点状态可查询 |
| 09 配置 | JSON/CSV→强类型registry | 多行CSV→每表索引+registry | 配置包按局固定，运行参数白名单 | 多配置集、区服覆盖、整包版本和来源 |
| 10 数据 | SQL事务；缓存按需 | 房间内存，结算事务耐久 | 局内内存，结果耐久+幂等回传 | 玩家owner内存+快照/日志，关键资产事务 |
| 11 调度 | 收益按请求计算或持久任务 | 回合计时；重启恢复按耐久需求选 | 对局Tick，运营cron独立 | 场景Tick、玩家到期、活动持久调度 |
| 12 线程 | 受管请求池/虚拟线程+有界DB | 房间lane/Actor，数据库外部IO | 单局或分区执行域，计算独立 | 玩家/场景各执行域，跨域消息 |
| 13 支撑 | 存档、离线收益、任务、奖励幂等 | 匹配/准备/回合/托管/重连/结算 | 输入校验、匹配、观战/回放按需 | AOI、社交、场景迁移、公会、资产 |
| 14 异常 | 业务拒绝/冲突/未知提交区分 | 房间错误与服务故障分开 | 慢客户端/实例失败/结果未知分开 | 实体隔离、节点失联、租约/数据错误 |
| 15 日志 | 结构化运行日志+奖励事件 | 房间生命周期/结算事件 | 对局摘要、网络/Tick指标，回放单独存储 | 跨服trace、经济审计、业务事件流 |
| 16 监控 | API延迟、DB池、成功率 | 队列、匹配等待、房间/重连 | Tick超时、包/丢包、实例容量 | 热点、owner、保存积压、配置/租约 |
| 17 外部 | 身份、支付/BI可选 | BI、只读GM可选 | 平台、战绩、赛事GM按需 | GM授权审批、BI、支付/客服 |
| 18 默认 | local profile；实际负载待填 | 回合时限/人数业务必填 | Tick/包预算业务必填 | 分区/耐久/容量业务必填 |
| 19 构建 | Java/Maven，原生或Boot | 单工程多职责，后续可拆产物 | 控制与对局分别构建入口 | 多模块契约/业务/适配/启动 |
| 20 验收 | 双设备冲突、重复领取、重启读档 | 多客户端对局、断线、重复结算 | 真实报文、弱网、Tick、结果回传 | 双owner拒绝、迁移、恢复、保存积压 |
| 21 补充 | 文件所有权、凭证、备份 | 蓝图/生成预览、对局ID | 排空、区域分配、制品/回放版本 | 合服迁服、故障域、恢复目标和演练 |

## 配方落到对象图的示例

以B为例，先建 `identity`、`lobby`、`matchmaker`、`room` 四个逻辑职责；本地环境可以将其合并到一个部署单元。创建浏览器WS端点、外部身份HTTPS链路、玩家档案与房间结果两个数据域、房间执行域、回合计时任务、配置集和日志出口。部署拆分时增加职责间链路和owner目录，不改玩家流程定义。

| 对象 | 候选选择和参数 | 需要成立的约束 |
| --- | --- | --- |
| 浏览器接入端点 | WS，Netty NIO，local loopback:7001；上线TLS另配 | `NET.BROWSER`、`NET.TRANSPORT`；Origin/path，真实握手；不走原生TCP |
| 会话服务 | guest演示或指定真实渠道；opaque session，单实例内存/多实例共享存储 | session generation、撤销、票据原子消费；真实身份缺绑定时不能声称登录可交付 |
| 房间执行域 | 按roomId串行lane，线程建议由CPU推导 | 不在owner执行数据库IO；回调检查room generation |
| 回合任务 | 玩家回合期限由规则填写，触发器投递到房间 | 超时行动幂等，结束房间取消任务，重复触发无重复效果 |
| 配置集 | CSV多行头，Item/Skill表→不可变registry；新房间固定版本 | 引用校验、整包发布、旧局引用保留 |
| 结算数据域 | SQL事务存储，matchId幂等，结果待确认可查询 | 回包超时不盲重发奖励；数据库故障时不宣称已完成耐久结算 |
| 重连策略 | 候选60s窗口、席位保留、快照恢复 | 认证、owner、配置版本和序列一致；超过预算重进而非无限重放 |
| 验收方案 | 两客户端准备→回合→断线→恢复→结算→重复提交→重启查询 | 报告实际运行/未运行，不以生成文件存在代替场景通过 |

## 每个配方必须带出的文档与接口

生成计划至少列出：需求流程、逻辑职责/部署图、状态所有权、监听和链路、数据与配置、策略实例、参数来源、所需服务端能力契约、实现绑定及缺口、文件/依赖计划、启动关闭步骤、正常/失败/恢复验收。

对需要客户端算法、外部引擎或平台SDK的场景，Java服务端原型负责承诺范围内的接口和行为；客户端代码、协议测试驱动、外部依赖及未完成部分各自标明，不能将它们藏在一个“已支持该游戏类型”状态里。

新场景通过改变流程、状态权威、时间/耐久/连接约束派生；若现有选项无法表达，补充能力契约与目录，再规划服务端实现。先确认全目录的结构和表达能力，之后才按实现批次确定具体优先级。

## B3a 固定钱包配方（2026-10-24）

固定账号钱包配方沿用 PostgreSQL 账号、Redis token、Mongo 稳定玩家 UID；货币原子事实要求副本集。客户端只查询，可信游戏逻辑记账；完整客户端、支付退款和跨服 owner 路由不在该配方内。

完整字段、API 和验证边界见 [钱包迁移契约](../../migrations/20261024-wallet-ledger.zh-CN.md)。

## B3b 显式钱包投递配方（2026-10-24）

`economy.wallet.delivery` 明确绑定 `account-wallet-outbox-kafka-v1`：独立 Kafka dispatcher/非资产观察 consumer、Mongo inbox 事务、持久重试/隔离和本地审计重放；普通钱包配方不自动启动消息链。配置、来源闭包、指标/日志和 0.x 离线迁移见 [B3b 契约](../../migrations/20261024-wallet-outbox-delivery.zh-CN.md)。这不是通用数据域或所有 Kafka 候选已实现的声明。

## Redis 通用 JSON CRUD（2026-10-24）

`data-domain.redis-json-crud` 复用现有 Redis envelope store 与 JSON API；单组件 standalone 主存储、无 TTL、CAS、最后一次 operationId 回放和持久墓碑。生成服务只读 `ZERO_REDIS_URI`，缺失即失败，凭据不入蓝图/报告；混合 provider、HTTP/鉴权、HA 和 RPO/RTO 不在本阶段。详见 [迁移契约](../../migrations/20261024-generic-redis-data-domain.zh-CN.md)。


### 服务身份 HTTP 数据域切片（2026-10-24）

通用内存 JSON、PostgreSQL、MongoDB、Redis 数据域可显式绑定 `httpApiRef=zero-data-json-http` 与 `httpAuthentication=service-bearer`。引导工具的数据域页提供统一开关；所有域需为 runtime 并绑定同一存储组件，不支持与账号/房间/钱包固定配方隐式混装。默认关闭。

生成同一 `POST /v1/documents/execute` 适配层、loopback 启动入口和真实 HttpClient 验收程序。外部摘要凭据文件经 `ZERO_DOCUMENT_HTTP_AUTH_FILE` 注入，按域 × CRUD 精确授权，不包含玩家/租户所有权；不得在蓝图写 token、URI 或凭据。缺配置、未知配置及不支持的鉴权类型阻断。

执行上限 64、期限 3 秒；写开始后超时返回结果未知，实际操作退出前不归还名额。版本、CAS、最后 operationId 回放和墓碑语义不变。完整配置、错误映射、轮换和验证边界见[迁移契约](../../migrations/20261024-data-domain-http-auth.zh-CN.md)。这只完成服务身份数据域 HTTP 切片，不代表整个 AUTH/NET/API 候选族已完成。

## network.loopback-probe-v1（2026-10-24）

从空白项目选择“本机网络诊断”，勾选 TCP/WebSocket，生成独立 Java 21 工程。NetworkProbeMain self-test 自启所选监听完成 ping/echo 并检查关闭；serve 输出实际端口供另一个 JVM 使用 client。只交付诊断能力，不组合账号/钱包/数据域配方。

## UDP 诊断进展（2026-10-24）

本机诊断可新增 UDP，CLI 使用 client udp PORT ping 或 echo（完整 Unicode 可用 --text-file）。生成脚本接受 udp、tcp,udp、websocket,udp、all；self-test 按实际选择验证并检查 TCP/UDP 端口释放。

## KCP 诊断切片（2026-10-24）

network.loopback-probe-v1 支持 TCP/WebSocket/UDP/KCP 十五种非空组合。KCP 默认关闭，启用时必须附带 TLS 服务身份控制面，短期票据只在 TLS 内传递；数据面 ChaCha20-Poly1305。外部证书/信任及 token 文件通过环境变量注入，不写入蓝图和生成报告。3 秒业务总期限，无应用重试/自动重连/回退；它不是玩家业务网络或通用公网入口。字段、资源预算、局部 ID、生成迁移及验收见 [KCP 契约](../../migrations/20261024-network-kcp-generation.zh-CN.md)。其他 codec、业务会话/重连、TLS/WSS 通用监听及 GUI 客户端继续保留候选状态。

## 认证 Kafka RPC 查询生成（2026-10-24）

新配方：独立空白工程 → 添加 RPC 查询需求 → 导出 Java 21 工程 → 注入外部认证 Kafka 材料 → provider/caller 两个 JVM 验证；有状态命令、Nacos、配置表和监控不在该配方中。

见 [迁移契约](../../migrations/20261024-rpc-query-generation.zh-CN.md)与 [历史RPC/配置/监控台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。

## config.csv-startup-v1（2026-10-24）

独立空白工程 → 编辑/导入配置 schema → 应用需求 → 导出 Java 21 工程 → 替换示例 CSV → Maven 测试 → 启动完整校验 → typed 读取不可变集合。表和字段由 schema 生成，items/kinds 仅为示例。运行数据改动重启，schema 改动重新生成构建；不自动合并 RPC、网络或已有游戏业务配方。操作见 [指南](../../guides/csv-config-generation.zh-CN.md)。

## 本机 JVM 监控切片（2026-10-24）

独立空白蓝图 → 展开本机JVM监控 → 编辑三键JSON草稿并应用 → 保存/导入 → 组合审查选择源码/输出 → 构建并设置外部token → Java运行 → 私有Prometheus配置抓取 → Grafana导入模板。CLI复用同一准入；本轮真实Prometheus验证通过，Grafana实例导入未执行。

见[使用指南](../../guides/monitor-generation.zh-CN.md)、[迁移](../../migrations/20261024-monitor-generation.zh-CN.md)及[历史状态台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。

## ops.local-v1 固定组合（2026-10-25）

显式组合需求 ops.local，owner role.ops-local，两个 component ops.local.gm / ops.local.monitor 保存各自子配置，provider repository.zero-ops.local、contract contract.ops.local、template ops.local-v1，承载模块 zero-gm-rest。Flutter 与专用 CLI 共用严格准入，不自动合并旧蓝图。共享 GmComponent 与 MonitorService；唯一入口 LocalOperationsMain，两个回环认证监听，维护 probe 和采样 ready 语义独立。

本轮完成组合真实进程、Prometheus 抓取/规则、Grafana 实例导入读回；后续任意 profile 组合、远程、持久化与部署仍延后。见[指南](../../guides/local-operations-generation.zh-CN.md)和[迁移](../../migrations/20261025-local-operations-composition.zh-CN.md)。

## 两个运维组合的生成工程质量（2026-10-26）

`ops.local-v1` 与 `ops.config-local-v1` 新输出增加自包含 `quality` profile；普通 `mvn clean verify` 保持编译/JUnit，交付使用 `mvn -Pquality clean verify`。共享质量贡献位于 infrastructure，不新增公共贡献 SPI；LINE ≥60%、BRANCH ≥50% 为生成胶合 BUNDLE 聚合门槛，check 输入筛选 `group/zn/zero/prototype/**/*.class`，完整 vendored 报告保留。普通流程增加 GM 契约用例；质量 profile 的 Checkstyle/PMD 含测试源码，SpotBugs threshold/failThreshold 均为 High，检查主类。独立 CSV、GM、监控等 profile 未自动扩展。

详见[质量迁移](../../migrations/20261026-operations-generated-quality.zh-CN.md)与[配置运维指南](../../guides/config-operations-generation.zh-CN.md)。
