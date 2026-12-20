# prototype-builder

PowerShell 示例中的 `$env:ZERO_WORK` 指向你选择的工作目录，`$env:ZERO_DOCKER_ROOT` 指向外部服务数据目录。请按本机环境设置所需变量。

Windows 桌面工具通过架构画板和引导表单配置服务、模块、通信与状态，审查蓝图后可生成独立的 Java 21/Maven 工程。首次运行请按[便携包使用说明](../../README.md)准备工具和配套源码。命令行可以复用桌面导出的蓝图。

### 架构画板

填写契约时点输入框右侧的“添加”，可以一次补入分页参数、处理结果或事件信息，也可以选择“自定义字段”填写名称和类型。设计端口的契约 ID 可直接按名称选择。服务监听、组件地址和关系期限也可以点“常用”或下拉箭头选值，再按实际环境修改。详见[常用选项与自定义输入](../../docs/migrations/20261214-builder-workbench.zh-CN.md#常用选项与自定义输入)。

浅色和深色模式都能通过输入框的轮廓判断当前焦点。带“待填写”或“待选择”的字段需要补充，选中的选项带有勾选标记。快速开局缺少服务名或接入方式时，点击“使用示例”会定位到对应位置。可在工作台设置中切换外观，详见[输入与操作提示](../../docs/migrations/20261214-builder-workbench.zh-CN.md#输入与操作提示)。

点击顶部的“架构画板”即可编辑当前设计。已有设计也可在“开始”页选择“继续编辑画板”。“从空白开始”用于新建设计。点击画板上方的“五阶段表单”可返回表单。

数据库使用圆柱轮廓，缓存使用叠层，Kafka 使用六边形，代理使用箭头，外部客户端使用显示器。缩小画板时也保留这些图形。选中节点可在右侧查看具体类型和配置。

阶段导航、宽屏表单的蓝图概览和画板属性栏均可收起。拖动各栏边缘的分隔线调宽，双击分隔线恢复默认宽度。属性栏收起后，点击右边缘的“属性”可再次展开。需要配置关系、定位修复项或处理尚未应用的输入时，工作台会展开相关属性。

选中服务后按 F2，可一起改显示名和已有 TCP、WebSocket、HTTP 监听的地址与端口。选中可配置组件后，F2 打开对应设置。也可以用右侧常驻的“快速编辑”。右键节点或按 Shift+F10 可展开“配置服务”，直达接入、存储、模块、关系或参数。右键多选中的节点可整理整组。

点右侧“关联”可按节点、协议或关系 ID 查找，沿调用方向跳到对端或中间的 Kafka 集群。点卡片的问题图标可查看缺少的配置和修复建议，选择一项即可前往对应位置。详见[节点快改与场景预设](../../docs/migrations/20261214-builder-workbench.zh-CN.md#节点快改与场景预设)。

在大图中，按 Ctrl+F 输入完整 ID 再按 Enter，可直接定位节点或关系。点击节点后，按 F 查看选区，按 0 回到全图。方向键微调位置，按住 Shift 可一次移动 10 个画板单位。更多操作见[大图编辑与定位](../../docs/migrations/20261214-builder-workbench.zh-CN.md#大图编辑与定位)。

想一起整理多个节点，可以在画板按 Ctrl+A 全选，或用 Ctrl+F 查找后批量选中。右侧属性栏支持排成一行、一列或网格。点击列表中的节点可单独查看，按 F 回到整组。[批量选择与整理](../../docs/migrations/20261214-builder-workbench.zh-CN.md#批量选择与整理)中介绍了如何调整选区和撤销布局。

从首页选择示例或打开蓝图。预览时可以切换示例，再回来继续编辑。进入画板后可收起阶段导航和属性面板，按“适配画板视图”恢复全局视野。字段应用后按 Ctrl+S 保存草稿。首次生成服务工程时，先确认源码，再查看预计写入的文件。CLI 预览和独立运行步骤见[工作台迁移指南](../../docs/migrations/20261214-builder-workbench.zh-CN.md)。

画板上的 HTTPS POST 直连可绑定接收方已有只读操作。端口选择、CLI 回放及旧蓝图操作步骤见 [HTTPS 类型化关系](../../docs/migrations/20261202-https-operation-selection.zh-CN.md)。

“快速开局”提供 16 个起点。展开“其他可运行起点”，可按进程数、TCP、WebSocket、Kafka 或 PostgreSQL 筛选。在“协作与内容”中可选浏览器协作、跨端创作，在“多服务”中可选网页网关。先改服务显示名和接入方式，核对结构和启动依赖，再点“使用示例”进入画板。起点提供网络、进程、状态与调用的框架初值，业务在生成工程的扩展入口实现。旧商业拓扑与容量位于“高级拓扑规划”。

空白设计可从顶部打开画板，点击“添加服务器”，或在空白处右键把服务器、本地模块或组件插入当前位置。点击卡片名称配置职责和运行进程，点击卡片内的标签配置接入、状态或模块。拖动卡片名称移动节点。创建关系可从右下连接点拖向接收方，也可点工具栏“添加关系”并选择两端。画板用箭头显示请求方向，连线标签可右键打开“配置关系与方式”、定位两端或创建同方向的另一条关系。搜索可按名称、协议或稳定 ID 定位对象。当前可装配同进程调用、Kafka 调用与静态接口直连。

从“添加组件”选择“绑定 PostgreSQL 持久状态”并指定负责服务，画板会显示数据库及存储关系。选择带“规划”标识的 MongoDB、Redis、Kafka、Nacos 等组件时，可配置相应的逻辑用途并绘制协议连线。规划对象需要完成实际装配或移除后才能生成运行工程。

建立 Kafka RPC 时，先添加 Kafka RPC 组件，再从调用方拖到 Kafka 并选接收方；也可以从 Kafka 拖到接收方，再选调用方。直接在两服务间建立 Kafka 调用时，在属性中指定中间组件。每条关系有独立的名称、操作和出入口，点击发送或接收任一段可修改同一关系。节点的“出入口与关系”可以逐条打开 TCP/WS 入口、RPC 或存储关系。

在 Kafka 节点可固定公开的 Broker 地址，关系详情可检查并配置两端材料引用和服务的 RPC 预算。生成报告列出关系端口、请求主题、消费组和回复前缀。选定地址与受保护部署材料不一致时，工程在启动前拒绝。

两个服务器之间可直接画 HTTP/HTTPS 或 gRPC 关系。右键连线选择“配置关系与方式”，可编辑调用方向、方法、端口、请求期限和两端材料别名。HTTP GET/POST 和 gRPC 一元调用可启用只读运行。明文 HTTP 和 h2c 固定使用本机回环。HTTPS 和 gRPC TLS 可配置独立的监听地址和调用目标，支持两台机器间的静态直连。部署时按生成报告提供接收端身份、逐目标信任证书和关系签名密钥。

不同的具体监听 IP 可使用同一端口。端口占用同时检查直连监听和 TCP/WebSocket 入口。遇到地址重叠时，从「设计问题」展开「对照关联配置」，点击相关关系或入口可直接编辑监听地址或端口。部署覆盖的实际地址以接收进程绑定结果为准。

部署到多台机器时，从服务器的「接入与进程」或画板的进程属性配置部署节点。放在同一台机器的进程选择相同标识。归属完整后，每个节点可独立使用同一端口，同节点可用回环 HTTP/h2c，跨节点使用 HTTPS/gRPC TLS。关系属性显示节点方向，按生成报告把各进程启动在对应节点。

旧接口关系继续作为规划导入。改向保留原 ID，提交按钮固定在属性栏底部，切换关系前会提示处理未保存设置。右键“新建反向关系”可保留原连线并新增反向请求。两端独立发起只读请求时，可把接收处理结束的那条关系设置为“接收方处理后直接返回”。框架会拒绝在这次接收处理中继续调用其他服务。

若接收方已有同种传输的监听，可点“沿用接收方监听设置”带入地址和端口。修改公共监听时，勾选“同步给接收方同协议的关系”，一次保存即可更新这些接口的监听设置，也可整体撤销。运行边界和材料键见 [0.x 迁移说明](../../docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

已有运行关系可从属性栏切换通信方式。单操作、未绑定状态域的只读调用可改为 HTTP 或 gRPC 直连，已启用的直连可改为同进程或 Kafka。草稿带入原名称、两端和业务操作，保存后关系 ID 保持一致。切换后按新的生成报告为两端提供材料。

多条线连接同一对服务器时，可右键选择“查看两端的关系”。目录按实际协议筛选，支持搜索方法、路径、操作和调用方向，例如“业务服务 → 接入服务”。Kafka 两段在线上分开显示，在目录中对应同一条关系。选中结果即可打开其属性。

在直连接口属性中先选择规划或启用运行。规划可以记录其他 HTTP 方法、参数化路径和 gRPC 流式接口。运行态提供 GET/POST 与一元 gRPC，并在字段旁提示需要修正的旧值。

从画板“设计问题”选择监听、路由或端口冲突，展开“对照关联配置”可比较同组关系和 TCP/WebSocket 入口，点击一项就能打开对应属性。

在画板“审查与生成”处理诊断并生成独立工程。调用循环会标出实际参与闭环的关系。保存草稿、导出设计和切回五阶段表单共用同一蓝图，移动卡片只改视图。运行材料请按生成工程 README 提供，用户规则放在非受管包中。已接入的能力与限制见[生成交付契约](../../docs/prototype/generation-contract.zh-CN.md)。

商业快速开局的画板可以“从规划创建运行草稿”。选择一个角色，先把完整原规划导出到另存文件。新草稿保留项目说明、原始需求文字和所选角色的名称及标识，起始形态为无房间单进程回环 TCP。其他角色、结构化需求、部署及策略仍可从原规划文件恢复。新草稿另存到“打开草稿”，可继续配置模块和通信并走正式生成。

双玩家房间工程可从 `plans/blueprint.json` 继续设计。源码漂移时，在“审查与生成”选择“重新审查实现来源”。保留房间时核对新源码摘要。移除房间并配置新服务时，先在定位页处理房间需求，再核对旧房间绑定移除及新服务绑定增加。应用差异后再生成；用户文件仍按原所有权规则处理。CLI `tool/review_service_source.dart` 使用同一审查入口。

### 蓝图工程的命令行入口

在 `packages/prototype-infrastructure` 执行以下命令。输入为桌面导出的已审查蓝图（UTF-8 JSON，最多4 MiB），不是预设编号；与桌面复用同一准入、来源绑定、renderer和受管文件保护。已有来源变化需显式审查，不自动清空或替换绑定。

在桌面端确认写入时，可以按变更类型筛选，再搜索服务标识、模块、参数名或文件路径。移除的文件排在前面。确认会应用全部变更。命令行如需核对同一份预览，请使用 [`--preview` 和 `--expect-preview`](../../docs/migrations/20261214-builder-workbench.zh-CN.md#来源审查与写入)。下方两条命令直接生成工程。

一次来源快照最多 2000 个文件、32 MiB，每文件最多 2 MiB。源文件增长越界时拒绝生成，可在源文件保存完成后重新审查。

```powershell
dart run tool/generate_service_project.dart <repository-root> <output-directory> <reviewed-blueprint.json>
dart run tool/generate_service_project.dart <repository-root> <output-directory> <output-directory>/blueprint.json
```

第一条生成，第二条用受管蓝图再生成。新增用户文件保留，受管文件被修改时明确拒绝。回执分别报告新建、更新或缺失恢复、移出归属及保留数量。完全相同的工程只核对内容和归属，实际运行须另验。

生成工程的 `reports/` 列出了文件和实现来源。部署时，请按工程 README 为所选能力提供身份材料和口令。业务扩展点、分页、原收据和未知结果的处理方式也以该工程的 README 为准。选用首领或排行示例时，伤害或分数由服务端可信业务提交。[迁移说明](../../docs/migrations/20261105-demand-driven-architecture.zh-CN.md)

修改服务能力或更新源码后，在“审查与生成”使用“重新审查实现来源”：选择源码、核对实际来源差异、显式应用。取消保留原设计；未知或手工修改的来源声明不会被覆盖。命令行使用同一用例，先读取审查结果，再把返回的 `confirmationId` 用于输出一个新蓝图文件：

```powershell
dart run tool/review_service_source.dart <repository-root> <edited-blueprint.json>
dart run tool/review_service_source.dart <repository-root> <edited-blueprint.json> --apply <confirmationId> <new-reviewed-blueprint.json>
```

输入或源码在两次命令间变化时，旧确认标识失效；已有输出文件拒绝覆盖。应用不写工程、不代表运行已验收，之后仍使用正式生成入口核验来源及受管文件。重审目前只处理本工具可完整识别的服务装配仓库来源；其他来源保留原诊断，不能靠删除声明绕过。服务职责可混合本地模块与同机多个独立进程；`--local` / `--process` 只启动所选资源，通信、共享状态和外部暴露需另外明确建模与实现。

当前已接线的认证RPC组合可直接在“配置与策略”主阶段调整请求期限、在途、排空、每资源关闭和有界调用诊断，无需手写字段。默认与项目/服务覆盖来源由共享解析器解释，CLI消费同一蓝图。生成的`RUNTIME-CONFIGURATION.md`和`reports/rpc-runtime-configuration.json`说明最终值；`rpc-runtime.properties`由所有RPC入口严格读取，外部身份材料仍独立保存。自定义服务现可声明两个独立进程间的只读 Kafka 调用：目标无需 TCP/WS 监听，业务通过同一 ServiceBusiness/ServiceCallContext 接入；外部身份材料、十二项 RPC 参数及资源关闭由生成组合根装配。正式 CLI 生成工程已完成真实双 JVM、失败/期限、用户扩展和再生成的有限验证；当前 Windows 从空白跨进程建模、独立运行、用户扩展与再生成也已通过该只读范围验收。写入、状态 owner 与多节点装配仍为本轮未完成项，不能仅凭选项声明运行能力。

需要复核六能力单服务、回环TCP、端口0的正式工程时，可运行 `dart run tool/run_service_capability_acceptance.dart formal <generated-project> <new-evidence-directory> <new-protected-material-directory>`。此入口新增五份用户示例，执行原quality和三组独立进程；仅接受全新样本文件/材料位置，不覆盖已有业务。材料必须位于工程和仓库外；不把凭据、临时材料或测试通过等同生产就绪。具体样本预算与未覆盖范围写入验收报告。

独立工程的生成、预构建、外部材料、正式运行、用户扩展与再生成分别验收；完整入口索引及诊断/账号/钱包/投递的严格设置见[正式验收指南](../../docs/guides/prototype-acceptance.zh-CN.md)。0.x调用方影响及必要输出变化见[本轮迁移](../../docs/migrations/20261101-prototype-builder-candidate-completion.zh-CN.md)。

上一批 [CSV配置、异步网络RPC与认证JVM监控组合](../../docs/guides/network-rpc-config-monitor-generation.zh-CN.md) 支持TCP/WS/双传输；完整CSV先于监控/Kafka/业务资源，唯一角色会话、先RPC后监控关闭，ready仅JVM新鲜。

此前接通 [异步网络RPC与CSV启动配置组合](../../docs/guides/network-rpc-config-generation.zh-CN.md)（当时34个精确profile，TCP/WS/双传输）；双端强类型快照先于角色会话，caller复用唯一网络RPC，provider无业务监听，未发布。

此前接通 [异步网络RPC与认证JVM监控组合](../../docs/guides/network-rpc-monitor-generation.zh-CN.md)（当时33个精确profile，TCP/WS/双传输）；唯一角色会话、先RPC后监控关闭，ready仅JVM新鲜，未发布。
此前接通 [业务网络到认证Kafka只读查询](../../docs/guides/network-rpc-query-generation.zh-CN.md)（当时32个精确profile，TCP/WS/双传输）；异步QueryService、唯一caller与有序关闭。原Kafka期限漂移修复须显式审查来源，未发布。
此前接通 [配置、持久数据与认证JVM监控组合](../../docs/guides/network-postgresql-config-monitor-generation.zh-CN.md)（当时31个精确profile，TCP/WS/双传输）；单快照/池/业务网络、配置先行与有序关闭，ready仅JVM新鲜，未发布。
此前接通 [持久数据业务与CSV启动配置组合](../../docs/guides/network-postgresql-config-generation.zh-CN.md)（当时30个精确profile，TCP/WS/双传输）；完整配置先行，双参数工厂复用快照/API与单池owner，不启用监控，未发布。

此前接通 [持久数据业务与JVM监控组合](../../docs/guides/network-postgresql-monitor-generation.zh-CN.md)（当时29个精确profile，TCP/WS/双传输）；复用PG业务和认证监控，ready保持JVM语义，旧24 profile源码归档不变，未发布。

此前接通 [业务网络与PostgreSQL文档组合](../../docs/guides/network-postgresql-data-generation.zh-CN.md)（当时28个精确profile，TCP/WS/双传输）；补齐持久数据API、单池owner与受管IO，旧24 profile源码归档保持原时点，未发布。

此前已接入 [业务网络与有界内存文档组合](../../docs/guides/network-memory-data-generation.zh-CN.md)（当时27个精确profile，TCP/WS/双传输）；复用数据API注入业务与CAS/幂等契约，旧24 profile源码归档保持原时点，未发布。

认证 Kafka 查询与 JVM 本机监控精确组合使用工作台入口或 `packages/prototype-infrastructure/tool/generate_rpc_monitor.dart`；配置及迁移边界见[组合说明](../../docs/migrations/20261031-rpc-monitor-composition.zh-CN.md)。

## 当前入口（2026-10-30）

本工具是当前唯一开发主线：Flutter/Dart 规划与生成，输出 Java 21 框架脚手架。已支持的固定 profile 用作装配样本；下文日期段落记录各 profile 的使用及历史范围，不是后续优先级。

仓库根执行 `./tools/prototype-builder/scripts/run-debug.ps1` 启动；执行 `./tools/prototype-builder/scripts/verify.ps1` 恢复锁定依赖并验证全部四包和 Flutter。脚本也支持从其他目录通过绝对路径调用，工具通过 PATH 或 `-DartExecutable` / `-FlutterExecutable` 定位，日志保存于 `.tmp-evidence/prototype-builder/<时间>/`，可用 `-EvidenceDirectory` 覆盖。`-SkipFlutter` 仅验证 Dart，不包含桌面端。

已有锁定依赖缓存时，使用 `./tools/prototype-builder/scripts/verify.ps1 -Offline` 在本地恢复依赖并运行同一套检查。Flutter 分析和测试复用恢复结果，缺少锁定缓存时恢复会失败。

重装或盘符变化后，必须在各 Dart 包重新 `pub get --enforce-lockfile`；只在 app 执行不能修复子包旧的 package_config。脚本自动完成该步骤，不升级 lockfile。

## 有主资源状态原型（2026-10-28）

需求页新增静态精确路由与 Nacos 精确发现两个明确入口，生成 Kafka + PostgreSQL 的通用有主资源命令工程。两种组合共用权威 owner/incarnation/epoch 路由、接收/事务 fencing、CAS/幂等及提交后回执；不自动改造已有账号/房间业务。

在 packages/prototype-infrastructure 执行：

```powershell
dart run tool/generate_owner_state.dart <repository> <output> static
dart run tool/generate_owner_state.dart <repository> <output> nacos
dart run tool/generate_owner_state.dart <repository> <output> static <output>/blueprint.json
```

构建 `mvn -Pquality clean verify`，启动依照产物 README 设置外部安全材料。两个 profile 不支持隐式混装、自动重试或 HA。使用与继续开发见[指南](../../docs/guides/owner-state-generation.zh-CN.md)。


2026-10-28 按蓝图装配：账号/房间页提供“启动 CSV 房间配置”和“本机 JVM 监控与接入计数”
两个独立开关。CLI：

```powershell
dart run tool/generate_account_room_composition.dart <仓库目录> <输出目录> core 10000
```

从 `packages/prototype-infrastructure` 运行；变体为 `core`（均关闭）、`config-only`
（仅配置）、`monitor`（仅监控）、`config`（均开启）。最后的 TTL 毫秒参数仅在需要
覆盖默认值时传入；示例 10000 供验收使用。能力关闭不要求其凭据/资源；再生成后
执行 clean 构建。见[迁移与边界](../../docs/migrations/20261028-blueprint-account-room-assembly.zh-CN.md)。

2026-10-28 设计资料补全：CSV、监控、GM、运维、网络诊断和 RPC 输出补齐目录
快照，全部现有运行 profile 均保留可追溯设计。修复五类 UI 导出再导入被顺序
误判的问题，22 种变体验证全部交付文件往返一致；来源/绑定变化与用户文件
冲突继续拒绝。见[0.x 迁移](../../docs/migrations/20261028-generation-design-delivery.zh-CN.md)。

2026-10-28：四种数据域运行工程补交可导入的 `blueprint.json` 和目录快照；
现有运行工程导出的蓝图可在来源/绑定完全一致时再次生成，账号/房间组合导入
不会再因验收集合排序被误阻断。源文件变化与手改绑定仍需重新审查。
见[迁移与证据入口](../../docs/migrations/20261028-generation-blueprint-roundtrip.zh-CN.md)。

独立的 Flutter/Dart 游戏服务端原型创建工具。当前受限输出包含房间、身份/账号、钱包、数据域、网络诊断、RPC、配置、监控、GM及固定运维组合。[生成契约支持表](../../docs/prototype/generation-contract.zh-CN.md#当前运行输出范围2026-11-01-工作树核对)列出当前36个profile、变体、入口、前置、quality及证据边界；当前顺序见[整体计划](../../docs/planning/prototype-roadmap.zh-CN.md)，接入方法见[开发流程](../../docs/planning/guided-integration-workflow.zh-CN.md)。

## 当前源码生成入口

生成前会核对项目标识、绑定承诺文件与实际输出；缺失或空白实现不能提交。通用数据域配方要求所有域显式为 runtime，外部数据库共用同一声明组件；未接入业务、额外架构、选项与配置会阻断运行输出，并可保留为 plan-only 资料包。具体边界见[生成链路迁移](../../docs/migrations/20261028-generation-pipeline-completion.zh-CN.md)。

在项目需求页选择示例，审查通过后选择 zeroServer 源码目录和输出目录。生成工程携带所选工作树的已审查模块、依赖闭包、许可证和 SHA256，仓库外可构建。
账号示例启动 LoginServer 与 PrototypeServer；登录账号落 PostgreSQL，游戏端读取 Redis token，账号可恢复但房间仍在内存。
MongoDB 玩家档案/结算、钱包与显式 Outbox 后续配方已有实现记录，详见[实现台账](../../docs/planning/repository-implementation-backlog.zh-CN.md)；不能推断其他持久化/资产语义已覆盖。

CLI 复现入口位于 packages/prototype-infrastructure/tool：
run_repository_acceptance.dart source-root [explicit-controlled-maven-cache-seed]；
generate_account_example.dart source-root output-directory [ttl-ms]；
run_account_acceptance.dart --settings <external-settings.json> <new-evidence-directory>（仅引用外部受限材料；账号专项要求精确Redis故障文件，不再接受Compose stop/up参数）。
`generate_json_data_example.dart source-root output-directory` 会生成有界内存 JSON 文档 CRUD profile；`generate_postgresql_data_example.dart source-root output-directory` 会生成 PostgreSQL bytea envelope JSON CRUD profile；`generate_mongo_data_example.dart source-root output-directory` 会生成 MongoDB BSON envelope JSON CRUD profile。三者都支持 create/read/update/delete、版本 CAS 与 operationId 幂等，Mongo/PostgreSQL 连接从环境变量读取，都是可信进程内 API 示例，没有 HTTP listener 或网络鉴权。
通用 JSON 数据域行为与验证边界见 [迁移说明](../../docs/migrations/20261024-generic-json-data-domain.zh-CN.md)；房间/账号闭包见 [仓库生成迁移说明](../../docs/migrations/20261023-repository-backed-generation.zh-CN.md)。

## 边界

- 纯 Dart 领域层不依赖 Flutter、Java、JDK、Maven、zero-* 源码或旧向导。
- JDK/Maven 不参与工具自身运行；当前仅由 Dart 进程适配器在首批输出工程验收时显式调用。
- `tools/prototype-wizard/`、`tools/prototype-desktop/`、旧 REST、旧 schema、旧 JAR 和旧生成编排均不是依赖。
- 缺 provider 的契约保留为 gap；通用组合计划继续固定为 `generationAllowed=false`。
- `CAP.ROOM_LIFECYCLE` profile 只在蓝图明确确认该需求、状态 owner、契约和验收场景后生成；`CAP.IDENTITY_ACCESS` profile 还要求同时确认房间生命周期需求。未覆盖的额外需求会阻止生成，不会被静默忽略。
- 工作台可分别导出版本化蓝图/组合报告和 `zero.prototype.catalog` 完整目录快照；组合文件清单会列出 `catalog/catalog-snapshot.json`。
- 组合审查提供通用 `plan-only-composition-v1` 资料包导出：保留需求、蓝图、契约、来源、依赖、生命周期、诊断、缺口和文件所有权，不生成 Java 运行源码，也不表示工程可构建或验收通过。它与两个受限运行 profile 必须写入不同输出目录。
- plan-only 导出对敏感配置值做脱敏，并拒绝本机绝对来源路径和嵌入凭据的来源 URL；来源不会被下载或验证。

## 包

| 包 | 职责 |
| --- | --- |
| `prototype-domain` | 不可变模型、状态、诊断、版本化 JSON 和纯规则 |
| `prototype-catalog` | 01–21 完整候选目录、第 22 空位、22 个配方、8 个核心流程、28 项垂直能力和策略/配置元数据 |
| `prototype-application` | 选择/配置解析、绑定引用校验、依赖拓扑和需求到计划/生成用例 |
| `prototype-infrastructure` | 蓝图存储、安全输出 writer、plan-only 资料包与房间/身份/JSON 数据域 profile renderer、JDK/Maven 进程适配器和仓库外验收驱动器 |
| `app` | Windows Flutter Desktop；只消费应用用例，不复制规则 |

工作台按用户决策顺序提供 18 步导航，并按“需求 / 架构 / 运行 / 交付 / 审查”五个阶段分组；每一步显示自己的进度（未涉及、n 项已选、缺 n 项等）。需求节点与流程关系允许表达自定义和非标准玩法；场景配方仅作可选建议，技术目录保留在每个主题页。步骤编号与 01–22 目录主题编号分开显示，避免两套编号混淆。

## 快速开局与架构总览

空白蓝图的首屏提供“快速开局”：选择回合制房间、实时对局、持续世界或异步/放置四种游戏形态，再选择原型验证、单区商业或多区商业规模，并按需启用身份会话、持久化、观测告警、GM/第三方接口和热更。商业规模还可选择单进程、网关+逻辑、控制面+数据面或自定义拆分；单进程不再被强制改成拆分，适合单服或小规模商业起点。自定义节点分别声明服务器定位、内部传输、服务间验证、副本数、CPU、内存和单实例容量覆盖；留空时按容量与可用性自动推算。生成结果包含区域、职责、部署/实例组、端点、链路、协议、数据域、配置集、执行域、池、任务、集成和环境，同时写入核心玩法需求、可选身份需求、可选 GM 管理需求及各自的五类验收、目录选择、配置初值和场景参考。

商业规模额外提供目标峰值 CCU、容量余量、可用性档位和部署目标。副本按“峰值 ×（1+余量）/ 单实例容量估算”与可用性下限取较大值，实例组数量与部署副本保持一致；单进程固定 1 副本，不把多个独立进程伪装成高可用。每区域预算、目标 CCU、可用性目标、RPO/RTO、副本依据和容量假设都会写入蓝图，并在架构总览中显示。容量模型不覆盖存储容量、IOPS、网络带宽和数据库连接池上限，这些仍需在数据、部署和验收阶段单独确认。容量是设计假设，不是压测结论或生产 SLO 承诺；生成后可以在“部署与资源”页逐项覆盖。关闭身份与会话时不会残留登录职责、登录链路或登录部署；观测开启时会为商业非单进程拓扑生成独立观测节点，单进程拓扑只保留观测选择，不伪造独立进程。

快速开局只写入带 `quickStart` 来源的待确认建议，不会自动确认需求或绕过生成门禁；已有草案会先要求确认再替换。生成后自动打开“架构总览”，按接入/逻辑/数据/运行四层显示对象、服务器定位、链路验证、容量与故障域、需求所有权和商业基线覆盖（身份会话、持久化、恢复、观测、安全、部署生命周期、容量、可用性、验收、测试、GM/运营/热更）。账号运营能力归入“第三方接口”的 GM 目录，不再作为玩家登录选项；账号结构仍留在“身份与登录”。总览只做设计级检查，不宣称 provider、实现、容量或验收通过。房间形态在需求确认后可进入已交付的房间 profile；其他形态当前输出可审阅架构和计划资料包，不会把缺口伪造成可运行工程。所有对象、选择、配置和需求仍可在原步骤逐项修改；概览面板提供“重新快速开局”入口，侧栏“快速建模”可随时回到快速开局面板。快速开局的形态、规模、拓扑、容量和开关在切换步骤后保留，不会因离开首屏而重置。

需求编辑器可为自定义功能补充输入、输出、执行域、失败策略和资源预算，并维护多条验收案例（正常、非法输入、重复、恢复、结果未知等）。组合审查会从实际计划显示需求、能力契约、装配端口以及 provider/缺口追踪；这些字段复用 `RequirementNode.attributes.contract`，不代表 provider 已实现。

组合审查按“就绪度 → 下一步 → 需求与实现追踪 → 实现缺口 → 生成文件预览 → 导出与生成 → 技术附录”组织。生成就绪度由应用层 `GenerationReadinessUseCase` 单点判断，生成器复用同一规则；界面只解释缺少什么、去哪里处理，不再自行推断生成承诺。

目录选项在快照中保留稳定 ID，并带有面向用户的中文名称、用途和候选语义；当前 183 个选项族按“候选实现、能力/职责项、方案选择、流程节点、建议默认值、预算/目标维度”区分候选区，候选说明与适用边界分开。选择关系、作用域、状态、来源和诊断在界面统一使用中文标签，技术 ID 收进“技术细节”。场景参考页只保留垂直能力和流程/配方两个视图，技术目录在对应主题页浏览；参考建议可以添加和移除。

组合审查可以导出通用 plan-only 资料包，也可以生成经过门禁的运行 profile。plan-only 包用于审阅和继续设计，包含固定路径的 JSON 资料与 Markdown 说明；即使组合存在阻塞诊断，也会保留需求和缺口，不会据此生成服务端实现。不要把该资料包目录直接用于已生成的运行工程。

场景页提供“垂直能力”和“流程与配方”两个参考视图，覆盖核心流程、场景配方和垂直能力，支持跨视图搜索；选项族在对应主题页展开后显示全部候选、组合关系、配置字段、策略引用、来源和实现/验收状态。完整可审阅清单位于 `docs/prototype/options/vertical-capability-catalog.zh-CN.md`，由 `prototype-catalog` 的 Dart 导出器生成。

蓝图使用 `zero.prototype.blueprint` schema，当前支持主版本 `1`。编码会稳定排序对象集合、拒绝真实敏感值和本机绝对来源路径；导入遇到未知主版本会给出诊断。来源模型区分 local、GitHub、Maven、inline 和 generated，并保留版本、摘要、许可证、仓库和凭据引用字段。

目录快照为 `zero.prototype.catalog` schema 1.3.0，新增可选的 `candidateKind` 候选语义字段；旧 1.0/1.1/1.2 快照缺少该字段时按 `implementation` 读取，旧 1.0.0 快照缺少流程图/垂直能力数组时仍按空集合读取。版本变化和消费者迁移影响见 [`CHANGELOG.md`](CHANGELOG.md)。

从 `packages/prototype-application` 运行组合器测试：

```powershell
dart pub get
dart test
```

运行 Windows 工作台：

```powershell
.\tools\prototype-builder\scripts\run-debug.ps1
```

调试脚本会自行定位 `app/`、运行 `flutter pub get`，再执行 `flutter run -d windows`；不要求先切换工作目录。可追加 Flutter 参数或指定 Flutter 安装路径：

```powershell
.\tools\prototype-builder\scripts\run-debug.ps1 -FlutterArgs @('--verbose')
.\tools\prototype-builder\scripts\run-debug.ps1 -FlutterExecutable 'D:\env\Flutter\flutter\bin\flutter.bat'
```

构建并打包 Windows Release：

```powershell
.\tools\prototype-builder\scripts\package-windows.ps1
```

默认先按锁文件恢复依赖，再运行 `flutter build windows --release --no-pub`。脚本将完整 `app/build/windows/x64/runner/Release/` 打成版本化 ZIP，并在 `tools/prototype-builder/dist/` 写入 SHA-256 校验文件。ZIP 包含应用程序、Flutter 与插件 DLL 以及 `data/` 资源。

```powershell
.\tools\prototype-builder\scripts\package-windows.ps1 -OutputDirectory 'D:\artifacts\prototype-builder'
.\tools\prototype-builder\scripts\package-windows.ps1 -SkipPubGet
.\tools\prototype-builder\scripts\package-windows.ps1 -Clean
```

`-Clean` 会先清理构建缓存，再恢复锁定依赖。已有依赖状态的目录可用 `-SkipPubGet` 跳过恢复。相对输出目录以 `tools/prototype-builder/` 为基准，已有 ZIP 或校验文件会被拒绝覆盖。

如果源码解包路径包含中文，可从原目录调用同一脚本，指定一个已有父目录下的新 ASCII 暂存路径。暂存路径可含空格，位于工具源码目录之外，且会保留用于核对或排查。暂存构建会恢复依赖，使用已缓存的依赖和 SDK 资产时可加 `-Offline`。

```powershell
.\tools\prototype-builder\scripts\package-windows.ps1 -StagingDirectory 'D:\builds\Workbench Stage' -OutputDirectory 'D:\交付 验收' -Offline
```

当前验证命令还包括 `flutter analyze`、`flutter test` 和 `flutter build windows --release`。没有 JDK/Maven 也可以运行领域、目录、组合和工作台测试；只有显式运行首批输出工程验收时，Dart 进程适配器才会探测并调用 JDK/Maven。

首批输出：Java 21、Netty WebSocket + Jackson JSON v1、单进程有限内存双玩家房间；Maven Central 是唯一依赖仓库。第二批 `identity-room-websocket-json-v1` profile 增加本地 guest/session：opaque token 默认 TTL 15 分钟、撤销和代际递增，房间身份从 session 派生。身份和房间共用同一个有界串行 owner，不引入 Postgres、Redis 或 RPC。输出工程附带 Java WebSocket 验收客户端和直接依赖锁；依赖验收会把解析出的传递 JAR 摘要、POM/父 POM 许可证来源写到 `verification/dependency-resolution.acceptance.json`。

身份 profile 的 `session.status` 和 `session.commandStatus` 不返回原始 token；结果未知时用相同 `guestStart` commandId 重放可取得仍有效的原结果，调用端应为此类 commandId 使用不可预测的随机值。token 只在进程内存中，重启后 session/room 不可用；该 profile 不提供 TLS、密码、OIDC、持久账号、跨进程会话或生产认证保证。

首批房间/guest profile 的原始范围外：持久化结算、进程重启恢复、PostgreSQL、Redis、RPC、多实例/跨进程状态、权限/GM、完整运营后台、其余目录能力的 Java provider，以及通用多 profile 生成。后续独立切片见本页后文与主路线，不能反向改变首批边界。写入器提供同卷 staging、文件所有权与摘要检查、冲突保护和异常回滚；断电/强杀原子性、取消操作以及完整生成器覆盖率尚未验证。

仓库外首批房间验收可在 `packages/prototype-infrastructure` 执行：

```powershell
dart run tool/run_first_batch_acceptance.dart
```

它在系统临时目录创建独立工程和 Maven 仓库，不调用旧工具或 zero-* Java 源码。生成工程、依赖锁、验收报告和实际限制均详见对应 `verification/` 文件及 `tasks/active/20261019-prototype-builder-rewrite/VERIFY.md`。

仓库外身份/session 验收使用：

```powershell
dart run tool/run_identity_batch_acceptance.dart
```

它额外覆盖 session 过期/撤销、伪造身份拒绝、session 命令结果脱敏、撤销后的推送隔离、身份 profile 重启丢失和重生成冲突保护。

## Redis JSON CRUD 生成

在 `packages/prototype-infrastructure` 运行 `dart run tool/generate_redis_data_example.dart <source-root> <output-directory>`。输出工程使用 Java 21；设置 `ZERO_REDIS_URI` 后按输出 README 运行 `RedisJsonDocumentExample`，再用打印的 `RESTART_SUFFIX` 独立复验墓碑、数据和最后操作回放。具体边界见 [迁移说明](../../docs/migrations/20261024-generic-redis-data-domain.zh-CN.md)。


## 通用数据域 HTTP（2026-10-24）

数据域区域设置上方可选“启用数据域 HTTP API”。先把全部数据域绑定同一已支持 provider/组件并设为 runtime；开关添加服务身份 HTTP 契约，不代填秘密或自动放宽权限。

CLI 示例：在 prototype-infrastructure 包执行 `dart run tool/generate_http_data_example.dart <repository-root> <output-directory> json|postgresql|mongo|redis`（最后一项选择一个值）。输出含 loopback HTTP 启动器、外部摘要凭据配置说明和真实 HttpClient 验收程序。

接口、64 在途/3 秒期限、写结果未知、凭据轮换及未实现边界见[迁移说明](../../docs/migrations/20261024-data-domain-http-auth.zh-CN.md)。原进程内生成仍默认关闭 HTTP。

## 本机网络诊断生成（2026-10-24）

引导页“本机网络诊断”支持 TCP/WebSocket/UDP/KCP十五种非空组合；使用独立空白工程。也可在 prototype-infrastructure 包目录运行：

```powershell
dart run tool/generate_network_probe.dart <zero-server-root> <output-directory> both
```

第三个参数接受 tcp、websocket、udp、kcp、逗号分隔组合、both（TCP+WS）或all（四传输）。输出 Java 21 工程的 README 提供 self-test、serve、client 命令。只监听 127.0.0.1，诊断协议使用 ZeroBinaryFrame + JSON payload；未知配置与混合业务阻断。

### UDP 诊断扩展

引导页需显式勾选 UDP；一个数据报一个帧，双向最多 1200 字节，客户端只发送一次、总期限 3 秒。UDP 丢失/重复/乱序是边界的一部分，超时不代表未执行。

## 四传输诊断阶段（2026-10-24）

网络诊断新增默认关闭的 KCP，运行需外部 TLS/身份材料；生成 tools/init-probe-security.ps1 供 Windows 本机初始化。CLI all 表示 TCP/WebSocket/UDP/KCP，支持十五种组合。

含TCP/WS时另生成GreetingService/HandlerServer业务样本；纯TCP、纯WS和TCP+WS具有quality门禁，混入UDP/KCP则不具有该门禁。原诊断和业务样本为独立入口，业务样本不提供UDP/KCP。

## 认证 Kafka RPC 查询生成（2026-10-24）

Flutter 需求页新增“添加 RPC 查询需求”。CLI：在 packages/prototype-infrastructure 执行 `dart run tool/generate_rpc_query.dart <repository> <output>`。

输出独立 Java 21/Maven Kafka provider/caller，材料经外部文件注入；当前仅只读 echo、静态路由、3 秒期限，不自动重试。见 [迁移](../../docs/migrations/20261024-rpc-query-generation.zh-CN.md)。

## 游戏 CSV 配置生成（2026-10-24）

独立空白蓝图的需求页可展开“游戏配置表”，编辑表/字段/主键/引用或导入 schema JSON，再应用。CLI 在 `packages/prototype-infrastructure` 执行：

```powershell
dart run tool/generate_config_csv.dart ../../../.. $env:ZERO_WORK/my-game-config $env:ZERO_WORK/schema.json
```

输出 `config.csv-startup-v1` Java 21 工程，生成 record 和全部表/引用校验后的不可变 `GameConfig`；CSV 改动重启生效，schema 改动重新生成构建。支持四种标量、单字段主键、同包引用及固定输入预算；在线重载和混合业务仍阻断。schema 示例、运行及冲突处理见 [使用指南](../../docs/guides/csv-config-generation.zh-CN.md)。

## 本机 JVM 监控生成

Flutter“项目与需求”支持“本机 JVM 监控”schema草稿/应用，导入或保存重开后从“组合审查”生成。CLI位于 `packages/prototype-infrastructure/tool/generate_monitor.dart`，三参数为源码目录、输出目录、schema文件。独立 `monitor.jvm-local-v1` 不接受其他profile混合，运行凭据不进入生成器。见[指南](../../docs/guides/monitor-generation.zh-CN.md)。

## 两个本机运维组合与交付门禁

`generate_operations.dart <repository> <output> <local-operations-schema.json>` 生成 `ops.local-v1`；`generate_config_operations.dart <repository> <output> <config-schema.json> <local-operations-schema.json>` 生成 `ops.config-local-v1`。两个 renderer 通过 infrastructure 内部质量贡献复用固定 Checkstyle/PMD/SpotBugs/JaCoCo 配置，继续使用现有来源闭包、组合根和 SafeProjectWriter，不新增公共贡献 SPI。

普通 `mvn clean verify` 保留编译/JUnit 流程并新增 GM 契约用例；交付使用 `mvn -Pquality clean verify`，Checkstyle/PMD 含测试源码，SpotBugs 检查主类。输出工程内质量配置采用相对路径，SpotBugs threshold/failThreshold 均为 High；JaCoCo 报告全部编译源码，LINE ≥60%、BRANCH ≥50% 仅约束 `group.zn.zero.prototype.*` 的 BUNDLE 聚合；check execution 输入为 `group/zn/zero/prototype/**/*.class`，report 不筛选。独立 `config.csv-startup-v1`、GM 和监控 profile 未在本批自动接入该门禁，也不能沿用两个组合的通过证据。

共享 `quality` profile 从工程的相对路径运行 JaCoCo，支持含中文和空格的工作目录。构建会清理上一轮的覆盖率数据，缺少本轮 `target/jacoco.exec` 时明确失败。已生成工程通过同一蓝图再生成来更新受管 POM。 [本轮迁移与复核](../../docs/migrations/20261105-demand-driven-architecture.zh-CN.md)

[本机运维指南](../../docs/guides/local-operations-generation.zh-CN.md)、[配置运维指南](../../docs/guides/config-operations-generation.zh-CN.md)、[0.x 迁移](../../docs/migrations/20261026-operations-generated-quality.zh-CN.md)。


### 生成资料与文件完整性（2026-10-28）

计划资料包按已有清单逐项验证非空内容、来源和需求归属；有业务缺口的设计仍可导出。
运行工程与计划包共用的 writer 在创建目录前拒绝大小写路径别名、文件/目录冲突和
保留元数据目录；缺失的受管文件仍可再生成补回，用户新增文件仍保留。

在 prototype-infrastructure 包执行只读复核：

    dart run tool/verify_generated_project.dart <工程目录>

受管文件完整且摘要一致返回 0，缺失/修改返回 1，
无效 schema、空清单、错误归属或非法路径返回 2。用户新增文件只提示，不因此失败。
同一个本地输出目录一次由一个生成进程写入。桌面和 CLI 共用 `.prototype-builder/transaction.lock`，占用时等当前生成结束后重试。旧工程沿用原归属清单，首次通过检查后创建空锁文件。并用桌面与 CLI 时请同步升级两端。
不要通过删除 ownership 绕过保护；坏清单应保留原目录并在新目录重新生成。
详见[迁移与验证](../../docs/migrations/20261028-generation-output-integrity.zh-CN.md)。

### 本机运维专项运行验收（S5）

先在输出工程按README执行quality构建及runtime依赖复制，再在prototype-infrastructure包执行：

```powershell
dart run tool/run_operations_acceptance.dart <生成工程> <新证据目录> [单阶段超时秒数]
```

只接受ops.local-v1 / ops.config-local-v1，复用S1真实场景与既有IoProcessAdapter；不构建、不启动中间件。先验证ownership，使用新随机凭据启动直接Java子进程，检查认证、采样就绪、GM/配置查询、自然退出、端口释放及缺凭据拒绝。报告包含profile、蓝图/来源hash、工作目录、命令、PID、退出码、脱敏日志、已验/失败/未执行与超时；失败也落盘，成功返回0、失败1、参数错误/已有证据目录2，Ctrl+C请求取消返回130并记录cancelled。已有证据目录不覆盖。

构建/在线离线/缓存及配置发布不由此工具验收，报告明确标记；quality构建日志和原配置发布契约测试须另行保留。超时清理只停止本工具创建的直接Java PID；外部强杀无法保证报告或子进程清理。`verify_generated_project.dart`仍只读检查文件完整性，不能替代这个真实运行入口。未迁入工具的专项脚本仍是历史证据；RPC专项见下一节。

### 认证RPC专项验收（S6）

从prototype-infrastructure包准备两个新的仓库外目录（已有目录整体拒绝）：

```powershell
dart run tool/prepare_rpc_acceptance.dart <仓库> <新provider目录> <新caller目录>
```

两端均由现有RepositoryGenerationService生成，额外添加 `example.rpcacceptance` 用户自有Java文件：provider实现QueryService，caller通过QueryRuntime发起显式新调用；不修改vendor/受管样本，不自建线程。provider另含本地业务规则JUnit。用户文件允许再生成保留；再次准备不覆盖已有工程，复生成仍使用 `generate_rpc_query.dart`。

在两份输出中分别执行README的quality与依赖复制命令，按需加 `-o`验证已有缓存，然后创建外部非敏感settings JSON：

```json
{
  "providerDirectory": "D:/acceptance/provider",
  "callerDirectory": "D:/acceptance/caller",
  "providerConfig": "D:/private/provider.properties",
  "callerConfig": "D:/private/caller.properties",
  "timeoutSeconds": 40,
  "negativeConfigs": {
    "wrong-key": "D:/private/wrong-key.properties",
    "untrusted": "D:/private/untrusted.properties",
    "wrong-password": "D:/private/wrong-password.properties",
    "expired": "D:/private/expired.properties"
  }
}
```

替换示意路径，均须绝对路径；timeoutSeconds为1–300单阶段预算。properties使用文档约定的UTF-8、无转义 `key=value`，口令为32–128位base64url，材料/角色/期限以Java准入为权威。工具额外读取材料用于期限检查及日志脱敏，永不改写配置或续签账户。仅同一endpoint/namespace的两端可运行。

```powershell
dart run tool/run_rpc_acceptance.dart <settings.json> <新证据目录>
```

基础场景包含双JVM回显、Unicode/预算/非法输入、并发与重复只读、无provider、缺配置/角色错误、用户业务与错误、caller超时但provider仍在途、pending清空和自然关闭。provider注册标记不当作就绪，真实caller成功才通过。负向配置可选，接受上述四项及 `hostname-mismatch`；必须预先在受限环境准备，工具不生成秘密变体或替换broker证书。未提供的场景保留not-executed。

若确需断开/恢复测试，在settings显式添加 `fault` 对象，四键为 `context`、`containerId`（完整64位ID）、`composeProject`、`composeService`。工具要求本机Docker endpoint、ID/Compose标签匹配、容器已运行且未暂停，才允许pause；finally恢复同一ID，失败报告提示人工处理。不会启动/初始化/删除容器，禁止把共享服务作为目标。恢复后使用同一个caller发起最多三次不同的新查询，每次都是显式新调用，不是业务自动重试。

报告逐项区分passed/failed/cancelled/not-executed，包含角色、蓝图/来源与用户文件摘要、配置引用、命令、PID、退出码和脱敏日志。成功0、失败1、参数/已有证据目录2，Ctrl+C取消完成清理后130；恢复或清理失败返回1。成功只表示所选场景，不把未提供的负向/故障项算作通过。构建、Maven在线/离线与缓存未由此入口执行，须保留单独日志；Docker inspect正文不写报告以免暴露容器环境。操作系统强杀不能保证报告或清理。

详见[S6迁移与验证](../../docs/migrations/20261031-rpc-acceptance-entry.zh-CN.md)。S4旧脚本继续作为历史证据；本入口不自动复现其修改broker证书的副作用。

### 账号/房间组合的生成交付补全（2026-10-28）

两个现有组合输出匹配的 SLF4J API/simple 1.7.36、stderr 诊断配置及可追踪的运行依赖；组合根与接入层关闭具备幂等和逐资源失败聚合。运行时业务契约不变。迁移见 [说明](../../docs/migrations/20261028-account-room-generation-completion.zh-CN.md)。

从 prototype-infrastructure 目录运行 `dart run tool/run_account_acceptance.dart --settings <settings.json> <new-evidence-directory>`；入口启动真实LoginServer与PrototypeServer，检查EOF自然关闭及端口释放。先按产物README完成构建和runtime依赖复制，账号验收TTL明确为8–30秒；设置仅引用工程外受限材料及精确Redis故障文件，角色环境先按白名单筛选，不继承无关provider秘密。钱包专项使用同样的`--settings`格式但拒绝Redis故障字段。当前持久结算准入修复及匹配最终验收进度见plan026，不能用早期九轮代表后续源码。

### S7 认证RPC的第三方诊断

新RPC工程通过既有生成贡献固定SLF4J API/simple 1.7.36，默认WARN写stderr；配置与两个runtime坐标记入rpc-implementation，受管资源为src/main/resources/simplelogger.properties。原源码闭包及QueryService/认证/期限/未知结果/关闭不变。默认不dump Kafka配置，原QUERY_FAILED ZERO-RPC-*仍是应用错误标记，库诊断不自动提供框架TraceId。

验收工具在两端manifest均声明诊断时检查原始子进程输出无NOP/多binding/配置dump，raw秘密检查在保存日志脱敏前执行。旧产物的新检查保持未执行。simple不是脱敏器；用户覆盖级别/实现后须重新核对，不能从默认WARN实测推导DEBUG/TRACE安全。升级、依赖冲突及切换边界见[S7迁移](../../docs/migrations/20261031-rpc-diagnostic-logging.zh-CN.md)。

## S8 CSV启动配置与JVM监控（2026-10-31）

Flutter需求页“启动配置与本机监控”支持显式选择仅CSV、仅监控和无GM组合。CLI在packages/prototype-infrastructure执行 `dart run tool/generate_config_monitor.dart <repository> <output> <config-schema.json> <monitor-schema.json>`；独立工程入口ConfigMonitorMain，先CSV后监控，ready为配置已加载且采样新鲜。新组合有quality，原独立profile不增加quality。运行、扩展、严格拒绝与迁移见[指南](../../docs/guides/config-monitor-generation.zh-CN.md)和[plan008](../../plans/plan008-CSV启动配置与JVM监控无GM组合.md)。

## 基础能力专项验收（2026-10-31）

先按生成README构建并复制依赖，再在packages/prototype-infrastructure执行 `dart run tool/run_foundation_acceptance.dart <generated-directory> <new-evidence-directory> [timeout-seconds]`，支持独立CSV、独立monitor和无GM组合。只读前置检查、真实HTTP/关闭/失败与脱敏报告；不代替构建，无效/取消均非成功。见[专项指南](../../docs/guides/foundation-acceptance.zh-CN.md)。


## 本机验证的并行度

统一脚本可显式传 `./tools/prototype-builder/scripts/verify.ps1 -TestConcurrency 2 -EvidenceDirectory <directory>`。
未传保持Dart/Flutter默认并行度；仅控制测试进程数量，全部测试、原时限、分析和quality门槛保持。summary.json记录所用值，0表示使用默认值。
大批真实写盘/再生成测试出现磁盘争用时，可用明确的并行度复验；失败或中断日志须保留，不能把降并行后的结果描述为默认并行度已通过。
