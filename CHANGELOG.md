# Changelog

## 未发布

工作台支持下拉选择常用字段与地址，选择后仍可修改。契约可追加分页参数、处理结果和事件信息，也可自定义字段名并选择类型。设计端口可以直接关联已有契约。使用方法见[常用选项与自定义输入](docs/migrations/20261214-builder-workbench.zh-CN.md#常用选项与自定义输入)。

工作台浅色和深色主题增强了输入框、按钮和选中项的对比度。快速开局、画板编辑和需求窗口会标出“待填写”“待选择”，部分长表单把保存错误固定在按钮上方。旧蓝图可直接使用，详见[输入与操作提示](docs/migrations/20261214-builder-workbench.zh-CN.md#输入与操作提示)。

工作台顶部常驻“架构画板”主按钮。数据库、缓存、消息集群、网关等组件采用不同的轮廓，缩小后仍可区分。阶段导航、蓝图概览和画板属性栏可以收起、拖动调宽或双击分隔线恢复。编辑需要输入时，属性栏会自动展开。详见[画板入口与面板操作](docs/migrations/20261214-builder-workbench.zh-CN.md#画板入口与面板操作)。

架构画板支持按 F2 快速编辑服务与可配置组件。右键菜单可按职责打开配置，属性栏可查找关联、定位问题和查看修复建议。快速开局增加浏览器协作、跨端创作和网页网关三个起点，预览时可以修改服务名和接入方式。详见[节点快改与场景预设](docs/migrations/20261214-builder-workbench.zh-CN.md#节点快改与场景预设)。

架构画板可以批量选择查找结果，将节点排成一行、一列或网格。在选区中查看单个节点、移出误选项都能保留其余选择。整理位置后按 Ctrl+Z 可整组撤销，详见[批量选择与整理](docs/migrations/20261214-builder-workbench.zh-CN.md#批量选择与整理)。

架构画板支持按完整 ID 定位、方向键微调和一键切回全图。大图缩小时突出选中对象和相邻连线，放大时按视口加载卡片和标签。旧蓝图无需转换，详见[画板操作与迁移](docs/migrations/20261214-builder-workbench.zh-CN.md#大图编辑与定位)。

服务工程写入前可以按服务、模块、参数名和路径筛选变更。确认时会核对预览版本，避免覆盖预览后由其他窗口生成的新版本。命令行可选用 `--expect-preview`，详见[0.x 迁移说明](docs/migrations/20261214-builder-workbench.zh-CN.md#来源审查与写入)。

架构工作台可在切换设计或退出前保存草稿，支持收起导航和属性面板。服务生成增加来源状态、写入预览、运行材料清单和双缓存自检。旧蓝图与已有工程的处理见[0.x 迁移说明](docs/migrations/20261214-builder-workbench.zh-CN.md)。

生成工程会保留源码依赖的可选标记和排除规则。Java 脚手架升级会保留用户归属，回滚前先检查整批文件。另修复了运行时重复启动、网络关闭、缓存重复加载和 Kafka RPC 迟到响应等问题，减少了分页、健康采样和发现通知的开销。升级步骤和复验方法见[0.x 迁移说明](docs/migrations/20261213-scaffold-runtime-review.zh-CN.md)。

原生协议缓冲区改用可选 JNA，WebSocket 慢读端写超时会直接关闭连接。升级步骤见[0.x 迁移说明](docs/migrations/20261211-native-buffer.zh-CN.md)。

## v0.2.0 · 2026-12-11

提供 Windows x64 架构画板便携包和配套源码。首次使用、源码目录迁移与旧工程升级见[发行迁移说明](docs/migrations/20261211-builder-release.zh-CN.md)。

- 补齐框架子模块的接入入口，修复缓存加载失败时等待方挂起、JSON 编解码悄悄替换非法文本及 BOM 遗漏适配器版本的问题。[逐模块接入审核迁移说明](docs/migrations/20261202-module-integration-audit.zh-CN.md)

- 修复生成回滚时备份碰撞、配置订阅与截止时间、缓存与耐久状态、网络请求身份、RPC 超时和服务发现通知等问题。依赖旧行为的应用请核对[审核修复迁移说明](docs/migrations/20261202-project-audit.zh-CN.md)。

- 新建 HTTPS POST 直连时可选择接收方已有只读操作。画板与 CLI 回放共享端口选择和请求绑定校验。[0.x 迁移与回放示例](docs/migrations/20261202-https-operation-selection.zh-CN.md)

- plan029 增加接收端操作选择、蓝图启动默认方案、按进程生成 Dockerfile 和按资源生成本地 Compose。画板增加语义连线、聚合、筛选、尺寸及节点菜单。见 [0.x 迁移说明](docs/migrations/20261201-prototype-builder-generation-quality.zh-CN.md)。
- plan028 改善生成工具开局、画板命中、实例参数和审查定位，新增本地双缓存示例及本机主题偏好。初次来源审查支持已准入的 v1 服务蓝图。Windows 启动器使用独立 UI 线程，缩短大画板选择后的帧调度等待。见 [0.x 迁移说明](docs/migrations/20261201-prototype-builder-interaction.zh-CN.md)。

- plan027 R2dd 在高 DPI 下按显示器工作区设置 Windows 工作台的初始窗口位置和尺寸。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-30-r2dd-高-dpi-下的初始窗口)。

- plan027 R2cz 切换画板、进入审查及打开其他蓝图前，检查新建和编辑中的关系。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-30-r2cz-离开画板前确认未提交的关系)。

- plan027 R2cy 在保存草稿或导出蓝图前检查画板关系编辑状态，提示用户就地提交、还原或取消。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-30-r2cy-保存前提交关系设置)。

- plan027 R2cx 进入新建的空白画板时初始化 v2，直接添加框架模块。既有草稿与旧工作台按原流程使用。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2cx-空白草稿直接添加模块)。

- plan027 R2cv 在画板和正式 CLI 展示已回滚或需人工恢复的结果。CLI 提供可选的 `writeRecovery` 和 `recoveryMessage`。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2cv-查看生成失败后的恢复结果)。

- plan027 R2cu 修复备份或安装移动已完成又报错时的原位生成回滚。无法确认时保留备份与暂存，已有蓝图与工程归属清单可直接使用。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2cu-生成移动报错后的恢复)。

- plan027 R2ct 在工作台和 CLI 另存前按 4 MiB UTF-8 读取边界核对实际字节数，超限时保留原件和目标。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2ct-蓝图另存遵守读取上限)。
- plan027 R2cs 串行处理工作台的文件选择，避免导入、导出、重审和生成发起并行选择。取消、失败或完成后可以重试。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2cs-工作台依次处理文件选择)。
- plan027 R2cp 补齐在线本地文件 CSV 热刷新工程的生成质量测试，覆盖按职责准备、错误包拒绝和恢复及关闭后的刷新准入。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2cp-补齐在线-csv-热刷新工程的质量测试)。
- plan027 R2cd 修复签名 HTTP 与外部 HTTP(S) 混合装配的重复端口键。正式报告和独立 Java 工程使用各自监听配置。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2cd-分开配置外部-web-与签名-http-监听)。
- plan027 R2cc 支持在画板和 CLI 显式登记两个外部客户端间的参考图关系，保存原始箭头、端点、方向及来源摘要。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2cc-登记外部客户端的参考关系)。
- plan027 R2cb 支持为已有 CSV 热刷新模块显式选择 Nacos 3 配置来源，运行时按所选配置和外部令牌整包读取与刷新。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2cb-为-csv-热刷新选择-nacos-配置来源)。
- plan027 R2ca 支持在画板和 CLI 显式登记无连线绑定的参考图图例，保留来源摘要和运行装配。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2ca-显式登记参考图图例)。
- plan027 R2by 支持画板与 CLI 选择 ClickHouse 只读视图，生成按职责借用的参数化查询和工程外凭据接线。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2by-为职责配置-clickhouse-只读视图)。
- plan027 R2bx 支持从已登记端口的职责外框选择同职责的另一端口，保留旧箭头，并为已选 Prometheus 观察入口生成实际 HTTP 质量测试。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2bx-从已登记的职责外框选择另一端口)。
- plan027 R2bw 支持从画板和 CLI 配置类型化外部 HTTP/HTTPS，只读操作按指定方法、路径和职责身份接入 Java 工程。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2bw-配置外部-http-和-https-入口)。
- plan027 R2bv 支持 CLI 预览及回放外部节点移除。画板与 CLI 共用引用保护及影响摘要。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2bv-预览及回放外部节点移除)。
- plan027 R2bu 支持将参考图的职责外框显式对应到已选职责，再从真实箭头锚点选择该职责的模块端口。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2bu-从职责外框选择模块端口)。
- plan027 R2bt 补齐 CLI 外部节点创建及显示配置。画板与 CLI 分配外部节点标识时避开现有模块、端口和引用。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2bt-回放外部节点创建与配置)。
- plan027 R2bs 支持将所选职责的 Nacos 发现模块连接到外部节点。生成工程启动前比对发现材料的地址和命名空间。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2bs-为-nacos-发现模块选择发布节点)。
- plan027 R2br 支持在画板和 CLI 登记与既有关系起止端口、方向和中介一致的两段原图路径。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2br-登记两段中介路径)。
- plan027 R2bq 支持在 PostgreSQL 资源访问关系选择独立表，沿用节点地址与数据库。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2bq-为-postgresql-关系选择独立表)。
- plan027 R2bp 支持在画板和 CLI 将原图箭头登记到端口及方向一致的既有关系。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2bp-将原图箭头登记到既有关系)。
- plan027 R2bo 允许从画板及 CLI 重新审查已有的租约目录和 Nacos 直连绑定，保留被改写或重复绑定的拒绝。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-29-r2bo-已审查的目录绑定可再次审查)。
- plan027 R2bn 支持预览职责迁移前后的运行进程、关系和有效参数，画板和 CLI 沿用相同规则。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-28-r2bn-职责迁移到运行进程)。
- plan027 R2bd 在画板、生成准入及来源审查内复用同一次服务装配，缩短大图语义规划。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2bd-复用服务装配结果)。
- plan027 R2bc 支持在画板与 CLI 把旧 HTTPS POST 只读关系迁移成类型化端口，保留直接返回、TLS 配置、材料和期限。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2bc-迁移旧-https-post)。
- plan027 R2bb 支持在画板与 CLI 显式迁移旧 Kafka 权威状态关系。提交沿用原租约选路，查询沿用只读收据和原数据。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2bb-迁移旧-kafka-权威状态关系)。
- plan027 R2ba 修复生成的 gRPC 端点把空闲断网连接算作业务排空失败的问题。保留在途响应及实际业务超期报告。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2ba-grpc-直连排空)。
- plan027 R2az 在画板和 CLI 将旧同进程权威状态关系拆为类型化提交与原结果查询，沿用归属及持久收据。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2az-迁移旧权威状态关系)。
- plan027 R2ay 在画板和 CLI 支持旧 gRPC h2c/TLS 一元只读关系转类型化端口，旧回环 HTTP GET 保留原方法。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2ay-迁移旧一元-grpc)。
- plan027 R2ax 接入旧回环 HTTP 只读关系的类型化迁移和直接返回约束。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2ax-迁移回环-http-直接返回)。
- plan027 R2aw 在类型化 Kafka 请求和旧只读关系迁移中保留 Nacos 发现及有界重试。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2aw-迁移-kafka-发现与安全重试)。
- plan027 R2av 将固定 Kafka 旧只读调用纳入共享类型化端口迁移。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2av-将固定-kafka-旧调用迁移为类型化端口)。
- plan027 R2au 支持将旧 Nacos 发现职责开关迁移为模块实例，保留原发现材料、发布端点和 Kafka 选路。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2au-将旧-nacos-发现迁移到模块实例)。
- plan027 R2at 支持预览并确认迁移旧 OTLP 职责开关，装配报告记录新模块的职责和配置前缀。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-27-r2at-将旧-otlp-出口迁移到模块实例)。
- plan027 R2ap 为大图编辑倍率下的连线增加按物理像素预算分配的双轴绘制余量，降低首次平移的光栅开销和峰值内存。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-15-r2ap-大图连线绘制范围)。
- plan027 R2ao 支持复制和导入子图时保留纯本地职责间的只读同进程请求，预览展示副本职责、操作契约、执行方式和期限。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-15-r2ao-复制子图的同进程请求)。
- plan027 R2an 为本地缓存加入画板模块属性和 CLI 批量配置，可跨职责选择缓存，预览有效值与来源，并按字段设置或恢复继承。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-15-r2an-批量配置本地缓存)。
- plan027 R2am 支持在模块属性和 CLI 预览并移动规划模块或本地缓存的职责归属。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-15-r2am-移动模块归属)。
- plan027 R2al 修正复制或导入后视口只显示部分结果的问题，自动定位副本及内部关系。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-15-r2al-子图视口定位)。
- plan027 R2ak 支持在画板及 CLI 从另一份蓝图导入选中职责，预览 ID、协议归属和有效配置。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-15-r2ak-跨蓝图导入子图)。
- plan027 R2aj 支持复制职责内部已装配的本地缓存借用关系，预览副本关系、目标缓存和归属。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-14-r2aj-复制本地缓存借用关系)。
- plan027 R2ai 增加子图复制的 CLI 预览和确认，输出新 ID、引用影响和配置来源。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-14-r2ai-子图复制命令行)。
- plan027 R2ah 支持复制独立本地缓存模块，预览副本的启动参数及来源链。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-14-r2ah-复制独立本地缓存模块)。
- plan027 R2ag 支持在同一画板预览并复制职责子图，显示新 ID、断开的关系和继续引用的契约。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-r2ag-画板子图复制)。
- plan027 R2af 支持固定一个或多个节点的位置，自动排布保留固定坐标。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-r2af-固定节点和自动排布)。
- plan027 R2ae 支持消费端口拉线到空白处创建目标职责草稿。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-r2ae-端口拉线创建目标草稿)。
- plan027 R2ad 支持从重叠位置选中不同端点的逻辑关系，复用画板查找。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-r2ad-画板重叠关系点选)。
- plan027 R2ac 为逻辑画板增加拖动吸附，支持单节点和多选整体对齐。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-r2ac-画板节点拖动吸附)。
- plan027 R2ab 为逻辑画板增加可展开的小地图，支持用指针和方向键定位视口。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-r2ab-画板小地图导航)。

- plan027 R2z 降低画板选中和拖动大图时的属性栏装配开销。旧版能力分配预览在对应面板打开时计算。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-r2z-画板属性栏装配开销)。

- plan027 R2aa 支持在逻辑画板聚焦时按 Delete 删除选中的服务、可编辑外部节点或关系，沿用引用校验和撤销。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-r2aa-画板键盘删除)。

- plan027 A12 支持将含已识别只读 Kafka 调用的 v1 自定义服务预览升级为 v2。缺少 Kafka 节点时，可显式添加节点并保留原调用契约。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-a12-旧只读-kafka-蓝图升级)。

- plan027 R5n 支持在自定义租约目录下为无状态 TCP 只读关系配置副本组，按有效成员选路，并在签名中绑定成员与进程代际。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-r5n-租约目录无状态副本)。

- plan027 R4q 支持职责模块整包校验并刷新 CSV 配置。业务扩展按版本申请刷新，旧快照可继续读取。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-r4q-职责-csv-配置热重载)。

- plan027 R4p 支持职责模块显式选择 Quartz UTC 调度，通过业务工厂绑定异步动作并按模块预算排空。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-r4p-quartz-调度模块)。

- plan027 R4o 支持经 TLS TCP 读取采集模块的 ClickHouse 日志。关系显式配置授权主体、页长、查询期限与并发预算，部署使用独立只读账号。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-r4o-已采集日志读取)。

- plan027 R4l 支持从本地日志模块显式配置 Kafka 日志出口，使用工程外材料和有界发送队列。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-13-r4l-kafka-日志出口)。

- plan027 R2w 在架构画板显示已配置的 Prometheus HTTP 观察关系，并说明回环自动端口的分配时点。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r2w-指标观察的画板标注)。

- plan027 R4k 支持原图箭头选择已映射节点的具体端口，并按指标模块接入授权的 Prometheus 回环读取。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r4k-指标观察关系)。

- plan027 R3af 支持在参考图箭头映射中显式选择客户端监听入口，并在画板预览关系与端口。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3af-参考图客户端入口)。

- plan027 R3ac 支持模块端口发送和接收同进程及 Kafka 类型化单向消息。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3ac-模块端口的单向消息)。

- plan027 R3ab 支持模块请求端口绑定权威状态域的提交与原意图收据，覆盖同进程和 Kafka。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3ab-模块端口的权威状态请求)。

- plan027 R3aa 支持模块请求端口通过 Kafka 完成异步类型化只读调用，使用所属职责的 Kafka 预算。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3aa-模块端口的-kafka-只读请求)。

- plan027 R3z 支持模块请求端口通过自定义租约目录完成异步 TCP 只读调用。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3z-模块端口的自定义租约目录)。

- plan027 R3y 支持模块请求端口通过静态或 Nacos 目录选中无状态副本。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3y-模块端口的目录选路)。

- plan027 R3x 支持同一进程中不同职责的类型化模块请求。纯本地职责支持异步调用和受控同步等待，在线职责支持同进程异步调用。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3x-同进程模块请求端口)。

- plan027 R3w 支持模块端口间的 HTTPS 和 gRPC TLS 类型化异步只读请求。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3w-模块-https-和-grpc-tls-请求端口)。

- plan027 R2v 在画板横竖排切换时保留缩放、平移和节点选中。见 [0.x 说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r2v-画板窗口布局)。

- plan027 R3v 支持模块端口间的固定回环 gRPC h2c 类型化异步只读请求。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3v-模块-grpc-h2c-请求端口)。

- plan027 R3u 支持模块端口间的固定回环 WebSocket 类型化异步只读请求。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3u-模块-websocket-请求端口)。

- plan027 R3t 支持静态与 Nacos 无状态副本按稳定成员 ID 应用网络启动预算。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3t-副本成员网络预算)。

- plan027 R3s 支持为运行进程选择显式环境，并预览和配置该环境的网络启动预算。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3s-环境网络预算)。

- plan027 R2s 修复边标签因卡片移动而避让时的引线重绘。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r2s-边标签引线重绘)。

- plan027 R3r 支持在画板进程属性和 CLI 配置所属网络职责的在途上限与排空期限。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3r-进程网络预算)。

- plan027 R3q 在 schema 2.0.0 中诊断无网络职责消费的显式网络参数。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3q-显式网络参数准入)。

- plan027 R3p 支持模块持有固定 HTTP 和 TCP 类型化请求端口，按稳定端口 ID 绑定处理器。CLI 回放回执列出请求端口模块声明。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-12-r3p-模块请求端口)。

- plan027 R2q 对大图连线按原顺序分块绘制，复用未移动分块的绘制结果。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r2q-大图连线绘制复用)。

- plan027 R4j 支持在线职责持有进程内 Actor、启动配置、日志和指标模块，生成测试按所选部署进程验证。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r4j-在线职责的进程内模块)。

- plan027 R5m 为直连和同进程通信接通独立追踪，支持有界内存快照与可选本机 OTLP。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r5m-直连和同进程追踪)。

- plan027 R5l 接通 Kafka 单向和发布订阅的生产、消费 span，使用签名信封传递父上下文。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r5l-kafka-单向消息追踪)。

- plan027 R7d 的文字提议接入类型化操作、消息载荷、端口和关系声明，与 CLI 共用校验。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r7d-文字提议中的类型化端口)。

- plan027 R5k 为静态和 Nacos 无状态副本组接通显式成员权重、零权重停用和加权调度。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r5k-无状态副本成员权重)。

- plan027 R7c 支持可选本机文字辅助及离线响应重放，接受前校验建议与原文行号。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r7c-本机文字辅助)。

- plan027 R7b 支持从 Excalidraw 预览并接受显式对象、端口和关系映射，保留来源摘要。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r7b-参考图显式映射)。

- plan027 R7a 支持从明确的结构描述预览并接受架构提议，画板和 CLI 共用编辑事务。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r7a-结构描述提议)。

- plan027 R6d 为选用迁移的生成工程提供类型化 Java dry-run 和显式用户规则。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r6d-生成工程迁移预览规则)。

- plan027 R6b 增加只读作用域迁移预览，核对持久身份、路由版本、检查点及用户规则引用。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r6b-作用域迁移预览)。

- plan027 R6a 为新增 PostgreSQL 权威状态域提供显式的平行数据命名空间。作用域持久身份用于租约、路由、状态和收据。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r6a-平行数据命名空间)。

- plan027 R5j 接通显式 Kafka 类型化权威状态提交与 PostgreSQL 独立只读收据。提交按当前 owner 代际和原栅栏路由。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r5j-跨进程类型化权威状态)。

- plan027 R5i 支持同进程类型化端口绑定权威状态域。提交和原结果查询复用持久收据与原权威栅栏，状态规则由用户在业务工厂注册。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r5i-类型化权威状态调用)。

- plan027 R5h 支持显式配置固定与静态目录的类型化 TCP 只读重试。发送方在原总期限内管理每次尝试和退避，静态组可在下次尝试时选择下一成员。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r5h-显式只读重试)。

- plan027 R5g 支持 Nacos 目录的无状态副本组。调用按声明成员顺序轮询当前健康快照，签名同时绑定成员、端口和进程代际。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r5g-nacos-无状态副本)。

- plan027 R5f 支持为类型化异步回环 TCP 关系设置实际在途上限、令牌限流和传输故障熔断。各关系独立治理，继续受发起职责总预算约束。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r5f-有向调用的关系治理)。

- plan027 R5e 为自定义租约目录增加有界快照等待和发布者显式刷新。调用方可取消实际网络等待，接收方的刷新与心跳共用租约顺序和在途工作。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r5e-租约目录等待与刷新)。

- plan027 R5d 支持自定义租约目录。接收职责在就绪后注册，按原租约续租，并在目录重启后重新注册。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r5d-自定义租约目录)。

- plan027 R5c 支持类型化回环 TCP 关系显式使用 Nacos 目录。请求签名绑定实际接收端口与进程代际。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r5c-显式-nacos-直连目录)。

- plan027 R5b 支持静态目录的无状态副本组。调用按成员顺序轮询，签名绑定目标成员和实际端口。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r5b-静态无状态副本组)。

- plan027 R5a 支持异步回环 TCP 的静态发现。调用职责从外部清单取得目标地址，固定直连继续由现有端口设置驱动。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r5a-静态目录)。

- plan027 R2l 在职责和审查摘要显示已声明的模块实例，并标记规划中的模块。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r2l-职责模块摘要)。

- plan027 R4i 支持本地强类型 CSV 启动表。各模块独立读取外部目录，业务工厂借用已验证的不可变表快照。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r4i-类型化-csv-启动表)。

- plan027 R2j 对密集画布的节点和标签按原顺序分组重绘，降低拖动和缩放的 UI 阶段耗时。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r2j-大图绘制分块)。

- plan027 R4h 支持本地结构化日志。业务可按职责借用日志管线，保留经过安全处理的有界历史。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r4h-本地结构化日志)。

- plan027 R4g 支持本地指标模块，业务可按职责借用注册表并独立保留有界样本历史。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r4g-本地指标注册表)。

- plan027 R4f 支持本地启动配置。业务工厂可借用本职责的不可变配置快照，文件由部署方提供。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r4f-本地启动配置)。

- plan027 R4e 支持本地周期维护任务，业务工厂可显式绑定异步动作并使用独立触发及排空预算。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r4e-本地周期维护任务)。

- plan027 R4d 支持显式本地 Actor 执行域，并增加 `ExecutorActorScheduler.closeAndDrain()` 供组合根等待实际处理。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r4d-可选本地-actor-执行域)。

- plan027 R4c 支持 MongoDB Repository 模块。可通过相同模块 ID 和 `resources.repository(moduleId)` 替换存储实现。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r4c-mongodb-repository-模块)。

- plan027 R4b 支持通过资源端口绑定 PostgreSQL Repository 模块。所选模块使用独立有界连接池及部署方预建表。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r4b-postgresql-repository-模块)。

- plan027 R4a 支持显式 Redis 缓存模块和后端端口绑定。生成工程按模块装配独立键空间、TTL、连接和排空预算。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r4a-redis-缓存模块)。

- plan027 R3o 支持显式 Kafka 发布订阅。每个发布端口使用一个共享主题和一次生产确认，各订阅关系使用独立消费组及实际处理预算。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r3o-kafka-发布订阅)。

- plan027 R3n 增加显式 Kafka 单向消息绑定，区分生产确认、目标实际处理和消费提交。部署者预建消息主题，运行装配无需回复主题。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r3n-kafka-类型化单向消息)。

- plan027 R3m 支持同机跨进程 WebSocket 类型化只读请求。独立监听使用有界的签名二进制消息，并保留目标实际工作预算与排空。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r3m-同机服务间-websocket-请求)。

- plan027 R3l 支持同机跨进程 TCP 类型化只读请求。服务间监听使用独立配置，并沿用直连签名与排空。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-11-r3l-同机服务间-tcp-请求)。

- plan027 R3k 支持通过同一发布端口向多个同进程订阅端口投递类型化载荷，逐条报告受理并分别跟踪实际处理。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-10-r3k-同进程类型化发布订阅)。

- plan027 R3j 增加独立版本化载荷和同进程异步单向消息绑定。生成的发送接口区分执行器受理与目标实际完成。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-10-r3j-同进程类型化单向消息)。

- plan027 R2h 缩短大图的布局提交 UI 帧。位置未变的连线可复用路径，标签仍按当前布局重新避让。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-10-r2h-画板布局提交)。

- plan027 R3i 支持在外部客户端与服务的端口关系上显式绑定类型化 TCP/WebSocket 入口。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-10-r3i-类型化-tcpwebsocket-入口)。

- plan027 R3h 将类型化只读请求接入 Kafka RPC，通过端口关系引用显式 broker。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-10-r3h-类型化-kafka-rpc)。

- plan027 R3g 将类型化只读请求接入 gRPC h2c 和 TLS 一元调用。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-10-r3g-类型化-grpc-一元调用)。

- plan027 R3f 将类型化只读请求接入 HTTPS POST，并支持已审查直连关系在改动后重新审查来源。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-10-r3f-类型化-https-post)。

- plan027 R3e 可将同一职责的消费端口绑定到本地缓存模块，业务工厂按稳定关系 ID 借用该实例。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-10-r3e-本地缓存模块的资源端口)。

- plan027 R3d 可为两个纯本地职责之间的同进程只读关系选择受控同步等待，生成有期限且保留中断语义的类型化客户端。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-10-r3d-纯本地职责的受控同步等待)。

- plan027 R3c 支持两个纯本地职责通过类型化端口关系异步请求。为参与职责生成本地异步入口、期限、在途预算及排空。见 [0.x 迁移说明](docs/prototype/generation-contract.zh-CN.md#2026-11-10-r3c-纯本地职责的同进程异步请求)。

- plan027 R2 的 v2 蓝图可保存内部设计端口和定向关系。画板支持端口拖线、并行关系及折叠后的容器锚点。未绑定运行实现时，生成会定位到具体端口或关系。见 [0.x 迁移说明](docs/migrations/20261110-design-ports.zh-CN.md)。

- M24 Windows 工作台在首帧显示与首次前置时按初始尺寸刷新，移除启动阶段的临时缩放和恢复计时器。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md#启动窗口尺寸m24)。

- M26 实际监听启动失败时，生成工程报告服务、协议、生效地址和覆盖键，保留原始异常原因。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md#实际监听启动失败的定位m26)。

- M26 生效启动配置会预检当前进程的固定监听。冲突报告双方端口键及可覆盖的地址键，画板可复制直连监听覆盖键。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md#生效监听的启动冲突预检m26)。

- M26 跨节点 HTTPS 与 gRPC TLS 的启动覆盖沿用画板非回环规则。启动在读材料和绑定端口前指出具体配置键，共用同一接收端的关系采用同一约束。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md#跨节点直连的启动覆盖m26)。

- M26 HTTPS 与 gRPC TLS 直连统一 IPv6 的有效写法。等价地址可共用监听，启动覆盖也使用统一地址完成签名和建连。画板提示 IPv6 与端口分开填写。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md#ipv6-直连与启动覆盖m26)。

- M26 组合审查可显式复用当前设计上次成功使用的源码和实际输出目录。复用重新审查当前设计及来源，要求运行工程的归属清单仍在。另选目录和计划资料包独立。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md#复用上次运行工程目录m26)。

- M26 直连接口按规划和运行展示请求选项。运行态提供 HTTP GET/POST 和一元 gRPC，保留并提示旧值，参数化路径可在规划中保存。TLS 业务契约与装配报告使用同一路由标识。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M26 共享监听、重复直连路由和固定端口冲突按组显示。画板可对照涉及的请求和监听，并直接打开另一条关系或入口修复。CLI 阻断回执提供相关对象 ID。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M26 支持在既有只读关系上原位切换 HTTP、gRPC、Kafka 和同进程方式。画板增加同一对服务器的关系目录，按实际协议、方法、路径和方向定位。标签分行显示，常见的跨组重叠会自动错开。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M26 可从接口或业务连线右键新建反向关系。普通只读关系可选择接收方处理后直接返回，框架会在该请求内拒绝继续调用。并行直连接收端的地址和端口可一次同步及撤销。进入画板或打开关系编辑时会收起旧提示，避免遮挡保存按钮。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M26 画板的 HTTPS 与 gRPC TLS 关系可装配为跨进程只读调用。右键可配置监听地址、调用目标和端口，并行关系可沿用接收端设置。静态多节点直连纳入生成审查。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M26 画板可将 HTTP GET/POST 和 gRPC h2c 一元关系显式装配为同机双进程只读调用。接收端口、方法、操作和两端签名材料随关系生成。新增协议按需引入，旧接口规划继续由准入定位。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M26 画板增加 HTTP/HTTPS 与 gRPC 直连规划、连线右键编辑、交换方向和按 ID 搜索。关系提交保留稳定 ID，循环诊断定位实际参与关系。布局变化复用装配和准入结果。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M26 画板的 Kafka RPC 需要绑定独立 Kafka 组件。发送和接收分别显示，同节点对的多条关系各自拥有名称、端口和操作契约。生成前检查组件引用，启动前验证明确配置的 Broker 地址。服务间 HTTP 接口规划支持方法、路径和两端材料别名。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M01/M26 工作台改为框架运行边界和 12 个可编辑的运行起点，画板支持原位插入、配置外部组件与规划连线。服务参数诊断按所属服务定位。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M25 生成工程的 `quality` profile 支持中文工作目录。覆盖代理和数据使用相对路径，每次构建核对本次执行数据，缺失时失败。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M17 生成的监听与发现共用数字地址解析，支持合法 IPv6 混写并拒绝带前导零的 IPv4 段。蓝图准入、独立配置与再生已复核。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M25 Windows 打包支持从中文源码目录使用独立的 ASCII 暂存路径，并可从缓存恢复锁定依赖。已有暂存目录及交付产物会被拒绝覆盖。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M19 OTLP 时间戳按原无符号纳秒范围生成十进制字符串，减少编码分配。请求字节、时间边界和独立工程来源升级均已复核。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M26 私有用户数据域缺失时，画板定位负责模块并显示原修复按钮。由画板进入的审查也回到同一侧栏，五阶段表单保留原定位方式。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M19 有界追踪导出在收到已成功的原生 JDK 阶段时直接归还名额，仍返回独立的完成观察。模块、有限负载和仓库外来源升级已复验。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M13 六能力验收工具按受管 README 重写和已移除模块文件分别核对冲突类型。对应验证见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M26 画板中的端点问题会显示负责服务器并展开侧栏里对应的 TCP 或 WebSocket 编辑块。旧蓝图用法、双入口运行和再生证据见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M26 从画板问题列表定位端点或数据域时，属性栏保留具体对象，画板显示并选中负责服务。Windows 原版对照、实际生成和再生复验见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M08 生成服务对订阅槽额度明确返回 `SUBSCRIPTION_LIMIT`。回环 TCP、WebSocket 的写期限、真实关闭与重订阅验证见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M01 表单、画板和导出契约按服务运行位置说明能力。本地快照、内存数据和单主体关系约束进入共享契约。旧蓝图再生和显式断言处理见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M02 为缺少私有用户数据域提供专用诊断和原添加按钮定位。重复域继续阻断并指向数据域详情。诊断消费见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M01/M05 离线生成工程的 README 对应 `--local`、本地业务入口和实际选中的能力。Windows 空白生成、仓库外运行、用户扩展及再生保护已验证。既有项目升级见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M15 已结算的 RPC 调用先归还逻辑名额和定时器再通知调用方。用原代理串联复现旧拒绝，回归保留实际提交、取消和总期限责任。调用方语义见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M21 二进制帧编解码固定内部 `ZRO1` 字节，公开帧头副本可供独立修改。旧字节、仓库外默认与用户 TCP 入口及再生已复验。兼容字段和新调用入口见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M16 画板和职责表单区分服务运行进程、详细部署与实例组。移动服务仅改写运行进程归属，保留已有规划与审查定位。Windows 导出核对和 11 个独立样本的生成字节对照见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M21 Java 脚手架显式迁移复用工程锁，本地启动器在监听器停止报错后仍清理运行时并保留原错误。实际旧路径复现、定向测试和 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M20 来源重审和正式生成按实际读取字节执行单文件和单快照预算，文件增长越界在写入前拒绝。三个真实来源清单和读取耗时对照见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M23 桌面和 CLI 共用本地输出目录的独占锁。旧清单可继续使用，首次通过校验后建立空锁文件。双进程冲突及旧清单复验见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- 已生成的通用 OTLP 服务可按原绑定规则显式重审来源，继续核对角色、模块、模板和文件声明。 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)

- Redis 文档的集合目录与单项 CAS 由同一 Lua 脚本维护，提前检查类型和权限。仓库外默认与用户扩展、实际 ACL 拒绝和 Redis 8.4.4 重启恢复已验证。部署账户和现有 7.x AOF 环境的注意事项见 [Redis 0.x 迁移说明](docs/migrations/20261024-generic-redis-data-domain.zh-CN.md)。

- M17 可为通用 Kafka 只读连线显式选择 Nacos 实例轮询。独占请求主题在真实消费分区就绪后发布，停止时等待已接纳回复提交。仓库外真实路由、分区拒绝、摘除和恢复已有证据，见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M18 生成的通用 Kafka 调用暴露调用方名额不足的局部拒绝码。真实暂停 Kafka 验证有界运输、业务显式拒绝、原请求查询责任、本地业务和原进程恢复。仓库外质量、用户扩展及再生通过，见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- 缓存回源名额跟踪到实际 loader 完成。等待超时或取消后，未完成回源仍受原容量约束，迟到结果不回填。仓库外容量 1 探针、默认与用户 TCP 扩展和再生通过。调用方迁移见[本轮说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M19 通用 Kafka 服务可按角色选用本机 OTLP/HTTP Collector。CLI 和 Windows 的仓库外双 JVM 验证了签名父子链、真实导出、用户扩展和再生。Collector 停止时继续返回原业务结果，并记录实际导出失败。接线与 0.x 迁移见[本轮说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M19 为生成服务的 OTLP 出口按现有在途名额合批。逐 span 回执和超时纳入同一批次期限，框架离线质量和仓库外回环及再生已验证，正式性能仍在验收。 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)

- M26 通用服务可选择 Nacos 端点发现，并在画板编辑部署材料键。修正关闭期间等待业务后过早关连接的竞态，TCP 和 WebSocket 按原排空期限等待响应写入。CLI 与 Windows 独立工程的真实 Nacos/TCP、Kafka 材料别名、用户扩展及再生通过。外部覆盖键及源代码迁移见[本轮说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M26 增加与表单共用蓝图的架构画板，可添加服务、配置接入和持久状态、拖线配置同进程或 Kafka 调用。Windows 从空白生成的独立输出通过 TCP/PG 与 Kafka/PG、用户扩展及再生保护。0.x 视图与编辑 ID 迁移见[本轮说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- C06-C：状态租约准备/就绪发布分离，生成根在业务与接收入口就绪后发布；调用可显式引用状态域，未接通运行仍阻断。旧start接口复用原语义；迁移见20261105说明。真实PG/用户扩展/再生、完整工具1503与新Windows有限编辑已验，跨进程owner仍进行中。

- C06-C持久预算有限闭环：PG状态/原收据共享记录数与逻辑载荷预算，满额原子拒绝并保留历史查询/回放；生成参数接到provider。默认有界、SQL前缀收紧，按20261105迁移停止旧写入并核对容量/权限。原quality/16真PG、CLI与Windows独立扩展/再生、完整工具1499及有限性能门槛通过；延迟预算检查与单条状态/收据SQL减少竞争/往返。CPU与初始化开销及原失败样本见storage-budget/result.md，整体Goal/owner跨进程装配仍进行中。

- C06-C框架SPI：OwnedStateService原子提交业务状态、意图指纹和原响应，显式PG codec严格校验格式/预算；真实PG争用、提交后超时和独立只读查询有限通过。通用Service生成组合根仍在接线，不能把原型公开API验收作为自定义装配完成；新codec/错误码迁移见20261105说明。

- C06-C开发中：通用服务状态开始独立于业务能力建模，共享解析负责服务、代际与明确存储来源；自定义有主状态运行接线仍阻断，尚未交付。旧数据声明不自动转换，迁移及有限证据见本轮说明。

- C06-C：新增按资源代际/原请求ID的纯收据查询，内存/PG/容量包装及独立receipt命令接通；未观察到不等于未执行，查询不启动Kafka/发现/租约或创建schema。0.x新增FencedStateStore方法并统一512字符ID上限，迁移与当前证据见20261105说明。

- C06-C：无状态只读Kafka自定义服务已通过CLI与Windows从空白独立闭环；owner写入正在补齐完整请求绑定、可信接收门与原单调期限，旧仅身份签名请求须同步升级，详见0.x迁移。写入/owner自定义装配仍未完成。

- C06-C框架装配前置：可信RPC接收门统一实际在途/排空，通用Kafka部署材料在资源前预检并保留证书快照；连接预算类型移至zero-rpc-kafka供Query与自定义装配共享。直接类型调用方需按0.x迁移说明更新；自定义跨进程生成仍未完成。

- C06-C实施中：服务调用明确区分传输与操作语义，旧调用不猜测只读；新增框架RPC请求绑定辅助。跨进程装配仍阻断，尚未宣称运行交付。迁移和范围见20261105需求驱动架构迁移。

- prototype-builder：服务执行资源移至组合根；有入站调用的内部服务可关闭全部监听，保留共享在途/排空、身份和再生成保护。迁移与有限证据见20261105说明，跨进程装配继续。

- 2026-11-07：owner RPC预算前移至提交入口，覆盖排队/路由并可接受上游剩余时间，原签名保留；不重试、不硬取消。相关原quality及仓库外公开API/再生有限通过，真实外部与自定义装配仍待验，计时语义变化见0.x迁移。

- 2026-11-07：显式服务设计增加同进程调用声明、共享准入与桌面编辑；生成组合根接入固定目标、原请求上下文、双端身份约束与共享实际在途预算。完整工具及CLI/Windows从空白独立工程、用户Service真实调用和再生保护有限通过；启动间歇白屏、跨进程/owner接线仍未完成。0.x迁移和匹配证据见本轮说明，不代表C06全部完成。

- 2026-11-07：生成ServiceBusiness保留同步用法并接通实际异步阶段；真实在途预算保持至完成，异常/取消保留结果未知，关闭等待原排空期限。用户可直接适配异步Service，不手工join；跨服务链接仍在C06继续。0.x迁移与独立运行证据见本轮迁移。

- 2026-11-07：框架 `NettyWebSocketServer` 增加可选借用服务端 TLS 上下文，双握手后发布连接且初始化不续期；共享 `NettyTlsIdentity` 严格加载有界PKCS12材料并由probe复用。旧WS入口保持，probe密码格式收紧见0.x迁移。相关原quality/真实WSS及probe通信通过；端点TLS选择、固定声明及所选进程材料预检已接；CLI与实际Windows从空白的独立工程、用户扩展、真实TLS和再生有限通过，证据见plan027 M04-C05。

- 2026-11-07：服务自定义修改后可在审查主阶段或CLI显式重新核对实现来源；未知声明、过期确认和受管修改仍拒绝，不自动丢弃绑定。本地模块部署误报已修，混合本地数据与两个有能力进程的独立运行/用户替换/再生、完整工具1465项及末次显示修复对应复验通过；有限范围与0.x迁移见plan027 M04-C04，未发布。

- 2026-11-07：同机独立进程装配增加显式进程选择、活动服务清单及桌面新建/空进程审查入口。真实两个JVM隔离、完整工具1459项及桌面从空白独立运行通过；随后修正独立进程提示及Windows首帧重绘，全应用519与两次原生启动复验通过。0.x迁移及有限范围证据见本轮说明M04-C03，未发布。

- 2026-11-06：自定义脚手架支持选择服务器执行业务，不再以缺少工具内置玩法阻断；类型化远端职责被拓扑提醒正确识别，UI与生成说明明确开发者Service责任。CLI及Windows从空白生成/独立quality/认证调用/再生成通过；迁移与证据见plan027 M04-C02，未发布。

- 2026-11-06：独立文档HTTP入口的六项预算接通工程级共享配置、来源摘要、严格启动资源和实际连接/执行/关闭行为；生成连接默认收紧为256。输入与响应按阶段计时，未知写和晚完成关闭责任保持。原生编辑/生成及仓库外运行证据见plan027/M21/http-budgets，0.x迁移须重新生成构建，未发布。

- 2026-11-06：查询连接/启动/发布预算接入共享高级配置和实际Kafka资源，topic启动检查改为共同期限并保留主失败与关闭责任；完整资源14→22字段，0.x迁移见本轮说明。DS10验证进行中，未发布。

- 2026-11-06：RPC与网络/配置/监控组合共享关闭顺序，保留首次失败并允许晚完成清理；重复close不再静默成功。0.x迁移见 `docs/migrations/20261105-demand-driven-architecture.zh-CN.md`；真实外部组合验收尚未完成。

## 2026-11-05 — 需求驱动架构与运行闭环（实施中，未发布）

- 发现请求预算修正为Naming实际字段；驱动隐式请求重发关闭。发现等待/通知容量贯穿共享项目与服务配置、准入、计划、Flutter、生成资源及Java启动，外部身份材料不变；0.x迁移与当前验收边界见plan027/M17，真实Nacos通信仍待验证。

- Nacos发现通知新增有界名额和最终快照合并，SDK写前明确过载拒绝，取消/关闭保留实际回调与首次失败责任。默认1024的参数及0.x回调迁移见本轮说明；基础quality通过，工具/生成与真实provider闭环仍在接线，未发布。

- 静态RPC路由快照移除重复过滤和集合复制，原quality与新独立工程/再生通过；有限实测每次至少少分配约376B，延迟波动未达稳定性门槛。证据plan027/M22。
- RPC轮询按完整查询隔离有界位置，修复交错服务负载偏斜；实例权重/负载拒绝非有限值，owner仍精确路由。相关原quality通过，真实发现/跨进程验证另计；0.x迁移见本轮说明M17。

- RPC客户端增加默认关闭的显式有界安全重试、总期限与本地尝试摘要，接入共享参数和QueryRuntime；过载/关闭的通用不可用错误不自动重试，Kafka暂时发送失败单独安全分类。幂等声明不提供业务去重；14项配置迁移与实际验收状态见本轮迁移及plan027/M15，未发布。

- RPC启动期限/在途/排空/关闭与按选择启用的有界调用诊断接入共享配置解析、六实际生成入口和Flutter参数主阶段；外部身份材料继续隔离。QueryRuntime保留首次关闭失败和晚完成责任。Java原quality与新独立非默认配置/Service替换通过，计划预算显示及最终运行验收仍进行中，详见0.x迁移和plan027。

- 追踪增加显式detached span和登记时上下文捕获，异步结束不覆盖完成线程scope；span属性在保存前受固定预算/共享安全门约束，错误改为固定分类而不导出异常原文。共享日志安全策略补拒绝普通字段/消息中的Bearer值。原quality52/runtime-log3通过，外部导出与跨进程接线仍进行中。
- TraceContext显式保留采样位并校验标准长度的非零小写十六进制标识；停止截断/补零伪造traceparent。作用域必须后开先关，非法span名称在取得scope前拒绝，关闭时导出模型失败也终结观察。基础45项及runtime-log调用方3项原quality通过，不代表跨进程追踪已接通。
- 严格JSON字节预算检查移除一次临时UTF-8编码数组，保留65536字节、Unicode/重复字段及响应副本契约。当前微基准8/60KiB每次少分配8208/61456字节；延迟测量不稳定，不宣称整体性能达标。原JSON/HTTP质量及独立HTTP扩展/再生证据见plan027/M22。
- TCP异步完成在EventLoop终止/拒绝后仍归还实际完成请求的预算并报告错误；不在完成线程运行顺序队列或生产状态机。关闭后的认证/replay结果不再投递状态机，实际replay责任独立释放；异常监听须支持关闭期间由完成线程调用，详见0.x迁移。
- 生成服务将已提交推送的实际写完成纳入关闭连接之前的排空窗口，与业务共享原deadline；修复先关连接再等待推送的顺序，保留超期失败和实际资源责任。通用连接活动及恢复的真实/受控证据分别记录于plan027。
- 新增显式玩法/状态/联网/可见性/房间/部署独立边界；旧蓝图缺省不猜测，冲突共享诊断，未接线在线需求不允许被旧方案忽略。
- 五步骤主导航与按需详情、类型化服务编辑和按需共享参数已接入；六项在线职责及本地数据/主题模块按闭包装配，在线/离线仓库外样本通过局部quality，完整本轮验收仍进行中。
- Netty新增真实可配置关闭期限与termination，旧默认改为总5秒，所有权/中断/失败保留；迁移与验证范围详见本轮说明。
- TCP/WebSocket请求新增完整帧起算的总期限，显式跨鉴权、排队、业务和响应写传播；到期不重发、不提前归还实际业务许可。入站帧数/字节预算统一覆盖TCP并发与WebSocket，原NetworkTuning顺序预算API更名，生成配置接通三项实际参数。0.x迁移与本轮验证边界见plan027及迁移说明。
- TCP/WS应用帧写入新增准入起算的10秒默认期限及显式服务共享出站预算；超时结果未知、不重发，实际写结束前保留额度。可组合服务的写期限和两级字节预算接入共享配置，双入口不再分别占一份总量，maxInflight不再隐式改变出站额度。本切片provider通过真实慢读及原quality，工具/独立输出最终验收见plan027。
- 跨TCP/WS服务准入与初始化绝对期限接通，TLS回调等待真实握手；文字需求与验收计划分开显示实现状态，未分配需求可向明确服务一次分配。受管文件修改分别报告拒绝覆盖或删除，不改变保护。新来源须显式审查，已保存蓝图引用不改名。
- 验证与剩余工作见 [plan027](plans/plan027-需求驱动架构与运行闭环.md)，迁移见 [说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。此条不代表本轮运行验收或交付完成。

## 2026-11-01 — prototype-builder 交付候选收敛（未发布）

- 蓝图编码/解码共享持久化安全检查，补齐敏感配置和来源URL/路径绕过；plan-only先脱敏后校验。新增Mongo有界client工厂，原入口行为保持，含Mongo来源摘要须显式审查重建。
- 补齐显式草稿恢复与独立ID、36共享方案解释、正式Dart验收入口、有界provider/严格HTTP响应、真实Main EOF关闭与普通用户业务工厂。修复持久结算先写后准入、owner完成/关闭、身份推送及普通房间准入接入，保留真实失败和精确输出差异。
- 完整工具1266项/分析/锁定恢复、最终Reactor及两个guard通过；最终Windows两真实流程和全新缓存源码预验通过。[候选说明](docs/releases/20261101-prototype-builder-candidate.zh-CN.md)、[plan026](plans/plan026-prototype-builder交付候选收敛.md)索引各层证据和封包后的集中结论；[0.x迁移](docs/migrations/20261101-prototype-builder-candidate-completion.zh-CN.md)记录调用方影响。旧候选保留，productionReady=false。

## 2026-11-01 — 配置先行的异步RPC与认证JVM监控（未发布）

- 新增network.handler-rpc-query-config-monitor-v1，TCP/WS/双传输及双schema接通；全输入预检、CSV完整加载后才取得监控/Kafka/业务资源。
- 双端工厂借用强类型不可变快照，复用原唯一角色/监控owner、回滚与先RPC后监控关闭，ready仅JVM新鲜；原文件贡献与双schema编辑器共用，旧行为保持。
- 使用及0.x边界见[迁移说明](docs/migrations/20261101-network-rpc-config-monitor-composition.zh-CN.md)，验证见[plan025](plans/plan025-配置先行的异步RPC与JVM监控组合.md)；productionReady=false，旧源码候选保持原时点。

## 2026-11-01 — 异步网络RPC与CSV启动配置（未发布）

- 新增network.handler-rpc-query-config-v1，支持TCP/WS/双传输，双端工厂借用生成的强类型不可变配置。
- 全部CSV校验后才创建唯一角色会话/业务监听；复用既有异步预算、期限、排空/回滚与来源/写盘边界，无新runtime或协议格式变化。
- 使用及0.x边界见[迁移说明](docs/migrations/20261101-network-rpc-config-composition.zh-CN.md)，验证见[plan024](plans/plan024-异步网络RPC与CSV启动配置组合.md)；productionReady=false，旧源码归档保持原时点。

## 2026-11-01 — 异步网络RPC与认证JVM监控（未发布）

- 新增network.handler-rpc-query-monitor-v1，TCP/WS/双传输复用唯一网络RPC caller及认证JVM监控；provider仅RPC/监控，无业务监听。
- 具名角色入口先校验全部选项，失败回滚，先网络排空/释放RPC再关监控，ready仅JVM新鲜。共享文件贡献保持旧输出，无runtime/API/协议行为修改；详见[0.x迁移](docs/migrations/20261101-network-rpc-monitor-composition.zh-CN.md)。productionReady=false。
## 2026-11-01 — 业务网络接入认证RPC查询（未发布）

- 新增network.handler-rpc-query-v1，TCP/WS/双传输异步QueryService接入，复用唯一caller/网络owner及64在途，先排空网络再关RPC；provider无业务监听。
- 新响应文本使用显式状态前缀，成功正文4093字节；错误脱敏、远端超时/未知结果无自动重试。修复Kafka时间轮固定延迟tick漂移，含RPC来源摘要变化须显式审查重建，旧归档保留。详见[0.x迁移](docs/migrations/20261101-network-rpc-query-composition.zh-CN.md)。productionReady=false。
## 2026-11-01 — 配置持久数据与监控生命周期组合（未发布）

- 新增精确network.handler-postgresql-config-monitor-v1，TCP/WS/双传输；完整CSV先于任何监听/PG，工厂借用同一快照/API，复用唯一池和网络及认证监控owner。
- 先排空业务/关池再关闭监控，ready仅JVM样本新鲜；旧输出/协议/持久格式保持，使用与证据见[0.x迁移](docs/migrations/20261101-postgresql-config-monitor-composition.zh-CN.md)。productionReady=false，旧源码归档不变。
## 2026-11-01 — 持久数据业务与CSV启动配置组合（未发布）

- 新增network.handler-postgresql-config-v1，TCP/WS/双传输先完整CSV校验，再创建PG数据/业务工厂/监听；工厂同时借用强类型配置和数据API，工作树30个精确profile。
- 复用原PG资源owner与配置贡献，不启用监控，不改变文档协议或持久格式；使用与验收见[0.x迁移](docs/migrations/20261101-postgresql-config-composition.zh-CN.md)。productionReady=false，旧源码归档保持原时点。

## 2026-11-01 — 持久数据业务与JVM监控组合（未发布）

- 新增network.handler-postgresql-monitor-v1，TCP/WS/双传输同进程复用PG业务和认证JVM监控，统一回滚与关闭；工作树29个精确profile。
- ready保持JVM样本语义，不代表数据库可用；PG组件/日志/测试贡献共用，旧PG三变体各335文件逐字节保持。使用与证据见[0.x迁移](docs/migrations/20261101-postgresql-monitor-composition.zh-CN.md)，productionReady=false，旧源码归档不变。

## 2026-11-01 — 业务网络与PostgreSQL文档组合（未发布）

- 新增精确network.handler-postgresql-data-v1，TCP/WS文本业务接入共享持久JSON API，单池受管IO、启动实际探测、反向回滚及先排空后关闭；工作树28个精确profile。
- 保持原CAS/最后操作回放/墓碑与写未知结果语义；默认请求预算2048字节，不改协议或持久格式。CLI/工作台、来源及quality闭环；[0.x迁移与验证](docs/migrations/20261101-network-postgresql-data-composition.zh-CN.md)。旧源码候选保持原时点，productionReady=false。

## 2026-11-01 — 业务网络与有界内存文档组合（未发布）

- 新增显式 `network.handler-memory-data-v1`，复用TCP/WS文本业务接口与JSON文档API，通过工厂注入共享有界内存状态，支持CRUD/CAS/最后操作回放/墓碑；工作树27个精确profile。
- 来源、quality、工作台/CLI与安全写盘复用既有边界；[0.x迁移与验证](docs/migrations/20261101-network-memory-data-composition.zh-CN.md)。旧候选保持，productionReady=false。

## 2026-11-01 — 业务网络与CSV启动配置组合（未发布）

- 新增显式 `network.handler-config-v1`，完整加载不可变配置后创建用户业务实现、开放所选TCP/WS监听，复用既有handler/资源预算/失败回滚与quality。工作台和CLI共用严格规则，工作树为26个精确profile。
- 旧profile、运行时协议/API与源码候选保持；[0.x迁移与验证](docs/migrations/20261101-network-config-composition.zh-CN.md)。配置变更重启，不开放任意组合或声明生产就绪。

## 2026-10-31 — TCP/WebSocket业务与JVM监控组合（未发布）

- 新增显式 `network.handler-monitor-v1`，复用业务handler与监控能力，统一启动预检、失败回滚、关闭及用户实现注入；支持TCP、WebSocket与双传输，工作树为25个精确profile。
- 旧独立profile与源码候选保持；[0.x迁移与验证](docs/migrations/20261031-network-monitor-composition.zh-CN.md)。不开放任意组合，不改变运行时协议/API或声明生产就绪。

## 2026-10-31 — 24 profile 维护源码候选交付（未发布）

- 将 plan011–014 的真实路径隔离、读取失败回滚、CSV 引用重导入和写盘阶段冲突修复纳入新的本地源码候选；旧候选保持原样，版本仍为 0.1.2-SNAPSHOT。
- 743 项完整工具回归、82 项独立源码维护/生成回归、两个守卫、代表工程 quality/8 项 Java 测试、11 项真实运行检查及用户扩展/再生成保护通过；归档逐文件复读，见[交付说明与既有 0.x 迁移](docs/releases/20261031-candidate24-maintenance.zh-CN.md)。未新增运行能力，未发布。

## 2026-10-31 — 写盘阶段冲突保护（未发布）

- 安全writer核对实际移入备份的受管文件与ownership原字节摘要，安装前拒绝新出现的目标；检测到冲突时回滚，恢复受阻时保留用户现场和原备份。
- 正常输出、24 profile及清单格式保持；[0.x 迁移与验证](docs/migrations/20261031-writer-phase-conflicts.zh-CN.md)。不扩大并发事务保证，旧候选未重新打包。

## 2026-10-31 — CSV配置引用重导入稳定性（未发布）

- 独立CSV、CSV＋监控及配置运维需求构建按ID排序表引用，schema无修改重导入保持设计与生成字节稳定；旧顺序准入及非法引用拒绝保持。
- 字段和操作步骤顺序、24 profile及运行时保持；[0.x 迁移与验证](docs/migrations/20261031-config-reference-roundtrip.zh-CN.md)。旧候选未重新打包。

## 2026-10-31 — 安装后读取失败回滚（未发布）

- 安全writer在安装普通文件和ownership清单前记录摘要，安装后校验内容，读取失败可按原摘要回滚；外部修改仍保留现场和备份。
- 不改变24 profile、生成内容或清单格式；[0.x 迁移与验证](docs/migrations/20261031-writer-read-failure-rollback.zh-CN.md)。旧源码候选未重新打包。

## 2026-10-31 — 生成来源真实路径隔离（未发布）

- 仓库生成服务在蓝图准入后、快照读取前按真实路径拒绝来源/输出祖先重叠，覆盖目录别名与尚未创建的输出父路径，解析失败不降级。
- 保留 writer 文件保护、24 profile 和生成内容；[0.x 迁移与验证](docs/migrations/20261031-repository-output-boundary.zh-CN.md)。旧源码候选未重新打包。

## 2026-10-31 — 24 profile 源码候选补齐（未发布）

- 补齐已完成 RPC＋JVM 监控组合的交付归档，保留旧候选；本批完整回归、独立源码生成及 quality 证据见[候选说明](docs/releases/20261031-candidate24.zh-CN.md)。
- 版本、API、协议和存储格式不变；适用迁移沿用[组合迁移](docs/migrations/20261031-rpc-monitor-composition.zh-CN.md)，未发布。

## 2026-10-31 — 认证查询与 JVM 监控组合（未发布）

- 新增显式 Kafka 查询与 JVM 本机监控 profile、工作台和 CLI 入口；资源回滚、关闭、用户扩展与迁移见[说明](docs/migrations/20261031-rpc-monitor-composition.zh-CN.md)。

## 2026-10-31 — 基础能力验收与版本候选收敛（未发布）

- CSV/monitor/无GM组合新增可复用真实验收CLI，严格前置、认证/失败/关闭、超时/取消与脱敏报告；不修改输入工程或runtime。
- 主pipeline纳入S8往返，收敛23个profile的支持/证据范围及源码候选清单，版本保持0.1.2-SNAPSHOT。
- [迁移与验证](docs/migrations/20261031-foundation-acceptance.zh-CN.md)，发布仍需明确确认。

## 2026-10-31 — CSV启动配置与JVM监控无GM组合（未发布）

- 显式两能力profile、严格准入与切换，复用foundation配置/监控贡献；CSV先加载，监听失败回滚，不引入GM。
- 新组合复用quality，独立profile保持；真实运行、业务新文件扩展、再生成保护见[迁移与证据](docs/migrations/20261031-config-monitor-generation.zh-CN.md)。

## 2026-10-31 — RPC第三方诊断日志（未发布）

- RPC生成复用现有SLF4J API/simple 1.7.36贡献，默认WARN写stderr，补受管配置与runtime依赖/诊断manifest，消除NOP回退。
- 共享贡献拒绝已声明日志API及已知其他binding；RPC切换移除失选配置/依赖，账号组合原配置保持。
- 真实验收额外核对原始输出无NOP/多绑定/完整配置dump，认证与TLS失败诊断可解释，秘密检查仍在脱敏之前执行。
- [迁移与验证](docs/migrations/20261031-rpc-diagnostic-logging.zh-CN.md)；无RPC业务、协议、框架模块或关闭语义变化。

## 2026-10-31 — 认证RPC专项验收入口（未发布）

- 新增双端RPC验收准备/运行CLI，复用既有生成服务、受管进程和quality；用户业务样本不改vendor或受管文件。
- 将双JVM、认证/预算、慢查询未知结果、pending/关闭与显式Kafka故障恢复迁为参数化专项，报告保留未执行、真实退出码及脱敏证据。
- 配置只读，故障目标校验本机context/完整ID/Compose身份；取消和失败恢复只处理本次资源，不自动修改broker证书或账户。
- [迁移与验证](docs/migrations/20261031-rpc-acceptance-entry.zh-CN.md)；无运行时API、协议或依赖变化。

## 2026-10-31 — 交付与维护闭环（未发布）

- 核对22个运行profile及HTTP/网络变体的入口、前置、quality和证据边界，修正工具README的过期传输说明。
- 补齐两个运维组合及JSON/PostgreSQL/Mongo样本的独立构建/运行、关闭与继续开发说明。
- 将S1两个运维组合的真实验收迁入参数化Dart专项入口，保留来源、命令、退出码、脱敏日志、失败/未执行及取消清理报告。
- [迁移与验证](docs/migrations/20261031-delivery-maintenance.zh-CN.md)；不改变运行时契约或依赖。

## 2026-10-31 — 多服务查询与来源装配（未发布）

- 现有认证 Kafka 查询支持注入 QueryService，生成独立业务样本与入口，业务无需管理 broker、关联 ID 或执行器。
- 修复取消观察阶段造成 handler 容量泄漏，provider 有界排空并保留关闭中断/失败原因；reply 校验规则实例内预编译。
- RPC 工程接入共享 quality、来源冲突校验与切换保护，验证真实双进程、故障、用户扩展及再生成。
- [迁移与验证](docs/migrations/20261031-service-query-assembly.zh-CN.md)。

## 2026-10-30 — 数据provider中立装配（未发布）

- 将Mongo钱包事务/Outbox实现移入zero-game-persistence-mongo，通用zero-data-mongo去除游戏依赖；原Java包/API/实现内容保持，消费者按迁移说明增加制品依赖。
- 通用Mongo生成不再裁剪业务源码，钱包profile显式选择新模块，manifest与POM统一严格去重/拒绝外部依赖漂移。
- Mongo独立/HTTP工程新增真实CRUD和生命周期契约测试，复用原quality门禁；独立服务先验证显式连接配置，HTTP关闭保留并聚合失败/中断原因。
- 守卫阻断通用数据模块重新依赖业务模块，补provider/HTTP切换和用户文件保护回归。
- [迁移与验证](docs/migrations/20261030-neutral-mongo-assembly.zh-CN.md)。

## 2026-10-30 — 通信与受管业务接入（未发布）

- 新增BoundedFrameHandler，提交前准入并保持预算至异步业务实际完成，取消等待不提前释放名额。
- 为所选TCP/WS交付独立业务service/handler/组合根和真实网络测试，保留原诊断入口及协议，新增样例共享IO、业务执行域与64在途预算。
- 纯TCP/WS工程接入既有quality门禁，验证切换、回滚、关闭中断、用户扩展和再生成保护。
- [迁移与验证](docs/migrations/20261030-managed-handler-generation.zh-CN.md)。

## 2026-10-30 — 配置与监控最小装配（未发布）

- 独立配置、独立监控和配置运维共享基础来源及能力文件贡献，保留既有输入、严格准入与生命周期。
- 独立 renderer 统一拒绝重复来源文件/模块和依赖冲突；补实际能力切换、关闭贡献及用户文件保护回归。
- [迁移与验证](docs/migrations/20261030-config-monitor-assembly.zh-CN.md)。

## 2026-10-30 — 脚手架主线整理（未发布）

- 将当前入口收敛至 Flutter/Dart prototype-builder 和框架模块装配，归档重复路线，保留旧任务及源码。
- 修复生成依赖按坐标静默覆盖：版本、来源属性和排除规则冲突统一拒绝；复用网络闭包，删除重复声明与局部冲突规则。
- 修复监控 HTTP 停止吞掉调用方已有中断，补直接回归并稳定运维生成关闭测试。
- 两项架构守卫纳入 11 个既有模块及 Adapter 边界，补齐依赖清单和拒绝测试。
- 新增锁定依赖恢复、分析、测试和退出码证据的统一验证脚本，适应重装及盘符变化。
- [迁移与验证](docs/migrations/20261030-scaffold-realignment.zh-CN.md)。

zeroServer 的重要用户可见变更记录在此。项目当前处于 `0.x` 开发预览阶段，公共 API、配置和协议仍可能发生破坏性变化。

格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本遵循 [Semantic Versioning](https://semver.org/lang/zh-CN/)。

## Unreleased

- M26 画板的运行进程可配置部署节点。归属明确后，通配监听按节点判断端口占用，同节点进程可使用回环 HTTP/h2c，跨节点使用 HTTPS/gRPC TLS。生成报告列出两端节点和启动进程。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M26 运行工程和计划资料包改为按实际差异再生成。内容相同的受管文件原位保留，缺失文件单独恢复。工作台和 CLI 分开报告更新与保留数量。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

- M26 按监听地址和端口校验直连与 TCP/WebSocket 接入。不同的具体 IP 可使用同一端口，等价地址、回环别名和通配重叠时，画板与 CLI 只列出参与冲突的对象。见 [0.x 迁移说明](docs/migrations/20261105-demand-driven-architecture.zh-CN.md)。

### 房间重启恢复基础（2026-10-29，实施中）

- 增加房间状态恢复校验、保持序号且不伪造历史事件的恢复入口。
- 增加版本化检查点 codec、Repository CAS 和完整有界分页加载；失败保留原因，不发布部分加载结果。
- 同步 game-persistence → room 的依赖与 Dart 来源闭包。四组合业务恢复接入和真实依赖验收尚未完成；见[0.x 迁移](docs/migrations/20261029-account-room-recovery.zh-CN.md)。

### 有主资源定向路由与双组合生成（2026-10-28）

- 新增 zero-ownership-rpc / zero-ownership-prototype / zero-ownership-nacos：权威 owner、incarnation、epoch 精确定位，独占 Kafka 请求 topic，接收校验与 PostgreSQL 同事务 fence/CAS/收据。
- 写命令只在提交后回执，不自动重试；显式接管恢复后发布路由，续约失败停准入，关闭排空并精确释放。
- Flutter 与 Dart CLI 接入 ownership.kafka-static-v1 / ownership.kafka-nacos-v1；严格契约、来源闭包、外部凭据、独立 quality 与用户扩展保护。
- 精确 ownership 故障改用 ZERO-OWNERSHIP-* 稳定码；既有只读查询、轮询 Actor 路由与账号/房间本地语义不变。见[0.x 迁移](docs/migrations/20261028-owner-routing-generation.zh-CN.md)。


### 分布式网关受管异步入口（2026-10-28）

- 新增显式 `ManagedGameActorGateway`，把同步发现和发送准备切至注入的受管 IO 域，保留原本地网关入口。
- 在途上限覆盖排队、解析和实际投递完成；满载、拒绝、关闭、空阶段及异步失败均明确终止。
- 捕获可信身份并在工作域恢复/清理；结果副本取消不提前释放名额；关闭只拒绝新调用，不关闭借用资源。
- 不新增跨调用 FIFO、端到端超时、自动重试或 owner fencing。见[迁移及使用边界](docs/migrations/20261028-managed-game-actor-gateway.zh-CN.md)。

### 事件重试终止与失败保留（2026-10-28）

- 修复成功、不可重试失败及 Error 仍排队访问重试执行器，导致结果被拒绝异常覆盖的问题。
- 只调度实际重试；策略在单次失败完成路径同步判断，总尝试上限仍为 16。
- 策略故障、调度拒绝、空完成信号明确终止并保留原因；隔离返回结果副本和重复完成通知。
- 不修改总线失败后继续派发及最终死信语义，不新增公共接口或线程资源。见[0.x 迁移](docs/migrations/20261028-event-retry-terminal.zh-CN.md)。

### 账号/房间按蓝图能力装配（2026-10-28）

- 启动配置与 JVM 监控独立可选，新增 core/config-only 两种交付；四组合共享应用计划、来源闭包和 renderer。
- Flutter 提供两个独立开关并恢复导入选择，CLI 支持 core/config-only/monitor/config；旧 config 含义不变。
- 关闭监控不生成其实现/观测资产或创建凭据依赖、线程、监听；关闭配置使用双人、30 秒默认规则。
- 能力切换重新绑定来源，保留用户扩展，拒绝覆盖或删除被手改的受管文件；质量门禁不变。
- 无协议、存储格式或蓝图 schema 迁移。见[0.x 迁移与验证](docs/migrations/20261028-blueprint-account-room-assembly.zh-CN.md)。


### 运行工程设计资料完整交付（2026-10-28）

- 七类既有生成器补齐目录快照及重开说明；与数据域共享设计资料贡献，快照纳入来源、需求和文件所有权。
- 修复五类 profile 的规范化蓝图导入误判；验收按唯一 ID 比较、配置表引用按集合比较，内容及有序步骤不放宽。
- 仓库入口统一既有 codec 顺序，22 种生成变体改为比较全部文件的往返一致性，修复账号/房间验收和组合报告漂移。见[0.x 迁移](docs/migrations/20261028-generation-design-delivery.zh-CN.md)。

### 生成蓝图往返与数据域资料补全（2026-10-28）

- 四种通用数据域及 HTTP 变体补交输入蓝图、组合和目录快照，统一纳入来源追踪及文件所有权。
- 导入生成蓝图后，完全相同的仓库来源与绑定可安全复用；来源漂移和绑定手改继续在写盘前拒绝，不自动升级。
- 修复账号/房间两个组合被蓝图规范排序误判为验收内容变更的问题；仍严格检查案例内容、数量和步骤顺序。见[0.x 迁移](docs/migrations/20261028-generation-blueprint-roundtrip.zh-CN.md)。

### 生成产物与验收完整性续补（2026-10-28）

- plan-only 生成按既有文件清单核对非空内容、唯一/完整路径、来源与需求归属；阻塞设计仍可导出，残缺资料包在 writer 前拒绝。
- 安全 writer 与 ownership 解析共享可移植路径检查，拦截大小写别名、文件/目录冲突和保留元数据目录别名；纯输入错误在创建输出目录前拒绝。
- 只读生成验收 CLI 复用 ownership schema 校验，缺少/空文件清单、错误归属或非法路径不再误报成功；保持退出码 0/1/2 约定。迁移与证据入口见[说明](docs/migrations/20261028-generation-output-integrity.zh-CN.md)。

### 现有生成链路补全（2026-10-28）

- 修正钱包 Outbox 实现绑定的源码路径，使声明指向实际交付的 vendor 文件；运行生成新增项目身份、唯一文件路径及绑定文件非空完整性检查，失败在写盘前拒绝。
- 通用数据域不再静默忽略业务需求、显式配置或额外架构；阻断 runtime/plan 混用以及 PostgreSQL/Mongo/Redis 多组件被折叠到单端点。纯设计仍可完整导出资料包，共享存储组件的合法配方不变。
- 新增18个既有 profile / 22种变体的贯通生成回归，核对来源摘要、实现文件与 ownership；未扩大运行支持范围。见[0.x 迁移与验证入口](docs/migrations/20261028-generation-pipeline-completion.zh-CN.md)。

### 账号/房间组合：游戏接入指标（2026-10-28）

- 两个现有组合共享游戏入口计数：当前连接、在途请求和 success/error/busy/invalid 四类结果，固定六序列，无身份标签，重启归零。
- zero-monitor 增加显式附加只读快照构造入口，复用认证 /metrics 与现有受管执行器；冲突/预算受控，附加失败保留 JVM 并暴露有效性与累计失败次数，/ready 语义不变。
- 接入完成路径统一处理异常、空 stage/空响应并只结算一次；断连只减少连接数，在途等待处理完成。登录与其他 profile 不自动启用。
- 生成契约、manifest、观测面板与真实验收器同步；保留房间/资产/结算指标缺口。迁移、计数边界和验证见[游戏接入指标](docs/migrations/20261028-account-room-ingress-metrics.zh-CN.md)。

### 账号/房间组合：生成交付补全（2026-10-28）

- 两个现有组合固定引入匹配的 SLF4J API/simple 1.7.36、stderr 配置与依赖清单，补回第三方诊断；不影响其他 profile。
- 登录启动失败回收已取得资源；两进程关闭尝试全部步骤并聚合失败；网络入口重复关闭不再向已终止事件循环提交任务，组合根拒绝重复启动。
- 生成 DeliveryContractTest 和仅供测试的 CompositionProcessProbe；真实验收器补监控/配置传参、鉴权/就绪、自然退出与端口释放，清理失败不能输出成功报告。
- 组合根模板按生命周期职责从原大文件独立，装配入口分离附加文件与 ownership；不新增公共 SPI、不改变业务协议或存储格式。
- 迁移与精确验收范围见[生成交付补全](docs/migrations/20261028-account-room-generation-completion.zh-CN.md)。下方 2026-10-26 的“无日志绑定/关闭未验证”为历史时点，本条及关联验证记录更新当前状态。


### 账号/房间组合：生成工程质量门禁（2026-10-26）

- `account-room-monitor-v1`、`account-room-config-monitor-v1` 复用 infrastructure 内部质量贡献，新增输出自包含 Checkstyle/PMD/SpotBugs/JaCoCo 的 `quality` profile；普通 `mvn clean verify` 保持编译/JUnit 流程。
- Checkstyle/PMD 含测试源码，SpotBugs threshold/failThreshold 均为 High；生成胶合 LINE ≥ 60%、BRANCH ≥ 50% 为 BUNDLE 聚合门槛，check execution 按 `group/zn/zero/prototype/**/*.class` 筛选生成类。
- 为满足门禁展开生成模板的星号 import，并新增 `CompositionContractTest` 覆盖组合根未启动即关闭、出站错误码映射、无持久化适配器拒绝语义、房间非法转移与满员/开局后拒绝加入；另新增 `ServerEndpointContractTest`，在回环端口用真实 WebSocket 客户端验证信封校验、单在途准入、异常映射、非 `/ws` 不升级与未绑定即关闭，监控契约补重复关闭幂等。不改变协议、权限、存储、线程或业务状态机。
- 实测：config 38 项测试、monitor 35 项测试；Checkstyle/PMD/SpotBugs 均 0 违规；生成胶合 LINE 70.68% / 70.61%，BRANCH 58.64% / 60.35%。其他独立 profile 不自动升级；见[0.x 迁移](docs/migrations/20261026-account-room-generated-quality.zh-CN.md)与[当前任务证据](tasks/active/20261026-account-room-generated-quality/VERIFY.md)。
- 再生成卫生实测：同一蓝图两次生成 629 个文件逐字节一致；误删受管文件重新生成即补回；同一目录切换 `config`→`monitor` 会移除 config 专属文件并保留共用与质量资产，随后构建通过；待移除的受管文件若被手改则拒绝删除（退出码 255），不静默丢失用户内容。
- 运行验证（真实进程）：生成工程 README 的构建命令从零缓存可用；启动后输出 `GAME_SERVER_READY`，`/metrics` 鉴权 401/200 与 `/ready` 语义成立；WebSocket 侧坏 JSON 返回 `INVALID_COMMAND` 且连接可继续、Redis 不可达时 `SESSION_UNAVAILABLE` 失败关闭并回带 `requestId`；七个启动失败场景均退出码 1 并打印稳定标记。两个 profile 的运行时分离成立：`monitor` 变体不设配置根即可启动。运行期无 SLF4J binding（第三方内部诊断日志被丢弃），优雅关闭未验证。
- 验收计划与实现对齐：`verification/minimal-protocol-client-plan.json` 的 `startupFailures` 补入实测到的第四类 `GAME_SERVER_ERROR START_FAILED`（运行凭据缺失或不可读），生成测试新增断言钉住全部四条，避免文档与运行时行为漂移。
- 生成工程的 `gaps` 声明补入一条实测缺口：运行期 classpath 只有 `slf4j-api` 而无绑定，第三方 Netty/Mongo 诊断被丢弃并在启动打印 3 条 `SLF4J:` 提示（业务代码不经 slf4j，业务日志不受影响）；生成 README 增加「运行期依赖说明」给出恢复方式。同时逐条核对全部 8 条声明的来源，3 条运行时证实、5 条标注为代码/设计核对。
- 新增只读复核工具 `tool/verify_generated_project.dart`：逐文件比对 `.prototype-builder/ownership.json` 的 SHA-256，受管文件缺失或被改即以 `OWNERSHIP_FAILED` 退出 1，未登记的用户扩展只提示不失败，状态文件不可用退出 2。当前产物 config 628 条、monitor 529 条全部相符；在复制品上人为改文件、删文件、加文件后三类问题均被正确分类。
- 协议边界实测：非 `/ws` 的 HTTP 请求不会被处理、也不会收到任何响应；9086 字节帧直接断开连接且进程存活；同连接两帧在途时 `SERVER_BUSY` 拒绝会**先于**前一帧的响应到达，响应顺序不等于请求顺序。生成 README 补入这三点（客户端必须按 `requestId` 关联），生成测试加断言。
- 监控端点复测：`/metrics`、`/health`、`/ready` 九种凭据组合中，无凭据与错误 Bearer 一律 401，正确 Bearer 200；`/ready` 在首个采样完成前为 503、之后 200，因为就绪由「最近一次采样成功且未过期」决定，与外部依赖可达无关；稳态 `/metrics` 只含 JVM/进程/监控家族，无业务指标。生成 README 同步补入这两点，避免用户把首采样窗口的 503 误判为部署失败。
- 工作台审查页：组合审查的「运行工程」说明此前对两个账号房间组合 profile 落到兜底文案，看不到启动 CSV 容量与重连窗口、也看不到 `-Pquality` 门禁；现按 profile 分支补齐启动配置、进程内监控与质量门禁（LINE ≥ 60%、BRANCH ≥ 50%），ops/config-ops 分支同步补门禁短句，gm 与纯 monitor 不加。`flutter test` 全量 108 项通过。

### 账号/房间组合：对局结算门禁（2026-10-26）

- `room.finish` 新增断线门禁：对手断线且仍在重连窗口内时返回 `OPPONENT_RECONNECTING`，不写结算、不改房态。此前窗口内的连接抖动可以被在线一方立即结算成对手失败。
- 窗口过期后在线参与者再次提交 `room.finish` 即完成结算；结算结果仍是 `finished`，因为持久层 `PersistentSettlements.commit` 只接受该值——`forfeit` 在真实执行中被拒为 `INVALID_GAME_DATA`，所以弃权没有独立结果字面量（尝试与反证记录在任务 VERIFY）。
- 判定只有一个来源 `Room.settlementRejection(player, now)`，胶合层 `finish` 与持久结算前置共用；`zero-room` 源码与公共 API 未改，旧的 `account-postgresql-redis-room-v1` 不含该判定（生成测试断言）。
- 修复组合工程既有缺陷：持久结算成功后重新绑定连接时用了空 token，导致结算方同一连接上后续推送以 `SESSION_UNAVAILABLE` 失败并被解绑；改为复用该命令已认证的 token。
- 已知边界：没有服务端定时判负或自动结算，双方都掉线且不再发命令的房间不会自动收尾；结算记录无法区分「对手未归」与普通完成。细节见[迁移说明](docs/migrations/20261026-account-room-composition.zh-CN.md)与[任务证据](tasks/active/20261026-account-room-composition/VERIFY.md)。

### 账号/房间组合：启动配置与进程内监控（2026-10-26）

- 新增两个独立固定形状：`account-room-monitor-v1`（账号 + 房间 + 游戏进程内 JVM 监控）与 `account-room-config-monitor-v1`（再追加 `room` 启动配置表）；不兼容两种形状，旧 `account-postgresql-redis-room-v1`、`config.csv-startup-v1`、`monitor.jvm-local-v1` 输出不变。
- 业务能力直接复用既有 `zero-auth`/`zero-auth-redis`/`zero-room`/`zero-monitor`/`zero-hot-update`，公共 API 未改；改动只落在生成胶合层：房间容量来自启动配置（`maxPlayers` 2–8，`default` 行）、`room.*` 快照新增 `capacity` 字段、持久结算在参与者不等于两人时返回 `SETTLEMENT_REQUIRES_TWO`、游戏进程在绑业务端口前启动监控并在关闭时按 `endpoint → monitor → rooms → owner → auth → tokens → persistence` 释放。
- 启动失败语义：坏配置/越界容量/缺默认行以 `CONFIG_ERROR <code>` 非零退出且不绑定端口；监控端口占用或凭据非法以 `GAME_MONITOR_ERROR <code>` 非零退出并回滚已打开资源。
- 已知边界：重连窗口未纳入配置（生成胶合层未调用 `disconnect/reconnect`，写入字段即为假覆盖）；业务指标、远程监控暴露、质量门禁仍不在本组合；本批质量门禁不自动扩展到该组合。
- 迁移与验收范围见[0.x 迁移](docs/migrations/20261026-account-room-composition.zh-CN.md)与[任务证据](tasks/active/20261026-account-room-composition/VERIFY.md)。

### 账号/房间组合：断线保留与窗口内重连（2026-10-26）

- 两个组合 profile 现在把 `zero-room` 的 `disconnect`/`reconnect` 接到真实链路上：连接关闭后席位保留，同一账号在窗口内执行任一 `room.*` 命令即恢复成员身份，超窗后由下一次 owner 命令释放席位。
- `room.*` 响应新增 `disconnected` 数组；执行了恢复的响应新增 `resumed: true`。不新增消息类型、不新增拒绝码、不改任何 `zero-*` 源码。
- `roomrules.csv` 新增 `reconnectWindowMillis` 列（1000–3600000）；仅监控变体的窗口固定为 30000 ms。该列有真实读取方（`RoomMember.reconnectable` 判定与到期清扫），不再是装饰字段。
- 线程模型不变：断线登记只投递一次 owner 任务，不阻塞 Netty IO；到期清扫是惰性的，没有新增定时器线程。
- 已知边界：对局进行中的断线即使超窗也只标记不释放（不发明弃权/判负，结算仍需两名参与者）；候场房间若再无任何命令，席位保留到进程停止。细节见[迁移说明](docs/migrations/20261026-account-room-composition.zh-CN.md)。（该条的影响判断已被上面「对局结算门禁」条目修正：断线成员仍计入参与者，房间本来可结算；真实问题是缺少窗口内保护。）

### 两个运维组合的生成工程质量门禁（2026-10-26）

- `ops.local-v1`、`ops.config-local-v1` 复用 infrastructure 内部质量贡献，新增输出自包含 Checkstyle/PMD/SpotBugs/JaCoCo 的 `quality` profile；普通 `mvn clean verify` 保持编译/JUnit 流程，新增 GM 契约用例；Checkstyle/PMD 含测试源码，SpotBugs threshold/failThreshold 均为 High，检查主类。
- 生成胶合 LINE ≥60%、BRANCH ≥50% 为 BUNDLE 聚合门槛，check execution 筛选生成类，vendored 源码保留完整报告和静态检查；质量文件进入 ownership。修复生成星号 import 与配置测试枚举质量子目录的问题，不改变运行协议/权限/状态机。
- 其他独立 profile 不自动升级；输出与验证范围见[0.x 迁移](docs/migrations/20261026-operations-generated-quality.zh-CN.md)和[当前任务证据](tasks/active/20261026-operations-quality-baseline/VERIFY.md)。

### 整体计划与引导接入流程（2026-10-26）

- 后续主线统一为核对现有 zero-server、补齐本批模块/组件、接入 Flutter/Dart 工具、统合创建工程并独立验收；补充阶段依赖、职责边界、质量门禁与下一轮工作包。
- 更新过期的从零重写和下一步入口，保留历史规划快照。仅文档调整，无 API/schema/运行行为变化；现有工程无需迁移或重生成。见[规划迁移](docs/migrations/20261026-guided-integration-plan.zh-CN.md)和[验证记录](tasks/archive/20261026-guided-integration-plan/VERIFY.md)。

### 配置在线重载与本机运维组合（2026-10-25）

- 新增 ops.config-local-v1：完整不可变配置候选、异步准备、双人审批、维护ON期间原子发布；保留旧视图、严格幂等与审计故障后的认证结果查询。Flutter/CLI共用双schema准入，唯一组合根管理配置/GM/监控生命周期。
- CSV schema拒绝重复键并保留新增生成成员名；旧配方不自动升级。见[0.x迁移](docs/migrations/20261025-config-operations-generation.zh-CN.md)、[操作指南](docs/guides/config-operations-generation.zh-CN.md)及[验收证据](tasks/archive/20261025-config-live-operations/VERIFY.md)。

### 本机运维组合（2026-10-25）

- 修正首版 null 准入、组件 schema 归属、来源限制和分阶段关闭；GM 生命周期改为共用 GmComponent。组合故障测试、真实进程、Prometheus 抓取与 Grafana 导入通过。0.x 旧组合蓝图需重新生成，见[迁移](docs/migrations/20261025-local-operations-composition.zh-CN.md)和[证据](tasks/archive/20261025-local-operations-composition-verified/VERIFY.md)。

- 新增 `ops.local-v1`，同一 JVM 组合维护开关和 JVM 监控，严格共享准入、双回环监听、互异凭据和启动失败回滚。详见迁移说明。

### 本机维护开关工程生成（2026-10-25）

- 新增 gm.maintenance-local-v1，Flutter/CLI共用严格准入，输出独立Java21工程：回环Bearer、精确双人审批、dry-run、维护CAS、内存幂等、脱敏文件审计与接入探针。
- Netty HTTP新增显式连接预算；GM固定32连接、64KiB请求、受管IO及关闭提交屏障。前置审计失败阻断，后置失败保留提交事实。
- 真实HTTP/进程、重启、并发幂等、容量/超时和离线构建已验收，仓库quality通过。见[迁移](docs/migrations/20261025-gm-generation.zh-CN.md)及[证据](tasks/archive/20261024-gm-generation/VERIFY.md)。远程、生产持久化、玩家资产、部署和多profile延后。


### 本机 JVM 监控工程生成（2026-10-24）

- 新增 `monitor.jvm-local-v1`，Flutter/CLI 共用严格 schema 与准入，生成独立 Java 21 工程、固定 JVM 快照采样、回环三端点 Bearer 认证及 Prometheus/Grafana 资产。
- 新增受管采样/HTTP 资源及累计3秒关闭预算；旧 exporter 按 family 连续输出并保留旧 timestamp，旧 HTTP 入口收紧精确路由/方法/query/重复认证拒绝。
- 两套空缓存/离线构建、真实进程与 Prometheus 抓取、规则 firing/recovery 已验收；默认 lint 保留两条 `_count` 命名建议，Grafana 未实例导入。见[迁移](docs/migrations/20261024-monitor-generation.zh-CN.md)及[证据](tasks/archive/20261024-monitor-generation/VERIFY.md)。业务指标、profile 组合、远程和部署通知延后。


### CSV 游戏配置启动工程生成（2026-10-24）

- 新增 Dart `config.csv-startup-v1`、Flutter schema 编辑与 CLI，生成强类型 Java record、多表主键/引用检查和不可变启动集合，CSV 修改后重启生效。
- 共享 CSV 加载器严格拒绝坏 UTF-8；`ConfigTableDefinition` 直接构造器新增读取策略参数。生成模式执行完整表头及 16 表/32 字段/1 万行/4 MiB/4096 字节单元格预算。
- 独立空缓存构建、三套生成工程、最大组合、错误脱敏和冲突保护已验收；详见 [0.x 迁移](docs/migrations/20261024-config-csv-generation.zh-CN.md)和[验证记录](tasks/archive/20261024-config-csv-generation/VERIFY.md)。在线配置发布继续保留后续范围；监控独立切片见上方条目。

### 认证 Kafka RPC 独立工程生成（2026-10-24）

- 新增 `zero-rpc-query` 和 Dart `rpc.kafka-query-v1`：复用 common 接口、Kafka adapter、严格 payload codec 和受管线程，生成双 JVM 只读查询工程。
- 外部 SASL_SSL/证书主机名校验、broker ACL、短期 HMAC 身份与精确方法权限；3 秒业务期限、64 在途、无应用自动重试。HMAC 仅签身份元数据，不宣称完整消息签名。
- Flutter 显式入口、严格生成准入、固定源码闭包、真实认证 Kafka 正反路径；[0.x 迁移](docs/migrations/20261024-rpc-query-generation.zh-CN.md)与[验收记录](tasks/archive/20261024-rpc-kafka-generation/VERIFY.md)。配置和监控生成见上方独立切片；其他 RPC 候选仍待接入。

### 四传输诊断生成闭环（2026-10-24）

- 新增 KCP 生成与 Java CLI，复用真实 TLS 服务身份控制面、短期票据和 ChaCha20-Poly1305；外部安全材料不写入蓝图或生成源码。
- TCP 接入增加可选的握手前 socket 上限及 TLS 期限；KCP 控制面采用 64 连接/3 秒，诊断任务和会话有界。
- 引导页、Dart 契约和源码依赖闭包支持四传输十五种组合；`all` 改为四传输，详见 [0.x 迁移](docs/migrations/20261024-network-kcp-generation.zh-CN.md)和[验收记录](tasks/archive/20261024-network-completion/VERIFY.md)。

### UDP 诊断生成与单报文边界（2026-10-24）

- 引导页支持 UDP 单选及与 TCP/WebSocket 任意组合；复用既有 ping/echo，新增 1200 字节双向帧预算、一次发送/3 秒期限客户端。
- UDP 诊断采用 256 地址上下文、30 秒空闲回收、64 个在途任务；修正通用 UDP 接收缓冲的截断边界。
- ProbeServer 改为显式 transport/port 映射；[0.x 迁移说明](docs/migrations/20261024-network-udp-generation.zh-CN.md)包含 API、蓝图与不可靠交付语义，[验证记录](tasks/archive/20261024-network-udp-generation/VERIFY.md)记录实际范围。

### 本机网络诊断生成与 Java 客户端（2026-10-24）

- 引导页支持 TCP/WebSocket 单选或组合，生成独立 `network.loopback-probe-v1` 工程；混入业务或未知配置会阻断。
- 新增 `zero-net-probe`，复用现有 Netty/帧/JSON codec，提供严格 ping/echo 协议、3 秒总期限客户端、启动失败回收与关闭。
- [0.x 协议说明](docs/migrations/20261024-network-probe-generation.zh-CN.md)和[验收记录](tasks/archive/20261024-network-protocol-clients/VERIFY.md)区分已验证范围与 UDP/KCP、鉴权、重连等后续能力。

### 通用数据域 HTTP/API 与服务身份鉴权（2026-10-24）

- 四种通用数据域可通过引导界面显式启用共用 HTTP API；新增 `zero-data-json-http`，复用 Netty、安全 SPI、JSON CRUD 和受管 IO。
- 外部摘要凭据、精确域 × CRUD 授权、loopback 监听、64 在途/3 秒期限；写超时返回结果未知，保留名额直到实际退出。未实现玩家所有权和公网入口。
- 生成 HTTP 启动器和真实客户端验收；缺连接配置失败关闭，PG/Mongo 构造失败回收资源。[迁移说明](docs/migrations/20261024-data-domain-http-auth.zh-CN.md)记录接口和轮换规则，[验收记录](tasks/archive/20261024-data-domain-http-auth/VERIFY.md)记录实际测试边界。

### 通用 Redis 数据域生成（2026-10-24）

- 新增 `data-domain.redis-json-crud` renderer、readiness、源码闭包和验收 CLI；复用现有 Redis/JSON 模块，不改账号/token/cache 行为。
- 连接仅通过 ZERO_REDIS_URI，无 TTL，单文档 CAS、最后操作回放和持久墓碑；运行时阻断无效绑定和多 provider 组合。
- [0.x 迁移说明](docs/migrations/20261024-generic-redis-data-domain.zh-CN.md)说明数据/配置边界；[验证记录](tasks/archive/20261024-generic-redis-data-domain/VERIFY.md)包含独立构建、真实重启及 ACL/AOF 问题修复证据。

### 通用 JSON 数据域生成（2026-10-24）

- 新增 `zero-data-json`：严格 JSON 文档 CRUD API、版本 CAS、operationId 幂等、有界内存 store 与失败分类；不包含网络鉴权。
- 数据域解析加入组合依赖图；未绑定实现的设计数据域保留 gap，runtime 未知 provider、缺组件或未绑定实现会阻断。
- 新增 `data-domain.json-crud` 生成 profile，覆盖有界内存 JSON CRUD；另新增 `data-domain.postgresql-json-crud`，复用 PostgreSQL `bytea` envelope/CAS 存储。
- 0.x 蓝图/API 与生成 profile 变化见[迁移说明](docs/migrations/20261024-generic-json-data-domain.zh-CN.md)，仓库外 Java 21 Maven 编译记录见[任务验证](tasks/archive/20261024-prototype-data-domain-generation/VERIFY.md)。
- PostgreSQL profile 的配置、回滚和真实 Docker 验证见[迁移说明](docs/migrations/20261024-generic-postgresql-data-domain.zh-CN.md)。
- 新增 `zero-data-mongo` 对 `zero-data-json` 的通用闭包与 `data-domain.mongo-json-crud` renderer；复用 BSON envelope、单文档 CAS、operationId 幂等和墓碑，连接从 `ZERO_MONGO_URI`/`ZERO_MONGO_DATABASE` 注入。
- Mongo 通用源码快照排除钱包专用子包和 `zero-game-persistence`，不改变现有钱包行为；真实 Mongo 隔离环境与 Java 21 重启证据见[迁移说明](docs/migrations/20261024-generic-mongo-data-domain.zh-CN.md)。

### B3b 钱包 Outbox 投递与消费者幂等（2026-10-24）

- 新增独立 `zero-outbox-kafka` Adapter、WalletChanged v1 严格 JSON schema、Mongo outbox v2 lease fencing、重试/死信/重放端口和非资产观察投影。
- Kafka broker ack 与消费者 inbox 状态分离；消费者按稳定 source/event key 幂等，毒消息必须持久隔离后才能推进 offset。
- 显式 delivery profile 输出独立 dispatcher/consumer、本地状态/审计重放入口和日志指标闭包；仓库外生成工程已独立构建并验证进程投递与消费者重启去重。
- [迁移说明](docs/migrations/20261024-wallet-outbox-delivery.zh-CN.md)记录 outbox v2 显式迁移与未验证边界。

### B3a 玩家货币账本（2026-10-24）

- Mongo 副本集事务原子更新账户、不可变账本、幂等收据和 outbox；支持重复回放、冲突检测、并发扣减和未知结果按原键核验。
- 新增 account-wallet-mongo-replica-set-v1 固定配方；钱包只开放认证查询和结果查询，客户端发币被拒绝，可信服务端通过持久化端口记账。
- 已进行认证副本集事务与故障测试、仓库外独立构建、真实 PostgreSQL/Redis/Mongo WebSocket 及游戏进程重启验收；单节点测试不覆盖故障切换，outbox 外部投递仍未实现。
- [迁移说明](docs/migrations/20261024-wallet-ledger.zh-CN.md)定义字段/API/配置边界；[验证记录](tasks/archive/20261024-b3a-player-currency-ledger/VERIFY.md)记录命令、结果和未测范围。

### 仓库源码生成、账号登录与 Mongo 游戏主数据（2026-10-24）

- 运行生成重新计算组合计划，阻断结构错误、过期计划和未支持的选项/配置；追加示例保留组件、放置、消息契约与诊断。
- 桌面生成选择当前 zeroServer 源码目录，随工程交付已审查模块依赖闭包、MIT 许可证、原始 POM 和逐文件 SHA256；房间实际调用 zero-room/zero-actor/zero-core。
- 新增 zero-auth 和 zero-auth-redis：PostgreSQL Repository 账号 CAS、PBKDF2 密码哈希、Redis 有限期 opaque token、撤销和共享限流。
- 新增账号示例与双进程生成：登录服务读写账号并签发 token，游戏服务通过只读 Redis 凭据逐请求校验，远程 IO 不进入房间 owner。
- 新增 `zero-game-persistence`：MongoDB 持久映射 principal 与玩家 UID，提供版本化玩家档案/改名和按 `matchId` 幂等结算记录；生成游戏服务新增 `player.profile`、`player.rename`、`match.status`。
- 实测仓库外独立构建与真实 PostgreSQL/Redis/MongoDB WebSocket 闭环，包括重复结算回放、登录/游戏进程重启后的档案和结算读取、房间不恢复、TTL 与 Redis 故障拒绝/恢复。跨文档资产事务、跨游戏服 owner 和房间恢复仍未实现。
- 迁移见 [源码生成与账号登录](docs/migrations/20261023-repository-backed-generation.zh-CN.md)，证据见 [任务验证记录](tasks/active/20261023-repository-backed-generation/VERIFY.md)。

### 原型创建工具全模块核对（2026-10-23）

- 修复角色放置改绑与删除后的残留引用，同步角色、部署和实例组；作用域只允许区域，服务器总览从实际放置读取角色。
- 快速开局支持同一角色的多部署/多区域放置计划；放置可选声明数据域读写范围，旧的单部署字段和未声明范围仍按兼容规则读取。
- 服务器消息关系按 `linkRoutes` 限定端点对与链路方向，不再随意交叉组合生产者和消费者部署；契约端口不一致的消息使用不同路由。
- 多部署路由现在核对两端放置、角色归属和部署引用；生命周期把进程启动与服务就绪分开，业务调用方向只作为提示。
- 二次复查修复保存排序导致的放置误报、空写范围丢失、消息关系的虚假部署组合和跨阶段依赖误判；快速开局角色候选与生成器共用来源，部署编辑分别维护启动与就绪依赖。
- 服务间设置只应用于角色调用；管理入口使用独立 `protocol.admin`，仅内部管理部署有对应监听。显式非法内部端口保留并由 `SERVER-15` 阻断。
- 调整静态与动态文案，补充角色编辑、消息关系、监听、目录展示回归。多部署分配、混合全局/区域数据写权限和运行时通信绑定仍有明确限制。
- 评估与迁移见 [评估报告](docs/archive/20261109-historical-planning/prototype-builder-evaluation-20261023.zh-CN.md)、[迁移说明](docs/migrations/20261023-prototype-evaluation.zh-CN.md)；最终验证见 [验证记录](tasks/archive/20261023-prototype-evaluation/VERIFY.md)。
- 验证：五个模块分析通过；放置读写范围、就绪顺序和多部署路由均有回归测试；Windows release 构建成功。具体数量见任务验证记录。

### 组件层、业务能力与目录补全（2026-10-23）
- 新增顶层 `architecture.components`：组件拥有类别、运行方式（自托管/托管/外部）、部署归属、端口、安全、健康检查、依赖和运维代价；旧蓝图缺字段按空列表读取。
- 新增 12 个通用组件定义（PostgreSQL、MySQL、MongoDB、Redis、对象存储、Kafka、配置中心、API 网关、Prometheus、日志后端、追踪后端、支付网关）。快速开局显式选择或按持久化/观测/运营/消息基线推荐；`deriveDefaultComponents=false` + 空列表表示显式不生成组件。
- 新增 8 个业务能力：玩家档案、背包与物品、货币账本、邮件、聊天、好友与公会、任务与成就、商店结算。能力复用 `role.player`/`role.economy`/`role.social` 等角色时只合并能力与状态所有权，不重复创建角色。
- 数据域写 `componentRef`，可靠事件写 `brokerComponentRef`，支付集成写 `componentRef` 与 `requiresComponent`；新增 `COMPONENT-00..06` 缺口诊断，`DATA-01` 只对未绑定组件的持久化数据域报告。
- 目录新增 `COMPONENT.CATALOG`、`COMM.SCHEMA`、`DATA.BACKUP`、`OBS.INCIDENT`、`BUILD.CICD`、`TEST.CONTRACT`，扩充 `ROLE.CORE`/`ROLE.CAPABILITY` 候选；目录版本 `2026.10.23.1`，选项族 191→197。
- 快速开局新增“通用组件”分组选择、自动推荐开关和选中组件摘要；部署页接入通用组件集合；架构总览新增组件度量、组件清单和设计覆盖行。
- 顶层蓝图 schema 升到 `1.2.0`，主版本仍为 1；旧 1.0.0/1.1.0 蓝图可读。迁移说明见 `docs/migrations/20261023-component-capability-catalog.zh-CN.md`。
- 验证：`prototype-domain` 89 项、`prototype-application` 108 项、`prototype-catalog` 21 项、`prototype-infrastructure` 16 项、`app` 72 项通过；`dart analyze`（domain/application/catalog）与 `flutter analyze`（app）无问题。

### 架构边界一致性 P0–P2 加固（2026-10-23）
- 消息端点不再静默回退：`match.queue` 未选 `room.allocate` 时不再把 `MatchFound` 投给 `role.arena`，而是跳过该消息契约并报 `CAPABILITY-03` 缺口；所有能力消息的生产者/消费者缺失都按同一规则处理。
- 写 owner 可定位：shard/lease 放置参与 `OWNER-03` 冲突检查，缺少 `shardKey`/`leaseKey` 报 `OWNER-05`；全局数据新增 `writeOwner`/`writeMode`，纯全局角色只在 `writeRegion` 激活放置，`OWNER-06` 校验写区域内的活跃写者。混合全局/区域数据的角色保留缺口，不默认所有区域可写。
- 消息与链路绑定：消息契约新增 `linkRoutes`（`from`/`to`/`linkRef`），合同在路由之后生成；`MESSAGE-09` 校验端点对方向；旧/手写契约只有 `linkRefs` 时保留非阻断缺口。`retryOwnerMode=none` 不再写角色，`MESSAGE-10/11/12` 补齐重试模式、命令期限/顺序/幂等/未知结果和至少一次去重。
- 生命周期：启动边由部署 `startAfterRefs` 和有向服务器链路派生（被调用方先启动）；双向链路报 `LIFECYCLE-02`，多部署无可派生依赖报 `LIFECYCLE-01`；总览基线只在存在部署启动边时标记覆盖。
- 数据与执行域：跨服务器持久化数据域报 `DATA-01`（数据服务端点/凭据/安全/故障域尚未建模）；新增 `EXEC-01..03` 校验执行域 owner、模型、shard/mailbox/fencing 组合。
- 投影与状态真实性：服务器关系保留数据域/角色的全部部署对；默认目录状态显示“未逐项核定”，无数据能力显示“无状态”，不再把默认四元组伪装成逐项结论。
- 顶层蓝图 schema 仍为 `1.1.0`，`quickStart` 仍为 `2.0.0`，目录版本未变；新属性为可选，旧蓝图仍可读取。
- 验证：`prototype-domain` 84 项、`prototype-application` 102 项、`prototype-catalog` 21 项、`prototype-infrastructure` 16 项、`app` 70 项通过；`dart analyze` 与 `flutter analyze` 无问题。

### 服务器模块组件与服务器间关系（2026-10-22）
- 新增 `prototype-domain/lib/src/server_module_topology.dart`：`serverModuleGroups()` 按部署汇总角色/放置、数据域、任务、配置集和消息契约；`ServerModuleComponent` 带稳定 ID、来源对象、owner/scope、消息产出/消费方向与补充事实。没有解析到部署的对象进入 `deploymentRef=null` 的“未归属模块”，不静默回落；悬空引用仍由 `SERVER-04` 报告。
- 明确服务器间关系的定义：`serverModuleRelations()` 只派生四类跨服务器事实——调用（`kind=server` 链路）、消息路由（消息端点跨部署，`linkRefs` 为空表示未绑定传输链路）、数据依赖（`kind=data`，只表示数据 owner 在另一台服务器）和热更分发（控制面，不是业务调用）。同部署链路、同部署消息、客户端接入和外部集成不进入该列表。
- 架构总览新增“服务器模块组件”和“服务器间关系”区段：前者按服务器显示组件分组与计数，消息标注“产出/消费”；后者显示来源 → 目标、类别、传输/端口/承载链路，并用“网络/逻辑”区分调用与逻辑依赖。该区段移入 `architecture_overview_modules.dart`，`architecture_overview.dart` 保持 1451 行。
- 这里的“模块”仍是已有归属对象，不新增 `modules[]`、不把 `BUILD.MODULE` 或 `ProviderBinding.moduleId` 当作部署模块；不新增诊断码、不改变 `GenerationReadinessUseCase` 门禁。
- 顶层蓝图 schema 仍为 `1.1.0`，`quickStart` 仍为 `2.0.0`，目录版本未变；无迁移器、无运行时。
- 验证：`prototype-domain` 65 项（新增 11 项组件/关系投影）、`prototype-catalog` 21 项、`prototype-application` 93 项（新增 2 项生成蓝图投影）、`prototype-infrastructure` 16 项、`app` 70 项（总览用例补充组件/关系断言）通过；`dart analyze`、`flutter analyze`、workspace analyze 无问题，Windows Release 构建成功（29.3s），`git diff --check` 无输出。

### 状态 owner 反向核对与生成器归属合并（2026-10-22）
- 新增诊断 `OWNER-04`（error，阻断）：数据域的 `ownerRef` 指向某角色，但没有任何角色在 `stateOwnerFor` 声明该域时，写事实没有可核对的状态所有者。生成器把 `ownerRef` 同时写入数据域 `refs`，悬空引用由 `RULE-01` 报；`OWNER-04` 只核对 owner 角色存在但未声明的情况。若已有别的角色声明该域，`OWNER-02` 已经报出冲突，`OWNER-04` 不再重复。
- 修复生成器的半声明：形态模板与能力模板都命中同一角色时，此前只在角色 `stateOwnerFor` 为空时才合并形态模板的数据域。默认身份开局的 `role.auth` 由能力声明 `data.session` 后，形态模板的 `data.account` 被跳过——数据域 `ownerRef` 指向它，角色却没声明它。实测 288 组“形态 × 规模 × 能力束 × 身份开关 × 房间 owner”中 48 组带此缺口，全部是 `data.account → role.auth`；修复后重新实测为 0 组。
- 校验逻辑从 `validation.dart` 抽到新的 `owner_validation.dart`，`OWNER-02` 的文案、路径和阻断级别逐字保留；`validation.dart` 不再继续膨胀。
- 顶层蓝图 schema 仍为 `1.1.0`，`quickStart` 仍为 `2.0.0`，目录版本未变。行为变化：手写/导入蓝图若数据域 owner 角色没有声明该域，现在会被阻断；快速开局生成结果在默认身份路径下补上 `data.account` 声明。
- 验证：`prototype-domain` 54 项（新增 5 项双向核对）、`prototype-catalog` 21 项、`prototype-application` 91 项（新增 1 项归属合并）、`prototype-infrastructure` 16 项、`app` 70 项通过；`dart analyze`、`flutter analyze`、workspace analyze 无问题，Windows Release 构建成功，`git diff --check` 无输出。

### 区域作用域修正与数据域区域编辑（2026-10-22）
- 修复全局数据域的区域覆盖：`regionScope=global` 的数据域此前把 `regions` 写成只有写区域（`['realm.primary']`），与同一对象的 `replication`（主区写入+只读副本）自相矛盾——副本存在于备区，数据却声明只出现在主区。现在多区域部署下两种作用域都覆盖全部区域，`writeRegion` 仍是唯一写区域；单区域部署不变。
- `REGION-01` 收紧：`global` 的 `writeRegion` 必须是该数据域 `regions` 之一。此前只核对写区域是“蓝图里存在的区域”，指向一个自己没声明覆盖的区域也能通过。
- 新增“数据与持久化”步骤的“数据域区域作用域”区：区域作用域、覆盖区域勾选、写区域与复制/读取策略集中编辑，并显示写 owner 与所属服务器。此前只能展开对象属性 JSON 手写。从 `regional` 切到 `global` 时清掉 `per-region`（不是真实区域），由 `REGION-01` 要求用户选定写区域，不默认编造。
- 放置与部署的区域列表改为读容量模型这一唯一来源，去掉两处写死的 `realm.primary`/`realm.secondary` 副本；生成结果不变，但区域数量变化时不会再出现“部署覆盖两个区域、放置只生成一个区域”的分叉。
- 顶层蓝图 schema 仍为 `1.1.0`，`quickStart` 仍为 `2.0.0`，目录版本未变；`regions` 是既有字段，只是取值被修正，重新生成后生效。
- 验证：`prototype-domain` 49 项（新增 4 项区域写区域/覆盖反例）、`prototype-catalog` 21 项、`prototype-application` 90 项（新增 1 项单区域覆盖）、`prototype-infrastructure` 16 项、`app` 70 项（新增 4 项区域编辑）通过；`dart analyze`、`flutter analyze` 无问题，Windows Release 构建成功。

### 服务器端口冲突判定补齐与监听清单可见（2026-10-22）
- 修复 `SERVER-03` 漏报：此前只在“两条监听的类别不同”时报端口冲突，同一服务器上的两条内部监听（或两条对外监听）占用同一端口不会报告——而这同样会让至少一条监听在启动时绑定失败。现在任意两条监听占用同一端口都阻断，冲突说明改用统一标签点名具体两条监听（如“内部 gRPC:10000 与 内部 HTTP/REST:10000”），不再只说类别。
- 新增 `serverListenerLabel()`（`prototype-domain`）：监听在诊断与界面里的统一写法（类别 + 协议:端口），校验器与总览共用，避免同一监听在多处写法不同。
- 架构总览的服务器卡片新增“监听”一行，列出该服务器的完整监听清单（客户端/对外/管理/内部，含协议与端口）。此前卡片只显示对外服务与访问限制，内部监听只能从某条链路的 `targetPort` 间接推断，或手工打开蓝图才看得到。
- 顶层蓝图 schema 仍为 `1.1.0`，`quickStart` 仍为 `2.0.0`，目录版本未变；`listeners` 字段形状不变，旧蓝图按原值读取。行为差异只有一处：手写/导入的蓝图若存在同类监听抢同一端口，现在会被 `SERVER-03` 阻断；快速开局对话框本就拒绝重复端口，生成结果不受影响。
- 验证：`prototype-domain` 45 项（新增 1 项同类监听端口冲突反例）、`prototype-catalog` 21 项、`prototype-application` 89 项、`prototype-infrastructure` 16 项、`app` 66 项（总览用例补充监听清单断言）通过；`dart analyze`、`flutter analyze` 无问题，Windows Release 构建成功，`git diff --check` 无输出。

### 链路按目标服务器分组与派生监听去重（2026-10-22）
- “链路协议”区从逐条平铺改为按目标服务器分组：组头显示目标部署、组内链路数与该目标已声明的内部监听；组内两条以上时新增“整组设为”，一次把该组全部服务器链路写成同一个监听（一次 `replaceObjects`，不产生逐条中间态）。同进程调用的链路仍显示固定标记，不参与整组设置。
- 修复派生内部监听的重复：此前显式声明 `gRPC:12011` 而服务器 `transport` 也是 gRPC 时，生成器会再追加一条派生的 `gRPC:10010`，同一协议出现两条监听，`portFor` 还会取到派生值而不是用户声明值。现在派生监听只在显式监听未覆盖该协议时生成；显式监听为默认传输设定端口时，链路端口跟随用户声明值。
- 顶层蓝图 schema 仍为 `1.1.0`，`quickStart` 仍为 `2.0.0`，目录版本未变；`listeners` 的字段形状不变，既有蓝图的监听条目仍按原值读取。
- 验证：`prototype-domain` 44 项、`prototype-catalog` 21 项、`prototype-application` 89 项（新增 1 项“显式监听替代派生监听”）、`prototype-infrastructure` 16 项、`app` 66 项（新增 2 项分组与整组写入）通过；`dart analyze`、`flutter analyze` 无问题，Windows Release 构建成功，`git diff --check` 无输出。

### 链路端口显式选择与端口解析收紧（2026-10-22）
- “链路协议”下拉从“协议”改为“协议 · :端口”，按目标服务器的内部监听逐条列出：同一协议开了多个端口时（如 HTTP 的 7000 与 7001），链路必须自己选中其中一条，选中即写入 `transport`、`targetPort` 与 `transportOverride=true`。此前这类链路只能选到协议，端口永远“待定”，`SERVER-11` 无法消解。
- 新增诊断 `SERVER-13`（gap，不阻断）：链路协议匹配目标服务器的多条内部监听，但未声明端口、或声明的端口不在其中——连接位置不确定。选定端口后该诊断消失；服务器级的 `SERVER-11` 仍提示“同协议多监听”。
- 收紧生成侧端口解析：`_ServerProfile.portFor` 不再回落到第一条内部监听。协议对不上就是没有可用端口，交由 `SERVER-08` 报缺口；跨部署链路指向一个声明“同进程调用”的服务器时，不会再被编造该服务器另一条监听的端口（`SERVER-05` 仍按阻断处理这种矛盾声明）。
- `SERVER-12` 保持原义（该协议只有一条监听、链路端口与之不符），与 `SERVER-13`（该协议有多条监听、链路没锁定其中一条）分工明确。
- 顶层蓝图 schema 仍为 `1.1.0`，`quickStart` 仍为 `2.0.0`，目录版本未变；未新增网络运行时或可达性验证。
- 验证：`prototype-domain` 44 项（新增 1 项多监听端口歧义反例）、`prototype-catalog` 21 项、`prototype-application` 88 项（新增 1 项“不借用无关监听端口”）、`prototype-infrastructure` 16 项、`app` 64 项（新增 1 项、改写 1 项链路协议 UI）通过；`dart analyze`、`flutter analyze`、workspace analyze 无问题，Windows Release 构建成功，`git diff --check` 无输出。

### 多协议内部监听与逐链路协议（2026-10-22）
- 快速开局的服务器卡片新增“内部监听”：可为同一台服务器声明额外的内部监听（协议 + 端口），生成时与按“内部传输”派生的自动监听合并写入部署 `listeners`；因此一台服务器可以同时接受 gRPC、HTTP/REST 和自定义 RPC。添加对话框直接拒绝端口越界、与对外端口冲突、端口重复和同协议重复；生成后仍由 `SERVER-03`/`SERVER-11` 复核，不在生成时静默去重。
- 架构编辑器新增“链路协议”区：每条服务器链路单独选择协议，选项来自目标服务器的内部监听；选中后写 `transport`、`targetPort`（该协议监听的端口）与 `transportOverride=true`。A→C 走 HTTP、B→C 走自定义 RPC 不再需要手改 JSON；同一部署内仍固定 `同进程调用`，目标缺对应监听时给出提示但不阻断。
- 新增诊断 `SERVER-11`（同一服务器多条内部监听使用同一协议，链路只写协议时端口不确定）与 `SERVER-12`（链路 `targetPort` 与该协议监听端口不一致），均为 gap、不阻断，但阻止“连接矩阵已闭合”的声称。
- 生成器按目标服务器的协议解析链路端口（`_ServerProfile.portFor`）；协议词表 `serverInternalTransports` 由“内部传输”和“添加协议”共用；`serverInternalListeners()` 成为“哪些监听承接入站调用”的唯一定义。
- 顶层蓝图 schema 仍为 `1.1.0`，`quickStart` 仍为 `2.0.0`，目录版本未变；未新增网络运行时、容器端口映射或可达性验证。
- 验证：`prototype-domain` 43 项（新增 2 项协议/端口反例）、`prototype-catalog` 21 项、`prototype-application` 87 项（新增 1 项监听合并与端口解析）、`prototype-infrastructure` 16 项、`app` 63 项（新增 3 项监听与链路协议 UI）通过；`dart analyze`、`flutter analyze`、workspace analyze 无问题，Windows Release 构建成功，`git diff --check` 无输出。

### 服务器对外服务、连接矩阵与模块归属（2026-10-22）
- 每台服务器新增暴露方式（外部可达 / 仅内部 / 仅本机）、对外协议、对外端口、访问限制、职能（游戏逻辑、战斗与房间、匹配、中心、区服目录、排行与世界 Boss、协调、全局 Actor、发行渠道、GM 管理、审计、定时任务、观测）和热更参与；写入部署对象的 `exposure`、`externalProtocol`、`externalPort`、`restriction`、`logicRole`、`logicRoles`、`hotUpdate`、`listeners`、`endpointRefs`。默认入口进程对外、管理面仅本机、其余仅内部；对外可达默认 `TLS+鉴权`，改成 `无限制` 会被 `SERVER-02` 阻断。
- 模块显式指向服务器：数据域、定时任务和配置集写 `deploymentRef`（多区域保留 `deploymentRefs`），消息契约写 `producerDeploymentRefs`/`consumerDeploymentRefs`，热更任务写 `targetDeploymentRefs`；悬空引用由 `SERVER-04` 阻断。
- 链路在生成末尾统一解析 `kind`（client/server/data/integration）、两端部署、传输、验证、暴露与 `targetPort`；客户端接入来源留空并标记 `externalClient`，同一部署内是 `同进程调用`，服务器间调用使用目标服务器的内部监听协议与端口。目标服务器没有对应内部监听时报 `SERVER-08` 缺口——同一服务器需要对不同来源使用不同协议时，必须补第二个内部监听；快速开局目前只生成一条。
- 热更：`task.hot-update` 写 `targetScope`（all/selected）与目标列表；目标为空、悬空、包含未开启热更的服务器，或 `all` 未覆盖全部服务器，由 `SERVER-06` 阻断。`quickStart.serverSlots[]` 与新增 `hotUpdateTargets` 记录解析后的服务器配置。
- 游戏逻辑服务器由 `logicRoles` 中的“游戏逻辑”识别，不由定位标签推断；没有服务器承担游戏逻辑时报 `SERVER-07` 缺口，空白中心与纯后台拓扑不被阻断。
- 架构总览新增服务器连接矩阵（来源 → 目标、传输、验证、端口、消息数）；服务器卡片与数据域卡片显示对外服务、访问限制、职能和所属服务器。
- 顶层蓝图 schema 仍为 `1.1.0`，`quickStart` 仍为 `2.0.0`，目录版本未变；未新增运行时。
- 验证：`prototype-domain` 41 项（新增 5 项服务器词汇/派生边 + 12 项服务器诊断）、`prototype-catalog` 21 项、`prototype-application` 86 项（新增 5 项生成测试）、`prototype-infrastructure` 16 项、`app` 60 项（新增 2 项、改写 2 项）通过；`dart analyze`、`flutter analyze`、workspace analyze 无问题，Windows Release 构建成功，`git diff --check` 无输出。

### 放置编辑器的保存前拦截（2026-10-22）
- “服务器架构”步骤的角色放置对话框在保存前拦下两类“落盘即错误”的输入：重复放置标识（同一角色 + 部署 + 作用域，此前会静默覆盖既有放置）和重复活跃写 owner（`OWNER-03`）。提示随角色/部署/作用域/所有权模式/活跃开关实时出现或消失，保存被拒时对话框留在原地、不写入任何对象。
- 判定抽到 `prototype-domain` 的 `placement_owners.dart`：`placementIdentityKey`（角色 + 部署 + 作用域）、`placementOwnerKey`（角色 + 作用域，仅 `active` 且 `stateOwnerMode=active`）与两个纯冲突查询函数；领域校验器与对话框共用同一份定义，`PLACEMENT-03`/`OWNER-03` 的判定语义不变，导入或手改的蓝图仍由校验器阻断。
- 引用缺失或空白的放置不再以 `null` 参与重复分组（此前拼接成 `null|null` 之类的键），这类行仍由 `PLACEMENT-02` 阻断。
- 对话框只拦截这条放置自身的冲突，其他诊断不在保存时拦截，避免把无关错误变成无法保存的理由；拦截只解释冲突并点名既有放置 ID，不替用户合并、改 `stateOwnerMode` 或换作用域。
- 顶层蓝图 schema 仍为 `1.1.0`，`quickStart` 仍为 `2.0.0`，目录版本未变；未新增运行时。
- 仍未完成：独立“高级模式”开关，以及三个超过 1500 行、低于 2500 行例外上限的 UI/生成文件拆分。
- 验证：`prototype-domain` 24 项（新增 14 项放置判定）、`prototype-catalog` 21 项、`prototype-application` 81 项、`prototype-infrastructure` 16 项、`app` 58 项（改写 1 项、新增 2 项放置对话框测试）通过；`dart analyze`、`flutter analyze`、workspace analyze 无问题，Windows Release 构建成功，`git diff --check` 无输出。

### 手写消息契约的创建、改绑与删除（2026-10-22）
- “服务器间通信”步骤的消息契约面板支持手写契约：可以新建、编辑和删除；能力派生的契约仍只允许调整 `deadlineMs` 与重试 owner。
- 创建时一次校验会被 `MESSAGE-02..06` 阻断的前置条件（唯一语义 owner、至少一个生产者/消费者、至少一条承载链路、语义、交付、`schemaRef`、`deadlineMs`、唯一重试 owner），不满足时留在表单里逐条提示，不存出立刻阻断设计的半成品。
- 手写契约带 `manual=true`、没有 `capabilityRef`；ID 为 `message.<family>`（小写字母、数字、下划线），与任何既有对象 ID 冲突时拒绝创建，不自动改号。
- 创建、改绑和删除同时写回契约 `linkRefs` 与所绑定链路的 `messageRefs`（一次 `BlueprintEditing.replaceMany`），反向索引按消息 ID 排序；删除时清理反向引用，避免 `MESSAGE-08` 悬空或同一关系两个来源。
- 消息语义/交付/重试 owner 的允许集合抽到 `prototype-domain` 的 `message_vocabulary.dart`，领域校验器与手写表单共用同一份定义；`MESSAGE-02..06` 的判定语义不变。
- 顶层蓝图 schema 仍为 `1.1.0`，`quickStart` 仍为 `2.0.0`，目录版本未变；未新增运行时，也不把 `manual` 契约当作已实现的消息通道。
- 仍未完成：独立“高级模式”开关，以及三个超过 1500 行的 UI/生成文件拆分。
- 验证：`prototype-domain` 10 项、`prototype-catalog` 21 项、`prototype-application` 81 项、`prototype-infrastructure` 16 项、`app` 56 项（新增 8 项草稿校验 + 3 项 UI 测试）通过；`dart analyze`、`flutter analyze`、workspace analyze 无问题，Windows Release 构建成功，`git diff --check` 无输出。

### 配置作用域解析与回退合并（2026-10-22）
- 新增 `ConfigurationScopeResolver`：每条配置路径生成从具体到全局的有序覆盖链——具体落位 → 对象覆盖（角色/执行域/数据域/消息/链路/端点）→ 部署覆盖 → 区域覆盖 → 对象作用域默认值 → 部署默认值 → 区域默认值 → 工程/环境默认值。显式覆盖（带 `scopeRef`）优先于任何不带 `scopeRef` 的同族默认值；同一层出现多个不同值时工具不按定义顺序挑选，而是阻断。
- 计划新增 `configurationScopes`：记录每条路径的覆盖层（作用域、覆盖对象、来源、变更方式、是否允许覆盖、层级）与 `conflictRefs`。链上不保存值，计划包会随工程导出，敏感配置的实际值不会被复制。
- 修复 `ConfigurationResolver` 的两个静默丢失：解析结果此前丢掉 `scopeRef` 与 `unit`，且按 `scope+path` 合并，多区域覆盖会被误判为重复字段；解析键改为 `scope+scopeRef+path`。
- 新增诊断：`CONFIG-02`（同一覆盖位置两个不同值，阻断）、`CONFIG-03`（覆盖对象的作用域种类与配置作用域不一致，阻断）、`CONFIG-04`（作用域有多个实例但配置未写覆盖对象，缺口）、`CONFIG-05`（同一层级无法排序的覆盖，阻断）。
- 生成蓝图因此新增缺口（不阻断）：当某作用域存在多个对象时，`deployment.replicas`、`observability.metrics.enabled`、`backup.schedule`、`gateway.maxConnections` 这类未写覆盖对象的配置会明确报告“作用于哪一个实例未知”。
- 运行时按区域/部署分层加载、热更新生效顺序与缓存回退仍未实现，属 gap；顶层蓝图 schema 仍为 `1.1.0`，`quickStart` 仍为 `2.0.0`，目录版本未变。
- 验证：`prototype-domain` 10 项、`prototype-catalog` 21 项、`prototype-application` 81 项（新增 8 项作用域解析测试）、`prototype-infrastructure` 16 项、`app` 45 项测试通过；`dart analyze`、`flutter analyze`、workspace analyze 无问题，Windows Release 构建通过，`git diff --check` 无输出。

### 入口接入边界与文档收口（2026-10-22）
- 入口角色方向的链路现在显式标记为对外接入边界：缺端口的 `role.gateway`/`role.api` 链路写 `externalIngress=true` 与 `externalIngressRef`，`MESSAGE-07` 缺口文案区分“入口对外边界”和“缺少契约端口”，不再把前者报成后者那种可修复的遗漏。
- 入口边仍然不进入装配图、不阻断设计：客户端接入是外部端点，不是内部能力之间的契约端口。没有为入口新增 `core.ingress` 需求，因为 `GenerationReadinessUseCase` 会把没有垂直能力的需求节点当作生成阻断，新增该节点会让已验收的 room/identity profile 从“可生成”变成“有阻断”。
- 文档收口：[工具契约](docs/prototype/options/tool-contracts.zh-CN.md)补齐结构版本（蓝图 `1.1.0`、`quickStart 2.0.0`）、放置/消息/执行域/区域作用域/`scopeRef` 字段表和装配边与入口边界语义；[组合规则](docs/prototype/options/composition-rules.zh-CN.md)的诊断表补齐触发条件、级别（阻断/缺口/警告）与修复动作；[完整清单](docs/prototype/options/catalog-complete.zh-CN.md)补充协议与消息契约分层、任务与执行域/区域作用域关系、执行域字段与“单线程≠单进程”。
- 迁移说明修正：数据域的 `regions` 为空或 `global` 缺 `writeRegion` 会触发 `REGION-01` 阻断（此前文档写成“缺失不阻断”）；同时写明配置按区域回退合并尚未生成，属明确 gap。
- 验证：`prototype-domain` 10 项、`prototype-catalog` 21 项、`prototype-application` 73 项（新增 1 项入口边界测试）、`prototype-infrastructure` 16 项、`app` 45 项测试通过；`dart analyze`、`flutter analyze`、workspace analyze 无问题，Windows Release 构建通过，`git diff --check` 无输出。

### 消息路由、区域作用域与配置覆盖（2026-10-22）
- 消息按端点派生传输链路：一条链路只表达一个方向，复用已有同向链路（如管理→账号），生产者与消费者相同时落在 `link.<角色>-local` 本地执行域链路；消息 `linkRefs` 不再把反向消息挂在入口链路上。
- 生成的链路现在携带契约端口：两侧端点都有能力契约时写入 `sourcePortRef`/`targetPortRef`，`plans/assembly-graph.json` 首次出现真实装配边（Actor 事件、世界 Boss、排行、审计等内部流）。入口角色没有接入契约，入口方向的消息仍是缺口。
- `MESSAGE-07` 缺口现在指出具体缺端口的端点（例如 `role.gateway`），不再只说“链路没有端口”。
- 数据域新增区域作用域：`regionScope`（`regional`/`global`）、`regions`、`writeRegion`，多区域部署下全局数据声明复制策略；新增 `REGION-01`（阻断）、`REGION-02`/`REGION-03`（缺口）。区域作用域只影响放置和写 owner，不改变业务契约。
- `ConfigValue` 新增可选 `scopeRef`：数据域级配置写明显式覆盖对象（`auth.sessions[].ttl` → `data.session`、`room.maxPlayers` → `data.room`）；配置编辑器保存时保留 `scopeRef` 并显示覆盖对象；新增 `CONFIG-01` 校验不存在的覆盖对象。
- 新增 `PLACEMENT-07`：角色内联 `placements` 指向不存在的放置或别的角色的放置时阻断，避免内联视图与顶层放置不一致。
- 架构总览的数据域卡片显示区域作用域、覆盖区域和复制策略。
- 顶层蓝图 schema 仍为 `1.1.0`，`quickStart` 仍为 `2.0.0`，目录版本未变；按用户确认不做旧 `quickStart` 导入迁移。
- 验证：`prototype-domain` 10 项、`prototype-catalog` 21 项、`prototype-application` 72 项（新增 7 项路由/区域/配置测试与 1 项配置序列化）、`prototype-infrastructure` 16 项、`app` 45 项测试通过；`dart analyze`、`flutter analyze`、workspace analyze 无问题，Windows Release 构建通过，`git diff --check` 无输出。

### 装配图消息追踪与放置覆盖（2026-10-22）

- 装配边新增 `messageRefs`：由消息契约的 `linkRefs` 反向推导，`plans/assembly-graph.json` 现在能看出每条装配边承载哪些消息族，链路仍只负责传输、不复制交付语义。
- 承载消息但链路缺少成对 `sourcePortRef`/`targetPortRef` 时新增 `MESSAGE-07` 缺口：不补造端口，也不阻断设计，但明确“这条交付路径没有进入装配图”。此前这类链路被静默跳过，装配图看起来完整而实际为零条边。
- 新增 `PLACEMENT-06` 缺口：角色既没有顶层 `rolePlacement`、也没被部署 `roleRefs` 列出、兼容字段 `deploymentRef` 也为空时，报告角色没有可解析的放置；草稿仍可保留该角色，但不能声称部署闭合。
- 修复同一消息族被两个能力声明时的 owner 冲突：`admin.accountOps` 与 `audit.write` 都声明 `AuditEvent`，此前会生成两个同 ID 契约并使链路 `messageRefs` 与消息 `linkRefs` 互相矛盾；现在族归数据 owner（`role.audit`），管理面只作为生产者并入端点。
- 新增 `MESSAGE-08`：链路声明的 `messageRefs` 与消息契约的 `linkRefs` 不一致或指向不存在的消息时阻断，避免同一条消息绑定出现两个互相矛盾的来源。
- 组合审阅附录新增装配边列表与“装配边尚未建立”提示，避免只列端口让人误以为装配已完成。
- 验证：`prototype-domain` 9 项、`prototype-catalog` 21 项、`prototype-application` 65 项（新增 7 项装配追踪）、`prototype-infrastructure` 16 项、`app` 45 项测试通过；`dart analyze`、`flutter analyze` 无问题，`git diff --check` 无输出。

### 服务端职责组合、放置矩阵与消息治理（2026-10-22）

- 快速开局从“服务器定位决定职责”改为“业务能力决定职责”：新增全局用户 Actor、匹配队列、房间分配、房间状态、实例注册表、租约、容量分配、区服目录、区服状态上报、排行读模型、世界 Boss、管理账号运营、发行渠道适配、会话签发和审计写入 15 项能力；选择后派生角色、放置、执行域、数据 owner、消息契约、链路和四类验收。
- 中心/登录/核心节点退为部署位置：空白中心合法，不再自动生成 `role.center`、`link.center` 或 `ROLE.COORDINATION`；缺少中心或管理节点时按共同部署处理并暴露 `CAPABILITY-01` 缺口。
- 新增顶层 `placements` 与 `messageContracts`：角色可有多个放置，部署可承载多个角色；消息族拥有语义、交付、顺序、幂等、期限、重试 owner、死信和 schema，链路只负责传输。承载消息的链路不再固定 `request-response`。
- 执行域新增模型、分片键、mailbox、状态后端、背压和 fencing；全局 Actor 默认按 `userId` 单线程分片、持久 mailbox、快照+日志和租约+epoch，单分片时提示容量/可用性限制。
- 房间状态默认归游戏服，中心是显式高级选择；全局 Actor mailbox 统一默认持久；发行渠道与 `REALM.CHANNEL` 分栏。
- 目录新增 `ROLE.CAPABILITY`、`ROLE.PLACEMENT`、`COMM.MESSAGE.SEMANTIC/DELIVERY/GOVERNANCE` 与发行渠道 `DIST.CHANNEL/VISIBILITY/ACCOUNT`，选项 183 → 191，目录版本 `2026.10.22.2`。
- 破坏性变化：顶层蓝图 schema `1.0.0` → `1.1.0`（旧 1.0.0 可读），`quickStart` 扩展 `1.1.0` → `2.0.0` 且不承诺导入旧扩展格式。已验收 room/identity profile 与生成门禁未改。
- 运行时（Actor、匹配、租约、排行、世界 Boss、渠道、审批审计）仍为缺口，未绑定实现。详见[迁移说明](docs/migrations/20261022-role-composition-placements-messages.zh-CN.md)。
- 验证：`prototype-domain` 9 项、`prototype-catalog` 21 项、`prototype-application` 58 项、`prototype-infrastructure` 16 项、`app` 45 项测试通过；`dart analyze`、`flutter analyze` 和 workspace analyze 无问题，`git diff --check` 无输出。

### 商业级快速开局与容量基线（2026-10-21）

- 快速开局新增目标峰值 CCU、容量余量、可用性档位和部署目标；副本由容量推算与可用性下限共同决定，实例组数量与部署副本一致，环境预算按每区域部署预算汇总。
- 商业规模支持单进程拓扑，不再强制拆分；单进程固定 1 副本，自定义节点可覆盖副本数、CPU、内存和单实例容量，定位变化时同步更新传输/验证默认值。
- 观测开启时为商业非单进程拓扑生成独立观测部署和业务到观测链路；关闭身份与会话时移除认证职责、登录部署和 `link.login`。
- 架构总览新增目标 CCU、副本依据、单实例容量、故障域、区域数以及容量/可用性/恢复目标基线。容量是设计假设，不是压测结论或生产 SLO 承诺。
- 修复热更机制选择使用不存在候选值的问题：`HOT.METHOD` 选择“快照切换”，并补充 `HOT.DISTRIBUTE`。
- 验证：`prototype-application` 39 项、`app` 37 项测试通过，`dart analyze` 与 `flutter analyze` 无问题。详见[迁移说明](docs/migrations/20261021-commercial-capacity-starter.zh-CN.md)。

### GM 账号运营与服务器拓扑（2026-10-21）

- 账号运营能力从“身份与登录”迁入 GM 目录：`AUTH.ACCOUNT.CAPABILITY` 替换为主题 17 的 `ADMIN.ACCOUNT.CAPABILITY`；账号结构仍留在登录域，运营能力由 GM 后台承担。
- 快速开局增加单体、网关+逻辑、控制面+数据面、自定义拆分四种拓扑；自定义节点可声明接入、登录、中心、业务、支撑、任务、GM 管理或观测定位，并设置内部传输与服务间验证方式。
- 生成独立 `role.admin`/`deployment.admin`、GM 需求和 `link.admin`；内部服务器链路补充 `COMM.SECURITY` 选择，架构总览新增服务器定位、服务间验证和 GM 账号边界检查。
- 验证：`prototype-catalog` 21 项、`prototype-application` 32 项、`app` 34 项测试通过；`flutter analyze`、`dart analyze` 和 Windows Release 构建通过。详见[迁移说明](docs/migrations/20261021-gm-account-server-topology.zh-CN.md)。

### 快速开局与架构总览（2026-10-21）

- `prototype-builder` 空白蓝图首屏新增快速开局：四种游戏形态、三种规模基线，以及身份会话、持久化、观测、管理接口和热更开关；一次生成接入、逻辑、数据、运行四层架构对象、示例需求、五类验收、目录选择、配置初值和场景参考。
- 新增架构总览：四层拓扑、通信链路与协议、需求所有权、商业基线检查和步骤跳转；生成后自动打开，也可从头部或概览面板进入。
- 快速开局结果以“待确认”和 `quickStart` 来源保存，不绕过生成门禁；已有草案先确认再替换。蓝图、目录和生成 profile schema 未改变，已有蓝图无需迁移。详见[迁移说明](docs/migrations/20261021-quick-start-architecture-overview.zh-CN.md)。
- 验证：`prototype-application` 31 项、`app` 33 项测试通过，`flutter analyze`、`dart analyze` 和 Windows Release 构建通过。

### 目录候选语义核对与拆分（2026-10-21）

- 全面核对目录候选，修复“说明句被当成候选”“一个单选项塞入整张清单”“把建议值/预算维度称为候选实现”等同类问题；候选标签不再包含适用边界，说明统一进入“适用场景/限制”。
- 新增 9 个基础拆分选项：`PROTO.GEN.TARGET`、`CFG.CSV.PARSER`、`BIZ.SOCIAL`、`BUILD.REPRODUCIBILITY`、`RESOURCE.SOURCE`、`SECRET.GOVERNANCE`、`DEPLOY.STRATEGY`、`IDENTIFIER.SUBJECT`、`IDENTIFIER.DETERMINISM`。
- 第二轮继续拆分 21 个复合选项：`AUTH.BALANCE.SCOPE`、`AUTH.REPEAT.LIMIT`、`AUTH.ADMISSION.CONTROL`、`REALM.REGION.ISOLATION`、`REALM.CHANNEL.PARTITION`、`REALM.MATCH.INSTANCE`、`REALM.STATE.REPLICATION`、`REALM.CROSS`、`ROLE.SCALE.DIMENSION`、`CONN.FLOW.OVERFLOW`、`EXEC.CANCEL`、`BIZ.PROTECTION.RISK`、`LOG.RETENTION.ACTION`、`EXT.GM.CONTROL`、`EXT.WEBHOOK.DELIVERY`、`OBS.METRIC.SCOPE`、`OBS.TRACE.EXPORT`、`OBS.HEALTH.OPERATIONAL`、`OBS.ALERT.BEHAVIOR`、`TEST.PERF.METRIC`、`SCHED.PRODUCT`。目录选项从 162 增至 183，目录版本提升为 `2026.10.21.3`。
- 修正关系与文案：`AUTH.GATEWAY`、`ROLE.TOPOLOGY`、`BUILD.MODULE` 改为单选；`ROLE.CORE`、`AUTH.SOURCE`、`CONN.FLOW`、`COMM.GOVERNANCE`、`EXEC.BUDGET`、`OBS.SLO`、`ERR.*`、`LOG.RETENTION`、`EXT.IDEMPOTENCY`、`BUILD.OWNERSHIP/DEPENDENCY` 等按可组合维度改为多选；`CFG.CSV`、`PROTO.GEN`、`IDENTIFIER.MODE`、`SECRET.MODE`、`DEPLOY.MODE` 保留单选。
- 账号能力中的“家庭/组织成员”拆为“家庭组”和“组织成员”；候选区按语义显示“职责、能力项、方案选择、流程节点、建议默认值、预算/目标维度”，流程节点按目录顺序保存并显示序号。
- 蓝图 schema、生成 profile、协议和 Java 输出未变；目录快照 schema 从 `1.2.0` 提升为 `1.3.0`，新增可选 `candidateKind`。旧蓝图中的旧候选值需要重新确认。验证：catalog 21 项、app 29 项测试通过。详情见[迁移说明](docs/migrations/20261021-catalog-candidate-semantics.zh-CN.md)。

### 账号模型候选拆分与说明（2026-10-21）

- “账号模型”拆为单选“账号结构”（单身份账户/多身份账户）和多选“账号能力”（游客升级、账号找回、账号合并、家庭/组织成员、封禁、申诉、账号注销、数据导出）；每个候选直接显示一句业务说明。后续核对已将“家庭/组织成员”拆为“家庭组”和“组织成员”，见上条。
- 选项卡片对带说明的候选使用单选/多选行，明确“只能保留一个”和“可同时启用多项”；目录选项从 152 增至 153，目录版本提升为 `2026.10.21.1`。
- 旧蓝图的账号候选值不再有效，需要重新确认；不自动猜测单身份/多身份。蓝图/目录 schema、生成 profile、协议和 Java 输出未变。验证：catalog 12 项、app 26 项测试通过。详情见[迁移说明](docs/migrations/20261021-account-model-clarity.zh-CN.md)。

### 工作台选项组织、文案与规划重构（2026-10-21）

- 18 步导航按五个阶段分组并显示进度；修复场景参考指向“默认参数”的错误主题映射，步骤编号与目录编号分开显示。
- 既有 152 个目录选项补充中文名称与用途，枚举/作用域/状态/诊断统一中文文案；场景参考页移除重复的技术目录视图，建议可移除。
- 需求表单改为直接编辑并内置多条验收管理；组合审查重构为就绪度、下一步、追踪、缺口、文件预览和导出，阻断项可跳转。
- 新增应用层 `GenerationReadinessUseCase` 并让生成器复用；蓝图 schema、目录 schema、运行 profile 与 Java 输出未改变，第 22 项仍保留在完整快照。详情见[迁移说明](docs/migrations/20261021-workbench-option-organization.zh-CN.md)。

### 功能契约编辑与追踪（2026-10-21）

- 需求编辑器支持输入、输出、执行域、失败策略和资源预算，并写入既有 `attributes.contract`。
- 组合审查新增需求→契约→端口→实现 gap 追踪；无 provider 仍保持缺口，不提升生成承诺。
- 顶层蓝图 schema、生成 profile 和既有文件无需迁移。Flutter 18 项测试及四个 Dart 包分析/测试通过。详情见[迁移说明](docs/migrations/20261021-contract-traceability.zh-CN.md)。

### 功能优先的原型工作台（2026-10-20）

- 需求入口以自定义功能、流程、规则、状态和验收为主；场景配方作为可选建议与验收视角。能力目录成为场景参考页默认视图，配方改从参考卡片应用。
- 蓝图 schema、场景建议结构、组合规则和已验收运行 profile 未改变，已有蓝图无需迁移。
- 验证：Flutter `analyze` 无问题；Flutter `test` 17 项全部通过。详情见[交互迁移说明](docs/migrations/20261020-feature-first-workbench.zh-CN.md)。

### 原型创建工具组合层与首版验收边界（2026-10-19）

- 新增[组合层设计](docs/planning/prototype-builder-composition-architecture.zh-CN.md)，明确需求图、架构蓝图、装配图、能力契约和生成计划的单向职责链，补齐端口绑定、provider/module/artifact/deployment 区分、依赖 DAG、资源预算、生命周期和诊断规则。
- 确认首版蓝图采用版本化 JSON，依赖支持本地项目和远端 GitHub 模块并预留 Maven repositories，页面按自然决策顺序组织，输出工程规划最小协议测试客户端。
- 将仓库外独立构建、测试和最小协议驱动列为第一阶段之后的硬验收；本轮只更新设计文档和迁移说明，不宣称新工具或 provider 已实现。

### 新会话从零实现创建工具（2026-10-19）

- 明确新工具完全从零实现，不复用当前 Java 向导和 Flutter 客户端源码；第一阶段固定为 Windows Flutter Desktop + 纯 Dart 领域包，先完成选项流程输入和前端组织，再逐项补功能与模板。
- 明确输出 Java 工程可以在契约匹配、依赖来源明确且仓库外验证通过时引用 zero-* 制品/适配器；工具本身不依赖 Java 后台。
- 增加可直接复制到新会话的[实现提示词](docs/planning/new-session-prototype-builder-prompt.zh-CN.md)，包含实施边界、领域职责、风险门禁、阶段报告与待确认问题。

### 完整选项、策略与配置清单（2026-10-18）

- 扩展01–21候选库存，第22项保持未命名；增加语义ID、单选/多选/重复对象/流程图关系和作用域，分开设计支持与实现状态。
- 新增组合与规则、类型化配置字段、策略触发与动作、游戏方案配方，覆盖常驻世界、异步回合、实时/帧同步、P2P协调、UGC、全球、弱网、赛事及托管集成等；包含四组逐项完整组合。
- 场景预设保留参数来源，合理但未实现的选项可见；本轮仅修改设计文档，未开始源码重写。见[文档入口](docs/prototype/options/README.md)和[迁移与验证](docs/migrations/20261018-comprehensive-option-catalog.zh-CN.md)。

### 引导工具选型目录与纯 Dart 方向（2026-10-18）

- 按用户 01–21 项建立候选方案、子选项、配置策略、接口职责与游戏场景参照；第 22 项保留未命名，具体支持范围和默认值待逐项确认。
- 更新路线为先确认通用架构选项和契约，再完整使用 Flutter/Dart 重写工具并按架构补全服务端代码；工具侧规划、校验、渲染和写文件不依赖 Java 后台或旧 Java 生成器。
- 归档两份此前单样本优先的规划草案，同步产品、架构、工具入口与协作规约。本轮仅改文档，源码及当前生成行为不变；见[迁移与验证说明](docs/migrations/20261018-wizard-option-catalog.zh-CN.md)。

### 服务端原型生成方向与组织调整（2026-10-18）

- 产品主目标转向从游戏需求创建独立服务端原型，建立需求规格、业务规划、生成交付与逐需求验收的文档入口及阶段路线。
- Java 创建工具迁至 `tools/prototype-wizard/`，Flutter 迁至 `tools/prototype-desktop/`；同步构建、打包、服务 JAR 定位与预览夹具路径，修正打包成功码传播。
- 归档七份旧目标、路线、评估及向导需求快照；现有运行时架构保留为参考，现有代码能力不因产品转向自动升级为已满足需求。
- 路径迁移与验证见[说明](docs/migrations/20261018-prototype-direction.zh-CN.md)。本轮未实现新的需求规划或生成行为。

- 根据框架缺口清单补齐可验证的运行时与生成链切片：WebSocket 服务器生命周期与帧预算、JSON codec 及同步/异步 handler 映射、Protobuf codec 与 protoc runner、OIDC/远程配置/集群热更/CGLIB/Trace 中立契约、类型化脚手架选择、TCP 生成装配、Kubernetes Helm 资源生成和 `runVerification` 任务语义。后续补齐 local Protobuf v1 官方 Java/C# 产物与业务映射、KCP 监听及受信控制面、双/三 JVM 角色拓扑验证；外部能力允许生成显式适配契约，实际 provider 与业务绑定由应用完成，不兼容模板组合仍拒绝；详见[缺口补全迁移说明](docs/migrations/20261016-framework-gaps-wizard.zh-CN.md)。

- 向导 schema v3 增加结构化实现配置、环境草案、依赖关联与实现范围；Flutter 改为扁平布局、桌面步骤导航和互斥展开，点击选项同步选中。计划页汇总框架实现与生成器装配缺口并阻止生成；存储/缓存选择驱动脚手架组件。迁移与验证见[向导配置与交互说明](docs/migrations/20261015-wizard-configuration-ux.zh-CN.md)。

- 拆分交互式向导的能力模型：通信治理、配置管理、观察性、GM/后台与热更新各自拥有独立字段和 schema 选项；schema v2 与 plan 的 `moduleDetails` 提供实现方式、配置键、依赖、外部服务和边界说明，Flutter 支持模块/选项两级展开。0.x 请求不再接受旧的 `observability=gm`/`hot-update` 混合值，迁移与验证见 [向导模块详情与治理拆分迁移说明](docs/migrations/20261015-wizard-module-details.zh-CN.md)。

- 完善向导 Flutter 客户端：服务 API 地址可配置并持久化，统一显示 REST 错误与任务终态，支持 schema/任务重试；通过真实 Java REST local 生成验收，覆盖 inspector、代码生成、Maven test 和 local smoke。详见 [Flutter 与端到端生成迁移说明](docs/migrations/20261015-wizard-flutter-e2e.zh-CN.md)。

- 为向导客户端增加 Windows x64 Release 便携 ZIP 构建与 SHA-256 清单脚本，以及 Debug/Release 本地启动脚本；不提供 MSI/安装器。详见 [Flutter 打包迁移说明](docs/migrations/20261015-wizard-flutter-packaging.zh-CN.md)。

- Flutter 启动时先探测向导 REST schema；服务不可用时自动启动随包 Java JAR，并在退出时仅清理客户端拥有的服务进程。Release 包增加 `service/zero-wizard.jar`、Maven Wrapper 与最小生成资源 checkout；客户端明确检查 Java 21+，打包构建在系统 Maven 不可用时回退到仓库 Wrapper。详见 [Flutter 服务自动启动迁移说明](docs/migrations/20261015-wizard-flutter-service-autostart.zh-CN.md)。

- 收紧交互式向导 Java/REST 契约：CLI 与 REST 共用请求校验，非法 JSON、字段、body 大小、方法和任务路径均返回稳定错误 envelope；任务日志/结果边界和服务关闭清理得到验证。详见 [向导契约稳定化迁移说明](docs/migrations/20261015-wizard-rest-contract.zh-CN.md)。

- 修正异步持久化调度 API 基线，使兼容性门禁与当前 `CompletionStage` 契约一致；同步修正能力台账中 AOI、状态同步和帧同步证据引用，避免旧测试名称与当前实现不一致。
- 新增独立 `tools/prototype-wizard/` Java 21 向导与 `tools/prototype-desktop/` 桌面客户端：CLI、REST 和 UI 共用版本化问答模型，可读取本地或公共 GitHub catalog，生成前展示模块、配置、外部服务和能力缺口。详见 [交互式向导 v1 迁移说明](docs/migrations/20261015-interactive-wizard-v1.zh-CN.md)。

### 产品目标复查修复与玩家链路（2026-10-14）

- Repository 公开示例采用默认受管远程 IO；Center/Logic Kafka 示例补齐短期服务身份签验、启动前校验与真实双 JVM 验收。
- NPC tick 改为有预算的轮转扫描，取消预先全量候选复制；失败事件携带统一异常、原始原因与当前 trace。
- 便利内存 Repository 对齐标准 local 的初始版本、删除后旧写和批量错误分类。
- 持久化调度 SPI 接收异步任务；部分落库失败和异步失败可观测，受管实现复用 PeriodicAsyncTask。
- World/Ranking 移除自动字符串序号入口与无界历史索引，统一显式序号；排行榜失败准入不发布目录，查询按赛季代际判断。
- CachePolicy 拒绝尚未实现的 stale=true，避免接受无效配置。
- 生成类型化异步 BO 和帧端点；local 模板返回真实结果 DTO，从 RepositoryCatalog 绑定正式玩家档案。
- 可选 Actor 上下文桥传递可信身份、trace 与剩余期限；保存成功后回到绑定 lane 更新版本，保留新脏代际。
- 每日奖励提供已认证 TCP、一次聚合 CAS 与有界待通知重放配方；真实 PostgreSQL runtime 重建验证恢复，不承诺跨资源 exactly-once。
- 包含破坏性 API、模板协议与示例 schema 变更；步骤和验证边界见[迁移说明](docs/migrations/20261014-product-goal-remediation.zh-CN.md)。

### 模块接入与常见场景应用（2026-10-12）

- 新增 `examples/module-recipes` 的七个独立可运行应用：基础运行时、事件/Actor、服务发现、正式 NPC、所有权、GM/REST、生产配置诊断。
- 提供真实 API 调用、受管生命周期、中文注释、可检查结果，以及幂等、非法输入、旧租约、审批/权限和缺失配置等失败场景。
- 更新 16 个模块的接入卡片和模块内示例导航；其他模块继续使用已有网络、存储、RPC、玩法与运维场景。
- 8 项测试、七个 main 与质量检查通过；仅新增示例，无框架 API、协议或存储迁移。命令与验证边界见[迁移说明](docs/migrations/20261012-module-recipes.zh-CN.md)。

### 新增 examples 审核修复（2026-10-12）

- 每日奖励改为玩家库存与领取日期的一次版本条件写，按服务端日期限领并固定奖励，拒绝时钟回拨；消除跨玩家幂等键串用、换键增发和双写部分提交风险。
- 玩家职责示例修复 UID 哈希碰撞、失效会话建角、认证前踢线、重复登录路由漂移、角色缓存版本及注册表不一致；补充 ErrorCode 和调用线程约束。
- AOI 演示真实快照/增量版本和全量恢复，帧同步验证实际输入消费及通知；补齐中文注释、失败边界和运行提示。
- 重写 62 张模块接入卡片与 62 份模块示例导航，链接真实 API 调用与测试，明确外部验证和跳过边界。
- 四组件探针使用随机记录、写后读及清理；脚本隔离项目、恢复环境变量、保留数据卷并以独立 JVM 运行，修复 SDK 在 Maven 内退出的线程/classloader 问题。
- 4 个场景共 18 项测试、Checkstyle、PMD、SpotBugs、JaCoCo 和真实四组件探针通过。示例 API/schema 与命令调整见[迁移说明](docs/migrations/20261012-examples-review.zh-CN.md)。

### Module access examples

- 新增 `examples/module-access`，为 62 个 `zero-*` 模块和根 examples 场景入口提供 63 张最小接入卡片。
- 每张卡片包含依赖坐标、核心 API、可运行场景、验证命令和线程/资源边界；各模块 examples README 已补充卡片链接。
- 仅新增文档和导航，不改变公共 API、运行时行为、协议格式或依赖方向。验证记录见 [模块接入示例迁移说明](docs/migrations/20261012-module-access-examples.zh-CN.md)。

### Multi server player example

- 新增 `examples/multi-server-player`，覆盖玩家注册、登录、创建角色、断线重连，以及登录服、中心服、逻辑服的职责切分。
- 增加 Kafka metadata、Nacos 注册查询、MongoDB/Redis 读写的 Compose 连通探针；玩家业务流程目前在单 JVM 内使用内存 Repository/Cache，RPC 契约尚未装配远端通信。
- 仅新增示例和文档，不改变公共 API、生产运行时或协议兼容策略。验证记录见 [多服务器玩家示例迁移说明](docs/migrations/20261012-multi-server-player.zh-CN.md)。

### Business development vertical slice

- 新增 `examples/business-slice`，以每日道具领取演示协议生成、玩家业务服务、Repository/缓存替换、幂等、内部事件、日志、指标和回归测试。
- 根 examples 导航以及 `zero-data`、`zero-cache`、`zero-event`、`zero-server-starter` 模块入口指向该业务开发示例。
- 仅新增示例和文档，不改变公共 API、协议格式、运行时行为或依赖方向；无生产代码迁移步骤。验证记录见 [业务开发纵向示例](docs/migrations/20261012-business-slice.zh-CN.md)。

### Module examples and usage notes

- 为全部 Reactor 模块新增模块级 `examples/README.md` 入口：能力模块提供代码入口与依赖选择说明，Parent/BOM、runtime provider 和 Adapter 说明装配边界并链接到可运行场景。
- 根 `examples/README.md` 增加模块示例索引；补充线程归属、资源关闭、可选 Adapter 和外部中间件前置条件。
- 仅增加文档与示例入口，不改变公共 API、运行时行为、协议格式或依赖方向；无需迁移代码。
- 验证记录见 [2026-10-12 模块示例](docs/migrations/20261012-module-examples.zh-CN.md)。

### 项目验收与异步 Adapter 准入修复（2026-10-11）

- Adapter 异步操作在通知完成回调前释放 in-flight 配额；回调立即发起下一次调用不再被误判为容量耗尽。修复分类异常时结果可能悬挂的问题。
- 独立 Redis 消费者示例的 direct IO 负例改为显式注入 direct 执行器，匹配默认 builder 按需创建受管 IO 的当前契约。
- 行为与验证边界见 [迁移说明](docs/migrations/20261011-project-review.zh-CN.md)。

### GitHub Actions 验收修复（2026-10-11）

- 同步已合并的 Netty/Jedis 升级依赖清单；统一入口验证 Maven Wrapper 的版本与下载文件一致性，避免重复固定历史版本。
- 修正事件/Actor 示例的执行器依赖断言、Kafka 示例的 SNAPSHOT BOM 版本及脚手架 CLI 退出码矩阵的完整运行时类路径。
- 配置热重载示例在启动前显式安装本地手动请求授权回调，恢复合法更新与非法数据保旧闭环，保留框架默认拒绝策略。
- macOS 平台事务测试改用真实临时目录，保留脚手架事务拒绝符号链接路径的保护。迁移和验证范围见[说明](docs/migrations/20261011-ci-actions-repair.zh-CN.md)。
### 开箱即用与轻量接入修复（2026-10-11）

- 精简 Production 装配默认延迟创建受管 IO，最小 Redis 工程不再依赖业务模板执行器；显式不安全执行器有稳定提示。
- 中立 healthSnapshot 提供运行期 READINESS，Production 状态增加 runtime/settings 快照；五类 Adapter 使用独立运行预算，Redis 数据/缓存共享。
- 新增 RuntimeModule.component 延迟工厂、依赖声明和自有资源回滚；catalog bindings 从一份声明生成元数据与安装代码。
- 生成工程自带 Maven Wrapper；Runner 统一 components/catalog 参数并按所选依赖安装，刷新当前生成器避免旧 SNAPSHOT 混用。文档示例、版本和迁移步骤同步修正。
- 公共 API、配置迁移及验证边界见 [迁移说明](docs/migrations/20261010-runtime-adapter-recovery.zh-CN.md)。

### Runtime Adapter 恢复与自定义组件入口（2026-10-10）

- Redis 数据/缓存共享运行时健康与准入状态；MongoDB、PostgreSQL、Kafka RPC、Nacos 接入同一健康、降级、探测恢复契约。远程读取失败和未知写结果采用不同安全错误码，未知结果不自动重发。
- 真实 Redis 断连/无响应演练修复 Repository 作用域覆盖准入与未知结果错误码的问题，保留跨模块框架 ErrorCode；无需增加数据模块对 runtime 的依赖。
- `RuntimeModule.value(id, key, value)` 提供 Java 最短显式安装入口，scaffold catalog 示例使用同一模块安装方式。新增的执行器依赖在规划阶段显式校验。限制和验证见 [迁移说明](docs/migrations/20261010-runtime-adapter-recovery.zh-CN.md)。

### 全量审计第二轮复核增量（2026-10-10）

- 修复 World/Ranking 归档水位使用字符串字典序的问题，新增显式单调 `long` 序号契约；日志尾帧读取改为 fail-closed，Actor/Event 执行域配置与热更能力描述同步收紧。

- HTTP 请求/响应期限接入 `ServerOptions`，保留 30 秒默认值；修正迁移退役 ID 语义和磁盘容量指标类型。详见 [复核增量迁移说明](docs/migrations/20261009-audit-round2.zh-CN.md)。

- AOI 等值换引用、KCP 冻结期进度超时和监控标签命名空间已补齐；GM 幂等容量达到上限时继续 fail-closed，未知副作用结果需经业务状态核对后人工收敛。
- EventRuntime 按共享能力模型声明执行器依赖，并使用受管 backgroundExecutor 派发，避免逻辑执行器上同步等待事件时自等待；Kafka RPC 响应发送增加三次失败终止边界，终止后提交 offset 并产生观测，不提供持久 DLQ。

### 全量审计第二轮收口（2026-10-09）

- Actor handler 超时会隔离对应 lane 并拒绝后续消息，实际异步任务完成前不释放串行许可；运行时生命周期、Nacos SDK 等待和 Kafka 生命周期操作采用有界预算及状态隔离。
- durable journal 升级到 schema v2，保存重放水位；World 和 Ranking 通过显式确认/归档边界保留幂等收据，拒绝无法安全重放的过期请求。
- CSV 热重载必须经过显式授权端口；当前仅交付本地 CSV 配置替换，CGLIB 修复、ClassLoader 插件化和集群同步仍未交付。
- 玩家连接关闭通过 `PlayerConnectionCloseCoordinator` 携带精确 `sessionId` 协调 logout，迟到关闭不会移除替换后的新会话；Windows 输出路径拒绝 Unicode 上标数字形式的 COM/LPT 保留设备名。
- 保留 `ZeroReader.readPresenceBits(int)` 既有 API。0.x 调整、验证和能力边界见 [迁移说明](docs/migrations/20261009-audit-round2.zh-CN.md)。

### 审计遗漏 F1/F2 修复（2026-10-09）

- 玩家 logout 清理投递失败后保留有界精确身份意图，支持相同请求重试；在途合并、观察者取消隔离，替换登录使旧清理失效。待清理 UID 上限 4096，满额在解绑前以 `ZERO-PLAYER-CLEANUP-CAPACITY-EXCEEDED` 拒绝。
- Java 生成计划校验类型与包前缀、单元声明与真实导入、不同导入之间的名称冲突；冲突绑定 `DSL_VALIDATION_FAILED`，在写盘前拒绝。合法跨包无引用同名及 `Class` 枚举继续支持。
- 0.x 调用方调整与验证见 [迁移说明](docs/migrations/20261009-audit-f1-f2.zh-CN.md)。

### 审计复查后续修复（2026-10-08）

- 修正替换登录与 logout 清理交错时的成功结果；Frame 新增可观察、失败可重试的 `closeAsync()`，同步 `close()` 不再把排队清理当成完成。
- Java 生成模板避免 JDK 类型/注解/异常名称遮蔽，补齐真实 runtime 导入符号冲突校验和生成后编译回归。
- 架构门禁增加继承/profile 生产图、环检测及审核清单，CI 接入隔离正负夹具；Redis 独立消费者显式接入受管 IO。
- API 检查改用进程内 javap；消费者脚本支持 Windows 本地编码日志的 ASCII 成功标记读取，保留退出码和新鲜 XML 校验。
- 0.x 关闭行为及生成命名迁移见[后续修复迁移说明](docs/migrations/20261008-audit-followup.zh-CN.md)。

### 审计 B6 修复（2026-10-08）

- validate 增加只读输出归属预检；类型深度、目标语言名称与可移植路径提前校验，feature 顺序和生成行尾固定。
- 输出事务 schema 2 区分 PREPARED 回滚与 COMMITTED 清理；四个公开单语言入口统一受管，删除 GeneratedOutputPlan 无参构造。
- 脚手架首建完整 staging、全量冲突预检、共用工程锁和恢复日志；force 不覆盖不同内容，模板替换只执行一次。
- 当前版本构件解析、Adapter 新报告覆盖与 CI 模式/退出码门禁加强。迁移及验证边界见 [B6 迁移说明](docs/migrations/20261008-audit-b6.zh-CN.md)。

### 审计 B5 修复（2026-10-08）

- 生命周期状态申请与用户钩子分离，相反过渡快速拒绝；STOPPED 后 close 直接到 CLOSED。维护停止使用可配置预算，执行器按 timer→worker 顺序共享累计关闭预算。
- Event 增加逆序 `afterPublish` 完成钩子，续调拒绝保留原业务失败和死信；通用重试/幂等仍未实现。
- World 迁移收据默认最多 4096 条且不淘汰旧收据，共享 scheduler 支持多服务；Scene 缺失移动统一领域错误。Room 创建回调锁外执行，准入有界且 CLOSED 冻结。
- NPC 修改入口改为 `spawnAsync`、`despawnAsync`、`tickAsync`，与 zone lane 串行；Logic 会话加强连接身份、关闭、容量、属性类型及请求统计原子性。
- 0.x API 和行为迁移见 [B5 迁移说明](docs/migrations/20261008-audit-b5.zh-CN.md)。

### 审计 B4 修复（2026-10-08）

- TCP 顺序入站增加活动帧与排队帧的计数/字节预算；扩容、启动资源回收、出站预算诊断和连接关闭错误码修正。
- Kafka handler 前重检期限，统一拒绝观测并限制 envelope 总量；Nacos 缓存填充受失效代际约束，监听失败历史最多保留 256 条。
- 缓存条件失效处理并发同版回填，写入增加独立观察超时，健康恢复需要成功证据及外部故障凭据；泛型组合键沿继承链解析，耐久信封比较避免重复编码。
- KCP 响应逐帧等待本地接收，静默接收屏障覆盖 ACK-only、未完整/乱序分片和延迟 FEC；可能保守拒绝迁移。
- 0.x API、配置和行为迁移见 [`docs/migrations/20261008-audit-b4.zh-CN.md`](docs/migrations/20261008-audit-b4.zh-CN.md)。

### 审计 B3 修复（2026-10-08）

- ownership 迁移拒绝 checkpoint 回退和不完整历史恢复；fenced state 在重放 request receipt 前验证当前 lease。内存 receipt 与 ranking receipt 达到容量后明确拒绝新键，不淘汰仍可重放的历史。
- `PlayerLoginResult` 增加不透明 `sessionId`，`PlayerService` 增加 `logout(PlayerLogoutRequest)`；本地服务拒绝 UID 双重在线，迟到连接不会解除替换会话。
- 本地排行榜按 `(uid, idempotencyKey)` 保存精确请求指纹和结果，同键不同请求拒绝；帧同步按活跃参与者保存输入序号水位，重放输入对齐当前帧，提交 trace 由 tick 命令提供。
- 0.x API 和运行时接入变化见 [`docs/migrations/20261008-audit-b3.zh-CN.md`](docs/migrations/20261008-audit-b3.zh-CN.md)。

### 审计 B0–B2 修复（2026-10-08）

- 完成审计编号建账、重复项归并和历史处置核对；修复 GM 授权默认拒绝、可信双人复核、审计写入确认、代理链来源解析、幂等终态留存和失败可观测性。
- GM 指纹改为长度前缀 HMAC；风险等级强制审批；拒绝、重放、幂等和审计失败进入统一安全边界记录。
- `SecurityContext` 改为不可变类并加入本地单调到期预算，防止墙钟回拨复活已过期上下文。
- GM 响应新增业务提交状态、审计失败和幂等记账失败字段；DSL、权限和诊断输出边界收紧。
- 0.x 迁移细节见 [`docs/migrations/20261008-audit-b0-b2.zh-CN.md`](docs/migrations/20261008-audit-b0-b2.zh-CN.md)。

### 审计 N1–N9 事实复核（2026-10-07）

- GM 标准入口绑定 DSL 实际目标和请求目标，命令或策略任一要求审批即验证，预演和幂等重放同样受闸门约束。
- Java/C#/TypeScript/GDScript presence 读取改为显式传入 schema 字段数，仅展开已知位并跳过未知位图；删除无参读取入口，需重新生成协议代码。
- 内存 ownership 路由过期后仍拒绝 epoch 倒退和同代其他 owner；保留同 owner 同代续租。
- 告警 YAML 拒绝控制字符及非法 PromQL 标识符，分别处理 PromQL 与 YAML 转义。
- N9 独立复核补齐 YAML 非法 Unicode 校验：拒绝 U+FFFE/U+FFFF 和孤立 UTF-16 代理项，避免整份规则无法解析；保留合法补充字符（如 emoji）。
- N1/N2/N5/N8 经源码、契约和针对性测试复核不作为缺陷修复。详见[复核报告](docs/audits/2026-10-06-full-code-audit.zh-CN.md)和[迁移说明](docs/migrations/20261007-audit-n-series.zh-CN.md)。

### 全量审计收尾（2026-10-07）

- 修复共享调度器 Room 实例错路由、Mongo 批量 CAS 逐项结果、缓存单飞准入与失败返回形式、本地进程控制令牌残留。
- 错误帧使用独立 ERROR 位，HTTP metadata 校验增加超时，KCP 拒绝无法覆盖绑定预算的票据；签名采用无歧义编码与 HMAC，补齐指标及日志转义。
- 删除不保证唯一性的 hash UID 工厂，要求权威账号映射；World 确定性分片并移除无效枚举，Frame 拆分参与者预算并提供 leave，GM 区分幂等错误状态。
- 收紧 Kafka 默认 fetch/poll 预算、ownership 时间粒度及 epoch 溢出，统一 Actor 关闭责任与 NPC 领域错误。原审计误判和既有设计约束按证据关闭。
- 破坏性 API、旧签名失效、无旧 UID 数据兼容和完整验证边界见[迁移说明](docs/migrations/20261007-full-code-audit-remediation.zh-CN.md)。

### 用户流程可靠性修复（2026-10-06）

- local demo 与 TCP 共用异步 BO，业务完成后记录成功/回包，失败保留稳定错误码；本地 TCP 显式使用仅限回环的 unmanaged 工厂，生产工厂策略不变。
- GM REST 改为严格 JSON；dryRun 必须是显式 boolean，响应增加追踪及安全结果字段，并按错误分类返回 HTTP 状态。
- run/demo 改为前台示例；serve/status/stop 通过真实 JVM 身份和就绪令牌管理本地长驻进程，等待优雅退出并保留日志。
- /health 保持存活语义，新增显式注入的 /ready（未接线默认 503）；修正 net-only manifest 对外部中间件的误报。
- 0.x 行为调整、升级步骤与验证边界见[迁移说明](docs/migrations/20261006-user-flow-reliability.zh-CN.md)。

### 全仓可靠性复核（2026-10-05）

- 本地告警在 sink 失败后保持可重试；持续满足条件时下次评估重投整条事件。单次 Prometheus 抓取对同名同标签序列按样本时间只输出最新值，同时间戳取后记录；注册表历史保留。
- API 符号门禁忽略不属于二进制方法描述符的 `synchronized` 修饰符，线程语义仍需单独审查。迁移与验证边界见[说明](docs/migrations/20261005-full-reliability-review.zh-CN.md)及[报告](docs/reports/full-reliability-review-20261005.zh-CN.md)。

### 数据、同步与 Kafka 性能修复（2026-10-05）

- Envelope CRUD 移除仓库级串行锁，显式注入受管 IO executor；生产便利工厂默认提供虚拟线程 remote IO，生产数据 provider 拒绝内联执行器。
- 三类数据驱动下推分块批量和分页；直接 PostgreSQL settings 工厂统一使用 HikariCP；持久化 flush 默认跨脏键最多 16 个在途保存，保留逐项确认与失败脏数据。
- SyncEnvelope 提供深不可变 payload 的一次准备、多观察者复用摘要；KCP Context 复用各方向 Cipher。Kafka production 成功事件改用计数观测，reply topic 配置改为实例独占 topic 的前缀，保留安全日志与请求签名。
- Kafka consumer 只提交成功终态的实际分区 offset；持久化失败诊断按脏对象代际隔离；帧同步增加可配置远期输入窗口；房间创建与首个命令线性化，保留可注入调度器和同步创建入口。
- 0.x API、执行域、部分提交及 Kafka ACL/provisioning 迁移见[迁移说明](docs/migrations/20261005-performance-issues.zh-CN.md)；逐项真实问题、设计边界与验证见[专项报告](docs/reports/performance-issues-20261005.zh-CN.md)。

### 反馈专项：RPC、网络、数据与边界适配（2026-10-04）

- Kafka RPC consumer 将业务 listener、反序列化后的用户回调和 response completion 移出 poll 线程；每分区顺序、应用执行器、批次处理预算和 `max.poll.records` 均可配置，默认批次上限为 100，避免慢 handler 长时间占用 poll 线程。
- 网络生命周期将同一连接的 replay 判定按到达顺序协调，超时任务使用连接执行器；TCP 业务帧顺序保护为 opt-in，业务帧也会刷新心跳活动计数。协议格式未变，当前 replay nonce 仍是连接内接收序列的合成值，真实发送方 nonce/单调序列号仍需后续协议扩展。
- Redis、Envelope repository、Nacos、runtime、EventBus、GM 幂等、分层缓存、GameActorGateway 和 NPC zone 修复了阻塞调用、锁内外部调用、失败授权锁死、重复 message id、L2 故障穿透和并发容器访问等已确认问题；执行器、冷却窗口和 TCP 顺序策略由装配方决定。
- 0.x 行为变化、配置示例、验证命令和剩余限制见[反馈专项迁移说明](docs/migrations/20261004-feedback-hardening.zh-CN.md)及[专项报告](docs/reports/feedback-hardening-20261004.zh-CN.md)。

### 帧同步容量复核（2026-10-04）

- `MARK` 缺失输入策略在消费玩家最后一条待处理输入后释放空玩家槽位，避免长运行对局累计不同玩家后永久拒绝新玩家；`REPEAT_LAST` 保留历史的行为不变。非重复上一输入的策略不再逐帧复制无用历史。见[迁移说明](docs/migrations/20261004-frame-sync-capacity.zh-CN.md)和[复核报告](docs/reports/concurrency-performance-followup-20261004.zh-CN.md)。

### 并发、异步与性能专项修复

- 修复 Actor/Player/RPC/KCP/HTTP 的异步异常终结、Scheduler 执行器与 timer 失败资源回收、KCP 锁顺序、UDP 异步发送错误丢失、Redis KCP 低容量连续调用与 Kafka 超时记录滞留。
- 缓存取消与物理 IO 完成分离，落实加载/写入准入及非递归完成；修复 Redis 未版本化覆盖写、PostgreSQL 并发幂等提交与 release 后 epoch 重用、本地 ownership 原子 fencing。
- 修复重复 drain、配置 watcher 自等待与提交失败残留、持久化 timer 迟到登记及快照失败悬挂；为 GM 内存去重记录增加容量与到期回收。
- Room 回滚检查点复用不可变视图以减少热点分配；NPC 零预算直接跳过并在预算耗尽后停止扫描。
- 同步 API 快照中一处已在 2026-09-30 迁移说明记录的 `RuntimeAssemblyPlan` 构造器变化，恢复符号门禁与当前契约的一致性。
- 取消、容量、装配及 drain 行为变化见[迁移说明](docs/migrations/20261003-concurrency-async-performance.zh-CN.md)，证据见[专项报告](docs/reports/concurrency-async-performance-20261003.zh-CN.md)。

### 首次运行路径与脚手架入口

- Java Runner、Doctor 和批量脚手架验证优先使用仓库 Maven Wrapper，并支持 `ZERO_MAVEN_CMD` 显式覆盖。
- 脚手架默认依赖版本统一为 `0.1.2-SNAPSHOT`；`RunLocalPrototype` 的参数错误输出 `RUNNER-INVALID-ARGUMENT`，环境错误输出 `RUNNER-ENVIRONMENT`。
- `NewLocalGame --help` 不再触发 codegen 构建；正式生成会先检查 Java 21，并给出可执行的环境修复提示。
- local 生成项目 README 和业务指南收敛为“运行、阅读业务指南、完成第一处业务修改”的三步路径，提供移动坐标修改与测试反馈示例，并澄清 demo 内嵌 BO 和独立异步适配器的区别。
- 这是 0.x 默认值与开发入口行为变化，详见[脚手架首次运行迁移说明](docs/migrations/20261003-scaffold-onboarding.zh-CN.md)。

### 可靠性审查修复与显式耐久提交

- 修复 Kafka RPC oneway 处理失败和损坏 envelope 触发 consumer 高速重建；reply topic 改用每个进程独占 consumer group。Redis driver journal 保留最近 1024 条记录，PostgreSQL ownership 断言在单事务内完成。
- EventBus 拦截器否决现在写入死信并返回失败；脚手架 `--force` 遇到已修改文件会拒绝覆盖，升级计划会提交新增模板文件；LocalWorldService 事件历史最多保留 4096 条。
- World 修改入口统一异步，事件/指标回调移到状态锁外；Room 通过不可变视图发布跨线程查询状态。
- 普通标脏新增有界退避、失败隔离和显式恢复；新增独立耐久提交服务及运行时装配，刷盘后确认、CAS 重放、未知结果核验、操作 ID 去重和冲突隔离。普通 markDirty 仍不耐久。
- 统一 Redis/MongoDB/PostgreSQL 与内存模拟的 save 快照版本契约；Redis 避免 Lua 大整数精度问题，分桶批量查询及 pipeline 计数有扫描预算。
- 缓存写回按键合并、溢出可观测、保留原代际防止旧值复活，生产 Redis 生命周期周期重试；未版本化 put 观察后端版本以处理进程重启。
- Kafka 超时计时器改为运行时注入和统一关闭；Player 自定义远程后端要求显式 IO Executor，维持单进程能力边界。
- 补充 CI `zero/**` 分支触发、版本/模块依赖说明和回归测试。破坏性 API、耐久确认与容量边界见 [迁移说明](docs/migrations/20261001-audit-reliability.zh-CN.md)。
- 全仓复核补充修复缓存 `Error` 泄漏、告警 `holdFor`/重复触发、Redis envelope 长度防御、Redis cache 远程 IO 执行域、ownership 错误码与锁边界，以及模块/示例 Maven parent 版本漂移；行为变化见 [全仓审计迁移说明](docs/migrations/20261002-full-audit.zh-CN.md)。

### 后续完善开发文档

- 新增《后续完善实施方案》，把业务状态所有权、受管远程 IO、场景化容量验证和运营闭环拆成可验收的 P0/P1/P2 工作流。
- 新增 Room 跨进程纵切片开发计划，明确 owner、epoch fencing、checkpoint、重连、结算幂等、双 JVM 故障矩阵和完成标准；该文档是 planned 方案，不代表当前 Room 已具备跨进程生产能力。
- 新增受管远程 IO 执行契约，明确阻塞分类、执行域、队列预算、deadline、取消、重试、未知写结果和关闭顺序。
- 新增游戏服务器开发与验收标准，按本地契约、外部 Adapter、双 JVM、容量长稳和发布恢复区分验证证据，继续保留 `productionReady=false` 边界。

### 灵活性与可扩展性

- 统一标准配置候选消费并保留文件/默认值来源；应用默认值可被系统属性和环境覆盖，Adapter 开关和预算使用相同规则。
- 装配计划携带同次解析的脱敏配置，生成项目统一诊断模型并提供无资源诊断入口。
- 显式版本化 JSON catalog 贯通 CLI、生成与升级，补充单值 Provider/profile 冲突检查及可运行 greeting 示例。0.x 行为/API 迁移见 `docs/migrations/20260930-flexibility-foundation.zh-CN.md`。

- 新增 typed runtime 配置安全诊断，可查看有效值来源、解析状态和 reloadability；敏感值固定脱敏。
- 脚手架组件改为统一元数据定义，Provider、Maven 坐标、装配表达式和配置样例保持一致，并支持应用显式注册自定义组件。
- `0.x` 迁移细节见 `docs/migrations/20260930-config-scaffold-flexibility.zh-CN.md`。
- 新增可选 `zero-ownership` 中立模块：以 resource generation、process incarnation、lease epoch、state version 和 requestId 提供跨进程 ownership fencing、CAS/幂等提交、可恢复迁移状态机及有界容量预算；新增独立可选 `zero-ownership-postgresql` 持久化 Adapter。真实 PostgreSQL 单实例外部测试已通过；不自动绑定 World、Room、Kafka、Nacos 或监控，数据库复制集切换、跨机房灾备、生产容量和长稳尚未验证。0.x 接入和迁移细节见 `docs/migrations/20260930-distributed-ownership-recovery.zh-CN.md`。

## 0.1.1 - 2026-09-29

### 修复与发布校正

- 固定 KCP TLS 登录示例测试的等待上限，避免慢速 CI 环境把正常票据下发判为超时。
- KCP 示例改为在已认证登录帧的处理阶段签发票据，消除连接建立与认证之间的时序竞态。
- TLS 握手成功后在所属 EventLoop 内立即启动生产网络生命周期，避免首个解密帧在生命周期初始化前到达而被丢弃。
- Codegen 浏览器互操作冒烟测试的等待时间改为可配置，默认 90 秒，适配较慢的 Linux CI runner。
- Codegen 浏览器冒烟测试改用结构化进程参数，正确处理含空格的浏览器与临时目录路径。
- 将脚手架默认版本、示例和用户文档的发布坐标统一到 `0.1.1`。
- 本版本不再改变运行时 API、协议格式、配置或持久化格式；首次接入迁移见 `docs/migrations/0.1.0.zh-CN.md`。

## 0.1.0 - 2026-09-29

### 生产网络生命周期最小可定制化

- production network lifecycle 不再隐式启用每 IP 默认限流或 fail-closed 安全链；调用方按需注入 `NetworkRateLimiter`、`SecurityChain`、`ConnectionLifecycleObserver` 和 `ProductionNetworkPolicy`。
- 心跳检查改为显式启用，保留握手/鉴权超时、入站预算和失败关闭等最小资源保护。
- 默认 no-op observer 跳过观测对象、单连接观测队列和执行器提交；显式 observer 仍按单连接顺序投递。
- 修复 KCP runtime 对可选监控类的隐式加载：最小消费者无日志/监控依赖也可启动；显式安装监控模块时仍接入采样。
- 移除私有默认 IP 桶及三项旧限流配置；网络 provider 不再依赖日志/监控能力，可选遥测工具的依赖改为 optional。显式安全链在生命周期组合根执行，直接构造和 runtime 入口保持一致。
- 0.x 行为迁移见 `docs/migrations/20260928-production-network-minimal-customization.md`。

### 2026-09-28 KCP 高级传输

- ZKCP/ZKCI 升级到 v1，提供可选 HMAC-SHA256、ChaCha20-Poly1305、AES-GCM、XOR/Reed-Solomon FEC 和可注册自定义策略。
- 增加 NAT challenge/response、`KcpClient.rebind()`、会话租约、冻结/迁移/代际 fencing，以及独立 `zero-net-kcp-redis` Lua 适配器。
- 这是 0.x 破坏性协议/API 变更；旧客户端必须重新登录并消费 v1 连接描述，详见 `docs/migrations/20260928-kcp-advanced-transport.md`。

### 2026-09-28 KCP 多场景与开箱即用优化

- 新增五类预设、分组配置与交叉校验、可信控制面连接描述、受管 Java 客户端及显式恢复/回退状态机。
- 新增可选 zero-runtime-kcp，一次安装接入命名配置、资源生命周期和低基数指标；提供独立 TLS/UDP main 示例。
- 按截止时间调度、主动发送、socket flush 合并、HMAC 暂存复用和按整帧实际引用释放预算，改善空闲与持续发送路径。
- 0.x KcpOptions 构造及默认帧上限变更、弱网测试和本机性能证据见[迁移说明](docs/migrations/20260928-kcp-scenario-optimization.md)。

### 2026-09-28 KCP 服务端闭环

- 新增独立 `zero-net-kcp` Adapter，使用 java-Kcp 算法与框架 Netty IO，提供真实可靠收发、帧编解码、有界队列与可观测错误。
- 支持已认证 TLS TCP 登录签发票据、HMAC 数据报认证、重放/地址校验、过期回收以及校验控制连接拥有权的显式 TCP 回退。
- 移除 KCP fail-fast 占位 API；新增真实 TLS/UDP Java 联调例子和故障测试。线格式、限制与 0.x 迁移见 [KCP 迁移说明](docs/migrations/20260928-kcp-support.md)。

### 2026-09-28 九项报告补充复核

- 房间消费者异常不再回滚已经发布的状态；默认历史容量仍为 1024，增加容量选择及原子窗口/缺口查询。
- 缺失玩家默认拒绝，提供显式 `CREATE_DEFAULT`；登录建会话前查权威仓库，原型示例和脚手架显式启用建档。
- L2 回填失败默认不写 L1，分层缓存与 Redis 门面可显式启用本地降级；自定义 envelope 存储必须实现原子 CAS，未覆盖时直接失败。
- PostgreSQL / MongoDB driver 直接保存拒绝版本倒退，数据包装器保留原始 cause；World 迁移统一 entity lane 并保留交接令牌到源释放；排行榜回调移出状态锁，保留提交后异常契约。
- flush 新标脏丢失在当前基线不成立，原有 generation 和条件删除已保护新入口。逐项结论、风险和验证见[复核报告](docs/reports/report-audit-followup-20260928.zh-CN.md)，0.x 行为变化见[迁移说明](docs/migrations/20260928-report-audit-followup.md)。

### 2026-09-28 报告核实与边界修复

- 完成网络、外部系统、安全、数据缓存、Actor/runtime 与游戏域报告的逐项核查；修复 TCP 默认裸入口、握手限流、UDP peer/超长包、数据库错误分类、持久化 flush、玩家重复登录、world 异步迁移和状态同步摘要校验。
- Redis 本地实现改为显式 prototype 入口，生产注册必须提供真实 `RedisClient`；Nacos/Kafka 保持真实 adapter 和外部依赖 fail-closed 语义；KCP/可靠 UDP/分布式 replay 等未实现能力继续显式 fail-fast。
- 0.x API/默认行为变化与迁移步骤见[迁移说明](docs/migrations/20260928-report-audit-remediation.md)，逐条真实性、证据和剩余风险见任务审计矩阵。

### 2026-09-27 协议工具通用性与工程化升级

- 统一四端 signed byte/short 与非负 int/long 边界，拒绝截断和超界对象；Godot 读取失败返回 null DTO，并保留可查询错误状态。
- `.si` 工程支持跨文件类型引用、来源诊断和方法 `@id(...)`；JSON 项目配置可在 CLI/GUI 共用，新增 validate/plan/check/prune/recover 及机器报告。
- 生成物使用摘要归属清单、文件锁与可恢复写入；显式清理仅删除未手改的过期产物，BOImp 始终保留。统一源码 LF，减少重复生成写入。
- 验证 Java 21、C# 8 / .NET Standard 2.1、.NET 8、TS ES2020 / Node / Chrome、Godot；补充两平台 CI。优化 GD 对象回填复制、C# 回填临时分配与 TS UTF-8 编码器复用。迁移及实测证据见[说明](docs/migrations/20260927-codegen-generalization.md)。

### 2026-09-26 协议生成工具多端升级

- Java、C#、TypeScript、GDScript 生成改为统一渲染与输出预检；跨语言路径冲突、非生成文件和错误目录在写盘前失败，BOImp 与同内容文件继续保留。
- GUI 的语言专用目录留空时跟随总输出目录，C# 默认命名空间与 CLI 一致；修复 Godot 嵌套 codec 作用域和类型推断错误，须重新生成 GDScript 文件。
- 增加四端实际编译、运行和固定协议字节向量冒烟测试。线格式未变，步骤与故障边界见[迁移说明](docs/migrations/20260926-codegen-upgrade.md)。

### 2026-09-26 数据安全、缓存与数据库兼容专项审查

- 修复 Redis 数据与缓存 namespace/collection/cacheName 中的 hash-tag 花括号和冒号分隔边界，避免改变 Redis Cluster 的 key slot 语义或产生跨空间 key 别名。
- 收紧本地数据 journal 路径片段校验，拒绝控制字符、Windows ADS 冒号、点段和尾随点空格等特殊文件名语义。
- 仓库注册表改为并发安全的首次注册语义，重复名称显式失败，不再静默替换运行中的仓库实例。
- 修复内存仓库和 envelope 仓库分页结束位置的整数溢出；不改变 Repository API、信封格式或数据库 schema。
- 完成 MongoDB、Redis、PostgreSQL 单实例兼容与落库场景审查；性能结论、未覆盖的集群/长稳边界和迁移步骤见[专项迁移说明](docs/migrations/20260926-data-cache-db-audit-20260926.md)及[审查报告](docs/reports/data-cache-db-audit-20260926.zh-CN.md)。

### 2026-09-26 线程、缓存与分布式一致性专项审查

- 修复 Actor lane 调度、运行时清理、事件完成、帧推进、网络生命周期和 World/Player/Room/NPC 状态边界中的可复现并发缺陷；异步完成、取消、关闭和旧版本状态不会再遗留不可回收队列或覆盖新状态。
- 修复分层缓存迟到回填复活已失效条目、加载 action stage 未传播取消、版本化失效与突变并发覆盖问题；新增 key 代际和确定性竞态回归测试。
- 修复 Redis 条件写/删除、驱动 envelope、持久化失败审计以及单实例外部验证路径；Redis 外部测试使用专用本地实例并保持失败显式。
- 修复 RPC 调用方取消未终止 transport response、pending request 清理、服务发现轮询和 Kafka/Nacos 外部 Actor 测试认证边界；默认外部组件仍 fail-closed。
- 修复 Production runtime 资源登记、关闭和外部 Adapter 失败回收路径，保持显式 provider 选择及失败不回退语义。
- 完整验证、迁移步骤和剩余风险见[线程、缓存与分布式一致性专项迁移说明](docs/migrations/20260926-concurrency-distributed-audit-20260926.md)及[审查报告](docs/reports/concurrency-distributed-audit-20260926.zh-CN.md)。

### 2026-09-26 质量基线与 Production 装配修复

- 恢复 Production Starter 的显式 Adapter 选择，修复全局禁止 LOCAL 连唯一的持久化管理器也拒绝、导致默认及混合装配失败的回归。未启用的 Adapter 可使用本地组件；显式启用的外部组件仍必须通过配置、创建和启动健康检查，失败不得回退。
- 补充外部组件缺健康声明、创建失败、启动健康失败的无回退及资源回收验证，默认 Starter 测试覆盖实际启动。
- 校正 README 中已过期的 net 生成编译限制，并注明历史审计候选及 production 策略的后续纠正。验证、迁移和剩余边界见[迁移说明](docs/migrations/20260926-quality-baseline.md)。

### 2026-09-24 代码审计核实与边界修复

- 修复 Redis 条件写跨槽脚本和失败本地 journal 误记录；world 状态、房间事件回滚、缓存失效和帧推进改为失败可重试的提交顺序。
- GM 审批默认 fail-closed，REST 幂等键贯通请求，失败幂等状态终止重试；本次 production 全局禁止 data/cache/RPC 的 LOCAL provider 策略已在 9 月 26 日纠正，见上方记录。
- 修复同步 RPC 本地超时取消、TLS 握手启动时序、完整帧 replay 摘要、UDP 帧长边界、HTTP 重复头覆盖、状态同步同版本回退、IP 字面量解析、稳定 UID 和场景进入/移动契约。
- NPC 重复 spawn 与 tick 旧快照覆盖被拒绝；重连时间回绕被阻止。报告误报和未改动设计边界记录于[迁移说明](docs/migrations/20260924-code-audit-20260924.md)及任务验证记录。

### 2026-09-23 依赖升级与验收修复

- 合入已通过完整本机门禁的 MongoDB Driver 5.9.2、Netty 4.2.17.Final、Nacos Client 3.2.3、Jedis 8.0.0，以及 Actions setup-java v6 / upload-artifact v7。
- SpotBugs Maven Plugin 4.10.3.0 因 zero-protocol 的 11 个 `UNS_UNSAFE_CALL` 质量告警保留 4.9.3.0；未使用 suppression 绕过门禁。
- 修复 net 脚手架装配参数、网络开关和 runtime 模板依赖闭包；默认拒绝握手，保留框架有界限流。验收入口补齐依赖构建与跨平台 classpath，普通 CI 明确采集本地范围证据，Stage 0 独立执行。
- 修复零延迟 scheduler 回调在 future 返回前重排导致的周期任务停摆；按登记身份管理回调和取消，保留原有调度与预算语义。
- 修复快速网络 bind 忽略已设置中断的竞态，保留启动失败错误码、listener 回收及借用 IO 组所有权。
- 调度器测试增加有界线程退出等待以消除关闭尾部竞态；独立调度示例使用显式异步完成信号，消除依赖固定 sleep 的验收误报。完整验证、外部 Docker 限制和回滚方式见[迁移说明](docs/migrations/20260923-dependency-upgrades.md)。

### 2026-09-23 公开检出 CI 入口

- 能力台账与发布材料检查使用已跟踪的公开证据，移除对维护者私有脚本、任务档案和本机规则的依赖，仍严格拒绝必需材料缺失。
- 平台事务测试先构建 reactor 依赖，再执行原有指定测试；修复 Windows 子进程 Path 键大小写导致的工具查找失败。验证与边界见[迁移说明](docs/migrations/20260923-public-ci-gates.md)。

### 2026-09-23 第三轮性能与 IO 资源治理

- 单帧出站省去批次包装并统一写/flush 完成屏障，修复同步写成功后漏报 flush 失败；AOI 少量变化减少临时集合。
- EventBus 同步成功使用可隔离转换的只读 CompletionStage，默认 Actor ID 保留字符串格式并减少构造中间表示。
- TCP/HTTP/UDP 统一通过 NettyIoResources 管理 IO 组；可选 runtime 装配支持资源登记、共享拥有权、回滚和独立连接回收。
- 绑定失败统一为 START_FAILED 并保留底层 cause。业务接入、可选资源拥有权及验证见[迁移说明](docs/migrations/20260923-performance-third.md)。
- 真实生成 DTO、GC/flush/TLS/建连参数对照及 2h 长稳证据见[第三轮报告](docs/reports/performance-third-20260923.zh-CN.md)；保留未采用候选和资源趋势边界，不调整部署默认值。
- 合并前审查修复负载驱动在最后响应移出在途表后、完成计数发布前提前汇总的竞态；最终结果等待计数结算，超时明确失败。历史样本保持原测量身份。

### 2026-09-23 codegen 对接修复

- Java 生成分发器的帧和数组入口统一使用只读 reader，在执行 BO 前拒绝对象外尾随数据；保持 DSL、线格式和业务签名。
- BOImp 仅首次创建，重生成保留已有业务代码；四语言生成文件内容不变时不重写，减少无效构建。
- 同步 CLI/GUI 提示与网络接入指南；新增真实生成代码编译/执行、分模块布局和重生成保护回归。0.x 行为变化与验证见 [迁移说明](docs/migrations/20260923-codegen-integration.md)。

### 2026-09-23 性能增量

- EventBus 使用同版本注册快照与同步迭代完成路径；AOI 合并观察状态、复用有界候选工作区并跳过无变化观察。
- 只读 payload 到 reader/生成 Dispatcher 贯通；自定义 codec 保留默认数组适配，ProtocolFrame 继续自持有且保持 record 表示。
- 排行榜复用同版本有界 TopN；保留原同步通知及全局锁。direct/Netty 优化重叠搬移。
- 业务接入、只读借用边界、生成入口及验证见[增量迁移说明](docs/migrations/20260923-performance-incremental.md)。

### 2026-09-23 性能方案 S0-S3

- 排名使用跨度跳表；缓存统计采用 LongAdder，Scene 私有状态由 Lane 独占；Actor 注册快照缓存派生类型解析，内部消息使用低成本关联 ID。
- Actor 增加每 Lane/全局准入、批次公平调度、关闭与固定维度队列观测；Local 和 Executor 共享调度语义。
- 协议提供无复制长度/只读视图及缓冲 codec 入口；Netty 直接缓冲编解码、同连接批写、显式水位/出站预算以及 NIO/AUTO/EPOLL 配置。
- AOI 增量维护观察快照并提供观察者释放；帧同步维护确定顺序并限制参与者历史。
- 0.x 默认行为、错误码、API 和验证边界见[迁移说明](docs/migrations/20260923-performance-plan.md)。性能报告同时列出排名写入和 Actor 显式 ID 路径的成本，不将吞吐倒数当作请求延迟。

### 2026-09-22 调度、AOI 与编码分配优化

- `ExecutorActorScheduler` 使用 64 个锁段和有序处理器快照，空闲 lane 回收与拒绝清理在所属段内完成；修复旧注销句柄误删同对象新注册及 direct executor 完成竞态递归。
- `InMemoryAoiIndex` 使用二维均匀网格，支持指定网格边长；保留精确视野、事件顺序和状态序号，超大范围只扫描已占用格。
- 默认编码路径有界复用临时堆缓冲；`ZeroPayloadCodec.write` 的 writer/视图仅可在同步调用内借用。direct 批量读写减少包装分配，native 原始地址操作补充 Cleaner 可达性保障。
- Java 21 基线不启用预览；相关源码注明 FFM 在 Java 21 为预览、Java 22 正式定版及后续迁移约束。迁移与验证见[说明](docs/migrations/20260922-performance-feedback.md)。

### 2026-09-22 安全、持久化与异步确认修复

- HTTP 元数据经应用验证后按请求传播身份；Kafka 默认拒绝未验证身份，runtime 支持显式注入 verifier。
- Kafka 关闭自动提交，异步业务及响应发送完成后提交批次；默认从 earliest 消费，默认消费组按实例隔离。
- Redis 条件写失败明确返回异常；删除快照、版本、索引和日志原子执行；本地日志强制刷盘并恢复完整记录边界。
- 缓存条件失效保留更新条目、同实体版本拒绝覆盖；容量淘汰有序且同步；单飞加载有超时和取消释放。
- Prometheus 接收外部异步执行器，支持 Bearer token，禁止无 token 的非回环绑定。
- 逐项结论、0.x API/默认行为变化及验证见[迁移说明](docs/migrations/20260922-security-storage-concurrency.md)。Actor、事件总线和 UDP 的原始缺陷描述不成立，保留实现并补充验证。

### 2026-09-18 文档整理

- 对照当前实现更新 TCP/脚手架入口、能力矩阵与路线图，补齐迁移和报告导航；修复公开文档对本机任务档案的引用。范围与验证口径见[整理说明](docs/migrations/20260918-documentation-audit.md)。

### 2026-09-17 报告核实修复

- 修复缓存单飞残留与旧值回填、停机脏对象未保存、帧输入拒绝/计数、房间资源回收、状态同步回退、排行榜溢出及 AOI 更新/离开标识问题。
- 事件处理器失败后继续派发，最终汇总错误；内存死信、指标与房间事件历史增加容量和淘汰统计。
- 协议声明长度分配前校验；Java 包名/DTO 后缀与输出路径校验；RPC 统一超时预算、时间轮选桶重验及 Kafka 尾随字节拒绝。
- 新增相邻路径回归验证。0.x 行为/API 调整和验证证据见 [迁移说明](docs/migrations/20260917-bug-report-verification.md) 与 [逐项核实报告](docs/reports/bug-analysis-verification-20260917.zh-CN.md)。

### Added

- ownership 增量补齐可选 owner 路由端口与 PostgreSQL 路由 Adapter、迁移 checkpoint 的 schema/codec/历史完整性元数据、`FailoverCoordinator.recover(...)` 恢复入口，以及 `CapacitySnapshot`/`CapacityBoundStateStore` 有界准入装饰器。所有能力仍通过显式模块和 Provider 接入；Java 21 focused、质量门禁和隔离 PostgreSQL 双 JVM 外部测试通过，复制集切换、跨机房、生产容量与长稳仍未验证。

- local TCP scaffold 的业务流程模板现在只接收 `LogAppender`，并通过组合根传入已验证的日志适配端口；不再让生成的业务侧代码直接持有 terminal `LogSink`。架构守卫与 7 个本地模板的生成、测试和运行验证均通过。

- P0-1 local scaffold now supports an explicit `net` component that generates a long-running TCP server/client pair, owns runtime/listener/service cleanup, and has a verified local loopback request/response smoke. The boundary remains prototype-only: authentication, TLS, heartbeat, rate limiting, capacity and long-stability evidence are not included.
- 脚手架事务新增工程级独占升级锁、原子 state/LATEST 指针写入和新增受控文件 rollback 清理；Windows 本地 focused evidence 已覆盖锁竞争与恢复，Linux/macOS 强杀和文件系统差异仍需 runner 证据。
- 脚手架新增安全升级操作 `--plan`/`--diff`/`--apply`/`--migrate`/`--rollback`/`--abort`：基于 ownership hash 做三路比较，用户修改的 generated 文件冲突即拒绝覆盖；apply 使用 `.zero/scaffold/transactions` 快照和原子替换，失败可恢复并回滚。旧 manifest 必须显式 migrate，`--force` 不再绕过冲突。详见 [脚手架 ownership 迁移说明](docs/migrations/20260914-scaffold-ownership-manifest.md)。
- 场景接入指南、可运行的最小中心—逻辑接口示例；runtime 脚手架新增 Kafka、Nacos、MongoDB、PostgreSQL 组件选择，自动补齐所需依赖并替换相应本地实现。
- `ProductionAssembly.plan()` 提供无资源的实际组件图；新增显式档位 builder overload，补齐 standalone 装配，生成工程可通过配置切换档位。

- P0-4 GM 生产运营边界扩展：新增有界审计查询/留存/归档契约、业务幂等 claim/conflict/TTL、break-glass 一次性授权边界、解析无关安全失败载体和 GM RPC transport-neutral boundary；内存实现仅用于 local/test，不声称真实 HTTP/Kafka/数据库运营闭环。
- 新增 `ZeroUnifiedEntryVerifier`，验证两端命令契约、脚本安全状态管理和 POSIX stop 幂等语义。
- 阶段 0 验收脚本的进程输出采集和超时进程树处理兼容 Java 17 进行预检编译；项目实际构建和运行仍明确要求 Java 21。
- 阶段 1 模块化运行时装配设计与 `zero-runtime` 1B/1C 通用契约：显式 catalog/selection、typed config、确定性依赖图、双资源账本、启动健康、single-use 生命周期、稳定错误码、安全诊断和共享能力模型；Local Starter、生成器、示例及模板已迁移，真实 Adapter provider 留待 1D。
- 1D-0 Production 迁移基础契约：`GameRuntime.optional(...)`、相互独立的 assembly/startup deadline，以及 `standalone`、`external-test`、`production` profile 和中立 data/discovery/resolver/network capability 词汇。
- 1D-1 Kafka RPC 正式 runtime provider：稳定 provider ID、typed startup schema、显式日志依赖、双 RPC capability、mandatory startup health，以及保持不变的安全属性白名单和延迟连接边界。
- 1D-2 MongoDB data 正式 runtime provider：稳定 provider ID、敏感 typed schema、`DataService` 多值贡献、mandatory startup health，以及立即登记到中立 build resource ledger 的 Mongo client。
- 1D-3 Redis provider family：包内共享资源句柄、独立 data/cache provider、单一中立 ledger client、`DataService`/`CacheService` 业务能力和各自 mandatory startup health；未公开 `RedisClient` typed capability。
- 1D-4/5 PostgreSQL 与 Nacos provider：敏感 typed schema、中立 data/discovery/resolver capability、mandatory startup health 和既有启动预算语义。
- 1D-6 production network provider：显式 policy、10 项非敏感 typed config、受管非内联 remote IO executor 和默认/自定义有界限流器。
- 1D-7 收敛：`ZeroProductionRuntime` 直接实现 `GameRuntime`，删除驱动 getter、package-private bridge、重复 resource scope 和旧 network factory。
- 首次公开 GitHub 仓库、完整项目首页、贡献指南、安全策略、行为准则、Issue/PR 模板和 Dependabot 配置。
- Java 21 GitHub Actions，覆盖默认测试、Checkstyle、PMD、SpotBugs、JaCoCo、示例和脚手架验证。
- 独立 `zero-benchmarks` JMH 模块以及 Zero Binary Protocol、Protobuf、FlatBuffers 的可复现横向基准。

- 新增显式 `ZeroServerTcpApplication` starter 生命周期门面，支持注入 listener 的 `start`/`probe`/`stop`、端口冲突补偿清理和重复停止幂等语义；脚手架可显式选择 `net` 组件并生成网络策略依赖。本地 TCP evidence 不代表 productionReady。

- 整理文档导航和职责：合并重复接入/API/容量说明，按指南、参考、运维和历史报告归类；修正 GM、监控、世界分片和脚手架状态。目录调整与旧链接迁移见[文档路径说明](docs/migrations/20260914-documentation-layout.md)，不改变运行时 API 或配置。

- runtime 外部 smoke 改为仅诊断，连接地址不写死进业务源码；缺失配置明确输出 incomplete，多来源 Repository 按来源名绑定。详见 [0.x 迁移说明](docs/migrations/20260914-scenario-composition.md)。
- 修复组件间装配超时跳过回滚、健康探针超出累计预算仍进入 RUNNING、诊断冻结集合选择 Builder 三项运行时 bug；均有修复前失败的确定性回归测试。
- 真实 TCP 示例使用框架统一管理的执行器，协议 codegen 移入构建插件依赖；场景消费者验证所选 SDK 与实际 provider 图，完整治理状态保持未完成。

- 修复 GitHub Actions 工作流的 `jobs` 顶层结构，恢复 compatibility、unit、quality、integration、Stage 0 和跨平台入口任务的正常解析。
- 修正 production network provider 对 `SecurityChain.tlsRequired()` 的配置传播，避免安全链要求 TLS 时被网络配置覆盖。
- 将 GM 幂等操作指纹改为带明确分隔符的 SHA-256 摘要，降低短整数 hash 碰撞导致错误复用的风险。
- 同步架构守卫与缺口台账文档中的当前模块数和能力状态；这些同步不改变 `productionReady=false` 边界。

- `zero-runtime` 在 1B 复审中收紧 callback 异常归一化、确定性 catalog/selection 冻结和 startup health 超时取消；公开异常与报告不携带 raw cause 或配置值。
- Local/Production Starter 统一复用 `GameRuntime` 生命周期与双 ledger 契约；Production Adapter 配置、健康预算和回滚已由正式 provider 接入同一组件图。
- Production 累计启动预算现在只覆盖 lifecycle start 与 startup health；planning/config/create 使用独立装配预算，不再从资源创建阶段提前消耗启动预算。
- 共享 capability model 现在可声明 provider-specific 依赖与实现制品，使具体实现依赖不会被错误提升为所有 provider 的能力依赖，生成器也能计算完整 provider artifact 闭包。
- 公开文档改为面向使用者、部署者和贡献者组织，移除内部任务、计划和审计材料。
- Maven 项目元数据、SCM 和 Issue 地址更新为 `yixunfei/zero-server`。

## 0.1.0-SNAPSHOT — Development Preview

### Runtime kernel

- Java 21 Maven 多模块工程、统一 Parent/BOM 和生命周期抽象。
- ErrorCode 分类、统一异常、配置快照、SPI 排序与基础执行域边界。
- 本地确定性 Actor 调度、lane 绑定、事件总线、拦截器、重试/死信基础能力和 TraceId 上下文。
- 受管定时任务契约与本地实现，支持 once、fixed-delay、fixed-rate、取消、限流、失败策略和观察器。

### Protocol and code generation

- Zero Binary Protocol buffer、Frame Codec、payload codec、注册表和 nullable/集合编码。
- `.si` 协议 DSL 解析、校验和协议 ID 管理。
- 生成 Java DTO/Codec/EventBO/默认实现/Dispatcher/ErrorCode/测试，以及 C#、TypeScript、GDScript 客户端协议代码和文档。

### Game model

- 游戏业务执行域、请求上下文和 Actor 投递网关。
- 玩家登录、会话、在线数据加载、Repository/Cache 协作和查询基础 API。
- 场景进入、移动、离开、实体坐标和查询基础 API。
- RPG、房间、场景同步、帧同步、NPC Tick、排行榜赛季、开放世界分片脚手架。

### Networking and RPC

- Netty TCP、UDP、HTTP 最小服务器和协议帧桥接。
- 显式启用的生产 TCP 生命周期最小实现：状态机、握手、异步鉴权端口、心跳、入站预算、限流、重连协调和遥测观察器。
- RPC request/response、oneway、broadcast 抽象和公共接口代理。
- Kafka RPC Adapter、pending request、超时轮、reply topic、correlationId、traceId、timeoutAt 与安全资源回收。
- Nacos 服务发现 Adapter 和 RPC 实例解析。

### Data and cache

- 统一 `Repository` / `DataService`、对象映射、数据 envelope 和版本冲突基础能力。
- MongoDB、Redis、PostgreSQL Adapter。
- 本地缓存、分层缓存、Redis L2、自动加载、写回/失效、版本和防击穿/防穿透基础能力。
- Redis 追加式数据日志和本地磁盘过渡实现。

### Operations

- CSV 配置加载与本地原子热重载，支持失败保旧、校验、哈希去重、WatchService 和审计观察器。
- GM 指令 DSL、注册、dry-run、执行编排、审计归因、业务提交状态和统一 ErrorCode。
- 统一结构化日志、敏感字段拒绝/脱敏、处理管线、System.Logger 和监控告警 Sink。
- 内存指标注册表、低基数标签约束、Prometheus 文本导出、Grafana JSON、告警规则和系统指标采集。
- 本地无 Docker Starter 与显式 Production Starter；真实 Adapter 默认不进入本地装配。

### Examples and developer experience

- RPG 本地业务闭环和协议驱动示例。
- 真实 TCP generated dispatcher 示例。
- CSV 配置热重载、受管定时任务和可观测性示例。
- 关键词驱动的项目脚手架生成、运行、结构检查和批量验证工具。

### Known limitations

- 当前不是生产就绪版本，不提供容量、长稳、p99 或 SLA 承诺。
- 生产 TCP 生命周期不包含完整 TLS/WAF/DDoS、真实账号鉴权和完整网关。
- GM 尚未提供完整 RBAC、IP 白名单和审批服务。
- 生产文件/Kafka 日志 Sink、Prometheus HTTP Endpoint 和完整告警推送仍待实现。
- CGLIB 修复、ClassLoader 活动插件和集群热更同步仍处于设计边界。
- 外部组件默认测试不会自动启动 Docker，需要部署方显式提供环境并启用 `external-tests`。

# 2026-11-06 M19 RPC观测传递（开发中）

- 可选父span字段由RPC调用上下文贯通Kafka请求和reply路由重写；未启用时保持v1字节，显式父上下文才使用v2。旧节点须先升级接收端，无自动降级重发。原受影响质量检查通过，真实跨进程链路仍待验。
- QueryRuntime新增借用的可选追踪装配，复用有界出口和异步上下文；关闭顺序、0.x构造变更和配置接线状态见本轮迁移说明。业务规则未扩展，productionReady=false。


- M01/M14：RPC参数诊断保留服务和位置，六个实际入口共用结构化准入并避免重复显示；普通入口说明改为查看可配置的最终期限及来源。蓝图字段/默认/范围不变；迁移见20261105-demand-driven-architecture。

- M02：审查错误页不再提供会改变业务架构的房间示例快捷动作，统一返回需求或逐项定位；需求阶段示例和既有房间能力保持。

### 2026-11-06 CB05-HC（实施中）

- HTTP生成组合根复用CloseSequence保留首次关闭失败，活动数据操作结束前不释放其storage，晚完成后可显式再次close补清理；保持公开open入口。迁移与证据见本轮migration及plan027。

- goal027 参数诊断直接定位并展开对应服务字段，支持高级参数与失效/歧义说明；实际Windows错误恢复通过（M21/configuration-navigation），不改变稳定配置ID。

- C06-C增量：自定义服务精确owner端点规则与原请求fence进入生成上下文，错域/实例/epoch拒绝；旧owner协议入口不放宽。0.x迁移及有限真实PG/用户扩展/再生证据见20261105说明与endpoint-fence/result.md，远程装配尚未完成。

- C06-C实际工作预算：复用提取的RpcWorkScope覆盖生成远程调用的排队/实际stage与排空；旧owner机器码保持，新增RPC停止/过载码。默认期限包含排队，不重试、不提前释放取消观察的真实工作；迁移见20261105说明。
- C06-C内部接线：物理进程共享启动身份、FencedRpcPayload原租约签名、只读owner/收据查询、每域纯Mutation注册和Kafka独占主题生命周期。正式准入仍保持阻断，迁移及真实内部证据见20261105说明与plan027。

- goal027 C06-C：显式持久状态调用进入正式装配准入；同进程固定域和跨进程精确实例共用原意图协议，生成报告/测试与最小可替换默认入口同步。0.x迁移见20261105-demand-driven-architecture，最终验收尚在进行。

- 2026-11-07：C06-C正式状态调用已完成本地/跨进程原quality、默认main/用户替换和桌面独立运行/再生验收；调用编辑器用共享名称勾选提交/原结果查询，稳定ID不变。迁移与证据见20261105-demand-driven-architecture及formal-call/result.md；不宣称整个Goal完成或生产就绪。

- 2026-11-07 开发中：QueryTracing的异步资源责任提取到既有zero-log.TraceOperationOwner，公开查询契约保持；分类回调失败不再遗漏活跃名额。自定义Service生成接线仍待验收，见M19/service-tracing及迁移说明。
