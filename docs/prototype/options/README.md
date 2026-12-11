# 引导构建工具选型目录

2026-11-10 范围校准：[完整需求](../requirements.zh-CN.md)和[实现设计](../../planning/prototype-builder-composition-architecture.zh-CN.md)为当前目标。此目录继续作为候选与历史契约参考；其中业务配方不得成为新工程默认功能，目录存在不表示已实现或已验证。新能力通过模块/端口/策略组合接入，缺项先登记并优先在工具端补齐。

2026-10-28 新增账号/房间能力装配：启动 CSV 与 JVM 监控独立选择，统一四种合法组合；不开放任意目录混装。见[迁移与验证](../../migrations/20261028-blueprint-account-room-assembly.zh-CN.md)。

2026-10-26 执行入口更新：目录继续完整表达需求；本批方案确认后，按“核对当前 zero-server → 先补模块/组件缺口 → 工具接入 → 独立工程验收”推进。当前优先级见[整体计划](../../planning/prototype-roadmap.zh-CN.md)，任务方法见[接入流程](../../planning/guided-integration-workflow.zh-CN.md)。本页后续带日期进展保留原切片边界，不作为新的下一步指令。

本机GM首切片已交付，详见[使用指南](../../guides/gm-generation.zh-CN.md)。仅gm.maintenance-local-v1，不代表全部GM候选、批处理、BI或生产后台已实现。

当前实现状态：已接入仓库源码房间、本地 guest/session 和独立账号登录/PostgreSQL/Redis token；MongoDB 档案/结算与 B3a 固定钱包配方已实现，另有通用 Mongo JSON CRUD profile（仅单文档 CAS/幂等/墓碑，不包含跨文档事务）；外部钱包投递须显式选择 B3b delivery profile。197 个选项族/1205 个候选的逐项工作清单见 [实现积压清单](../../planning/repository-implementation-backlog.zh-CN.md)。目录存在不等于生成实现完成。

版本：讨论稿 1，2026-10-18。一级分类来自用户确认的 1–21 项；具体方案、默认值、接口与首版支持范围均待逐项确认。第 22 项尚未命名，保留为空位。

## 产品与工作顺序

先在引导工具中建立服务器架构的选择、装配、配置、策略和接口，再根据确认方案补全服务端代码。目录不从现有 `zero-*` 模块反推。没有实现的合理方案可以编辑、校验和保存；实际工程交付必须如实报告缺口。

工具完全由 Flutter/Dart 实现：UI、领域模型、计划、校验、模板渲染、文件生成及任务编排均在本地 Dart 中执行，不保留 Java 接口后台，也不以调用旧 Java 生成器作为重写结果。JDK/Maven 用于输出的 Java 工程构建、测试和运行。输出工程自身的构建插件应单独声明，不能成为工具浏览、规划和写文件的隐藏 Java 依赖。

选项确认完成后由[组合层](../../planning/prototype-builder-composition-architecture.zh-CN.md)生成需求图、架构蓝图、装配图、能力契约和生成计划。组合层负责端口、依赖、资源、生命周期和实现缺口，确保全面候选不会被当前模块库存裁剪。

完整文档包如下；各页都是待确认的产品设计，尚非可导入的工具 schema：

| 文档 | 内容 |
| --- | --- |
| [选项主清单](catalog-complete.zh-CN.md) | 按01–21项覆盖实现选项、子维度、策略及配置族；22保留未命名 |
| [组合与规则清单](composition-rules.zh-CN.md) | 单选、多选、重复对象、策略图、补充provider及跨项约束 |
| [配置字段字典](configuration-dictionary.zh-CN.md) | 字段路径、类型、单位、启用条件、来源与校验；包含通用字段和每项专用字段 |
| [策略决策表](policy-decisions.zh-CN.md) | 触发条件、候选动作、组合关系、必配参数及失败/恢复验收 |
| [方案配方](solution-recipes.zh-CN.md) | 不同游戏流程的候选组合、四组逐项完整方案及具体对象实例 |
| [垂直能力、场景与候选全量清单](vertical-capability-catalog.zh-CN.md) | 8 类核心流程、28 项垂直能力、22 个配方，以及按 01–22 展开的全部选项族/候选/配置/策略/关系 |
| [默认参数](defaults.zh-CN.md) | 本地数值建议、来源、覆盖范围与资源预算 |
| [工具模型与接口](tool-contracts.zh-CN.md) | Dart工具职责、目标服务端契约、实现和验收状态 |

目录目标是全面表达常见与特殊场景，并允许自定义能力扩展；实现批次不应反向删减候选。技术名称是评估示例，具体版本、许可、平台和运行验证由实现绑定阶段确认。

全量清单由独立的 Dart catalog 导出，区分核心游戏流程、可组合场景配方、游戏垂直能力和技术目录。清单中的能力映射属于设计输入，不表示已有 provider、生成代码或验收通过。目录快照 schema 1.3.0 新增可选 `candidateKind` 候选语义字段；1.2.0 的 `scenarios` 与 `verticalCapabilities` 数组及四维状态继续保留；省略字段的旧快照按空集合、默认状态或 `implementation` 读取，迁移说明见 [`prototype-builder/CHANGELOG.md`](../../../tools/prototype-builder/CHANGELOG.md)。

## 一级目录

| 用户编号 | 主题 | 候选方案与子选项 |
| --- | --- | --- |
| 01 | 登录流程 | [身份来源、认证服务、Token/会话、网关、负载与重连身份](identity-topology.zh-CN.md#01-登录流程) |
| 02 | 区服类型 | [分区分服、大区大服、全球逻辑服、实例与混合](identity-topology.zh-CN.md#02-区服类型) |
| 03 | 服务器职责 | [单逻辑、中心协调、Actor 分区、分布式职责、水平扩展](identity-topology.zh-CN.md#03-服务器职责) |
| 04 | 服务器间通信 | [本地、HTTP、现成 RPC、消息中间件、自定义网络](network-execution.zh-CN.md#04-服务器间通信) |
| 05 | 各类型服务器的网络实现 | [传输、框架、IO 后端、监听和网关](network-execution.zh-CN.md#05-各类型服务器的网络实现) |
| 06 | 连接类型管理策略 | [短连接、长连接、连接池、心跳、负载和背压](network-execution.zh-CN.md#06-连接类型管理策略) |
| 07 | 协议类型 | [SI、JSON、Protobuf、消息语义与跨端代码](network-execution.zh-CN.md#07-协议类型) |
| 08 | 热更策略 | [范围、方式、分发、生效、失败与回滚](configuration-data.zh-CN.md#08-热更策略) |
| 09 | 游戏业务配置 | [CSV/JSON/SQL、映射、缓存、发现、同步](configuration-data.zh-CN.md#09-游戏业务配置文件与映射) |
| 10 | 缓存与数据库 | [数据域、存储、持久化、失败、重试与一致性](configuration-data.zh-CN.md#10-缓存数据库与持久化策略) |
| 11 | 定时任务 | [本地、业务 Tick、持久调度、分布式执行](network-execution.zh-CN.md#11-定时任务) |
| 12 | 线程与线程池 | [角色执行模型、RPC、外部 IO、队列及池预算](network-execution.zh-CN.md#12-线程模型与线程池管理) |
| 13 | 常见业务支撑 | [会话绑定、防护、异常探测、重连、玩法支撑](operations-business.zh-CN.md#13-常见业务支撑) |
| 14 | 异常体系 | [分类、错误码、边界处理、重试与降级](operations-business.zh-CN.md#14-异常处理机制与体系) |
| 15 | 日志 | [统一门面、业务埋点、审计、采集与传输](operations-business.zh-CN.md#15-日志与业务埋点) |
| 16 | 系统监控 | [指标、追踪、健康、告警、运行画像](operations-business.zh-CN.md#16-系统监控) |
| 17 | 第三方接口 | [GM、BI、支付、渠道、Webhook 等](operations-business.zh-CN.md#17-对外第三方接口) |
| 18 | 默认参数 | [候选数值、单位、继承、环境及预算约束](defaults.zh-CN.md) |
| 19 | 项目构建组织 | [原生 Java、Spring、Spring Boot、代码/进程组织](engineering.zh-CN.md#19-项目构建组织方式) |
| 20 | 测试与开发支持 | [模拟客户端、契约测试、故障注入、控制台](engineering.zh-CN.md#20-测试模拟与开发支持) |
| 21 | 待补充主题 | [部署升级、状态迁移、制品、密钥、时间与生成所有权](engineering.zh-CN.md#21-补充候选) |
| 22 | 未命名 | 等待用户补充，不生成空功能模块 |

## 统一的选择方式

一项通常包含多个可组合的子维度。示例：“登录流程”可同时选择独立认证服务、第三方 OIDC、Redis 中的不透明会话 Token 和独立网关；不能将它们做成四个互斥按钮。候选区必须区分“实现候选”“建议默认项”“目标维度”“流程或关系节点”，适用边界写入说明而不是候选标签；一个候选只能表达一个可判断的选择。

逻辑职责、部署进程、实例与数据归属分别建模。一个进程可以合并多项职责，一个职责可以部署多个实例；有状态实例的扩展必须明确路由与所有权。玩法场景提供推荐组合，不锁死拓扑。

作用域包括项目、区服、逻辑职责、部署单元、实例组、通信链路、数据域、配置集、任务及环境。只允许在该选项声明的作用域覆盖，不使用对所有类型通用的任意配置合并。运行参数继承草案见[默认参数](defaults.zh-CN.md)。

## 每个选项必须说明什么

| 信息 | 要求 |
| --- | --- |
| 标识与选择方式 | 稳定语义 ID；单选、多选、重复对象或派生值 |
| 适用场景 | 解决什么业务问题，以及不适用的边界 |
| 子选项与配置 | 类型、单位、取值范围、作用域、候选默认值、是否必填与敏感 |
| 依赖与互斥 | 生效条件、缺失项、冲突理由及处理建议 |
| 策略 | 正常、超时、重复、失败、重启、关闭和过载的行为 |
| 接口与输出 | 需要的能力契约、工程文件及业务扩展位置 |
| 验收 | 可观察的成功/失败场景，不能只检查依赖存在 |
| 状态 | 设计是否确认、工具是否支持、目标实现是否接入、生成工程是否验证，分别记录 |

接口职责和规则表达见[工具模型与契约草案](tool-contracts.zh-CN.md)。文中名称为职责占位，不是已经确定的 Dart/Java API。

## 逐项确认方式

先核对全部选项和组合的覆盖程度，再逐项确定作用域/子选项 → 组合与失败策略 → 配置和默认值 → 接口/验收 → 实现批次。记录“纳入设计、待研究、特定条件不适用”和独立的实现状态；不能把暂未实施误写为产品不允许选择。

建议先确认 01 登录，再确认 02 区服与 03 职责；随后是 04–07 通信、11–12 执行、08–10 配置数据、13–17 业务运营、19–20 工程支持，最后收敛 18 默认值和 21 补充项。所有主题均保留用户原编号。

逐类游戏的组合参照见[场景方案](scenarios.zh-CN.md)。先确认通用模型，再用多个场景检查组合是否足够，服务端模块实现后置。

## 完整清单的使用方式

完整清单不是一个项目级大单选表。工具应按蓝图对象显示：项目、区服、职责、部署、端点、链路、数据域、任务和环境。先选择对象，再挂载可重复的选项族；同一项目可以拥有多个协议、监听、数据库、调度器和第三方接口。

场景预设只负责批量填入建议值并保留每一项的来源，用户可以逐项覆盖。预设不能隐藏候选项、自动修改已确认决策或替代兼容性校验。专家模式应展示所有候选和全部依赖诊断。

每项表单至少需要显示：选择关系（单选/多选/重复/派生）、作用域、适用场景、默认来源、配置字段、敏感字段、依赖/互斥、正常/失败/关闭策略、生成产物和四维状态。工具应允许保存“设计合理但尚未有实现”的蓝图，并把缺口转为实现绑定任务。

B3a 的选项到模块/协议/配置闭包及精确范围见 [钱包迁移契约](../../migrations/20261024-wallet-ledger.zh-CN.md)。通用存储候选目录不因此整体标为完成。

## B3b 显式钱包投递配方（2026-10-24）

`economy.wallet.delivery` 明确绑定 `account-wallet-outbox-kafka-v1`：独立 Kafka dispatcher/非资产观察 consumer、Mongo inbox 事务、持久重试/隔离和本地审计重放；普通钱包配方不自动启动消息链。配置、来源闭包、指标/日志和 0.x 离线迁移见 [B3b 契约](../../migrations/20261024-wallet-outbox-delivery.zh-CN.md)。这不是通用数据域或所有 Kafka 候选已实现的声明。

## Redis 通用 JSON CRUD（2026-10-24）

`data-domain.redis-json-crud` 复用现有 Redis envelope store 与 JSON API；单组件 standalone 主存储、无 TTL、CAS、最后一次 operationId 回放和持久墓碑。生成服务只读 `ZERO_REDIS_URI`，缺失即失败，凭据不入蓝图/报告；混合 provider、HTTP/鉴权、HA 和 RPO/RTO 不在本阶段。详见 [迁移契约](../../migrations/20261024-generic-redis-data-domain.zh-CN.md)。


### 服务身份 HTTP 数据域切片（2026-10-24）

通用内存 JSON、PostgreSQL、MongoDB、Redis 数据域可显式绑定 `httpApiRef=zero-data-json-http` 与 `httpAuthentication=service-bearer`。引导工具的数据域页提供统一开关；所有域需为 runtime 并绑定同一存储组件，不支持与账号/房间/钱包固定配方隐式混装。默认关闭。

生成同一 `POST /v1/documents/execute` 适配层、loopback 启动入口和真实 HttpClient 验收程序。外部摘要凭据文件经 `ZERO_DOCUMENT_HTTP_AUTH_FILE` 注入，按域 × CRUD 精确授权，不包含玩家/租户所有权；不得在蓝图写 token、URI 或凭据。缺配置、未知配置及不支持的鉴权类型阻断。

执行上限 64、期限 3 秒；写开始后超时返回结果未知，实际操作退出前不归还名额。版本、CAS、最后 operationId 回放和墓碑语义不变。完整配置、错误映射、轮换和验证边界见[迁移契约](../../migrations/20261024-data-domain-http-auth.zh-CN.md)。这只完成服务身份数据域 HTTP 切片，不代表整个 AUTH/NET/API 候选族已完成。

## 本机网络诊断已接入（2026-10-24）

新增 TCP/WebSocket 单选及组合生成入口，复用 ZeroBinaryFrame + JSON payload，并提供 Java CLI。仅完成独立 loopback ping/echo 切片；UDP/KCP、其他 codec、重连及业务鉴权继续保留缺口。[详细契约](../../migrations/20261024-network-probe-generation.zh-CN.md)。

## UDP 诊断进展（2026-10-24）

UDP 已补充到诊断生成，支持七种非空传输组合。单报文 1200 字节、一次发送/3 秒期限；KCP 仍待认证控制面切片。[UDP 契约](../../migrations/20261024-network-udp-generation.zh-CN.md)。

## KCP 诊断切片（2026-10-24）

network.loopback-probe-v1 支持 TCP/WebSocket/UDP/KCP 十五种非空组合。KCP 默认关闭，启用时必须附带 TLS 服务身份控制面，短期票据只在 TLS 内传递；数据面 ChaCha20-Poly1305。外部证书/信任及 token 文件通过环境变量注入，不写入蓝图和生成报告。3 秒业务总期限，无应用重试/自动重连/回退；它不是玩家业务网络或通用公网入口。字段、资源预算、局部 ID、生成迁移及验收见 [KCP 契约](../../migrations/20261024-network-kcp-generation.zh-CN.md)。其他 codec、业务会话/重连、TLS/WSS 通用监听及 GUI 客户端继续保留候选状态。

## 认证 Kafka RPC 查询生成（2026-10-24）

新增独立只读 Kafka RPC 示例入口；完整选项目录不因示例缩减。

见 [迁移契约](../../migrations/20261024-rpc-query-generation.zh-CN.md)与 [历史RPC/配置/监控台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。

## CSV 配置生成已接入（2026-10-24）

新增 `config.csv-startup-v1`：表/字段可编辑的显式 schema、强类型 Java record、全部主键/引用校验后开放不可变集合，数据修改后重启生效。仅完成 CFG 启动子集，监控独立切片见下节；完整候选继续保留。见 [使用指南](../../guides/csv-config-generation.zh-CN.md)和[历史状态台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。

## 本机 JVM 监控切片（2026-10-24）

已接入独立 `monitor.jvm-local-v1`：当前JVM固定指标/不可变帧、认证health/ready/metrics及外部规则/面板；Flutter/CLI共用严格准入。仅完成OBS子集，后续优先GM/运维。

见[使用指南](../../guides/monitor-generation.zh-CN.md)、[迁移](../../migrations/20261024-monitor-generation.zh-CN.md)及[历史状态台账](../../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。

