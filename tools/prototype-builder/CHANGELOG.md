# prototype-builder 更新记录

## 2026-12-14 工作台与服务生成

- 关闭窗口和切换设计时可以保存、放弃或取消。意外退出后可从本机副本恢复为新项目。重开项目时可查看最近写入摘要。
- 示例预览保留已应用的修改。结构化描述可对照草图和待确认项。画板支持收起侧栏、筛选和比较配置、按关系查找连线。按 F1 查看快捷键。
- 服务审查可从实例追溯到绑定、参数和生成文件。支持预览文件变化、复制工程命令、检查外部测试配置和验证双缓存隔离。

升级步骤与验证结果详见[迁移说明](../../docs/migrations/20261214-builder-workbench.zh-CN.md)。

## 2026-12-01 生成配置、画布与容器产物专项

工作台提供接收操作选择、默认方案预览和生效来源。画布支持关系线型、Kafka 重叠段聚合、节点尺寸和上下文菜单。生成审查增加按进程选择 Dockerfile 和按资源选择本地 Compose。[迁移说明](../../docs/migrations/20261201-prototype-builder-generation-quality.zh-CN.md)

## 2026-11-29 R2ch 重审 ClickHouse 只读视图来源

- 画板和 CLI 识别已有蓝图中原样生成的 ClickHouse 只读视图绑定，继续拒绝改写或重复的绑定。见 [0.x 重审和再生成](../../docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2ch-重审-clickhouse-只读视图来源)。

## 2026-11-29 R2cg 启动覆盖文件的中文材料路径

- 独立服务工程使用严格 UTF-8 读取外部启动覆盖，接受文件开头的 UTF-8 BOM，保留 Java properties 转义。见 [0.x 迁移](../../docs/migrations/20261129-service-overrides-utf8.zh-CN.md)。

## 2026-11-27 R2bd 大图语义规划

- 组合计划、当前蓝图的生成准入和画板配置复用一次服务装配。见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2bd-复用服务装配结果)。

## 2026-11-27 R2bc 旧 HTTPS POST 迁移

- 类型化 HTTPS POST 可在配置中选择「接收方处理后直接返回」。从旧关系显式迁移时沿用原 TLS 地址、路径、材料与期限。见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2bc-迁移旧-https-post)。

## 2026-11-27 R2bb 旧 Kafka 权威状态关系迁移

- 画板与 CLI 预览同一权威域受影响的旧关系并一并确认。提交保留旧关系 ID、Kafka 节点和权威租约，新增查询端口沿用调用方的只读收据。见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2bb-迁移旧-kafka-权威状态关系)。

## 2026-11-27 R2ba gRPC 直连排空

- 生成端点在停止准入后等待已接入的流，空闲断网连接由资源关闭阶段回收。继续报告实际业务超出排空期限的失败。见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2ba-grpc-直连排空)。

## 2026-11-27 R2az 旧同进程权威状态关系迁移

- 画板与 CLI 显式拆分旧权威状态关系的提交与原结果查询。提交保留原关系 ID，部署和持久收据沿用原域。见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2az-迁移旧权威状态关系)。

## 2026-11-27 R2ay 旧一元 gRPC 迁移

- 画板与 CLI 显式迁移旧 gRPC h2c/TLS 一元只读调用，预览路由、期限和 TLS 配置，保留回环 HTTP GET 方法。见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2ay-迁移旧一元-grpc)。

## 2026-11-27 R2ax 回环 HTTP 直接返回迁移

- 旧签名回环 HTTP POST 只读关系可转为类型化端口，保留路径、期限、材料和接收方禁止下游调用的约束。见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2ax-迁移回环-http-直接返回)。

## 2026-11-27 R2aw Kafka 发现与重试的类型化迁移

- 共享迁移保留原 Kafka 节点、Nacos 实例选路和调用职责的重试预算，画板与 CLI 同时支持编辑两项声明。见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2aw-迁移-kafka-发现与安全重试)。

## 2026-11-27 R2av 固定 Kafka 请求端口迁移

- 画板和 CLI 将使用固定 Kafka 节点的旧只读调用迁移为异步类型化请求端口，预览保留 Broker 和原进程。见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2av-将固定-kafka-旧调用迁移为类型化端口)。

## 2026-11-27 R2au Nacos 发现迁移

- 画板和 CLI 支持预览并确认旧 Nacos 发现转模块，保留发布端点、材料键及 Kafka 选路。另存和重审步骤见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2au-将旧-nacos-发现迁移到模块实例)。

## 2026-11-27 R2at 本机 OTLP 出口迁移

- 画板和 CLI 支持预览并确认将旧职责开关迁移到显式模块实例，沿用原职责的有效参数和 Collector。另存、重审来源和运行验证见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2at-将旧-otlp-出口迁移到模块实例)。

## 2026-11-27 R2as 旧只读调用迁移到类型化端口

- 画板关系属性和 CLI 支持为旧同进程只读调用显式选择操作契约，预览消费和提供端口，确认后保留关系 ID 和职责。
- 另存、重新生成及 Java 用户接口迁移见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2as-将旧只读调用迁移到类型化端口)。

## 2026-11-27 R2ar 同进程发布订阅子图

- 复制和导入保留一对多订阅关系、各自期限和职责预算。部分选区在预览中列出断开的订阅。
- 发布端口、订阅处理器与实际投递见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2ar-复制子图的同进程发布订阅)。

## 2026-11-27 R2aq 同进程单向消息子图

- 画板和 CLI 支持在同一蓝图复制消息职责，也支持导入契约和预算兼容的蓝图。预览显示副本投递端口、预算来源、覆盖锁和断开的关系。
- 副本以各自的新端口和职责预算运行。另存、重新生成及独立 JVM 验证见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2aq-复制子图的同进程单向消息)。

## 2026-11-12 R3ae KCP 客户端入口

- KCP 入口可分别配置 TLS TCP 控制端口与 UDP 数据端口，认证后用受保护会话将类型化请求送到已选模块端口。
- 部署、客户端接入与再生成验证见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3ae-kcp-客户端入口)。

## 2026-11-12 R3ae 模块端口的客户端入口

- 类型化请求模块可选择所属职责的 TCP 或 WebSocket 监听，按实际监听和操作版本调用所选模块端口的处理器。
- 迁移、端口注册和运行验收见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3ae-模块端口的客户端入口)。

## 2026-11-12 R3ad 模块端口的发布订阅

- 消息模块端口可作为发布端和订阅端。同进程发布逐关系返回受理结果。Kafka 发布由 Broker 确认，各订阅端按独立消费者组处理。
- 迁移、端口处理器注册及实测见 [0.x 生成契约](../../docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3ad-模块端口的发布订阅)。

## 2026-11-10 R2 端口关系中介

- 设计端口关系可经由外部组件。两段连线共用一条关系的选择、编辑、删除和撤销，端口引用始终保留。
- 草稿格式、CLI 和返回旧版的操作见 [0.x 迁移说明](../../docs/migrations/20261110-design-ports.zh-CN.md#端口关系的外部中介)。

## 2026-11-10 R2 通用规划模块

- 模块属性和 CLI 支持添加、改名及移除带显式归属的规划模块。可连接内部设计端口，生成前按对象 ID 指出待绑定的运行实现。
- 保存和返回旧版的操作见 [0.x 迁移说明](../../docs/migrations/20261110-design-ports.zh-CN.md#通用规划模块)。

## 2026-11-10 R2 画布多选与布局

- 逻辑画布支持 Ctrl+点击和框选。所选节点可批量拖动、左对齐或顶对齐，一次撤销恢复该次布局。画布聚焦时支持 Ctrl+Z、Ctrl+Y、Ctrl+Shift+Z 和 Esc。
- 迁移说明：批量操作沿用 `editorView` 中已有的布局格式。旧蓝图和已生成工程可继续使用。生成字节对比见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-10 R2 部署投影

- 同一画板可切换逻辑与部署视图。按主机查看进程、显式服务放置与实例组，通过稳定 ID 查找部署单元和实例组。进程归属沿用既有编辑和撤销。
- 迁移说明：视图直接读取已有 `nodeId`、部署及放置引用和实例组。旧蓝图和已生成工程可继续使用，schema 及生成规则保持原契约。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-10 R1 本地缓存模块实例

- 自定义服务可独立添加多个本地缓存，按模块 ID 配置启动值，在画板撤销与重做。CLI 复用同一编辑和配置规则。
- schema 2.0.0 的缓存由同一服务生成器装配，用户扩展通过 `resources.localCache(moduleId)` 借用。旧开关、配置键与草稿原件的迁移见 [0.x 迁移说明](../../docs/migrations/20261110-module-instance-cache.zh-CN.md)。

## 2026-11-10 接口优先开发规范与工作量评估（仅文档）

- 补充共享 API/CLI、Flutter 控件及可用 Web DOM/语义节点优先策略；明确原生验证触发条件、集中检查点、失败重试边界与证据区分。
- 核对现有自动化资产和 Windows/IO 平台限制，设计随 R1 交付的最小非交互入口；同步执行卡、接手提示词和旧接入流程中的冲突规则。
- 新增[工作量与难度评估](../../docs/planning/prototype-builder-effort-assessment.zh-CN.md)，列明 R1–R8、范围假设、风险储备与校准方式，未启动实现或 Web 迁移。
- 迁移说明：本批仅改文档，不改变软件、schema、运行契约或生成规则，现有蓝图/工程无需迁移。验证限于文档引用、估算加总、源码事实和差异；结果见 plan027 顶部本批补充。

## 2026-11-10 目标与设计重定基（仅文档）

- 新增工具专属 AGENTS.md，统一完整需求、画布/节点/模块配置与装配设计，覆盖可替换发现、副本治理、协议、平行服务器/合服预留、幂等一致性和完整工程交付；不创建或默认用户业务。
- 更新路线、执行卡和后续开发提示词，沿用 plan027；保留六份旧稿及用户 Excalidraw 原始导出。
- 迁移说明：本次未修改软件、蓝图 schema、运行时或生成规则；现有蓝图和工程无需迁移。未来 schema 2.0.0 的迁移设计尚未实施，见[完整方案](../../docs/planning/prototype-builder-composition-architecture.zh-CN.md)第 14 节。
- 验证范围：文档引用、需求/阶段映射、差异与参考文件摘要；结果见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)顶部。不复用旧运行验收作为本轮软件通过证据，不发布。

## 2026-10-21

### 快速开局与架构总览

- 空白蓝图首屏新增“快速开局”：四种游戏形态、三种规模基线，以及身份会话、持久化、观测、管理接口和热更开关；生成区域、职责、部署/实例组、端点、链路、协议、数据域、配置集、执行域、池、任务、集成和环境。
- 同时生成核心玩法需求、可选身份需求及各自五类验收、目录选择、配置初值和场景参考；所有结果以“待确认”状态和 `quickStart` 来源保存，不改变生成门禁。
- 新增架构总览对话框：接入/逻辑/数据/运行四层拓扑、链路与协议、需求所有权、商业基线检查，并可跳转到对应步骤；组合审查和概览面板均可打开。
- 已有草案的快速开局会先要求确认；概览面板提供“重新快速开局”，空蓝图保护、名称/描述保留和替换确认均有测试覆盖。
- 新增 `ArchitectureStarterUseCase` 纯 Dart 用例；蓝图、目录、生成 profile 和 Java 输出 schema 未改变，已有蓝图无需迁移。迁移与验证见 [`docs/migrations/20261021-quick-start-architecture-overview.zh-CN.md`](../../docs/migrations/20261021-quick-start-architecture-overview.zh-CN.md)。

### 目录候选语义核对与拆分

- 全面核对目录候选：说明句不再进入候选；一个候选只表达一个可判断的选择；候选区按“实现、能力/职责、策略、流程节点、建议默认值、预算/目标维度”分类，不再共用“候选实现”文案。
- 账号能力拆为“家庭组”和“组织成员”；新增 `PROTO.GEN.TARGET`、`CFG.CSV.PARSER`、`BIZ.SOCIAL`、`BUILD.REPRODUCIBILITY`、`RESOURCE.SOURCE`、`SECRET.GOVERNANCE`、`DEPLOY.STRATEGY`、`IDENTIFIER.SUBJECT`、`IDENTIFIER.DETERMINISM` 等选项。
- 第二轮继续拆分 21 个复合选项：`AUTH.BALANCE.SCOPE`、`AUTH.REPEAT.LIMIT`、`AUTH.ADMISSION.CONTROL`、`REALM.REGION.ISOLATION`、`REALM.CHANNEL.PARTITION`、`REALM.MATCH.INSTANCE`、`REALM.STATE.REPLICATION`、`REALM.CROSS`、`ROLE.SCALE.DIMENSION`、`CONN.FLOW.OVERFLOW`、`EXEC.CANCEL`、`BIZ.PROTECTION.RISK`、`LOG.RETENTION.ACTION`、`EXT.GM.CONTROL`、`EXT.WEBHOOK.DELIVERY`、`OBS.METRIC.SCOPE`、`OBS.TRACE.EXPORT`、`OBS.HEALTH.OPERATIONAL`、`OBS.ALERT.BEHAVIOR`、`TEST.PERF.METRIC`、`SCHED.PRODUCT`。
- `AUTH.GATEWAY`、`ROLE.TOPOLOGY`、`BUILD.MODULE` 改为单选；`CONN.BINDING` 移除“连接代际”，`HOT.METHOD` 移除“滚动/重启”，`NET.CODEC` 移除“流控”，`BUILD.WEB` 移除“独立 admin 服务”，`LOG.BACKEND` 只保留日志框架。
- `DEF.AUTH/FLOW/EXEC/DATA` 的复合数值拆成单项默认值；流程节点按目录顺序保存，不再按字符排序；候选区直接显示适用边界。
- 目录选项从 162 增至 183，目录版本提升为 `2026.10.21.3`；目录快照 schema 从 `1.2.0` 提升为 `1.3.0`，新增可选 `candidateKind`。旧蓝图的旧候选值需要重新确认，蓝图 schema、生成 profile、协议和 Java 输出不变。迁移说明：[`docs/migrations/20261021-catalog-candidate-semantics.zh-CN.md`](../../docs/migrations/20261021-catalog-candidate-semantics.zh-CN.md)。
- 验证：`prototype-catalog` 21 项、`app` 29 项测试通过；生成清单和来源摘要已更新。

### 账号模型候选拆分与说明

- “账号结构”改为单选：单身份账户、多身份账户；“账号能力”新增为多选：游客升级、账号找回、账号合并、家庭/组织成员、封禁、申诉、账号注销、数据导出。后续核对已将“家庭/组织成员”拆为“家庭组”和“组织成员”。
- 带说明的候选在卡片内使用选择行，逐项显示业务含义；单选与多选分别提示只能保留一个或可同时启用多项。
- 目录选项从 152 增至 153，目录版本提升为 `2026.10.21.1`；旧蓝图的账号候选值需要重新确认。迁移说明：[`docs/migrations/20261021-account-model-clarity.zh-CN.md`](../../docs/migrations/20261021-account-model-clarity.zh-CN.md)。
- 验证：`prototype-catalog` 12 项、`app` 26 项测试通过。

### 工作台选项组织、文案与规划重构

- 18 步导航按五个阶段分组并显示进度；步骤编号与 01–22 目录主题编号分离，修复“场景参考”指向“默认参数”的错误映射。
- 内置既有 152 个目录选项补充中文名称与用途；选择关系、作用域、状态、来源、配置类型和诊断统一中文标签。目录 schema 与既有选项 ID 不变，`title`/`description` 值变化。
- 场景参考页移除重复的 01–22 技术目录视图；场景建议支持移除。
- 需求表单改为直接新增/编辑，新增验收案例管理；编辑一条验收不再丢失其他案例，空描述和重复 ID 会阻止保存。
- 架构对象表单只保留设计状态，自动建议稳定 ID；配置与来源表单补充字段说明。
- 组合审查改为“就绪度 → 下一步 → 需求追踪 → 缺口 → 文件预览 → 导出 → 技术附录”，阻断项可跳转。
- 应用层新增 `GenerationReadinessUseCase`，生成器复用同一门禁；新增 `ScenarioPresetUseCase.remove`。第 22 项不再作为普通主题入口，完整快照仍保留空位。
- 迁移说明：[`docs/migrations/20261021-workbench-option-organization.zh-CN.md`](../../docs/migrations/20261021-workbench-option-organization.zh-CN.md)。

### 功能契约编辑与追踪

- 需求编辑器新增结构化 contract 字段，组合审查显示需求、契约、装配端口和 provider/gap 追踪。
- 复用 `RequirementNode.attributes.contract`，旧蓝图和生成 profile 无需迁移。
- Flutter 18 项测试、四个 Dart 包分析/测试通过。

## 2026-10-20

### 功能优先工作台交互

- 工作台以用户自定义功能和流程需求为主线；场景参考可跳过，能力目录默认展示，场景配方由参考卡片应用为带来源建议。
- 蓝图 schema、建议结构和运行 profile 未变，已有蓝图无需转换。
- 验证：Flutter `analyze` 通过；Flutter `test` 17 项通过。完整迁移说明见 `docs/migrations/20261020-feature-first-workbench.zh-CN.md`。

## 2026-10-20

### Windows 本地调试与打包脚本（使用说明）

- 新增 `scripts/run-debug.ps1`，由脚本路径定位 Flutter app，获取 Dart 依赖并运行 Windows 桌面调试；支持额外 Flutter 参数及显式 Flutter 可执行文件路径。
- 新增 `scripts/package-windows.ps1`，构建 Windows Release，把完整 runner Release 目录打入按 `pubspec.yaml` 版本命名的 ZIP，并生成 SHA-256 sidecar；支持自定义输出目录、跳过依赖恢复和先运行 `flutter clean`。
- PowerShell 脚本采用带 BOM 的 UTF-8 编码，确保 Windows PowerShell 5.1 按正确编码解析中文。
- 打包输出默认在 `tools/prototype-builder/dist/`，已加入忽略规则。本地 ZIP 是可解压运行目录，不是安装器；解压后应保留其中所有 DLL 和 `data/` 内容。
- 迁移影响：不改变蓝图、组合资料包、Java 输出协议或 Flutter 应用行为；已有工作流可继续直接使用 Flutter 命令，也可切换到脚本入口。
- 验证证据：脚本解析、Release ZIP 解压后的运行文件检查和 SHA-256 校验见 `tasks/archive/20261020-prototype-builder-scripts/VERIFY.md`。

## 2026-10-20

### 通用 plan-only 组合资料包（迁移说明）

- 组合审查新增通用计划包导出，profile 为 `plan-only-composition-v1`。资料包包括规范化蓝图、完整目录快照、契约、装配、依赖、生命周期、资源、来源、诊断、缺口、生成计划和所有权说明；不会下载来源、执行命令或生成 Java 运行源码。
- provider 绑定会校验未知契约、重复绑定、冲突 provider、重复来源 ID 与空引用；部署启动/停止顺序由去重后的依赖拓扑确定。无法解析的绑定继续作为阻塞诊断和实现缺口保留。
- plan-only 导出会脱敏 `sensitive=true` 配置值，并拒绝本机绝对来源路径及在来源 URL 中嵌入的凭据。资料使用安全写入器维护 SHA-256 所有权清单，修改过的文件仍会阻止覆盖。
- 迁移影响：蓝图 schema、现有房间/身份 profile 协议与运行行为均未改变；现有蓝图无需转换。plan-only 和运行 profile 的 ownership manifest 不能在同一目录切换，需分别选择输出目录。当前没有已交付的 plan-only 工程需要迁移。
- 验证证据：四个 Dart 包的 `dart analyze`/`dart test`、Flutter `analyze`/`test`、Windows release 构建和两个既有 profile 的仓库外回归结果记录在 `tasks/archive/20261020-prototype-builder-general-composition/VERIFY.md`。

### 第二批本地 guest 身份/session profile（迁移说明）

- 新增独立 `identity-room-websocket-json-v1` profile，将 `CAP.IDENTITY_ACCESS` 的本地 guest 身份与 `CAP.ROOM_LIFECYCLE` 双玩家房间组合；旧 `room-lifecycle-websocket-json-v1` 保持原有 `playerId` 协议语义，不需要迁移。
- guest session 使用不透明 bearer token、SHA-256 摘要索引、默认 15 分钟 TTL、撤销、过期 tombstone 和 session generation。房间身份从 session 派生；状态/命令结果查询脱敏，不回传 token；撤销后停止房间推送。
- profile 沿用 WebSocket 文本帧 + JSON v1、字符串消息类型、Maven Central、Netty/Jackson；没有新增 PostgreSQL、Redis、RPC 或 `zero-*` Java 依赖。JDK 21 WebSocket 客户端和 JUnit 仅用于验收。
- session 与房间状态仅在同一进程的有界串行 owner 和内存中有效；重启后不可恢复。此 profile 不提供 TLS、密码、OIDC、持久账号、跨进程 session 或生产认证保证。协议消息/身份语义继续演进时须新增版本并提供客户端迁移说明。
- 仓库外身份验收通过：隔离 Maven Central 仓库 `clean verify`、协议驱动、重启探测、输出规则修改后重测和重生成冲突保护均退出码 0；依赖解析报告含 21 个 JAR 的 SHA-256/POM/许可证来源。最新临时工程和全量 Dart/Flutter 证据见 `tasks/active/20261019-prototype-builder-rewrite/VERIFY.md`。

### 首批受限输出切片（迁移说明）

- 增加只接受明确确认 `CAP.ROOM_LIFECYCLE` 需求、唯一状态 owner、已组合契约与完整验收场景的生成用例；通用组合计划仍保持 `generationAllowed=false`，其他能力仍报告缺口。
- 新增 `room-lifecycle-websocket-json-v1` 输出 profile：Java 21、Netty WebSocket、JSON v1、有限内存双玩家生命周期；不包含 PostgreSQL、Redis、RPC、持久恢复或多实例状态。
- 输出写入采用 ownership manifest、文件 SHA-256、输出目录内 staging/backup、用户修改冲突保护和异常回滚；已有用户改动不会被重生成覆盖。当前没有已交付的历史生成工程需要迁移；未来协议或状态语义变化须升级 profile/protocol 并附迁移说明。
- 仅使用 Maven Central。锁定的直接制品及传递依赖由独立临时 Maven 仓库解析；验收报告保留 21 个 JAR 的 SHA-256、制品 POM URL 和许可证声明来源。Netty 子模块从 `netty-parent` POM 继承 Apache-2.0 声明。
- 生成工程附最小 JDK 21 WebSocket 客户端；已在仓库外验证 `clean verify`、启动、双玩家流程、非法操作、重复命令、结果查询、同进程重连、进程重启不可用、输出工程业务规则修改后测试，以及重生成冲突保护。
- 迁移/范围边界：无生成项目数据库 schema 迁移；持久结算、重启恢复、PostgreSQL/Redis、RPC、权限/GM 和其它目录能力都仍是独立待确认批次。异常回滚不表示断电事务原子性，取消操作和通用生成器覆盖率未实现。

验证证据：`prototype-infrastructure` 的 `dart analyze`/`dart test`，四个 Dart 包的分析与测试，Flutter `analyze`/`test`；格式化后最新房间 profile 验收报告见 `verification/acceptance-report.json`，身份 profile 报告见 `verification/identity-acceptance-report.json`，各自同目录包含 `dependency-resolution.acceptance.json`。

## 2026-10-19

### 目录快照 1.2.0（兼容性说明）

- 在 `zero.prototype.catalog` 增加可选的 `scenarios` 与 `verticalCapabilities` 数组，分别描述核心流程和跨场景游戏能力，并映射到已有配方、技术主题；两类目录对象都携带四维状态。
- catalog 快照版本由 `2026.10.19` 提升为 `2026.10.19.2`；编码 schema 从 `1.0.0` 提升为 `1.2.0`，主版本保持 `1`。
- 1.0.0 JSON 没有这些可选字段时，导入器读取空集合或默认四维状态；模型也以空集合/默认状态作为兼容值。已有场景建议和蓝图 JSON 未改变。
- 当前工具的解码器按 schema 主版本校验并忽略未知 minor 字段；外部消费者若对字段做精确白名单校验，应允许这些新增字段。
- 新建目录清单由 Dart exporter 生成，覆盖 8 类核心流程、28 项垂直能力、22 个配方及 01–22 全量候选；映射数据是设计/浏览材料，不构成 provider 或目标实现完成证据。
- 本次没有修改协议、RPC、线程模型、provider 绑定、Java 输出、生成规则或运行承诺。

验证证据：`prototype-catalog` 的 `dart analyze`/`dart test`，`app` 的 `flutter analyze`/`flutter test` 和 `flutter build windows --release`。详细命令与结果记录在 `tasks/active/20261019-prototype-builder-rewrite/VERIFY.md`。

