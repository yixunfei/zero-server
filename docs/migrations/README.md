# 迁移说明

- [2026-12-14 架构工作台与服务工程迁移](20261214-builder-workbench.zh-CN.md)

- [2026-12-13 生成工程依赖、脚手架回滚与运行时行为](20261213-scaffold-runtime-review.zh-CN.md)

- [Java 21 原生协议缓冲区与 WebSocket 写超时](20261211-native-buffer.zh-CN.md)
- [v0.2.0 架构工具与源码迁移](20261211-builder-release.zh-CN.md)

- [2026-12-02 逐模块接入审核](20261202-module-integration-audit.zh-CN.md)说明 JSON 载荷、缓存异常与 BOM 的迁移。

- [2026-12-02 工程审核修复](20261202-project-audit.zh-CN.md)说明生成工程、认证、配置、网络、RPC 和数据的行为变化及复验方法。

- [2026-12-02 HTTPS 类型化操作选择](20261202-https-operation-selection.zh-CN.md)说明新建、旧关系迁移和 CLI 回放。

- [2026-12-01 生成默认方案、画布与容器产物](20261201-prototype-builder-generation-quality.zh-CN.md)说明已保存蓝图、运行材料和容器产物的迁移。
- [2026-12-01 生成工具交互优化](20261201-prototype-builder-interaction.zh-CN.md)说明示例、画板、来源审查和外观设置的使用变更。

- [2026-11-29 R2cg 外部启动覆盖使用 UTF-8](20261129-service-overrides-utf8.zh-CN.md)说明已有启动配置的编码、验证和回退。

- [2026-11-27 R2as 将旧只读调用迁移到类型化端口](../prototype/generation-contract.zh-CN.md#2026-11-27-r2as-将旧只读调用迁移到类型化端口)涵盖显式契约选择、另存和 Java 调用方及处理器的接入方式。
- [2026-11-27 R2ar 复制子图的同进程发布订阅](../prototype/generation-contract.zh-CN.md#2026-11-27-r2ar-复制子图的同进程发布订阅)涵盖一对多订阅、选区断开与端口注册。
- [2026-11-27 R2aq 复制子图的同进程单向消息](../prototype/generation-contract.zh-CN.md#2026-11-27-r2aq-复制子图的同进程单向消息)涵盖端口重映射、职责预算、跨蓝图配置兼容与重新生成。
- [2026-11-15 R2ao 复制子图的同进程请求](../prototype/generation-contract.zh-CN.md#2026-11-15-r2ao-复制子图的同进程请求)说明请求端口重映射、运行绑定和边界断开。
- [2026-11-15 R2an 批量配置本地缓存](../prototype/generation-contract.zh-CN.md#2026-11-15-r2an-批量配置本地缓存)涵盖画板和 CLI 选区预览、部分更新和恢复继承。
- [2026-11-15 R2am 移动模块归属](../prototype/generation-contract.zh-CN.md#2026-11-15-r2am-移动模块归属)涵盖稳定标识、目标职责的有效配置和关系准入。
- [2026-11-15 R2al 子图视口定位](../prototype/generation-contract.zh-CN.md#2026-11-15-r2al-子图视口定位)涵盖复制、导入和重做后的自动定位。
- [2026-11-15 R2ak 跨蓝图导入子图](../prototype/generation-contract.zh-CN.md#2026-11-15-r2ak-跨蓝图导入子图)涵盖两个蓝图的预览确认、协议冲突和缓存继承。
- [2026-11-14 R2aj 复制本地缓存借用关系](../prototype/generation-contract.zh-CN.md#2026-11-14-r2aj-复制本地缓存借用关系)涵盖副本端口归属、CLI 报告和运行借用。
- [2026-11-14 R2ai 子图复制命令行](../prototype/generation-contract.zh-CN.md#2026-11-14-r2ai-子图复制命令行)涵盖选区文件、确认摘要和新文件保护。
- [2026-11-14 R2ah 复制独立本地缓存模块](../prototype/generation-contract.zh-CN.md#2026-11-14-r2ah-复制独立本地缓存模块)涵盖显式值、继承来源和新运行键。
- [2026-11-13 R2ag 画板子图复制](../prototype/generation-contract.zh-CN.md#2026-11-13-r2ag-画板子图复制)涵盖 schema 2.0.0、引用预览、保存和撤销。
- [2026-11-13 R2af 固定节点和自动排布](../prototype/generation-contract.zh-CN.md#2026-11-13-r2af-固定节点和自动排布)涵盖布局版本、旧版读取和撤销。
- [2026-11-13 R2ae 端口拉线创建目标草稿](../prototype/generation-contract.zh-CN.md#2026-11-13-r2ae-端口拉线创建目标草稿)涵盖目标配置、一次撤销及旧版准入。
- [2026-11-13 R2ad 画板重叠关系点选](../prototype/generation-contract.zh-CN.md#2026-11-13-r2ad-画板重叠关系点选)涵盖交叉连线、重叠标签和草稿兼容。
- [2026-11-13 R2ac 画板节点拖动吸附](../prototype/generation-contract.zh-CN.md#2026-11-13-r2ac-画板节点拖动吸附)涵盖拖动对齐、取消和草稿兼容。
- [2026-11-13 R2ab 画板小地图导航](../prototype/generation-contract.zh-CN.md#2026-11-13-r2ab-画板小地图导航)涵盖视口定位、键盘操作及草稿兼容。

- [2026-11-13 R2z 画板属性栏装配开销](../prototype/generation-contract.zh-CN.md#2026-11-13-r2z-画板属性栏装配开销)涵盖原蓝图和旧版能力预览的使用方式。

- [2026-11-13 R2aa 画板键盘删除](../prototype/generation-contract.zh-CN.md#2026-11-13-r2aa-画板键盘删除)涵盖画板焦点、删除确认和撤销。

- [2026-11-13 A12 旧只读 Kafka 蓝图升级](../prototype/generation-contract.zh-CN.md#2026-11-13-a12-旧只读-kafka-蓝图升级)涵盖显式补充 Kafka 节点、另存升级副本及重新审查来源。

- [2026-11-13 R5n 租约目录无状态副本](../prototype/generation-contract.zh-CN.md#2026-11-13-r5n-租约目录无状态副本)涵盖成员设置、心跳、目录换代和部署。

- [2026-11-13 R4q 职责 CSV 配置热重载](../prototype/generation-contract.zh-CN.md#2026-11-13-r4q-职责-csv-配置热重载)涵盖固定来源目录、整包快照、职责归属和进程生命周期。

- [2026-11-13 R4p Quartz 调度模块](../prototype/generation-contract.zh-CN.md#2026-11-13-r4p-quartz-调度模块)涵盖 UTC 配置、原固定延迟任务和进程生命周期。

- [2026-11-13 R4o 已采集日志读取](../prototype/generation-contract.zh-CN.md#2026-11-13-r4o-已采集日志读取)涵盖日志查询端口、职责 TLS TCP 监听、独立只读材料及验证。

- [2026-11-05 需求驱动架构与运行边界](20261105-demand-driven-architecture.zh-CN.md)：独立运行维度、五步骤主路径、旧蓝图保留与共享阻断；实施中，实际运行尚待验收。

- [2026-11-01 prototype-builder 交付候选收敛](20261101-prototype-builder-candidate-completion.zh-CN.md)：持续任务实施中的蓝图持久化安全、Mongo有界工厂/来源漂移、草稿恢复与新项目ID影响；最终证据以plan026为准，未发布。

- [2026-11-01 配置先行的异步RPC与认证JVM监控](20261101-network-rpc-config-monitor-composition.zh-CN.md)：双schema/强类型快照先于资源，复用角色和监控owner，有序回滚关闭及JVM ready边界，未发布。

- [2026-11-01 异步网络RPC与CSV启动配置](20261101-network-rpc-config-composition.zh-CN.md)：双端强类型快照、配置先行、具名角色工厂与唯一会话，未发布。

- [2026-11-01 异步网络RPC与认证JVM监控](20261101-network-rpc-monitor-composition.zh-CN.md)：角色预检、唯一RPC/网络资源、ready边界和有序关闭，旧输出保持，未发布。
- [2026-11-01 业务网络到认证RPC查询及期限漂移修复](20261101-network-rpc-query-composition.zh-CN.md)：异步QueryService、状态前缀预算、部署身份与资源关闭；Kafka来源摘要变化须显式审查重建，未发布。
- [2026-11-01 配置持久数据与监控生命周期组合](20261101-postgresql-config-monitor-composition.zh-CN.md)：单快照/池/网络，配置先行、双参数工厂、认证监控ready及统一回滚关闭；未发布。
- [2026-11-01 持久数据业务与CSV启动配置组合](20261101-postgresql-config-composition.zh-CN.md)：完整配置先行、双参数业务工厂、数据/配置作用域、统一回滚与关闭；未发布。

- [2026-11-01 持久数据业务与JVM监控组合](20261101-postgresql-monitor-composition.zh-CN.md)：认证监控/PG业务的资源owner、ready边界、启动回滚与关闭，旧输出保持及验证；未发布。

- [2026-11-01 业务网络与PostgreSQL文档组合](20261101-network-postgresql-data-composition.zh-CN.md)：池owner、启动探测、受管IO、持久状态/失败与关闭、使用迁移及验证；未发布。

- [2026-11-01 业务网络与有界内存文档组合](20261101-network-memory-data-composition.zh-CN.md)：单域内存API注入、协议语义、容量/未知结果与生命周期；未发布。

- [2026-11-01 业务网络与CSV启动配置组合](20261101-network-config-composition.zh-CN.md)：完整配置后开放监听、业务工厂与快照所有权、显式迁移与验证；未发布。

- [2026-10-31 TCP/WebSocket业务与JVM监控组合](20261031-network-monitor-composition.zh-CN.md)：显式profile、共享业务接入、统一生命周期与继续开发；未发布。

- [2026-10-31 写盘阶段冲突保护](20261031-writer-phase-conflicts.zh-CN.md)：复核实际备份摘要、拒绝安装前出现的目标，冲突时回滚或保留现场及原备份；未发布。

- [2026-10-31 CSV配置引用重导入稳定性](20261031-config-reference-roundtrip.zh-CN.md)：三个现有profile规范表引用顺序，无修改schema重导入字节稳定，字段顺序与严格准入保持；未发布。

- [2026-10-31 安装后读取失败回滚](20261031-writer-read-failure-rollback.zh-CN.md)：提前固定安装摘要，临时读取错误后安全恢复，外部修改保留备份；未发布。

- [2026-10-31 生成来源路径隔离](20261031-repository-output-boundary.zh-CN.md)：真实目录关系校验、解析失败与准入诊断顺序，既有生成内容不变；未发布。

- [2026-10-31 认证 Kafka 查询与 JVM 监控组合](20261031-rpc-monitor-composition.zh-CN.md)：显式 profile、资源生命周期及迁移边界；未发布。

- [2026-10-31 基础能力验收入口](20261031-foundation-acceptance.zh-CN.md)：三profile真实专项、失败/超时/取消报告及源码候选边界；无runtime迁移，未发布。

- [2026-10-31 CSV启动配置与JVM监控无GM组合](20261031-config-monitor-generation.zh-CN.md)：显式profile、生命周期、用户扩展与能力切换；未发布。

- [2026-10-31 RPC第三方诊断日志](20261031-rpc-diagnostic-logging.zh-CN.md)：固定SLF4J 1.7.36单一binding、WARN/stderr配置、显式runtime依赖清单及原始输出验证；未发布。

- [2026-10-31 认证RPC专项验收入口](20261031-rpc-acceptance-entry.zh-CN.md)：显式准备双端用户样本、只读配置、真实运行/断开恢复与失败/取消报告；无runtime迁移，未发布。

- [2026-10-31 交付与维护闭环](20261031-delivery-maintenance.zh-CN.md)：支持范围核对、生成运行说明、可复用运维真实验收及失败/取消报告；无runtime/schema迁移，未发布。

- [2026-10-31 多服务查询与来源装配](20261031-service-query-assembly.zh-CN.md)：可替换只读业务、真实阶段准入/排空、共享质量门禁与独立进程验收；未发布。

- [2026-10-30 通用Mongo与业务实现隔离](20261030-neutral-mongo-assembly.zh-CN.md)：业务Mongo制品拆分、生成来源与配置前置校验、HTTP关闭原因聚合及真实provider验收；未发布。

- [2026-10-30 TCP/WebSocket受管业务接入](20261030-managed-handler-generation.zh-CN.md)：共享有界异步handler、独立业务扩展样例与选择/关闭/再生成保护；未发布。

- [2026-10-30 配置与监控共享装配](20261030-config-monitor-assembly.zh-CN.md)：内部来源/文件贡献复用，独立 renderer 来源冲突拒绝与能力切换；未发布。

- [2026-10-30 脚手架主线与依赖冲突](20261030-scaffold-realignment.zh-CN.md)：文档入口、子包恢复、依赖拒绝规则与验证入口；未发布。

- [2026-10-29 房间检查点与恢复基础（实施中）](20261029-account-room-recovery.zh-CN.md)：新增恢复入口、CAS 检查点和有界加载；四组合业务接入及真实依赖验收待完成。

- [2026-10-28 有主资源 RPC 与生成组合](20261028-owner-routing-generation.zh-CN.md)：权威 owner 定向、接收与事务提交 fencing、提交后回执，以及静态/Nacos 独立生成与验收。

- [2026-10-28 账号/房间按蓝图能力装配](20261028-blueprint-account-room-assembly.zh-CN.md)：启动配置与监控独立可选，统一四组合及能力切换的来源/文件保护。

- [2026-10-28 运行工程设计资料完整交付](20261028-generation-design-delivery.zh-CN.md)：七类目录快照、五类导入顺序修复及全文件往返一致性；保留原 schema、来源审查和用户文件保护。

- [2026-10-28 生成蓝图往返与数据域资料补全](20261028-generation-blueprint-roundtrip.zh-CN.md)：数据域输入/目录快照、相同来源绑定复用和账号组合导入排序修复；不自动迁移来源或运行数据。

- [2026-10-28 生成产物完整性与只读验收](20261028-generation-output-integrity.zh-CN.md)：计划资料完整交付、可移植文件树与 ownership 共用校验；坏清单不再误报成功，现有合法格式不变。

- [2026-10-28 现有生成链路补全](20261028-generation-pipeline-completion.zh-CN.md)：绑定文件完整性、钱包投递路径、数据域运行准入与计划资料保留；无 schema 或运行数据迁移。

- [2026-10-28 账号/房间组合生成交付补全](20261028-account-room-generation-completion.zh-CN.md)：诊断日志依赖、启动回滚、关闭幂等与真实组合验收接线。

- [2026-10-26 账号/房间两个组合的生成工程质量门禁](20261026-account-room-generated-quality.zh-CN.md)：`account-room-monitor-v1`、`account-room-config-monitor-v1` 复用同一 quality profile 与质量配置，展开生成模板星号 import 并新增组合契约测试；其他 profile 输出不变。

- [2026-10-26 账号/房间组合的启动配置与进程内监控](20261026-account-room-composition.zh-CN.md)：新增 `account-room-monitor-v1` 与 `account-room-config-monitor-v1` 两个固定形状、`maxPlayers` 与 `reconnectWindowMillis` 启动配置、`capacity`/`disconnected` 快照字段、`resumed` 标记与双人结算拒绝码；断线席位保留与超窗释放，既有 profile 不变。

- [2026-10-26 两个运维组合的生成工程质量门禁](20261026-operations-generated-quality.zh-CN.md)：显式 quality profile、独立质量配置和生成胶合覆盖阈值；仅新生成的两个运维组合采用，其他 profile 不自动升级。

- [2026-10-26 整体计划与引导接入流程](20261026-guided-integration-plan.zh-CN.md)：开发顺序、职责及文档入口调整，无 API/schema 变化，不要求重生成现有工程。

- [2026-10-25 配置在线重载与本机运维组合](20261025-config-operations-generation.zh-CN.md)：固定双schema配方、完整候选审批发布、认证结果查询、重启磁盘语义和共享生成成员变化。

- [2026-10-24 本机 JVM 监控工程生成](20261024-monitor-generation.zh-CN.md)：`monitor.jvm-local-v1` 的固定 JVM 指标、受管采样/HTTP/关闭、Flutter/CLI 准入、独立构建与 Prometheus/Grafana 资产边界。

- [2026-10-24 KCP 安全诊断生成](20261024-network-kcp-generation.zh-CN.md)：TLS 服务身份控制面、短期票据、加密 KCP、十五种组合和外部材料。

- [2026-10-24 UDP 诊断生成](20261024-network-udp-generation.zh-CN.md)：单报文双向预算、无重发客户端、地址/任务准入、ProbeServer API 与七种传输组合。

- [2026-10-24 本机网络诊断生成](20261024-network-probe-generation.zh-CN.md)：TCP/WebSocket、局部 ping/echo 协议、严格 JSON、有界 Java 客户端和独立生成验收。

- [2026-10-24 通用数据域 HTTP/API 与服务身份鉴权](20261024-data-domain-http-auth.zh-CN.md)：共用 HTTP renderer、外部摘要凭据、精确域/操作权限、有界执行与超时写语义。

- [2026-10-24 通用 Redis 数据域生成](20261024-generic-redis-data-domain.zh-CN.md)：无 TTL 主存储、CAS/最后操作幂等/持久墓碑、ZERO_REDIS_URI 与独立生成验收。

- [2026-10-24 通用 JSON 数据域生成](20261024-generic-json-data-domain.zh-CN.md)：`zero-data-json`、数据域解析与依赖闭包、JSON CRUD runtime profile 和当前存储范围。

- [2026-10-24 通用 PostgreSQL 数据域生成](20261024-generic-postgresql-data-domain.zh-CN.md)：`zero-data-postgresql` bytea envelope JSON CRUD、CAS/幂等/墓碑和真实 PostgreSQL 验证。

- [2026-10-24 通用 MongoDB 数据域生成](20261024-generic-mongo-data-domain.zh-CN.md)：`zero-data-mongo` BSON envelope JSON CRUD、CAS/幂等/墓碑、生成源码切片和真实 MongoDB 重启验证。

- [2026-10-24 通用 JSON 数据域生成](20261024-generic-json-data-domain.zh-CN.md)：`zero-data-json`、数据域解析与依赖闭包、JSON CRUD runtime profile 和当前存储范围。

- [2026-10-24 B3a 玩家货币账本](20261024-wallet-ledger.zh-CN.md)：Mongo 副本集事务、账户/账本/收据/outbox schema、可信记账 API、生成配方与验证边界。
- [2026-10-24 B3b 钱包 Outbox 投递与消费者幂等](20261024-wallet-outbox-delivery.zh-CN.md)：Outbox v2、Kafka 至少一次投递、非资产观察投影、显式迁移与故障边界。

- [2026-10-23 仓库源码生成与账号登录](20261023-repository-backed-generation.zh-CN.md)：源码闭包、生成门禁、注册 renderer、账号/Redis token 双进程方案和验证边界。

这些页面记录 `0.x` 开发预览中的行为和 API 调整。它们不表示正式版本兼容承诺；升级前应先运行当前验证命令并检查生成工程差异。

按日期记录的验证结论仅适用于当时环境和代码，不自动覆盖后续修改。没有运行时迁移的工具/证据变更也在此保留，以便追踪验收口径。

| 日期 / 主题 | 适用范围 |
| --- | --- |
| [2026-10-23 原型创建工具核对修复](20261023-prototype-evaluation.zh-CN.md) | 角色放置引用同步、消息路由、管理协议与内部监听、动态文案；保留多部署和多区写权限限制 |
| [2026-10-23 组件层、业务能力与目录补全](20261023-component-capability-catalog.zh-CN.md) | `architecture.components`、组件绑定、8 个业务能力、6 个目录选项；蓝图 schema 1.2.0、目录 `2026.10.23.1` |
| [2026-10-22 服务端职责组合、放置矩阵与消息治理](20261022-role-composition-placements-messages.zh-CN.md) | 业务能力决定职责、空白中心、placement/messageContract 顶层对象、执行域模型、消息语义与重试 owner；蓝图 schema 1.1.0、`quickStart` 2.0.0（不承诺导入 1.1.0） |
| [2026-10-21 商业级快速开局与容量基线](20261021-commercial-capacity-starter.zh-CN.md) | 目标 CCU、容量余量、可用性档位、部署目标、副本/预算/环境上限、商业单进程、自定义节点覆盖和观测节点；`quickStart` 扩展 1.1.0 |
| [2026-10-21 GM 账号运营与服务器拓扑](20261021-gm-account-server-topology.zh-CN.md) | 账号运营能力迁入 GM 目录、服务器定位/自定义拆分、服务间验证和 `role.admin`；旧账号能力选择需重新确认 |
| [2026-10-21 快速开局与架构总览](20261021-quick-start-architecture-overview.zh-CN.md) | 工作台首屏快速开局、四层架构总览、待确认来源、替换确认；无蓝图/目录/生成 profile schema 迁移 |
| [2026-10-19 新会话从零实现创建工具](20261019-new-prototype-builder-session.zh-CN.md) | 新工具源码边界、组合层、Windows Flutter Desktop 第一阶段、版本化 JSON、来源与仓库预留、协议测试客户端和仓库外硬验收 |
| [2026-10-18 全面选项与配置目录](20261018-comprehensive-option-catalog.zh-CN.md) | 选项、组合、类型化字段、策略决策、场景方案和定制化扩展；无源码迁移 |
| [2026-10-18 引导工具选型目录](20261018-wizard-option-catalog.zh-CN.md) | 通用架构选项与接口先行、纯 Flutter/Dart 重写方向、候选默认值及旧规划归档；未改源码 |
| [2026-10-18 原型生成方向与工具目录](20261018-prototype-direction.zh-CN.md) | 需求驱动的服务端原型目标、创建工具源码迁移、文档归档、新路线与路径验证 |
| [2026-10-16 向导框架缺口补全](20261016-framework-gaps-wizard.zh-CN.md) | 类型化生成选择、TCP/Kubernetes 装配、WebSocket/JSON/Protobuf/OIDC/追踪/热更新中立契约及剩余阻塞边界 |
| [2026-10-15 向导配置与交互](20261015-wizard-configuration-ux.zh-CN.md) | schema v3、结构化配置草案、依赖与实现范围、互斥展开及缺失能力生成门禁 |
| [2026-10-15 向导模块详情与治理拆分](20261015-wizard-module-details.zh-CN.md) | schema v2、通信治理/配置/观察性/GM/热更新独立字段、模块实现详情和 0.x 请求迁移 |
| [2026-10-15 向导 Flutter 服务自动启动](20261015-wizard-flutter-service-autostart.zh-CN.md) | Flutter 启动探测 REST、随包 Java JAR、最小生成资源和服务进程生命周期 |
| [2026-10-15 向导 Flutter Windows 打包](20261015-wizard-flutter-packaging.zh-CN.md) | Windows x64 Release 便携 ZIP、SHA-256 清单和本地 Debug/Release 启动脚本 |
| [2026-10-14 产品目标修复与玩家链路](20261014-product-goal-remediation.zh-CN.md) | D01–D08、显式归档序号、生成 Async BO、可信上下文、Actor 保存确认、玩家档案接线与奖励 schema 3/通知重放 |
| [2026-10-12 模块接入与常见场景应用](20261012-module-recipes.zh-CN.md) | 七个独立应用、16 个模块入口更新；无框架 API/存储/协议迁移 |
| [2026-10-12 新增 examples 审核修复](20261012-examples-review.zh-CN.md) | 每日奖励聚合 schema 2、示例 API/线程约束、外部探针命令及模块接入文档修正 |
| [2026-10-12 模块接入示例](20261012-module-access-examples.zh-CN.md) | 62 个 `zero-*` 模块和根 examples 的 63 张最小接入卡片；无运行时/API 迁移 |
| [2026-10-12 多服务器玩家生命周期示例](20261012-multi-server-player.zh-CN.md) | 注册、登录、角色、断线重连，以及 Kafka/Nacos/MongoDB/Redis Compose 验收；无生产 API 迁移 |
| [2026-10-12 模块示例与使用说明](20261012-module-examples.zh-CN.md) | 全部 Reactor 模块的 examples 入口、依赖选择和可运行场景导航；无运行时/API 迁移 |
| [2026-10-11 项目验收与异步 Adapter 准入](20261011-project-review.zh-CN.md) | 异步完成通知与容量释放顺序、Redis 独立消费者负例及验证边界 |
| [2026-10-11 GitHub Actions 验收修复](20261011-ci-actions-repair.zh-CN.md) | 依赖清单、Wrapper 版本检查、示例和 CLI 验收类路径、macOS 测试临时目录 |
| [2026-10-10 Runtime Adapter 恢复与组件入口](20261010-runtime-adapter-recovery.zh-CN.md) | 五类外部 Adapter 健康、拒绝与未知写结果，以及 Java/catalog 自定义组件入口 |
| [2026-10-09 审计遗漏 F1/F2](20261009-audit-f1-f2.zh-CN.md) | 玩家清理拒绝后的重试、身份代际及 Java 类型/包/导入校验 |
| [2026-10-08 审计 B6](20261008-audit-b6.zh-CN.md) | 生成校验、schema 2 恢复、首建事务、当前构件与真实测试覆盖 |
| [2026-10-08 审计 B5](20261008-audit-b5.zh-CN.md) | 生命周期预算、Event 完成钩子、World 收据、Room 终态、NPC 异步 lane 与 Logic 会话 |
| [2026-10-07 审计 N1–N9 事实复核](20261007-audit-n-series.zh-CN.md) | GM 目标/审批、四语言 presence 读取 API、内存路由 epoch 和告警 YAML |
| [2026-10-07 全量代码审计收尾](20261007-full-code-audit-remediation.zh-CN.md) | UID、Room、错误帧、Mongo CAS、缓存、HTTP/KCP、安全签名、GM、Frame/World 及进程清理 |
| [2026-10-06 用户流程可靠性](20261006-user-flow-reliability.zh-CN.md) | 本地异步/TCP、严格 GM JSON、安全结果、真实 JVM 启停和就绪探针 |
| [2026-10-05 全仓可靠性复核](20261005-full-reliability-review.zh-CN.md) | 本地告警失败重试、Prometheus 单序列最新样本和 API 门禁解释 |
| [2026-10-05 数据、同步与 Kafka 性能修复](20261005-performance-issues.zh-CN.md) | 显式 IO executor、批量/分页、连接池、flush 并发、共享摘要、KCP Cipher 和独占 reply topic |
| [2026-10-04 反馈专项：RPC、网络、数据与边界适配](20261004-feedback-hardening.zh-CN.md) | S1-S3、H1-H10 的确认修复、可配置并发行为、协议限制和未覆盖风险 |
| [2026-10-04 帧同步容量复核](20261004-frame-sync-capacity.zh-CN.md) | `MARK` 消费后释放参与者槽位、非历史策略减少逐帧复制 |
| [2026-10-03 并发、异步与性能](20261003-concurrency-async-performance.zh-CN.md) | 缓存取消/写入准入、ownership fencing、异步异常、drain 与 Room/NPC 热路径 |
| [脚手架首次运行路径（2026-10-03）](20261003-scaffold-onboarding.zh-CN.md) | Maven Wrapper、默认版本、Java 21 前置检查、CLI 错误提示和生成项目上手文档 |
| [线程、缓存与分布式一致性专项审查（2026-09-26）](20260926-concurrency-distributed-audit-20260926.md) | Actor/事件/运行时并发、分层缓存代际与取消、RPC/Kafka/Nacos/Redis 一致性及 World/Frame/Network 边界修复 |
| [质量基线与 Production 装配修复（2026-09-26）](20260926-quality-baseline.md) | 恢复显式 Adapter 选择；强制配置与健康校验、失败不回退的边界验证 |
| [代码审计修复（2026-09-24）](20260924-code-audit-20260924.md) | 既有 GM、网络、数据与游戏域修复；production 禁止 LOCAL 策略已由 9 月 26 日说明纠正 |
| [公开检出 CI 入口（2026-09-23）](20260923-public-ci-gates.md) | 能力/发布材料严格检查、平台事务依赖构建及 Windows Path 继承 |
| [依赖升级与候选合并（2026-09-23）](20260923-dependency-upgrades.md) | MongoDB、Netty、Nacos、Jedis 与 Actions 升级；SpotBugs 4.10 拒绝原因及外部测试边界 |
| [第三轮性能与 IO 资源治理（2026-09-23）](20260923-performance-third.md) | 单帧出站、只读成功 stage、IO 组拥有权与 runtime 可选装配 |
| [codegen 对接（2026-09-23）](20260923-codegen-integration.md) | 只读完整 payload 分发、业务实现保护、四语言增量写入与工具升级步骤 |
| [性能增量（2026-09-23）](20260923-performance-incremental.md) | EventBus/AOI 内部优化、只读输入及生成分发、精确 TopN 缓存 |
| [性能方案 S0-S3（2026-09-23）](20260923-performance-plan.md) | 有界 Actor、直接缓冲、网络预算、排名索引和游戏循环迁移 |
| [2026-09-22 调度、AOI 与编码分配](20260922-performance-feedback.md) | 分段调度、网格边长、同步编码 writer 借用约定与 native 生命周期 |
| [2026-09-22 安全、持久化与异步确认](20260922-security-storage-concurrency.md) | HTTP/Kafka 身份边界、异步提交、Redis 原子更新与缓存并发契约 |
| [2026-09-18 文档现状核对](20260918-documentation-audit.md) | TCP、脚手架、路线图及公开导航校正；无运行时变更 |
| [2026-09-17 缺陷核验修复](20260917-bug-report-verification.md) | 缓存、事件、持久化、玩法组件、协议与 RPC 行为/API 调整 |
| [2026-09-15 平台和生产门禁](20260915-platform-and-production-gates.md) | 平台事务测试、CI job 结论与 artifact 审查边界 |
| [2026-09-15 Kafka 验收与专项审计](20260915-kafka-and-production-audit.md) | 外部前置条件失败时的 blocked 证据与未覆盖专项 |
| [2026-09-15 无 SDK 消费者](20260915-no-sdk-clean-room-and-kafka-blocked.md) | 最小依赖验证及 Kafka blocked 分类 |
| [2026-09-15 Kafka 双进程](20260915-center-logic-kafka-two-process.md) | common-contract、center、logic 与独立 JVM 生命周期 |
| [2026-09-15 配置与运行时组合](20260915-config-lint-and-runtime-combinations.md) | 静态配置检查、空运行时和事件/Actor 组合 |
| [2026-09-15 Adapter 与混合装配](20260915-adapters-and-mixed-composition.md) | 独立 Adapter、实际依赖闭包和混合组件验证 |
| [2026-09-15 Actor 异步线程契约](20260915-actor-async-thread-contract.md) | 调度返回、拒绝、remote IO 与所有权边界 |
| [2026-09-14 TCP 生命周期](20260914-starter-template-tcp-lifecycle.md) | Starter 显式启停、probe 和 net 组件；后续生成入口见快速上手 |
| [2026-09-14 脚手架 ownership](20260914-scaffold-ownership-manifest.md) | 受控文件、冲突检查、升级事务、迁移与回滚 |
| [2026-09-14 业务异步边界](20260914-local-game-async-boundary.md) | local 模板职责划分与 CompletionStage 约束 |
| [2026-09-14 验收证据](20260914-acceptance-evidence.md) | 验收矩阵、CLI 退出码和证据清单 |
| [2026-09-14 文档目录](20260914-documentation-layout.md) | 文档移动/合并、书签与脚本路径调整；无运行时行为变更 |
| [2026-09-14 场景装配](20260914-scenario-composition.md) | runtime 档位、按需 Adapter、诊断和多数据来源绑定 |
| [入口安全](0.1.0-p0-2-entry-security.zh-CN.md) | SecurityChain、认证、重放和 TLS provider 边界 |
| [Adapter 恢复](0.1.0-p0-3-adapter-resilience.zh-CN.md) | 健康、预算、恢复和 fail-fast 语义 |
| [GM 操作](0.1.0-p0-4-gm-operations.zh-CN.md) | GM 审计、幂等和 break-glass 边界 |
| [GM 生产运营](0.1.0-p0-4-gm-production-operations.zh-CN.md) | 生产入口与持久审计边界 |
| [API 兼容](0.1.0-p0-5-api-compatibility.zh-CN.md) | 受保护公共 API baseline 和门禁 |
| [迁移说明模板](template.zh-CN.md) | 新增破坏性变更时复制并填写 |

迁移说明至少写明变更、影响、验证、回滚和未覆盖风险。具体实现仍以[能力矩阵](../capability-matrix.zh-CN.md)和[兼容门禁](../operations/api-compatibility-gate.zh-CN.md)为准。

- [2026-10-08 复查后续：Frame 关闭、Player、生成器与依赖门禁](20261008-audit-followup.zh-CN.md)。
- [2026-10-24 通用 PostgreSQL 数据域生成](20261024-generic-postgresql-data-domain.zh-CN.md)。
- [2026-10-24 通用 MongoDB 数据域生成](20261024-generic-mongo-data-domain.zh-CN.md)。

## 认证 Kafka RPC 查询生成（2026-10-24）

- [认证 Kafka 查询 profile、局部 common/codec ID、外部配置和权限预算](20261024-rpc-query-generation.zh-CN.md)

## CSV 配置启动生成（2026-10-24）

- [schema/record 与不可变集合、ConfigTableDefinition 读取策略参数和严格 UTF-8](20261024-config-csv-generation.zh-CN.md)
