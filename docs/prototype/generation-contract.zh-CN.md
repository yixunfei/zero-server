# 生成交付与验收约定

## 2026-12-14 服务生成的来源与预览

服务工程的桌面确认及 CLI 的 `--expect-preview <previewId>` 都会在独占写入期间核对预览。标识关联实际输出目录、已有归属清单及文件存在状态、待写入内容和归属。任一项变化都会中止确认。命中已有来源、归属或文件冲突时保留原诊断，其余预览不一致返回 `previewChanged`。重新预览后请检查最新差异。此标识用于比较状态，相同状态可重用，不授予写入权限。直接生成命令保留原行为。

桌面端按设计内容跟踪来源确认，画板布局只参与草稿保存。CLI 的 `--preview` 与写入使用同一来源检查、渲染及文件归属规则。成功预览返回 `status=preview` 和文件差异，实际写入仍重新检查。首次自动绑定与已匹配快照分别返回 `automaticFirstBinding` 和 `matchedSnapshot`。两种成功回执均保留 `runtimeVerifiedByThisCommand=false` 与 `productionReady=false`。

装配结果决定外部材料键、构建和启动步骤。测试配置预检只检查必填键，隔离服务仍需实际运行。旧输入、冲突恢复、命令和复验见[0.x 迁移说明](../migrations/20261214-builder-workbench.zh-CN.md)。

## 2026-12-13 生成工程的依赖与业务扩展

工程使用所选源码时，生成器核对直接依赖的版本、来源属性、可选标记和传递排除规则。同一坐标声明冲突时停止生成。源码依赖写入应用的直接依赖区，保留配方自己的依赖管理、插件和其他 profile。生成 Redis 文档工程时，驱动诊断由应用提供日志绑定，随应用记录在 `reports/data-domain-implementation.json`。

服务工程可参照生成的 `ServiceBusiness` 示例，在自己的包中编写业务实现并通过 `ServiceApplication.forLocal` 注入。工厂提供的资源由应用管理。更新框架源码后请先核对来源差异，再生成并复跑工程测试。升级步骤见[0.x 迁移说明](../migrations/20261213-scaffold-runtime-review.zh-CN.md)。

新建跨进程 HTTPS POST 关系时，画板与 CLI 可直接选择已声明的只读提供端口。签名材料、TLS 身份与信任由部署提供，生成的操作类供业务调用与注入。旧关系迁移和回放输入见 [HTTPS 操作契约](../migrations/20261202-https-operation-selection.zh-CN.md)。

## 2026-12-02 草稿保存与工程再生成

保存草稿期间，等待保存结果后可再保存、导入或打开其他草稿。生成器在安装前核对暂存文件与生成计划的摘要。需要人工恢复时，事务备份的 `old/` 下保留原始相对路径，包括工程自己的 `manifest.json` 和归属清单 `.prototype-builder/ownership.json`。

同一工程中的目录拼写须保持大小写一致。已有清单若同时包含 `src/API` 与 `src/api` 等目录别名，先保留原工程，将来源目录拼写统一，在新目录生成并迁回用户扩展。其余工程可继续在原目录再生成。见[审核与验证记录](../../plans/plan031-当前工程代码审核与缺陷修复.md)。

## 2026-11-30 R2dd 高 DPI 下的初始窗口

Windows 工作台启动时按目标显示器的工作区调整窗口位置和尺寸。0.x 升级后可直接打开原有蓝图和草稿。实际 100%、150% 和 200% 缩放已验证初始窗口边界、打开和取消 Windows 选择器以及焦点返回。见 [plan027 R2dd](../../plans/plan027-需求驱动架构与运行闭环.md#交付验证--r2dd-windows-初始窗口限制在工作区2026-11-30)。

## 2026-11-30 R2cz 离开画板前确认未提交的关系

选择了新连线的端点，或更改了已有关系的字段，进入审查、切到表单或打开其他蓝图前会提示处理当前关系。选择继续编辑可返回并提交。选择放弃时，审查与生成继续使用上一次提交的蓝图。

0.x 既有蓝图可继续打开。关系编辑需保留时，在离开前提交并保存草稿。见 [plan027 R2cz](../../plans/plan027-需求驱动架构与运行闭环.md#交付验证--r2cz-离开画板前确认未提交的关系2026-11-30)。

## 2026-11-30 R2cy 保存前提交关系设置

新连线和关系字段先留在编辑区。要让变更进入草稿、蓝图导出和生成工程，先点“保存调用”或“保存接口关系”，再保存草稿或导出蓝图。要继续使用上次提交的关系，可点“还原更改”。新连线进入属性侧栏后即可用“取消”放弃。

0.x 既有草稿和已导出的蓝图可直接读取。若先前在关系编辑期间保存过，重开后核查所需设置，再提交和保存。见 [plan027 R2cy 验证](../../plans/plan027-需求驱动架构与运行闭环.md#交付验证--r2cy-保存前提交关系设置2026-11-30)。

## 2026-11-29 R2cx 空白草稿直接添加模块

从新工作台或“重新快速开局”进入尚未建模、保存的空白画板，该画板以 schema 2.0.0 初始化，可以直接添加框架模块和类型化端口。v2 中选择普通运行起点时仍使用 v2。使用参考用户数据配方的起点生成可运行的 v1.2 草稿。

需要旧参考配方时，从工作台按原流程填写运行边界和兼容选项。已导入、保存或建模的草稿沿用自身版本。0.x 既有 v1 蓝图需要启用模块实例时，仍通过显式升级预览和确认。见 [plan027 R2cx](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2cv 查看生成失败后的恢复结果

画板在“最近生成结果”显示 writer 确认的恢复结果。已回滚本次文件变更时，排除写入失败原因后可重试。需要人工恢复时，先备份整个输出目录，再核对 `.prototype-builder` 下本次保留的 `.backup.*` 和 `.staging.*`。写盘前拒绝或尚无法确认的失败沿用原有诊断。

0.x 的 `generate_service_project` 失败结果继续使用非零退出码。writer 已确认恢复结果时，JSON 增加 `writeRecovery`（`rolledBack` 或 `manualRecoveryRequired`）和固定的 `recoveryMessage`。自动化请改用这两个字段，既有 `kind` 和 `relatedFile` 仍在适用时返回。蓝图、归属清单和生成的 Java 文件格式沿用原约定。见 [plan027 R2cv](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2cu 生成移动报错后的恢复

原位生成在备份或安装移动报错后核对实际文件状态。已移动的旧文件按实际字节恢复。仅在暂存源已经移走且目标仍匹配本次生成摘要时，才撤回已安装的文件。核对失败或目标已被编辑时，保留发生冲突的文件和 `.prototype-builder` 下本次 `.backup.*`、`.staging.*`。需要人工恢复时先复制整个输出目录，再核对保留的备份和当前目标。

0.x 沿用原蓝图和归属清单格式。正常升级继续使用已有目录或“生成到上次目录”。恢复完成后可重试原操作，无法确认时也可在新的空目录生成。此次恢复适用于 writer 收到的移动报错。进程强制终止、断电和其他程序无协调写入沿用既有保证范围。见 [plan027 R2cu](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2ct 蓝图另存遵守读取上限

工作台导出蓝图与 CLI 应用来源审查、描述提议、参考图映射、模块回放共用 4 MiB UTF-8 字节上限。另存时按实际序列化字节数检查，超限时在创建或写入目标前拒绝。schema 2.0.0 和 CLI 的新蓝图保存继续排他创建。

0.x 可直接打开既有蓝图。遇到超限拒绝时，缩小本次需要另存的内容后重新保存。原蓝图及已有目标可继续使用。见 [plan027 蓝图大小边界](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2cs 工作台依次处理文件选择

工作台一次发起一个文件或目录选择流程。导入、导出、打开草稿或源蓝图、来源重审、选择生成目录及导出计划资料包使用同一忙状态。当前操作取消、报错或结束后，可以重新发起选择。导入成功后按原有未保存改动检查替换当前蓝图。

0.x 升级后直接打开已保存的蓝图，继续使用现有工程路径。需要回退时，使用留存的蓝图和原工作台。见 [plan027 文件选择验收](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2cp 补齐在线 CSV 热刷新工程的质量测试

在线职责使用本地目录作为 CSV 热刷新来源时，生成工程包含 `ServiceCsvReloadStartupTest.java`。测试覆盖启动覆盖文件的 UTF-8 编码和大小限制、身份材料校验、按职责选择快照、错误包和预算拒绝、恢复，以及句柄在关闭后保持关闭。同一职责也使用 Nacos CSV 来源时，按原 Nacos 材料契约运行该职责的质量验证。

0.x 升级保留原蓝图和工程。用新版工具执行正式来源审查并重新生成，在工程外为在线职责提供原有配置与材料，再执行 `mvn -Pquality clean verify`。本批新增受管测试和归属记录，运行配置键和启动入口沿用原约定。已有工程中同路径的用户文件会触发原子拒绝，改用空目录生成或保留并移动该文件后重新生成。需要回退时用留存的蓝图与原工具重新生成。见 [plan027 在线 CSV 与启动回滚验收](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2ch 重审 ClickHouse 只读视图来源

打开已有含 ClickHouse 只读视图的服务蓝图，在组合审查中选择「重新审查实现来源」，或使用 CLI `review_service_source.dart`。审查识别原样生成的 `contract.clickHouseView.*` 绑定，预览来源摘要与绑定差异。核对后选择「应用已审查的来源」。CLI 可另存新蓝图，再用正式入口生成工程。修改过或重复的实现绑定仍需处理后才能重审。

0.x 迁移时保留原蓝图和已有含视图的工程，直接使用新版工具重审并确认。来源字节相同的情况下可精确再生。视图声明、运行配置和查询接口沿用原契约。验收见 [plan027 R2ch](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2cg 外部启动覆盖使用 UTF-8

服务装配工程的外部启动覆盖使用 UTF-8 Java properties，允许文件开头带 BOM。值中可直接填写带中文和空格的绝对材料路径。Windows 路径可使用正斜杠或按 Java properties 语法转义反斜杠。继续校验 64 KiB 上限、重复键和未声明键，非法 UTF-8 在启动加载阶段拒绝。材料文件各自沿用对应读取契约。见 [0.x 迁移](../migrations/20261129-service-overrides-utf8.zh-CN.md)。

## 2026-11-29 R2cd 分开配置外部 Web 与签名 HTTP 监听

旧版在同一工程同时选择外部 HTTP(S) 和明文签名 HTTP 时，会给两类监听复用 `<服务ID>.http.port`。同一职责同时承接两类监听时，生成的默认配置出现重复键，Java 进程在启动时拒绝读取。

用同一蓝图重新审查并生成。混合工程的外部监听使用 `<服务ID>.http.port`，签名 HTTP 使用 `<服务ID>.httpRpc.port`。报告 `operationIngress[].portKey` 和 `serviceCalls[].portConfiguration` 给出各自的键。若旧的工程外覆盖用 `.http.port` 指定签名 HTTP 端口，将这个值移到 `.httpRpc.port`，再按需填写外部监听端口。签名材料键沿用原关系。画板与 CLI 对固定监听的相同地址、相同端口报告冲突。独立 Java 进程的覆盖配置也在业务工厂前检查冲突。

0.x 沿用 schema 2.0.0。单独启用签名 HTTP 或外部 HTTP(S) 时使用原端口键。需要回退时可用原蓝图和旧版工具生成单一监听的工程，并使用对应的原外部配置。见 [plan027 混合监听验收](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2cc 登记外部客户端的参考关系

在画板“参考图显式映射”或 CLI `preview_architecture_reference.dart` 的映射 JSON 中，用可选数组 `externalArrows` 填写原图箭头 ID。两端各自需要实际锚点，并通过已有映射或本次 `objects` 对应到不同的外部客户端。预览可查看原图 ID、两端和方向，确认另存后重新打开仍可查看。CLI 预览在 `addedExternalArrows` 给出等价结果。

0.x 沿用 schema 2.0.0。蓝图来源随原图摘要保存各箭头的 `sourceRef`、`targetRef` 和 `bidirectional`。重复及过期登记会被拒绝，失效端点在来源审查前报告所在字段。已登记的外部关系进入生成蓝图及内部归属摘要，选定进程和运行文件沿用既有装配。需要回退时使用登记前的蓝图重审并生成。见 [plan027 外部关系验收](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2cb 为 CSV 热刷新选择 Nacos 配置来源

在已有 CSV 热刷新模块上添加消费端口，使用“资源访问”连到外部 Nacos 节点，进入“配置资源绑定”，填写公开地址、命名空间、配置组、dataId 和读取期限。CLI `configurePortResource` 的 `binding` 与原图箭头的 `resource` 均使用 `{"kind":"nacosCsvSnapshot","snapshot":{...}}`。快照字段依次为 `endpoint`、`namespaceId`、`groupName`、`dataId` 和 `timeoutMillis`。应填写 HTTPS 或用于隔离验证的回环 HTTP，期限为 100–10000 毫秒。

部署者用 Nacos 3 的配置管理面发布所选项，内容为 `{"schemaHash":"…","tables":{"文件名.csv":"完整 CSV 文本"}}`。使用生成的 `GameConfig.schemaHash()` 及 `config-schema.json` 中全部文件名。将读取权限限制到所选配置项，并在工程外文件保存该账号的访问令牌。覆盖文件使用 `<模块ID>.config.nacosTokenFile` 引用该文件，刷新时重新读取令牌。装配报告 `csvConfigModules` 记录角色、有效读取限额、材料键、实际消费类与来源字段。Nacos 配置端点沿用既定的 `/nacos/v3/client/cs/config` 路径。见 [Nacos 3.2 配置客户端接口](https://nacos.io/en/docs/v3.2/manual/user/open-api/)。

通过 `resources.csvReload(moduleId)` 读取当前版本，用 `refresh(expectedRevision)` 显式刷新。候选通过既有表头、类型、主键、引用和预算校验后整包发布。失败时保留当前完整快照。首次读取失败在用户业务工厂前报告；关闭后刷新被拒绝。Java 21 Maven quality 使用工程外 `-Dservice.test.settingsFile=<覆盖文件>` 提供稳定的测试配置。

0.x 沿用 schema 2.0.0。本地目录模式继续使用 `<模块ID>.config.csvDirectory`。切换时先确认所选来源、重审并生成。回退可使用原蓝图，或解除 Nacos 资源关系和消费端口后重审并生成。真实目录模式对照的 774 份文件逐字节一致。见 [plan027 Nacos 配置验收](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2ca 显式登记参考图图例

在画板“参考图显式映射”或 CLI `preview_architecture_reference.dart` 的映射 JSON 中，使用可选的 `legendElements` 数组填写图例原始 ID。可以在同一映射中填写 `objects` 和 `arrows`。单独登记图例时这两个对象可留空。先预览图例、待选图形及待选箭头，再确认另存。图例应为原图中无连线绑定的可映射图形，或两个端点均未绑定的箭头。原件摘要、图例 ID 以及已接受的对象和关系记录在同一蓝图来源中。

0.x 沿用 schema 2.0.0。已有映射可直接打开，按需登记图例。选中实际连线的锚点、重复登记和过期确认均被拒绝。来源审查后，图例登记进入生成工程的蓝图和归属摘要，装配范围和运行文件沿用原设计。回退时使用登记前的蓝图重新生成。见 [plan027 图例验收](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2by 为职责配置 ClickHouse 只读视图

在职责中添加“ClickHouse 只读视图”模块和一个消费端口，连接到外部 ClickHouse 节点的提供端口，将关系设为“资源访问”。打开“配置资源绑定”，填写公开地址、数据库、已部署视图、投影列、等值匹配列和类型，并设置最大行数、期限与在途查询上限。匹配列支持 `String` 或 `UInt64`。一个模块选择一个视图，同一职责可添加多个独立实例。

CLI `edit_service_modules.dart replay` 使用 `addClickHouseView` 和 `configurePortResource`。后者的 `binding` 与参考图箭头的 `resource` 都使用 `{"kind":"clickHouseView","view":{...}}`。视图字段为 `endpoint`、`database`、`name`、`columns`、`keyColumn`、`keyType`、`rowLimit`、`timeoutMillis`、`maxInFlight`。参考图预览显示地址、投影与查询边界。确认后另存，按正式来源审查生成。用 `reports/service-assembly.json` 的 `clickHouseViews` 核对关系、进程、材料键与参数来源。

部署者创建视图，并将对应视图的 SELECT 授予独立查询账号。生成工程读取工程外的 `<模块ID>.clickhouseView.credentialsFile`，其 UTF-8 properties 中包含 `username` 和 `password`。运行连接使用 HTTPS 和 JVM 信任库，隔离环境可用 `http://127.0.0.1:<port>`。业务在自身工厂通过 `resources.clickHouseView(moduleId).query(key)` 执行参数化等值查询。String 键最多 256 个 UTF-8 字节，UInt64 使用精确无符号十进制。响应以固定投影返回，超过行数或字节上限、列不匹配和超时均失败。进程关闭时取消在途请求并释放客户端。外部视图、历史数据和账号生命周期由部署者管理。

0.x 沿用 schema 2.0.0。已有日志写入或日志读取蓝图按原关系再次审查和生成。需要新增查询时显式配置上述模块和资源关系，原蓝图可用于回退。Java 21 Maven quality 使用工程外的 `-Dservice.test.settingsFile=<覆盖文件>` 和适用于选定视图的 `-Dservice.test.clickhouseViewKey=<键>`。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2bx 从已登记的职责外框选择另一端口

打开已有蓝图和同一参考图。外框已在 `objects` 中对应端口时，可以再把外框的原始 ID 写入 `roleContainers`，指向已映射到职责的原始元素。现有端口须由该职责或直属模块拥有。为新箭头填写 `sourcePortRef` 或 `targetPortRef`，显式选择同一职责的另一端口。缺省端口沿用 `objects` 中的登记。预览和确认使用原图的实际锚点与方向。

原图 GameServer 外框 `YjBXls67uj8ky5FkulpHE` 已登记 `port.game.logExport`。以 `roleContainers` 指向职责名称 `KkBUbW_HkTPe1iQHPah27`，再为状态观察箭头 `tz5RI7RXBPIYDuMazrdmX` 选择指标模块的 `port.game.status`。CLI `preview_architecture_reference.dart` 与画板“参考图显式映射”都支持这项选择。通过正式来源审查后，用 `reports/service-assembly.json` 的 `metricObservations` 核对端口、进程与材料键。指标入口使用自己的工程外令牌文件。

0.x 继续按 schema 2.0.0 打开原蓝图。确认新增映射后另存，重审来源并生成。已选 Prometheus 观察入口的工程同时生成 HTTP 材料、鉴权和监听释放测试，可用 Java 21 Maven `-Pquality verify` 执行。回退时从本次编辑前的蓝图重新生成。实测、兼容边界及回收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2bw 配置外部 HTTP 和 HTTPS 入口

在画板的职责属性启用 HTTP 入口，选择回环明文或 TLS。将外部客户端的消费端口连到职责或直属模块的提供端口，选择请求响应及只读操作契约。在入口绑定中填写 `GET` 或 `POST` 和绝对路径。GET 的契约须无请求字段。POST 用严格 UTF-8 JSON 对象传递字段。一个职责的每组方法和路径只选一个操作。

CLI 使用 `edit_service_modules.dart replay`，以 `configureEndpoint` 选择 `transport: "http"`，以 `configurePortIngress` 选择 `binding: {"kind":"listener","http":{"method":"GET","path":"/v1/status"}}`。参考图的箭头可在 `ingress` 中填写同一声明。来源审查后，从 `reports/service-assembly.json` 的 `operationIngress` 核对方法、路径、职责、模块、监听及材料键。生成工程由 `SERVICE_READY` 输出 `httpIngress` 实际端口。

客户端在 `Authorization` 头提交 Bearer 令牌，工程使用职责的外部 SHA-256 身份材料。HTTPS 额外提供 `<服务ID>.http.tls.keyStoreFile` 和 `<服务ID>.http.tls.passwordFile`，客户端校验证书信任和服务名。外部监听与同职责的帧式监听共用连接和实际业务上限。调用观察到期后，已开始的业务继续占用名额直至完成。框架提供契约和处理器绑定，登录、用户会话及区服查询由业务实现。

装配报告 `networkHttpRequest` 关联实际消费的网络参数。完整读取、HTTP 空闲及聚合后的响应总期限消费 `totalRequestTimeoutMillis`，HTTPS 握手消费 `initializationTimeoutMillis`。HTTP 等待队列使用 Netty 的独立边界。每连接的帧数量、帧字节和帧写入参数按帧式监听的范围解释。

0.x 保留 schema 2.0.0 和现有监听、关系、配置字段。已有蓝图无需转换。使用本版共享网络源码时重新预览来源差异，确认后生成或在原工程精确再生。选择外部 HTTP 的蓝图在现有 `ingress` 中保存新增的 `http` 字段。原蓝图及其部署材料可用于回退。已有签名服务间 HTTP/HTTPS 使用原绑定及监听。实测回执见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2bv 预览及回放外部节点移除

0.x 沿用 schema 2.0.0。CLI 使用 `edit_service_modules.dart preview-remove-dependency <blueprint.json> <component-id>` 审查删除影响。与画板共用的预览列出会一并移除的规划连线和继续保留的对象及需求引用。仍拥有端口，或仍被运行关系引用的节点必须先解除绑定。

确认影响后，CLI 使用 `replay` 的 `removeDependency` 写入新蓝图。画板可直接确认、撤销或重做。通过正式来源审查和生成更新已有工程，生成器撤出已取消的受管源码和依赖，并保留用户文件。外部服务的数据和材料由部署者管理。原设计可继续打开。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2bu 从职责外框选择模块端口

0.x 沿用 schema 2.0.0。画板“参考图显式映射”和 CLI `preview_architecture_reference.dart` 使用可选的 `roleContainers`，将外框的原始形状 ID 指向已经映射为职责的原始元素 ID。在箭头中填写 `sourcePortRef` 或 `targetPortRef`，可选择该职责或其直属模块拥有的设计端口。原图真实锚点和职责主映射继续保留。

例如已将原图 `a_KFjEB5QtLOUP7p-JptU` 对应到 LoginServer，填写 `"roleContainers":{"5KVyKX-zJuQANaWwYcLKe":"a_KFjEB5QtLOUP7p-JptU"}`，再为实际锚在外框上的 Redis 箭头指定 Login Redis 模块的消费端口。画板预览列出外框、主映射以及所选关系的真实端口。同一外框可用于同一职责的后续关系。已有纯对象和箭头映射可继续打开和生成，旧累计蓝图的 797 个生成文件已逐字节核对。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2bt 回放外部节点创建与配置

0.x 沿用 schema 2.0.0。`edit_service_modules.dart replay` 的 `addDependency` 使用 `type` 选择已有目录类型，例如 `nacos`、`redis` 或 `postgresql`。`id` 填写画板按相同规则分配的下一标识。若候选标识已被项目、要求、模块、端口或现有引用占用，CLI 报告当前可分配的标识。

使用 `configureDependency` 修改节点的 `name` 和 `setting`，并按选定类型回放运行目标。既有节点及其已审查工程沿用原标识和交付流程。导入含保留标识的蓝图时，画板和 CLI 分配同一新标识。多个回放步骤中的任一步拒绝时，输入保持且完整输出文件不会创建。见 [plan027 R2bt](../../plans/plan027-需求驱动架构与运行闭环.md#已交付--r2bt-共享外部节点创建和稳定标识2026-11-29)。

## 2026-11-29 R2bs 为 Nacos 发现模块选择发布节点

0.x 沿用 schema 2.0.0。已迁移到模块的蓝图可以继续使用原发现材料。要固定发布节点，在所选在线职责中添加 Nacos 发现模块和一个消费端口，在项目级 Nacos 外部节点上设置公开运行地址、命名空间和提供端口，然后以“资源访问”连接两端，选择“Nacos 发布节点”。现有旧发现开关仍通过 R2au 的显式迁移入口转为模块。

CLI 的 `edit_service_modules.dart replay` 使用 `addNacosDiscovery` 添加模块，并在端口关系中选择 `nacosPublication`。参考图的显式映射可在选定箭头的 `resource` 中填写 `{"kind":"nacosPublication"}`。装配预览能够定位目标缺失、端口不匹配或发现调用双方选择不同发布目录的关系。

正式生成后，`reports/service-assembly.json` 的 `nacosDiscoveryModules` 记录各职责的材料键及所选 `publication` 的关系、节点、公开地址和命名空间。组合根在初始化 Nacos 客户端和业务工厂前比对材料，凭据仍从工程外提供。按原用法启动各职责，关闭时撤回自己的发布记录。已存在的无发布节点工程可直接重审。同一蓝图在上一版和本版工具生成的 488 个文件逐字节一致。见 [plan027 R2bs](../../plans/plan027-需求驱动架构与运行闭环.md#已交付--r2bs-将-nacos-发布模块连接到指定节点2026-11-29)。

## 2026-11-29 R2br 登记两段中介路径

0.x 沿用 schema 2.0.0。画板“参考图显式映射”与 CLI `preview_architecture_reference.dart` 可通过可选的 `routes` 把两条原图箭头登记到一条既有中介关系。将原图起点、共同中介和终点映射到已有设计。中介可对应组件或它的直属端口。

```json
{
  "objects": {},
  "arrows": {},
  "routes": {
    "link.game.map": {
      "arrows": [
        {"id": "sQApO8ZUpn0xXlcmeTq5t"},
        {"id": "2pOUcbKGcOWBxqIrH_p1L"}
      ]
    }
  }
}
```

每段需有真实双端绑定。原图箭头两端均有箭头头部时，可在该段添加 `reverse: true`。职责或模块锚点可以通过 `sourcePortRef`、`targetPortRef` 选择直属端口。预览显示两段箭头、关系的起止端口及 `viaRef` 中介节点。确认从待映射箭头中移出这两条并保留其顺序。既有运行关系继续采用原配置，验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2bq 为 PostgreSQL 关系选择独立表

0.x 沿用 schema 2.0.0。画板选择资源访问关系，在 PostgreSQL 绑定中填写表名。留空时沿用外部节点的表。CLI `configurePortResource` 在 `binding` 里填写 `kind=postgresqlRepositoryBackend` 与可选 `table`。参考图的新增关系可在 `resource` 使用同样字段。

每条关系继续采用外部节点的公开地址和数据库。表名为 `public` 中 1–63 位小写标识符。部署先建表，再给对应模块的材料账号授表权限。对同一地址和数据库的同一张表仍只允许一个 Repository 模块。来源审查后，装配报告列出最终表、材料键和关系字段，生成的 PostgreSQL 运行类按这些值建立连接。验收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2bp 将原图箭头登记到既有关系

0.x 沿用 schema 2.0.0。已有设计可直接打开。画板“参考图显式映射”和 CLI `preview_architecture_reference.dart` 接受 `existingLinkId`。例如，`"arrows":{"原图箭头ID":{"existingLinkId":"link.login.sql"}}` 登记由原图双端绑定和设计端口共同核对的关系。

图形指向模块或职责时，可用 `sourcePortRef` 或 `targetPortRef` 选择该对象直属端口。原图两端均有箭头时可显式选择 `reverse`。设计关系的两端和方向必须一致。预览显示原图 ID、关系 ID、端口和现有绑定。确认只登记来源，后续来源审查与生成使用原有设计。现有新建关系映射继续使用 `linkId`、`name` 和 `interaction`。检验步骤见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-29 R2bo 已审查的目录绑定可再次审查

已审查的自定义租约目录和 Nacos 直连蓝图可从「审查与生成」重新读取仓库来源。打开原蓝图，核对来源差异并应用，再生成独立工程。CLI 可使用现有 `review_service_source.dart` 的预览与 `--apply` 流程另存确认的蓝图。

0.x 蓝图继续沿用原版本、目录节点与契约标识、成员权重及材料键。重审核对绑定的提供方、模板和生成文件等原字段。被修改、重复或无法识别的绑定仍会阻止重审并保留原输入，供用户核对。自定义租约目录的测试按生成 README 配置受保护的测试设置及目录进程。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 R2bo 记录。

## 2026-11-28 R2bn 职责迁移到运行进程

在画板选中服务器职责，打开「接入方式与运行进程」，选择已有进程或新建独立进程。已放置的职责会显示迁移预览，其中可核对前后进程、受影响的关系、有效参数及来源，以及新增的装配阻断。取消保留当前归属，确认后可撤销、重做和保存。草稿可继续修正诊断，正式生成前需通过来源审查。

在 `tools/prototype-builder/packages/prototype-infrastructure` 运行 `dart run tool/edit_service_modules.dart preview-process-move blueprint.json role.api process.gateway`。如果目标为新进程，可在最后传入进程名称。通过 `replay` 提交以下命令。

```json
[
  {
    "op": "placeServiceInProcess",
    "baseRevision": 0,
    "id": "role.api",
    "processId": "process.gateway",
    "processName": "入口进程"
  }
]
```

画板与 CLI 都保留职责、模块、端口和关系的 ID。空进程可在处理剩余配置及引用后显式移除。CLI 的 `removeEmptyProcess` 使用进程 ID。预览中的配置按新进程和所在环境的继承规则计算。

已有 0.x 蓝图沿用原有归属字段和版本。迁移后重新审查来源并生成，用新进程 ID 启动独立工程。以装配报告和启动资源核对生效值。跨进程迁移可能改变内存边界，需在预览中核对原有关系及装配诊断。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 R2bn 记录。

## 2026-11-28 R2bm 回放部署节点

在画板中选中运行进程，打开「配置部署节点」。部署到同一台机器的进程填写相同标识。已有节点可直接选择，清空表示待分配。

在 `tools/prototype-builder/packages/prototype-infrastructure` 运行 `dart run tool/edit_service_modules.dart replay blueprint.json commands.json edited.json`。命令的 `id` 是进程 ID，`nodeId` 填写节点标识，清除时显式填写 `null`。

```json
[
  {
    "op": "setProcessNode",
    "baseRevision": 0,
    "id": "process.mirror",
    "nodeId": "edge-a"
  }
]
```

画板和回放沿用相同的标识校验与大小写归一。回放保留进程 ID、服务引用及其他配置。非法标识会拒绝整批回放。同节点的监听继续按地址与端口检查，跨节点调用遵循现有 HTTPS 或 gRPC TLS 规则。

0.x 的现有蓝图可继续使用，新增命令沿用现有 `attributes.nodeId`。schema 1.x 蓝图需要正式来源审查时，可使用现有的显式升级流程另存至 schema 2.0.0。改动后的蓝图重新审查来源并生成。部署归属和调用路径可在 `reports/service-assembly.json` 核对。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 R2bm 记录。

## 2026-11-28 R2bl 窄视口工作台操作

窄窗口下，工具栏保留导入蓝图、画板切换和保存草稿。打开草稿、蓝图预览、导出和步骤导航可从「更多工作台操作」进入。各操作沿用现有文件与画板流程。

0.x 的蓝图和工程可直接使用。此次调整仅改变窄窗口中的操作位置。原有蓝图输入、文件动作和生成规则继续沿用。控件及正式生成的对照见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 R2bl 记录。

## 2026-11-28 R2bk 分层连接准入上限

在画板选择进程、所属环境或无状态副本成员，打开网络预算，填写「服务连接准入上限」。预览显示各职责或成员的有效值和来源。进程可限制职责、环境及成员覆盖，环境可限制成员覆盖。清空该字段可恢复继承。进程或环境声明需要至少有一个实际接收监听的职责。

CLI 的 `configureProcessNetwork` 和 `configureEnvironmentNetwork` 在 `values` 中以 `runtime.network.maxConnections` 为键，值为 `{ "value": 4, "allowOverride": true }`。`configureReplicaMemberNetwork` 对同一参数直接填写整数。每次回放替换对应作用域的预算集合，编辑单个字段时仍需一并传入要保留的其他字段。

解析顺序为目录、项目、进程、职责、所属环境和选定成员，原覆盖锁继续生效。客户端 TCP 和 WebSocket 监听按职责共用连接准入。服务间直连使用相应接收监听的预算。KCP 的会话上限仍为 65536，超过该值的 KCP 设计会在来源审查时被拒绝。

0.x 沿用 schema 2.0.0 和原运行配置键。已有蓝图继续按原有效值启动。添加覆盖后重新审查并生成，核对 `reports/service-assembly.json` 的有效来源及 `src/main/resources/service-runtime.properties`。成员选择键保持为 `<process>.replica.memberId`。移除新覆盖可恢复原值。独立 Java 实测及回收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 R2bk 记录。

## 2026-11-28 R2bh 回放 TCP 和 WebSocket 监听

在画板选中职责，启用 TCP 或 WebSocket 接入，填写地址和端口并选择传输保护。修改已有监听时保留监听和关系 ID。端口号 0 由运行环境分配。设计端口仍引用监听时，先解除传输绑定才能关闭该监听。

在 `tools/prototype-builder/packages/prototype-infrastructure` 运行 `dart run tool/edit_service_modules.dart replay blueprint.json commands.json edited.json`。以下命令把已有 WebSocket 监听改为 TLS。新建监听时可省略 `endpointId`。单独更新地址或端口时省略 `security` 即可沿用现有选择。

```json
[
  {
    "op": "configureEndpoint",
    "baseRevision": 0,
    "id": "role.api",
    "transport": "websocket",
    "endpointId": "endpoint.role.api.websocket",
    "enabled": true,
    "host": "0.0.0.0",
    "port": 8443,
    "security": "tls"
  }
]
```

0.x 蓝图继续使用 schema 2.0.0。确认新蓝图来源后重新生成。改为 TLS 时，为工程提供生成报告列出的证书与密码文件，并让客户端使用对应的信任材料。WebSocket 客户端切换为 `wss://`。运行与回收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 R2bh 记录。

## 2026-11-27 R2bd 复用服务装配结果

现有蓝图可按原流程重新审查来源并继续生成。当前蓝图的组合、生成准入及画板配置共用一次服务装配。写盘前仍按提交的蓝图和目录重新组合并核对已确认计划。有效配置的来源及诊断顺序遵循同一套规则。

对两份历史画布夹具逐项比对组合计划、诊断、准入和配置摘要，R5j Kafka 权威状态、R3g gRPC 与 R4q 参考组合在仓库外重新审查和生成后保持原归属摘要。规模、采样和独立 Java 验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-27 R2bc 迁移旧 HTTPS POST

先在画板预览并确认旧蓝图的 schema 升级，声明与旧操作同名的只读契约，再从关系属性选择「迁移到类型化端口」。预览列出原 HTTPS POST 路径、监听地址、调用目标、期限和签名材料别名。确认后可通过「配置请求绑定」继续调整并另存。直接返回已启用时，接收方继续拒绝在当前处理阶段调用其他服务。

CLI 使用现有 `edit_service_modules.dart` 显式升级旧蓝图和保存操作契约，再以 `preview_legacy_read_only_call_migration.dart <蓝图> <关系ID> <契约ID>` 预览。按回执使用 `--apply <confirmationId> <新蓝图>`。旧 HTTPS GET 继续使用原关系和方法，尝试转为类型化 POST 会返回清楚的拒绝。

来源审查并生成后，调用方使用所选契约的类型化请求，接收方绑定该契约的处理器。先关闭原调用端和接收端，再启动迁移版两端。M26 历史对照的两份独立 Java 21 工程分别通过离线 quality 33、42 项。仅 IPv6 的 Docker 网络实测成功、直接返回的反向调用拒绝、证书名称错误拒绝、恢复及端口重绑定。精确再生 376 项，手改冲突拒绝保留 379 份文件摘要。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 R2bc 记录。

## 2026-11-27 R2bb 迁移旧 Kafka 权威状态关系

在画板选中已明确声明提交和查询原结果的旧 Kafka 状态关系，选择「迁移提交与原结果查询」。预览列出同一权威域受影响的关系、进程、Kafka 节点、端口和类型化操作契约。确认后可以撤销、重做或另存。若某条旧关系的声明暂不支持映射，预览指出该关系并保留整域的原设计。

在 `tools/prototype-builder/packages/prototype-infrastructure` 可用以下命令先预览，再用返回的 `confirmationId` 确认或另存到新的路径。

```powershell
dart run tool/preview_legacy_read_only_call_migration.dart old.json link.call1 --kafka-state
dart run tool/preview_legacy_read_only_call_migration.dart old.json link.call1 --kafka-state --apply <confirmationId> migrated.json
```

提交沿用旧关系 ID、调用双方的权威租约选路和 Kafka 材料。原结果查询使用新关系与端口，调用方继续使用原独立 PostgreSQL 只读账号和原收据表族。幂等键、原意图、版本及用户变更规则通过生成的类型化契约传入。完成来源审查和生成后，先关闭该域的旧调用方与权威进程，再启用迁移版两端。回退时保留同一存储和材料，使用原蓝图对应的工程替换两端。

R5j 的历史旧蓝图与迁移版分别在仓库外通过 Java 21 离线 quality 23、27 项。实测覆盖 owner 停机时读取旧收据及拒绝提交、租约换代后的提交、回退读取新收据、只读账号拒绝修改和资源关闭。精确再生保留 525 份受管文件和用户扩展，受管冲突拒绝且 528 份工程文件摘要保持。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 R2bb 记录。

## 2026-11-27 R2ba gRPC 直连排空

对已选择 gRPC h2c 或 TLS 的蓝图，按原来源审查和生成流程更新工程，生成器替换受管的 `ServiceGrpcEndpoint.java`，保留用户扩展。`runtime.network.drainMillis` 用于等待已接入的一元 RPC 流及实际业务，连接收尾继续消费 `runtime.network.closeMillis`。

应用开始关闭时封闭 gRPC 准入。健康连接上的已接入请求可在排空期限内完成响应。连接断开后，空闲连接的关闭握手由资源关闭处理。若客户端观察已经超时而业务仍未完成，应用继续报告真实排空超期和结果未知。仓库外工程和 Docker 实测见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-27 R2az 迁移旧权威状态关系

在画板选中同时声明提交和原结果查询的旧同进程权威状态关系，选择“迁移提交与原结果查询”。预览列出原域、两个新操作契约和端口。确认后提交沿用原关系 ID，查询分配新 ID。两项继承原职责和入口剩余期限。确认可撤销，并可另存新蓝图。

CLI 从基础设施包运行 `dart run tool/preview_legacy_read_only_call_migration.dart <blueprint.json> <link-id> --local-state`，确认时追加 `--apply <confirmation-id> <new-blueprint.json>`。重新审查来源后生成。调用方用两个生成操作类接入原幂等键、版本和意图，接收职责继续通过 `resources.state(domainId).bind` 注册业务变更规则，使用原持久存储、材料及代际。原蓝图可回退。仓库外新旧 JVM 在同一数据库上交叉回读收据，见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-27 R2ay 迁移旧一元 gRPC

已有 gRPC h2c 或 TLS 的单操作只读关系可以在画板选择“迁移到类型化端口”。先声明同名操作契约，预览原一元方法、端口和期限。TLS 预览显示监听、调用目标和已有材料别名。确认后可撤销或另存新蓝图。命令行沿用 `tool/preview_legacy_read_only_call_migration.dart` 与 `--apply`，两条关系分别确认，生成前重新审查来源。

迁移保留原进程、签名材料、证书与信任配置消费点。Java 调用者和处理器改用生成操作类的 `call` 和 `bind`。处理期限时考虑原运输的 `RpcErrorCode.REQUEST_TIMEOUT` 和类型化调用方的 `TimeoutException`。回环 HTTP GET 保留旧关系和运行方法，类型化 HTTP 使用 POST。原蓝图和用户实现可用于回退，实测与回收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-27 R2ax 迁移回环 HTTP 直接返回

已有签名回环 HTTP POST 的旧单操作只读调用可从关系属性选择“迁移到类型化端口”。先声明同名操作契约。预览并确认原路径、端口、期限和接收方直接返回限制后，另存并重新审查来源。CLI 沿用 `tool/preview_legacy_read_only_call_migration.dart` 的预览和 `--apply` 流程。

类型化 `requestBinding` 可为异步回环 HTTP 声明 `returnDirectly: true`。所选接收处理收到原可信主体和剩余期限，尝试发起受管下游调用时返回 `SERVICE_CALL_NESTED_FORBIDDEN`。继续使用原签名材料键及监听；共用监听的其他路径维持各自的关系策略。Java 调用方和接收方分别接入生成操作类的 `call` 和 `bind`。原蓝图与用户源码可用于回退。运行等价与回收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-27 R2aw 迁移 Kafka 发现与安全重试

旧单操作只读 Kafka 关系显式启用发现或重试时，先声明同名请求和响应契约，再从关系属性选择“迁移到类型化端口”。与固定 Kafka 迁移共用确认、撤销及 CLI 另存。预览保留原 Broker、Nacos 发现设置和调用职责的重试预算。

类型化 Kafka 请求可在画板关系配置中分别选择 Nacos 发现和有界只读重试。CLI 的 `requestBinding` 可附加 `discoverTarget: true` 和 `retryReadOnly: true`。发现使用两端的既有 Nacos 配置和由目录选择的健康实例。重试继续消费发起职责的 `runtime.rpc.retry.*`，包括最多尝试次数、单次期限和退避。两项都要求异步无状态只读关系。原状态或接收方直接返回的语义应另行处理。

确认后重审来源。Java 用户实现使用生成的类型化请求和响应，保留原蓝图、外部部署材料和用户实现可回退。验证及回收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-27 R2av 将固定 Kafka 旧调用迁移为类型化端口

已有明确 Kafka 节点的旧跨进程单操作只读关系，可以在画板声明同名操作契约，再从关系属性选择“迁移到类型化端口”。预览显示消费端口、提供端口和原 Broker。确认后可以撤销或导出。CLI 沿用 `tool/preview_legacy_read_only_call_migration.dart` 的预览和 `--apply` 确认流程。

两个职责的进程、关系 ID、Kafka 材料、原异步执行与入口剩余期限保持。生成前重审来源，用户调用和目标处理器通过生成的操作类 `call` 和 `bind` 接入。保留原蓝图及用户实现以便回退。旧发现、重试、直接返回和状态关系需要独立迁移映射。仓库外 Java 21 对照见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-27 R2au 将旧 Nacos 发现迁移到模块实例

在画板选中仍使用旧 Nacos 开关的职责，打开“模块”并选择“迁移旧 Nacos 发现…”。预览列出新实例、原运行进程、发布端点、部署材料键、发现预算和受影响的 Kafka 选路关系。确认后可撤销并导出新蓝图。每次确认转换一个职责，已迁移职责与同一关系另一端的旧声明可共存。

CLI 从 `packages/prototype-infrastructure` 运行 `dart run tool/edit_service_modules.dart prepare-nacos <v2.json> <role-id>`，确认后运行 `dart run tool/edit_service_modules.dart apply-nacos <v2.json> <role-id> <confirmation-id> <new-v2.json>`。两端都迁移时，以第一个新副本为第二次预览的输入。v1 蓝图先按原流程升级到 schema 2.0.0。

迁移继续使用原 TCP 或 WebSocket 注册、健康目录查询、Kafka `discoverTarget` 关系及 `<职责ID>.discovery.credentialsFile` 或已有材料别名。报告 `reports/service-assembly.json` 列出模块、职责、进程、运行契约及配置前缀。生成前重审来源，原蓝图和部署材料用于回退。Nacos 直连目录、租约目录各有独立的关系和材料配置。验证进度见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-27 R2at 将旧 OTLP 出口迁移到模块实例

在画板选中职责，打开“模块”，选择“迁移旧 OTLP 出口…”。检查旧声明、实例 ID、运行归属及有效参数来源后确认。此次编辑可撤销。通过“蓝图与组合报告”导出新副本，重新打开后可继续编辑职责的调用链与 Collector 参数。v1 蓝图先按原流程升级到 schema 2.0.0。

CLI 从 `packages/prototype-infrastructure` 运行 `dart run tool/edit_service_modules.dart prepare-otlp <v2.json> <role-id>`。审查 JSON 回执后运行 `dart run tool/edit_service_modules.dart apply-otlp <v2.json> <role-id> <confirmation-id> <new-v2.json>`。确认绑定输入原文和目标职责，已有输出、过期确认及重复迁移均会拒绝。保留原蓝图可回退。

每个职责拥有一个出口实例。运行继续使用同一职责的 `runtime.rpc.trace.*` 和 `runtime.rpc.trace.otlp.*` 配置及 `<职责ID>.runtime.rpc.trace.otlp.*` 部署键，连接本机 `127.0.0.1` 的 `/v1/traces`。出口需要该职责参与已装配的通信关系并开启调用链诊断。生成前重审来源。`reports/service-assembly.json` 列出实例、职责、运行契约和配置前缀。Java 21 的拒绝、恢复、关闭和再生成对照见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-27 R2as 将旧只读调用迁移到类型化端口

在 schema 2.0.0 蓝图中，选中一条同进程单操作只读调用，在关系属性点「迁移到类型化端口」。先声明同名的只读操作契约，再显式选择要使用的版本及字段。预览列出新消费和提供端口，确认后保留原关系 ID、发起和接收职责、所属进程和异步调用。运行沿用入口剩余期限。关系上限使用网络全程期限所允许的最大值，调用继续取两者中较早的到期点。

0.x 可以保留原蓝图，也可确认迁移并另存副本。命令行从基础设施包运行 `dart run tool/preview_legacy_read_only_call_migration.dart <blueprint.json> <link-id> <contract-id>`，确认时追加 `--apply <confirmationId> <new-blueprint.json>`。缺少契约、过期确认和已有输出路径会给出诊断。当前迁移入口覆盖无需处理状态、发现、重试或直接返回策略的旧同进程关系。

重审并生成后，将用户调用实现改为生成操作类的 `call`，接收职责使用 `bind` 接入类型化处理器。用户仍负责定义请求和响应字段。原外部业务入口可以继续使用原请求形状，由用户的发起职责映射到所选契约。生成的在线运行测试覆盖已绑定处理器和未绑定拒绝。真实回环对照见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2as-旧同进程只读调用迁移到类型化端口)。

## 2026-11-27 R2ar 复制子图的同进程发布订阅

选中发布职责和要一起复用的订阅职责，再在画板预览复制或跨蓝图导入。副本共享一个新发布端口，每个选中的订阅关系保留自己的期限及目标端口。未选中的订阅列在断开关系中。两个订阅端口若属于同一职责，继续共享该职责的在途预算。

0.x 蓝图继续使用 schema 2.0.0。CLI 使用与 R2aq 相同的预览和确认命令，`messageRoutes` 中的 `interaction` 标记为 `publishSubscribe`。重审并生成后，发布方以新发布端口调用生成类的 `publish`，订阅方按各自的新端口注册处理器。发布结果按关系报告受理状态。验收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2ar-同进程发布订阅子图复制)。

## 2026-11-27 R2aq 复制子图的同进程单向消息

在逻辑画板选择消息两端的本地职责，从「画板工具」选「复制选中子图」或「导入子图」。预览会列出副本的投递端口、版本化契约和职责在途预算。确认后为职责、模块、端口和关系分配新 ID，并保留期限及异步至多一次投递。接收职责的启动预算继续按副本自己的职责生效。

跨蓝图导入使用目标项目配置。两边的有效预算、来源层级和覆盖锁须兼容。显式的职责预算随副本重建。只选一端时，预览列出断开的关系，保留设计端口以及待重新接线的显式预算。缺少运行绑定时，来源审查会定位待接线对象。

0.x 沿用 schema 2.0.0，现有蓝图可以直接打开。CLI 继续使用 `preview_architecture_subgraph_copy.dart`，有消息副本时报告新增 `messageRoutes` 和 `messageConfiguration`，断开后保留的显式预算列在 `unboundMessageConfiguration`。要在 Java 工程中使用副本，确认后重新审查来源并生成，按新的提供端口 ID 注册用户处理器。实测见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2aq-同进程单向消息子图复制)。

## 2026-11-15 R2ap 大图连线绘制范围

大图在编辑倍率下按当前视口和设备像素比计算连线绘制范围。范围保留横纵平移余量，跨出已有范围或比例变化后重算。连线的样式、端口命中、关系选择和原绘制顺序沿用现有画板逻辑。

0.x 草稿可直接打开。绘制范围只存在于编辑会话，保存及运行规划沿用蓝图原有格式。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2ap-大图可见范围与缩放光栅预算)。

## 2026-11-15 R2ao 复制子图的同进程请求

画板复制和跨蓝图导入支持纯本地职责间的只读同进程请求，包括由职责或请求模块拥有的端口。两端随选区一起复制时，副本使用新的职责、模块、端口和关系 ID，保留操作契约、异步或同步等待方式及关系期限。预览列出副本调用。跨蓝图导入时，若目标配置会改变有效调用预算或追踪开关，先处理预览指出的差异再确认。

只选中一端时，预览会列出断开的边界关系，并保留副本的设计端口。副本若因此缺少运行绑定，完成接线后再生成。权威状态绑定和其他传输的内部请求仍由预览明确阻断。

0.x 蓝图继续使用 schema 2.0.0，CLI 沿用 `preview_architecture_subgraph_copy.dart` 的预览及确认参数。有可复制的同进程请求时，报告会增加 `requestCalls`，其中列出新关系、职责与端口引用、契约及请求绑定。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2ao-同进程请求关系随子图复制)。

## 2026-11-15 R2an 批量配置本地缓存

在画板选择本地缓存模块，打开「批量配置本地缓存」。勾选至少两个实例，按启动参数选择保留各实例的值、设为同一个值或恢复继承。确认前可查看每个所选实例的当前值、应用后的值及各自来源。确认后可通过一次画板撤销恢复整批修改。

```text
dart run tool/edit_service_modules.dart preview-cache-batch <v2.json> <selection-and-values.json>
dart run tool/edit_service_modules.dart replay <v2.json> <commands.json> <new-v2.json>
```

预览输入使用 `{"ids":["cache.one","cache.two"],"values":{"runtime.cache.local.maxEntries":8}}`。预览列出各实例的有效值、来源链和当前值不同的字段。要应用变更，把同一对象放入重放命令数组，增加 `"op":"configureCacheBatch"` 和对应的 `baseRevision`。

在 `values` 中填写整数设置覆盖，填 `null` 恢复所列字段的继承。所选模块仍保存各自的其他覆盖。任一选中实例违反范围或覆盖规则时，整批拒绝。0.x 蓝图继续使用 schema 2.0.0，既有单模块 `configure` 命令按全量覆盖映射执行。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2an-批量设置模块配置)。

## 2026-11-15 R2am 移动模块归属

在画板选择规划模块或本地缓存，打开模块属性中的“移动到其他职责”。选择目标后预览受影响的关系及本地缓存的有效参数、单位和来源链。确认后更新模块归属，保留模块、端口及关系的 ID。用草稿保存或画板撤销继续编辑。源职责仍借用该缓存时，先处理预览指出的关系再移动。

0.x 蓝图继续使用 schema 2.0.0。移动复用目标职责的继承与覆盖规则，预览会列出因此改变的有效值。若源职责的缓存覆盖将失去读取方，预览会指向对应配置字段，待处理后再移动。移动结果继续经过正式来源审查和生成准入。

```text
dart run tool/edit_service_modules.dart preview-move <v2.json> <module-id> <target-role-id>
dart run tool/edit_service_modules.dart replay <v2.json> <commands.json> <new-v2.json>
```

在 `commands.json` 的命令数组中使用 `{"op":"moveModule","baseRevision":0,"id":"cache.sample","ownerRef":"role.target"}`。按实际命令位置填写修订号。命令影响及来源对照见 CLI 的 `move` 或 `moduleMoves`。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2am-模块归属移动)。

## 2026-11-15 R2al 子图视口定位

画板复制、导入及重做后，小图查看整图，大图定位副本及其内部关系和标签。该定位沿用现有视图与蓝图格式，0.x 草稿可直接使用。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2al-复制子图的视口定位)。

## 2026-11-15 R2ak 跨蓝图导入子图

打开目标蓝图，在逻辑画板的“画板工具”中选择“从蓝图导入子图”，打开源蓝图文件，再选择职责。预览显示新 ID、断开的边界关系、复用或新增的协议，以及副本的缓存参数和借用归属。确认后将对象和布局作为一次编辑写入目标草稿。用“保存草稿”持久化，或用画板撤销恢复。

源和目标均使用 schema 2.0.0。新增的操作和消息契约沿用其既有协议 ID 和声明，目标中同 ID、同声明的有效协议可复用。出现 ID 占用、协议冲突、目标悬空引用或缓存有效值变化时，先修正蓝图再导入。目标项目配置和运行边界继续参与正式生成准入。

```text
dart run tool/preview_architecture_subgraph_copy.dart <source.json> <role-ids.json> --into <destination.json>
dart run tool/preview_architecture_subgraph_copy.dart <source.json> <role-ids.json> --into <destination.json> --apply <confirmationId> <new-blueprint.json>
```

CLI 确认绑定两个输入的摘要和职责选区，输出必须使用新路径。0.x 既有同蓝图复制命令及确认规则沿用。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2ak-跨蓝图导入子图)。

## 2026-11-14 R2aj 复制本地缓存借用关系

在同一蓝图复制职责时，职责自身消费端口到所属本地缓存提供端口的有效借用关系随副本复制。预览显示副本关系、目标模块和归属。CLI 报告的 `cacheAccesses` 还包括两端端口、提供方、实际消费接口及启动键。复制后各职责通过自己的关系 ID 调用 `ServiceResources.localCacheForLink`，组合根管理各自缓存的生命周期。

0.x 继续使用 schema 2.0.0 和既有来源审查。源关系与副本关系都须通过实际缓存装配校验。其他内部运行绑定仍需在预览处理，跨选区的关系列为副本断开的关系。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2aj-复制本地缓存借用关系)。

## 2026-11-14 R2ai 子图复制命令行

在 `tools/prototype-builder/packages/prototype-infrastructure` 运行以下命令。`role-ids.json` 是职责 ID 数组，例如 `["role.service1", "role.service2"]`。预览报告包括新 ID、断开的关系、共享契约、缓存有效值及阻断原因。

```text
dart run tool/preview_architecture_subgraph_copy.dart <blueprint.json> <role-ids.json>
dart run tool/preview_architecture_subgraph_copy.dart <blueprint.json> <role-ids.json> --apply <confirmationId> <new-blueprint.json>
```

可接受的预览返回 `confirmationId`。确认使用相同输入文件及选区并写入新的蓝图文件。输入内容改变后重新预览，已有输出路径会被拒绝。命令保留现有视图记录，副本布局由画板投影。0.x 蓝图执行复制沿用 schema 2.0.0 要求，输出继续走来源审查和生成准入。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2ai-子图复制-cli-预览与确认)。

## 2026-11-14 R2ah 复制独立本地缓存模块

“复制选中子图”可复制职责内的独立本地缓存模块。确认前显示副本的有效启动参数、单位和来源链。显式参数随模块复制，继承参数继续按副本的归属解析。模块拥有自己的 ID、启动键和资源实例，可在属性栏独立修改。

0.x 蓝图沿用已有读取及 schema 2.0.0 升级入口。带职责级配置覆盖、运行关系绑定或其他归属约束的子图仍会在预览中显示待处理的引用。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2ah-复制独立本地缓存模块)。

## 2026-11-13 R2ag 画板子图复制

在逻辑画板选择职责，从“画板工具”打开“复制选中子图”。确认前可查看职责、内部规划模块、端口及内部规划关系的新 ID，跨选区连线和外部中介关系的断开情况，以及继续引用的类型化契约。原图保留这些关系。已绑定运行、放置、能力配置或无法识别的引用会在预览中指出。确认后一次提交副本和相对坐标，一次撤销恢复原视图与设计。

0.x 的既有蓝图可直接打开，执行复制需要 schema 2.0.0。旧蓝图可先走现有升级预览。副本沿用既有生成准入，未绑定的模块及关系仍会阻断生成。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2ag-画板子图复制预览)。

## 2026-11-13 R2af 固定节点和自动排布

在逻辑画板选中一个或多个节点，从“画板工具”选择“固定节点位置”。节点显示固定标记。手动移动可更新固定坐标。执行“自动排布”时，其余节点按实际尺寸避让固定节点，并保留展开状态。一次撤销可恢复排布前的视图。

新版可直接读取旧布局版本 1 和 2，首次固定后写入 `editorView.architectureCanvas` 版本 3，取消全部固定后恢复写入版本 1 或 2。读取不了版本 3 的旧工具会保留原布局记录。蓝图 schema 和运行输入沿用既有契约。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2af-固定节点和自动排布)。

## 2026-11-13 R2ae 端口拉线创建目标草稿

从展开的消费端口拖线到画板空白处，填写目标职责名称、执行位置和交互，再保存。目标职责、提供端口、规划关系和放置坐标一次提交，取消或撤销可恢复原设计。若起点已有契约引用，目标提供端口沿用该引用。

0.x 的既有蓝图沿用原打开流程。创建端口草稿需要 schema 2.0.0，旧蓝图先通过显式升级预览。生成前仍须配置协议、运行绑定及部署归属并通过准入。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2ae-端口拉线落到空白处创建草稿目标)。

## 2026-11-13 R2ad 画板重叠关系点选

点击多个逻辑关系共享的线段区域，或多个关系标签重叠的位置，可打开“此处的重叠关系”。列表显示方向、配置摘要和稳定 ID，可按名称、操作或协议查找。右键仍可操作当前命中的关系，也可打开此处候选。单一命中直接选中，中介的两段按同一个逻辑关系显示。

0.x 蓝图和草稿可直接打开。关系选择沿用现有导航，关闭候选列表保留原先选择。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2ad-画板重叠关系点选)。

## 2026-11-13 R2ac 画板节点拖动吸附

在逻辑画板左下角选择“开启拖动吸附”。拖动单节点或多选整体时，接近相邻节点的边缘或中心会吸附并显示对齐线。释放指针后一次提交布局，拖动期间按 Escape 可以取消。多选整体沿用同一位移。

0.x 草稿可直接重开。吸附开关仅用于当前画板会话，默认关闭。吸附后的坐标沿用现有布局格式。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2ac-画板节点拖动吸附)。

## 2026-11-13 R2ab 画板小地图导航

在逻辑画板左下角选择“打开小地图”。小地图显示节点分布和当前视口，选中的节点使用强调色。点击或拖动定位，聚焦小地图后可用方向键移动，每次移动约四分之一视口。框选和拉线时暂时收起小地图，完成后恢复。

0.x 可直接打开既有草稿。小地图定位沿用当前倍率和选中对象，视口移动仅作用于当前编辑会话。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2ab-画板小地图导航)。

## 2026-11-13 R2z 画板属性栏装配开销

画板在打开旧版蓝图的能力页时计算能力分配预览。查看职责或新版模块时，属性栏直接使用当前蓝图和共享装配结果。旧版能力仍通过原有预览和确认入口分配。

0.x 可直接重开既有草稿和蓝图。实测输入与性能边界见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2z-大图拖动与提交的布局分解)。

## 2026-11-13 R2aa 画板键盘删除

在逻辑画板单选服务、可编辑外部节点或关系并保持画板焦点时，按 Delete 打开删除确认。端口关系经中介绘成两段时，选择任一段都确认同一个关系。删除服务前校验模块和端口引用，确认框列出受影响的设计引用。取消保留草稿，确认后可撤销。文本字段继续使用 Delete 删除字符。

0.x 沿用已有蓝图格式和编辑历史。部署视图、端口或模块属性及批量选择继续使用各自的编辑入口。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2aa-画板键盘删除)。

## 2026-11-13 A12 旧只读 Kafka 蓝图升级

在工作台打开 v1 自定义服务，从模块属性选择“启用模块实例…”。已识别的旧式只读 Kafka 调用缺少外部节点时，可选择“预览添加 Kafka 节点”，再检查并接受升级。CLI 从 `packages/prototype-infrastructure` 运行 `dart run tool/edit_service_modules.dart preview <v1.json> --add-kafka-node`，接受时运行 `dart run tool/edit_service_modules.dart migrate <v1.json> <new-v2.json> --add-kafka-node`。已有有效 Kafka 节点引用的调用沿用原引用。预览保留原文，CLI 升级写入一个新路径，工作台接受后可撤销并另存副本。

0.x 升级保留项目、职责、进程和关系 ID，以及调用方向、鉴权、期限、重试、直接返回、发现和追踪配置。补充的 Kafka 节点沿用原部署提供的连接材料。生成前按现有流程重新审查并确认来源变化。旧发现和 OTLP 继续使用原职责声明，调用继续使用原运行契约。未知调用、状态写入和未映射的旧能力仍需要显式设计。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r8-a12-旧服务调用的显式迁移)。

## 2026-11-13 R5n 租约目录无状态副本

在接收进程的实例组选择“租约目录轮询”，或在 CLI 的 `saveStatelessReplicaGroup` 指定 `policy=lease-round-robin`。进程需独占一个无状态接收职责，请求关系显式选择租约目录和签名回环 TCP，只处理声明的只读操作。成员 ID、顺序、可选权重和网络预算沿用现有实例组。为每个接收 JVM 填写自己的 `<进程ID>.replica.memberId` 和不同的职责 `tcpRpc.port`。按装配报告给目录、查询方和发布方配置工程外的签名材料。

成员各自注册和续租。有效成员 ID、监听端口或进程代际冲突时拒绝新注册。续租和撤回校验成员、租约、目录世代与进程代际。接收进程退出或租期耗尽后，目录更新有效成员集合。调用方在当前集合内按声明顺序轮询，也可使用已配置的权重。一次调用选定一个成员，数据签名同时绑定监听端口、成员 ID 和进程代际。目录重启后，存活成员用新目录世代重新注册。已开启目录观察的调用方可用快照的 `members()` 读取有效成员。

0.x 沿用 schema 2.0.0。现有单接收租约目录和已有静态或 Nacos 副本继续使用各自策略。切换到租约副本时，显式编辑组策略，重新审查来源、生成并部署同版目录和参与进程。保留原蓝图及材料。部署边界为同机回环，跨主机目录与权威写 owner 仍各自验收。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5n-自定义租约目录的无状态副本)。

## 2026-11-13 R4q 职责 CSV 配置热重载

在职责模块属性选择“添加 CSV 热重载”，或用 CLI 的 `addCsvReload` 添加模块。配置项目 CSV 表结构，并为每个实例在部署配置中设置 `<模块ID>.config.csvDirectory`。所选进程在业务工厂运行前加载完整目录，执行文件、行、单元格及主外键校验。部署应在申请刷新前完成整个候选目录的准备，并在读取期间保持文件稳定。可用 `configure` 设置 `runtime.configuration.csv.drainMillis`，范围 100–30000 毫秒，默认 5000 毫秒。

业务工厂以 `resources.csvReload(moduleId)` 借用所属模块。应用启动后，通过 `current()` 读取一份带版本、发布时间、摘要和类型化表的快照，再用 `refresh(view.revision())` 异步申请刷新。每模块同时加载一份候选。整包校验通过且内容变化时发布新版本，已借出的旧快照可继续读取。忙碌、旧版本、内容相同或坏包均返回明确状态。进程关闭后拒绝新申请并丢弃尚未发布的候选，按模块期限等待实际加载。取消等待刷新结果不会取消加载，结果续段应避免同步等待应用关闭。

0.x 沿用 schema 2.0.0。已有 `zero-game-config.csv-startup` 模块继续通过 `resources.csvConfiguration(moduleId)` 提供启动快照。启用热重载时，显式添加 `zero-hot-update.csv-reload` 模块，完成来源审查并重新生成。相同蓝图可同时选用两种模块，目录分别配置。刷新由用户业务扩展触发，版本从每次进程启动的 1 开始。跨进程协调发布、远程刷新入口及代码热更新仍开放。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4q-职责级-csv-整包刷新)。

## 2026-11-13 R4p Quartz 调度模块

在职责模块属性选择“添加 Quartz 调度”，或通过 CLI 的 `addQuartzTask` 添加显式归属的模块。用 `configure` 设置 `runtime.maintenance.quartz` 下的 UTC 时、分、秒和关闭排空期限。时、分、秒用整数，−1 匹配该单位的每个值，至少固定一个字段。配置按目录、项目、职责及模块解析，部署可覆盖报告中列出的模块键。组合根在业务工厂和资源启动前核对所选进程的有效时间。

在所属职责的业务工厂调用 `resources.periodicTask(moduleId).bind(action)`。Quartz 使用 RAMJobStore 触发已绑定的动作，用户提供返回实际完成阶段的实现。每模块最多同时执行一次，忙时跳过触发。达到 Quartz 错过触发阈值的计划按跳过策略处理。失败计数可从借用接口读取。关闭封住触发，按各模块期限等待实际执行并释放 Quartz 线程。

0.x 沿用 schema 2.0.0。既有固定延迟任务沿用原 provider 和模块键。启用 Quartz 时显式添加实例、配置时间、重新审查来源并生成。Quartz 所选工程引入固定版本 Maven 制品，按职责和进程装配。持久化计划及集群接管仍待接入。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4p-显式调度-provider)。

## 2026-11-13 R4o 已采集日志读取

画板或 CLI 的 `configurePortLogQuery` 为已有 `requestResponse` 关系配置读取权限与预算。外部客户端的消费端口连接采集模块的提供端口，提供端口引用采集职责的 TLS TCP 监听。采集模块需要有效的 ClickHouse 存储关系。配置接受 1–32 个职责认证主体，每页 1–64 条，查询期限 100–10000 毫秒，同时执行 1–16 次。部署时把允许的主体加入职责凭据，为 `<关系ID>.logQuery.credentialsFile` 配置工程外的 UTF-8 `username`、`password` 属性文件，账号只授予所选表的 SELECT。装配报告的 `logQueries` 列出稳定 ID、端口、职责、进程、监听、主体和预算。

使用服务协议 v2 的认证帧，内层为 `operation=readCollectedLogsV1`、`relation`、`partition`、`offset` 和 `limit`，数值字段用十进制字符串。结果按固定主题与分区从包含式偏移升序读取，`records` 中每项包含 `offset` 和 `record`。`nextOffset` 是首个未返回的坐标，当前查询未发现后续项时为 null。同坐标一致内容归并，读到异内容时返回冲突。页面太大时可缩小页长并使用原游标重读。并发上限与截止时间作用于生成进程内的查询阶段。ClickHouse 同时接收执行预算，客户端超时可能先于数据库停止执行。[ClickHouse 查询预算](https://clickhouse.com/docs/concepts/features/configuration/settings/query-complexity)

0.x 沿用 schema 2.0.0。要启用读取，在已有采集蓝图中新建或选定客户端和采集模块端口，绑定 TLS TCP，再审查、确认和生成。参考图中 Client 已映射到某个旧端口时，可在独立草稿重新预览并接受 Client 到组件的映射，每条箭头仍需选择实际端口。原图及已接受的旧蓝图可继续使用。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4o-原图采集端与客户端关系)。

## 2026-11-13 R4n Hadoop 日志归档

0.x 沿用 schema 2.0.0。现有采集蓝图可按原配置生成。新增归档时，在采集模块添加消费端口，从该端口连接外部 Hadoop 节点的提供端口，并将 `resourceAccess` 关系配置为 Hadoop 日志归档。CLI 使用 `configurePortLogArchive`，参考图映射使用 `logArchive`。配置包含 `kind=webHdfsLog`、含端口的 HTTPS `nameNode`、允许的 `dataNodes` 主机与端口、预建 `directory` 和 `writeTimeoutMillis`。原图两端均有箭头时可显式设置 `reverse=true`，所选端口仍须由各端点直接拥有。

部署将 `<模块ID>.collector.hadoop.credentialsFile` 指向 UTF-8 属性文件，包含绝对路径 `delegationTokenFile` 和 `trustCertificate`。NameNode 与 DataNode 的证书均须通过该信任材料和目标主机名验证，DataNode 地址必须可由采集 JVM 解析。使用 Kerberos HDFS 签发的委托令牌，轮换后重启采集进程。部署应对带委托令牌的 URL 配置日志脱敏。运行材料留在工程外。归档目录由部署创建并授予采集账号读、写和重命名权限。

归档以 Kafka 主题、分区和偏移命名，文件名超出 HDFS 默认的 255 字节时用带下划线前缀的主题 SHA-256 摘要。文件先写入临时路径，再以无覆盖重命名发布，最终逐字节核对。同一坐标已有一致内容时确认重投，内容冲突时保留偏移。采集模块可使用 Hadoop、ClickHouse 或两者。选择多个下游时，所有下游均确认后才提交 Kafka 偏移；失败或中断仍可能留下其他已确认的写入。Maven quality 为 Hadoop 测试使用单独的合成数据目录。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4n-原图-hadoop-存储边)。

## 2026-11-13 R4m Kafka 日志采集与 ClickHouse

0.x 沿用 schema 2.0.0。已有草稿可以直接打开。新增采集时，为在线职责添加日志采集模块并放入明确进程，为模块分别添加 Kafka 采集与 ClickHouse 写入端口。采集关系使用 `pollWatch` 并配置主题、消费组、每批上限，存储关系使用 `resourceAccess` 并配置含端口的公开地址、库、表、写入期限。两条关系都需完整才能审查来源并生成。CLI 分别使用 `addLogCollector`、`configurePortLogCollection`、`configurePortLogStorage`。参考图使用 `logCollection` 和 `logStorage`，映射模块端点时明确选择其直接拥有的端口。

生成工程的 `reports/service-assembly.json` 记录所属进程、两个关系和两项外部材料键。部署提供 Kafka SASL_SSL 消费账号和 ClickHouse INSERT 账号，预建 `(topic String, partition UInt32, offset UInt64, record String)` 表。HTTPS 验证 JVM 信任库，测试可用回环 HTTP。采集进程首次从最早可用偏移读取；一批中所有同步插入确认后才提交偏移，失败时重新加入消费组，从已提交的偏移重投。提交前重启可能重投已经写入的行，去重依赖表设置。未知版本或无效记录使模块停止消费并保留偏移。验证与当前范围见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4m-原图-kafka-日志采集和下游确认)。

## 2026-11-13 R4l Kafka 日志出口

0.x 沿用 schema 2.0.0。既有本地日志模块可以显式添加消费端口，连到外部 Kafka 节点的提供端口。关系选择单向，画板配置 Kafka 日志出口，CLI 使用 `configurePortLogExport`，原图映射使用 `logExport`。绑定包含 `kind=kafkaLog`、`topic`、`queueCapacity`、`deliveryTimeoutMillis`、`closeTimeoutMillis`。每模块可选择一个出口。默认仅有本地历史，选中后原 `append` 经同一安全管线写入本地历史和有界发送队列。移除出口时同时清理专用端口与关系，再审查来源并生成。

部署先创建主题并授予发送账号对应权限，运行覆盖填写 `<模块ID>.log.kafka.credentialsFile` 的绝对路径。材料包括 `bootstrap`、`username`、`password` 和绝对路径的 `trustCertificate`，使用 SASL_SSL 与服务端名称校验。`exportSnapshot` 公开确认、拒绝、失败和关闭丢弃计数。队列包含实际在途记录，Broker 确认前关闭可能留下未知结果。独立工程证据及采集和存储侧进度见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4l-原图日志推送与采集的运行边界)。

## 2026-11-12 R2w 指标观察的画板标注

0.x 迁移可直接打开已有草稿或重新导入蓝图。已配置的指标观察在画板与属性栏显示 Prometheus HTTP。使用端口 `0` 时，属性栏提示端口由运行时分配，实际端口见 `METRICS_READY`。画板回归、Windows 原生复验和生成对照见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2w-画板显示已配置的指标观察)。

## 2026-11-12 R4k 指标观察关系

用 `pollWatch` 从外部观察端的消费端口连接到在线职责指标模块的提供端口，再选择 Prometheus 读取。画板可配置回环端口，`0` 交给系统分配。CLI 使用 `configurePortObservation`，参考图箭头使用 `"observation":{"kind":"prometheusHttp","port":0}`。箭头也可指定 `sourcePortRef` 和 `targetPortRef`，所选端口须直接归属原始端点对应的节点。已接受的模块映射继续保留。

0.x 沿用 schema 2.0.0。原本只供所属职责借用的指标模块可以显式添加一个提供端口及一条观察关系。工程外覆盖文件为每个模块指定独立的 `<模块ID>.metrics.http.tokenFile`，其绝对路径指向包含 43–128 个 URL 安全字符的受保护令牌文件。客户端用相应 Bearer 令牌读取 `127.0.0.1` 上的 `/metrics`，实际端口见 `METRICS_READY`。移除观察绑定和相应端口、关系后再审查及生成。授权、恢复和交付验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4k-原图的授权状态观察)。

## 2026-11-12 R3af 参考图客户端入口

在画板或 CLI 的箭头映射中，将交互设为 `requestResponse`，再声明 `"ingress":{"kind":"listener"}`。两端分别对应外部客户端消费端口和引用所属职责监听的提供端口。入口绑定独占该关系，`request` 或 `viaRef` 与 `ingress` 并存会阻止应用。预览显示监听入口，接受后可按原始图形和箭头 ID 追溯。

0.x 沿用 schema 2.0.0。既有映射可以继续使用原字段。迁移已有设计关系时，打开该关系配置监听入口。映射新增箭头时，先显式配置目标端口的监听，再以当前蓝图、参考图及映射重新预览和确认。来源审查和独立验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3af-参考图的显式客户端入口)。

## 2026-11-12 R3ae KCP 客户端入口

在所属职责配置 KCP 的具体监听 IP、TLS TCP 控制端口和 UDP 数据端口，再让提供端口引用该监听。端口号 `0` 在各自传输中由系统分配。控制端读取职责令牌摘要及所选 PKCS12 文件，认证后签发加密 UDP 会话。客户端通过 `ServiceKcpControl` 验证证书并保持控制连接，用签发的描述构造 `KcpClient`。数据帧只携带类型化请求，沿用控制连接绑定的主体及职责的实际工作预算。模块工厂按报告的目标端口调用 `bindPort`。

0.x 沿用 schema 2.0.0。迁移已有入口时保留契约、模块和端口 ID，显式选择 KCP 监听及部署材料，重新审查并生成。控制 TCP 和 UDP 数据可配置同一数字端口。工程报告分别列出两个配置键及控制协议版本。回放、质量门禁及实跑见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3ae-原图-kcp-客户端入口)。

## 2026-11-12 R3ae 模块端口的客户端入口

类型化请求模块的提供端口可选择所属职责的 TCP 或 WebSocket 监听，再将外部客户端关系配置为客户端入口。生成报告 `operationIngress` 记录监听、职责、目标模块及目标端口。接收职责的工厂用生成操作类的 `bindPort(resources, portId, handler)` 注册对应端口。认证和请求校验在派发前执行。未注册的模块端口返回 `OPERATION_NOT_IMPLEMENTED`。

0.x 沿用 schema 2.0.0。将已有客户端入口移到模块时，保留关系、端口、监听及契约 ID，明确模块所属职责，重新审查并生成，再注册模块处理器。已有职责入口仍由职责工厂处理。实际监听、再生成及运行验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3ae-原图-kcp-客户端入口)。

## 2026-11-12 R3ad 模块端口的发布订阅

将规划模块绑定为消息端口模块，再使用 `configurePortMessage` 为各条 `publishSubscribe` 关系配置版本化载荷和投递。发布端使用生成消息类的 `publish` 或 `publishKafka`，各接收职责用 `bindPort(resources, portId, handler)` 注册选定的订阅端口。同一职责的两个模块端口可分别注册。装配报告保留发布模块、订阅模块及每条关系的稳定 ID。

0.x 沿用 schema 2.0.0。迁移时保留模块、端口、载荷契约和关系 ID，重新审查并生成，再注册目标模块端口。原职责端口继续用 `subscribe`。同进程 `publish` 返回每条关系的执行器受理结果。Kafka `publishKafka` 在 Broker 确认后完成，所有订阅共用一个主题，各消费者组独立处理和提交偏移。再生成与独立运行证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3ad-模块持有的发布订阅端口)。

## 2026-11-12 R3ac 模块端口的单向消息

画板可将规划模块绑定为消息端口模块，CLI 对应用法为 `bindMessagePortModule`。配置版本化载荷、消费与提供端口，再用 `configurePortMessage` 设置同进程或 Kafka 异步投递。Kafka 关系选择外部 Broker，报告保留两端模块、端口、职责和预算。接收职责用生成消息类的 `bindPort(resources, portId, handler)` 分别注册提供端口。

0.x 沿用 schema 2.0.0。切换已有关系时保留模块、端口、契约和关系 ID，再审查并生成。同进程确认表示执行器受理，Kafka 确认表示 Broker 已接收。接收端实际工作按所属职责共享容量和排空预算。Kafka 未提交记录可能再投递，到期后按原期限拒绝。真实运行和旧工程对照见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3ac-模块持有的单向消息端口)。

## 2026-11-12 R3ab 模块端口的权威状态请求

在画板或 CLI 将模块请求关系的 `stateOwner` 绑定到接收职责拥有的持久状态域，选择 `commit` 或 `receipt`，使用异步 `inProcess` 或 `kafka`。报告以 `typedState.portHandler: authoritative-state-domain` 标出由权威域处理的模块端口。通过 `resources.state(domainId).bind` 注册用户变更规则。一个模块提供端口对应一个域操作，其他域、操作和用户处理器使用各自端口。

0.x 沿用 schema 2.0.0。切换已选关系时保留原域、关系、端口和契约 ID，再重新审查并生成。Kafka 提交使用既有精确 owner 路由和栅栏，收据由调用职责的 `stateQuery.<目标职责>.credentialsFile` 以只读权限查询。原数据、收据和代际使用既有持久身份。运行与再生成验收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3ab-模块持有的权威状态请求端口)。

## 2026-11-12 R3aa 模块端口的 Kafka 只读请求

在画板或 CLI 选择模块的消费和提供端口，在同一请求关系上用 `viaRef` 引用外部 Kafka 节点，并以 `configurePortRequest` 设置 `transport: kafka`、`execution: async` 和 `deadlineMillis`。接收工厂用 `bindPort` 注册生成报告中的 `targetPortRef`。两端沿用所属职责的 Kafka 预算、部署材料、固定请求主题及临时回复主题。

0.x 沿用 schema 2.0.0。已有职责端口工程继续按原蓝图生成。切换已选关系时保留关系、端口和契约 ID，重新审查并生成，再按报告注册模块处理器。真实 Broker、独立 JVM 和再生成验收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3aa-模块持有的-kafka-请求端口)。

## 2026-11-12 R3z 模块端口的自定义租约目录

模块请求端口可通过自定义租约目录进行异步只读 TCP 调用。画板或 CLI 使用现有 `configurePortRequest`，选 `transport: tcp`、`execution: async`、`routing: leaseDirectory`，以 `discoveryRef` 引用配置过的回环租约目录节点。接收职责可装配由该关系使用的无状态请求端口模块，处理器通过 `bindPort` 注册到生成报告中的 `targetPortRef`。

0.x 沿用 schema 2.0.0。现有职责端口蓝图可直接打开。切换已选关系时保留关系、端口和契约 ID，重新审查并生成，再按报告注册模块处理器。目录查找、发布和请求签名材料沿用原配置键。运行与再生成验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3z-模块持有的租约目录请求端口)。

## 2026-11-12 R3y 模块端口的目录选路

schema 2.0.0 的模块请求端口可通过静态或 Nacos 目录调用无状态副本。画板与 CLI 继续使用稳定关系 ID、契约和端口 ID。关系使用异步只读 TCP，`routing` 选择 `staticDirectory` 或 `nacosDirectory`，Nacos 继续引用唯一目录节点。接收职责可装配入站关系实际使用的请求端口模块，工厂用 `bindPort` 注册；副本成员 ID、权重和受保护签名材料沿用既有配置。

0.x 的已有蓝图可直接打开。切换到模块端口后重新审查并生成，按新报告的 `targetPortRef` 注册处理器。静态和 Nacos 的真实 JVM 验证覆盖加权选路、成员失效、恢复和监听释放。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3y-模块持有的目录请求端口)。

## 2026-11-12 R3x 同进程模块请求端口

schema 2.0.0 的两个不同职责可通过模块端口使用同进程只读请求。画板与 CLI 沿用关系 ID、契约和端口 ID，`configurePortRequest` 的 `transport` 设为 `inProcess`，填写 `execution` 和 `deadlineMillis`。纯本地职责支持 `async` 和受控 `sync`，在线职责需要处于同一个明确进程并使用 `async`。

目标职责的工厂通过生成契约类的 `bindPort(resources, portId, handler)` 注册处理器。异步关系使用 `call`，纯本地同步关系在持有本次上下文的受管 handler 中使用 `callAndWait`。纯本地入口使用 `executeLocalAsync` 和 `runtime.localCall.*`，同进程在线请求继续使用目标职责的身份与实际工作预算。超时后的实际任务仍保留名额直至完成。缺少处理器会明确失败。

0.x 的现有蓝图可直接打开。切换到同进程关系后重新审查并生成，保留用户工厂和稳定端口注册。纯本地及在线同进程运行、受管文件保护与旧工程对照见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3x-模块持有的同进程请求端口)。

## 2026-11-12 R3w 模块 HTTPS 和 gRPC TLS 请求端口

schema 2.0.0 的请求端口模块可使用固定 HTTPS 或 gRPC TLS 异步只读关系。画板与 CLI 沿用现有关系配置。HTTPS 路由填写 `path`，gRPC TLS 填写 `service` 和 `method`，两者均需要监听端口、监听地址和目标名称。跨节点关系继续要求非回环地址。同一接收职责的同种传输共用监听和 PKCS12 身份，各关系保留自己的路由、签名材料与稳定端口 ID。

0.x 的现有模块、关系与端口 ID 可直接沿用。切换传输后重新审查并生成，按装配报告提供调用方信任证书、接收方 PKCS12 和密码文件及双端签名材料。接收职责工厂继续通过 `bindPort` 绑定用户处理器。两种传输均在独立 Java 21 进程中验证了可信调用、信任错误、主机名不匹配、超时与关闭恢复。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3w-模块持有的-https-和-grpc-tls-请求端口)。

## 2026-11-12 R2v 画板窗口布局

窗口在横排和竖排之间切换时，画板保留手动缩放、平移和节点选中。需要重新居中时仍可点击“适配画板视图”。0.x 的现有蓝图可直接打开，窗口切换沿用现有草稿格式。已在 Windows Release 实际调整窗口并保存隔离草稿。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2v-画板窄窗布局切换的视图连续性)。

## 2026-11-12 R3v 模块 gRPC h2c 请求端口

schema 2.0.0 的请求端口模块可使用固定回环 gRPC h2c 异步只读关系。画板的请求属性选择 gRPC h2c。CLI 的 `configurePortRequest` 使用 `transport: grpc`、`execution: async`、`deadlineMillis` 和 `route` 中的 `service`、`method`、`port`。同一职责的关系共用 `<职责ID>.grpc.port` 监听，各自保留方法、签名材料与稳定端口 ID。用户工厂继续通过 `bindPort` 绑定处理器。

0.x 的现有模块、契约和端口 ID 可直接沿用。切换传输后重新审查并生成，按新生成的 gRPC 配置键准备外部材料。模块 WebSocket 和职责 gRPC 对照工程的输出逐字节相同。独立 Java 21 进程已验收双方法、超时、缺少处理器和关闭恢复。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3v-模块持有的-grpc-h2c-请求端口)。

## 2026-11-12 R3u 模块 WebSocket 请求端口

schema 2.0.0 的请求端口模块可使用固定回环 WebSocket 异步只读关系。画板的请求属性可直接选择该传输。CLI 的 `configurePortRequest` 使用 `transport: websocket`、`execution: async`、`deadlineMillis` 和 `route` 中的 `channel`、`port`。同一接收职责的关系可共用监听，各自使用独立帧通道和签名材料。运行时使用 `/service-rpc` 握手，监听键为 `<职责ID>.websocketRpc.port`，处理器继续按稳定端口 ID 通过 `bindPort` 注册。

0.x 的现有模块与端口 ID 可直接沿用。需要切换传输时，编辑关系后重新审查并生成，按新生成的 WebSocket 配置键准备外部材料。模块 HTTP 和职责 WebSocket 对照的原生成字节一致。独立 Java 21 进程已验证处理器隔离、超时、缺少处理器与监听恢复。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3u-模块持有的-websocket-请求端口)。

## 2026-11-12 R3t 副本成员网络预算

schema 2.0.0 的静态和 Nacos 无状态副本组可在画板实例组属性配置成员的 `runtime.network.maxInflight` 和 `runtime.network.drainMillis`。成员按原稳定 ID 保存。预览列出从目录、项目、进程、职责及环境继承的有效值。存在上层覆盖锁时，成员声明须先修正才能生成。

成员启动仍使用 `<process>.replica.memberId`。已选择成员的审查值在读取凭据和创建资源前应用到对应职责。明确设置的成员参数优先于同一职责的通用启动值，留空的参数继续按原启动材料解析。未知成员在启动预检中拒绝。成员身份继续用于签名和路由。

CLI `edit_service_modules.dart replay` 使用 `configureReplicaMemberNetwork`，`id` 为副本组 ID，`memberId` 为组内成员 ID，`values` 使用参数路径和整数值。空对象清除该成员预算。移除已配置成员前先清除其预算，其他组编辑保留成员值。已有蓝图无需升级。无成员覆盖的静态和 Nacos 对照工程保持原生成字节。真实双成员运行、排空与再生成结果见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3t-无状态副本成员的网络启动预算)。

## 2026-11-12 R3s 环境网络预算

schema 2.0.0 可在“部署与资源”创建独立运行环境，再从画板进程属性选择它。进程将其稳定 ID 写为 `environmentRef`。已接通的环境对象使用 `environment` 类型和作用域。带其他属性或引用的环境设计继续走明确准入。未选择环境的旧进程继续沿用原启动配置。

`runtime.network.maxInflight` 和 `runtime.network.drainMillis` 依次解析目录默认、项目、进程、职责、显式所属环境。各层覆盖锁继续生效。选用同一环境的网络职责各自执行环境预算，预览列出受影响的职责和来源。缺失或歧义环境、重复值及无网络职责消费的环境预算会阻断运行生成。部署节点的监听范围沿用原归属。

CLI `edit_service_modules.dart replay` 使用 `setProcessEnvironment` 关联进程 ID 与 `environmentId`，`null` 清除关联。`configureEnvironmentNetwork` 的 `id` 为环境 ID，`values` 使用参数路径和 `{value, allowOverride}`，空对象清除该环境的这组覆盖。若清除后需要恢复未分配状态，再清除进程的关联。已有蓝图可直接打开。实际 JVM 网络预算、排空、再生成与迁移验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3s-显式运行环境的网络启动预算)。

## 2026-11-12 R2s 边标签引线重绘

拖动卡片触发标签避让时，连线画笔按新的标签位置更新引线。0.x 沿用既有蓝图与 `editorView`，已有草稿可直接打开。真实拖动和引线绘制已通过控件回归，同一审查输入生成的 286 项受管输出逐字节一致。大图缩放和提交帧预算仍待达到。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2s-标签引线重绘)。

## 2026-11-12 R3r 进程网络预算

schema 2.0.0 可从画板的进程属性设置 `runtime.network.maxInflight` 与 `runtime.network.drainMillis`。这两个启动参数依次取目录默认、项目值、显式所属进程值和职责覆盖。项目与进程的禁止覆盖声明继续生效。一个进程承载多个职责时，每个职责分别取得并执行自己的预算。画板预览显示受影响职责的有效值和来源。生成报告与启动文件沿用各职责的原参数键。

CLI `edit_service_modules.dart replay` 使用 `configureProcessNetwork`，`id` 为进程 ID，`values` 的键为参数路径，每个值包含整数 `value` 和布尔值 `allowOverride`。一次命令替换该进程的这组覆盖，空对象清除。失效或歧义归属、重复声明和禁止覆盖会阻断生成。已有蓝图无需升级。去掉进程值后恢复原项目与职责解析。验收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3r-进程范围的网络启动预算)。

## 2026-11-12 R3q 显式网络参数准入

schema 2.0.0 中，项目级网络参数需要至少一个承担网络运行的职责，职责级网络参数需要该职责本身承担网络运行。没有对应职责的显式参数仍可保存在蓝图中，来源审查和运行工程生成会提示具体字段与作用域。修复已有草稿时，可以移除该覆盖或将它移到需要该参数的网络职责。混合工程的项目默认继续作用于网络职责。旧版蓝图保留原准入。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3q-启动预算与部署配置消费)。

## 2026-11-12 R3p 模块请求端口

在画板为职责添加请求端口模块，或从已有规划模块显式绑定。CLI 使用 `addRequestPortModule` 或 `bindRequestPortModule`，现有模块和端口 ID 保留。R3p 接通共享版本化操作契约的固定 HTTP 和 TCP 异步只读关系。回环 WebSocket 配置见本页 R3u。监听、鉴权、追踪与实际执行预算由所属职责和部署进程管理。装配报告同时列出职责、模块、端口与关系。

`edit_service_modules.dart replay` 的 JSON 回执在存在请求端口模块时输出 `requestPortModules`。条目是蓝图声明，是否可装配以同一回执的 `diagnostics` 为准。已有回执字段、蓝图和生成工程不需要迁移。

目标职责的用户工厂调用生成的 `Operation_*` 类的 `bindPort(resources, portId, handler)` 方法。使用同一契约的多个提供端口各自注册。未知端口、不同契约、重复注册或工厂结束后的注册会被拒绝。未注册的目标端口在请求时返回不可用，调用保留原期限并沿用既有失败语义。调用方使用 `call(context, linkId, request)` 按关系 ID 发起请求。

0.x 沿用 schema 2.0.0。旧职责端口可继续使用既有业务工厂入口。改为模块提供端口时，重新审查并生成工程，把用户处理器迁到对应端口 ID。其他传输或语义在模块请求端口上仍需显式接线和验收。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3p-模块持有的类型化请求端口)。

## 2026-11-11 R2q 大图连线绘制复用

大图的连线按原顺序分块绘制，拖动时重绘实际变动的分块。关系选择、命中、键盘操作和布局保存继续使用蓝图中的原关系与视图数据。0.x 沿用既有 schema 2.0.0 与 `editorView`，已有草稿可直接打开。500 节点、1500 条关系的对照中，拖动绘制及输入响应有改善，缩放与布局提交的整帧耗时仍待优化。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2q-大图连线绘制复用)。

## 2026-11-11 R4j 在线职责的进程内模块

已声明的在线职责可以显式选择进程内 Actor、UTF-8 启动配置、本地结构化日志和本地指标。资源由被选择的部署进程取得。业务工厂通过该职责的 `ServiceResources` 借用资源，继续负责自己的执行入口、日志字段和指标定义。启动配置在业务工厂之前校验，Actor 阶段随所属进程关闭。生成的模块测试按职责所属进程启动。

0.x 沿用原蓝图版本、模块 ID、参数路径及启动材料键。已保存的在线设计可重新审查来源并生成，用户无需移动职责。启用启动配置时运行及 quality 各自提供受保护的配置文件路径。关闭选择时按现有文件归属规则回收生成内容，使用对应模块 API 的用户扩展需随之调整。保留原本地配置及输出，兼容性用逐文件比较验证。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4j-在线职责装配进程内模块)。

## 2026-11-11 R5m 直连和同进程追踪

显式装配的直连、同进程请求及同进程消息关系可在项目或职责作用域配置 `runtime.rpc.trace.enabled`。直连沿用原签名信封和鉴权，接收方验签并确认主体后才采用父上下文。同进程关系沿用当前上下文，按目标实际完成记录处理阶段。选择本机 OTLP 的职责可向回环 Collector 导出已采样记录。服务可通过 `ServiceApplication.traceSnapshot` 查看内存记录和出口失败计数。

0.x 沿用 schema 2.0.0 和现有追踪键。使用项目级追踪设置的混合工程重新生成时，范围内的直连和同进程职责也会获得追踪配置。若需限定职责，使用职责级覆盖并重新审查来源。非 Kafka 职责的追踪关闭沿用 `runtime.network.drainMillis` 或 `runtime.localCall.drainMillis`。外部配置可停用已经生成的追踪。移除追踪设置及本机 OTLP 选择后重新生成会回收追踪文件，引用这些 API 的用户代码需同步调整。验证覆盖独立 TCP 进程、纯本地请求与消息、回环 OTLP 响应和失败、精确再生及关闭追踪后的原字节。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5m-非-kafka-链路的独立追踪)。

## 2026-11-11 R5l Kafka 单向消息追踪

Kafka 单向发送和发布订阅可在服务参数中选择 `runtime.rpc.trace.enabled`。选中的发送服务记录生产 span，并通过签名 Kafka 信封传递父上下文。选中的接收服务在验签和目标身份检查后记录消费 span。发布订阅的各消费组保留自己的预算和实际完成记录。装配报告列出双方追踪状态及父上下文来源。

0.x 沿用既有 Kafka 信封和部署材料格式。清除本次追踪配置后重新生成可回到原先的消息装配。已有签名消息继续使用原消息准入。验证使用本机隔离 Broker、独立 JVM、用户扩展及精确再生。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5l-kafka-单向消息追踪)。

## 2026-11-11 R7d 文字提议中的类型化端口

离线文字及本机辅助响应可用 `port-edit` 加单行 JSON 声明操作契约、消息载荷、端口和端口关系。命令字段与 `edit_service_modules.dart replay` 一致，文字行省略 `baseRevision`。类型化请求和消息绑定只能指向本次提议新增的关系，并须给出明确绑定。画板与 CLI 预览列出原文行号、设计 ID 及装配诊断，接受后可一次撤销。

0.x 沿用 schema 2.0.0 与原有文字命令。已有蓝图可继续使用画板或 CLI 编辑，按需使用新的文字声明。独立运行对照与拒绝边界见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r7d-文字提议表达类型化端口)。

## 2026-11-11 R5k 无状态副本成员权重

静态与 Nacos 副本组可按成员配置 0 至 100 的整数权重。配置后须覆盖全部成员并保留至少一个正权重。画板按行填写 `成员ID=权重`，CLI 的 `saveStatelessReplicaGroup` 接收可选 `memberWeights` 对象。空白权重沿用按声明顺序轮询。权重为 0 的成员在保留成员身份的同时退出调用方调度。静态目录仍需为所有声明成员给出合法且独立的地址。

每条调用关系按当前可用成员做加权轮询。Nacos 继续验证健康、成员身份、地址与进程代际。调用每次选择一个成员，沿用原期限与失败结果。修改权重后重新生成并部署调用方。装配报告记录实际权重和调度方式。清除权重后重新生成即可恢复原轮询。0.x 沿用现有 v2 副本组和启动材料格式。实测见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5k-无状态副本成员权重)。

## 2026-11-11 R7c 本机文字辅助

画板的文字提议仍可离线预览明确结构声明。展开“本机文字辅助（可选）”，填写端口并主动请求后，工具向 `http://127.0.0.1:<端口>/architecture-description/v1` 发出 POST。请求 JSON 只有 `schema` 和 `description`，其中 schema 为 `architecture-description-v1`。请在本机运行实现该协议的文字服务。端口随对话框关闭清除。

返回 JSON 使用同一 schema 和 `suggestions` 数组，每项提供从 1 开始的原文 `line` 和一条 `statement`。响应限 64 KiB 和 256 条建议，请求在五秒后超时，可主动取消。提议显示原文行号、实际建议和待确认项。整组建议通过共享编辑校验后，才能由用户作为一次画板编辑接受。原文随接受结果保留。

CLI `tool/preview_architecture_description.dart <blueprint.json> <description.txt> --suggestions <provider-response.json>` 在本地重放已取得的响应。应用仍要求确认标识和新的目标路径。确认标识绑定蓝图、原文和响应。0.x 沿用 schema 2.0.0，已有输入可继续通过离线入口处理。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r7c-可替换的文字辅助)。

建议可通过 `port-edit` 声明操作契约、消费与提供端口、连线及请求绑定。两个本地职责之间生成同进程请求时，显式选择这些类型化声明。旧式 `call` 声明沿用服务器职责边界。R2ce 使用临时本机模型从一份合成描述验收该流程，模型只在用户发起辅助时使用，生成的 Java 运行时无模型依赖。见 [R2ce 验收](../../plans/plan027-需求驱动架构与运行闭环.md#已验收--r2ce-使用真实本机模型验收文字辅助2026-11-29)。

## 2026-11-11 R7b 参考图显式映射

v2 蓝图的画板工具可以选择 Excalidraw 文件或粘贴其 JSON。先读取元素，再按原始 ID 指定目标职责、组件、模块或端口。只有双端真实绑定且两端都明确映射为设计端口的箭头可以新增关系。可显式选择 `request` 或 `resource` 绑定，沿用端口编辑与装配校验。预览显示实际将写入的端口和关系，并列出仍可映射的对象及箭头。

CLI `tool/preview_architecture_reference.dart --inspect <reference.excalidraw>` 查看原始 ID 和绑定。传入 `<blueprint.json> <reference.excalidraw> <mapping.json>` 查看提议。映射包含 `objects` 和 `arrows`，箭头值需提供 `linkId`、`name`、`interaction`，并可声明 `viaRef` 及与交互对应的绑定。确认标识绑定当前蓝图、参考图摘要和映射，应用要求新目标路径。使用同一份参考图时可以分批新增，已接受的映射保持可追溯。

0.x 延续 schema 2.0.0。新选用的蓝图以可选 `extensions.architectureReference` 记录源 SHA-256 和原图到语义 ID 的映射。它是审计信息。原图几何、图例和注释保留在参考文件。运行配置由用户接受的设计关系提供。原图与独立运行证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r7b-参考图显式映射)。

## 2026-11-11 R7a 结构描述提议

v2 蓝图可从画板工具选择“从文字预览架构”。离线入口读取每行的明确声明，支持 `runtime offline`、`runtime online <部署范围>`、`service <角色ID> <local|server> <名称>`、`place <角色ID> <进程ID>`、`listen <角色ID> <tcp|websocket> <plaintext|tls> <端口>`、`call <源> <目标> inProcess <语义> <操作ID>` 和 `dependency <资源类型>`。监听默认使用回环地址。原文中的其他行在预览中标为待确认。

预览列出实际变更、原文行号和装配诊断。接受后将原文保留到需求描述，新增结构走同一设计事务，可以一次撤销。CLI `tool/preview_architecture_description.dart` 可读取蓝图和描述，确认标识绑定两个输入。应用要求新的目标文件。0.x 沿用现有 schema 2.0.0，需先通过原有 v1 迁移预览。手工等价及真实生成验收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r7a-文字描述形成可审阅草案)。

## 2026-11-11 R6d 生成工程迁移预览规则

已声明迁移的 Java 工程生成 `ScopeMigrationDryRun`。使用 `plans()` 查阅稳定迁移标识和持久地址，再以 `preview(id, evidence, binding)` 核对类型化元数据。声明的 `ruleRef` 与用户 `RuleBinding` 必须一致。规则接收计划和证据并返回最多 64 个稳定诊断码。返回空列表且基础检查通过时，可供审查。生成器提供规则接口，具体规则由用户实现。

0.x 增量只随迁移声明贡献 Java 预览类、测试和报告。移除声明回收这三项，用户实现由文件归属保护。预览不会取得数据库或路由权限。仓库外运行及再生见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r6d-仓库外迁移规则扩展)。

## 2026-11-11 R6b 作用域迁移预览

蓝图 `extensions.scopeMigrations` 的 v2 条目指定不同作用域的两个持久域、预期路由和检查点版本、检查点 schema 与 codec，以及用户规则和别名映射引用。通过 `saveScopeMigration` 和 `removeScopeMigration` 编辑。画板“预览作用域迁移”和 `tool/preview_scope_migration.dart <blueprint.json> <migration-id> <checkpoint-evidence.json>` 共用只读检查，输入为源、目标检查点元数据及显式别名，限 256 KiB 与 1024 条映射。预览拒绝重复 JSON 字段。

预览通过表示可供审查。版本和检查点来自输入文件，生成报告给出目标下一路由版本和预期阶段。缺用户规则、身份或版本不匹配、历史不完整及映射冲突会阻断。CLI 退出 0 表示可供审查，2 表示预览阻断，1 表示输入或声明无效。预览不连接实际状态库、不发布路由、不执行用户规则。

0.x 使用可选扩展和受管报告。移除声明后回收报告，两个持久域与原持久身份保留。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r6b-作用域迁移-dry-run)。

## 2026-11-11 R6a 平行数据命名空间

v2 蓝图的可选 `architecture.dataScopes` 保存逻辑区服、分片或平行集群，以及项目内唯一的小写命名空间。画板从“添加组件”进入“管理数据作用域”，添加新的 PostgreSQL 持久状态时选择作用域。CLI 对应 `addDataScope`、`addScopedServiceState` 和 `removeDataScope`。受引用的作用域保留，未绑定持久域的作用域可保存草稿，生成前需要选择实际消费者。

状态、租约、owner 路由及原收据使用同一个身份。域 ID、项目身份与命名空间保持稳定时，显示名和部署位置的变化不会改变持久键。部署材料仍使用既有 PostgreSQL 表族。未选作用域的旧工程保留原资源 ID 和产物。已部署域的命名空间变更属于数据迁移，本入口只为新域设置作用域。真库隔离、跨进程验证与精确再生见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r6a-平行数据命名空间)。

## 2026-11-11 R5j 跨进程类型化权威状态

v2 类型化异步请求可在显式 Kafka 关系上绑定 `stateOwner`。通过 `configurePortRequest` 设置 `transport=kafka`、`execution=async`、目标权威 `domainRef` 及 `operation=commit|receipt`，关系的 `viaRef` 指向声明的 Kafka 节点。请求、响应、幂等提交与原结果查询沿用 R5i 的类型契约。

提交从 PostgreSQL 读取现有租约及 owner 路由，再向该进程代际的 Kafka 主题发送已签名意图和原栅栏。原结果查询复用调用方独立的 PostgreSQL 只读连接，使用原意图核对事务收据。已运行的调用方在 owner 或 Kafka 暂停期间仍可查询。启动仍需要通过所选 Kafka 和 PostgreSQL 材料的预检。过期或拒绝结果保留框架机器码，跨进程提交沿用原期限和未知结果语义。

0.x 继续使用现有 v2 和既有持久表族。只迁移用户选定的关系，同一状态域的旧式和类型化关系需分批完整切换。部署提供各职责的 Kafka 材料、owner 的 PostgreSQL 写入材料和调用方独立的 `stateQuery.<目标职责>.credentialsFile`，后者使用同一表族的租约、路由和收据三表的 SELECT 权限。Kafka ACL 与实际 owner 请求、代际组和回复前缀见生成报告。旧工程对照和真实依赖验收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5j-跨进程类型化权威状态)。

## 2026-11-11 R5i 类型化权威状态调用

v2 同进程异步端口请求可用 `stateOwner` 指定 `domainRef` 和 `operation`。提交为 `commit`，操作语义为 `idempotentWrite`。原结果查询为 `receipt`，语义为 `readOnly`。目标必须明确负责该持久状态域。请求类型包含 `action:text`、`requestId:text`、`expectedVersion:integer`、`input:text`，响应包含 `status:text`、`version:integer`、`response:text`。存储与权威失败沿用原框架机器码。

目标职责在业务工厂用 `resources.state(domainId).bind(actions, mutation)` 注册纯变更规则。默认骨架可启动，未注册规则时关系拒绝调用。提交在入队前捕获原权威栅栏，状态与收据由 PostgreSQL 同一事务写入。重放沿用原请求 ID、可信主体、操作、输入和期望版本。查询返回 `UNOBSERVED` 时，其版本占位为 0、响应为空，表示尚未观察到原收据。

0.x 沿用 v2。状态域、代际、存储材料和既有收据保持原契约。迁移一份状态域时，应先将其旧式关系从草稿解除，再使用类型化端口绑定该域并重新审查。删除类型化关系时，目标职责仍须有独立入口或另一条有效入站关系。再生沿用用户扩展和受管文件保护。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5i-类型化端口的权威状态调用)。

## 2026-11-11 R5h 显式只读重试

v2 固定或静态目录的类型化异步回环 TCP 只读关系可设置 `readRetry`。画板和 CLI `configurePortRequest` 共用 `maxAttempts`（2–8，包含首次）、`attemptTimeoutMillis`、`initialBackoffMillis`、`maxBackoffMillis` 与 `jitterPercent`。单次期限不超过关系期限，初始退避短于关系期限，抖动为 0–100%。完整值与发起职责见 `reports/service-assembly.json`。

发起进程在原请求和关系总期限内持有一次逻辑准入，退避与实际尝试共享该名额。每次尝试重新签名，连接拒绝和单次超时可按已声明预算重试。静态组可在下一次尝试中选下一成员。业务声明错误、权限与契约拒绝保留原结果。超时后仍可能已有接收方执行。关闭会取消退避中的待发尝试，并等实际发送提交返回。

0.x 沿用 v2。旧关系省略 `readRetry` 时继续单次尝试。可在画板关闭或在绑定 JSON 中省略字段，再审查与再生，保留关系、协议和成员 ID。再生撤下专用受管代码，用户扩展沿用归属保护。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5h-异步直连的显式只读重试)。

## 2026-11-11 R5g Nacos 无状态副本

在 v2 画板的接收进程配置无状态副本组并选择 Nacos 目录轮询。CLI `saveStatelessReplicaGroup` 使用 `policy: nacos-round-robin`，关系沿用 `routing: nacosDirectory` 及 `discoveryRef`。成员有 2–16 个显式稳定 ID，进程独占一个无状态接收职责，入站关系使用所选 Nacos 目录和类型化只读 TCP。

各接收进程用独立覆盖文件设置 `<进程ID>.replica.memberId` 和不同的 `tcpRpc.port`。调用进程读取当前健康启用的合法成员并按声明顺序轮询，缺席成员可暂时离开，重复成员、端口或进程代际使快照拒绝。签名绑定实际监听端口、成员及本次进程代际，调用只尝试一次。材料和权限沿用所选 Nacos 节点。配置键和身份约束见 `reports/service-assembly.json`。

0.x 沿用 v2。原有静态组继续使用 `static-round-robin`，Nacos 关系省略副本组时继续要求唯一健康接收记录。要恢复旧 Nacos 路由，可先在画板删除组或用 `removeStatelessReplicaGroup`，再审查来源和再生，保留关系与节点 ID。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5g-nacos-无状态副本)。

## 2026-11-11 R5f 有向调用的关系治理

v2 类型化异步回环 TCP 关系可在请求绑定内选择 `governance`。`maxInFlight` 为 1–64，`rate.perSecond` 和 `rate.burst` 各为 1–1000，`circuit.failureThreshold` 为 1–16，`circuit.openMillis` 为 100–60000。每组可独立选择，填写限流或熔断时须给出组内两个参数。画板与 CLI `configurePortRequest` 使用同一验证。参数为设计装配值，生效位置见 `reports/service-assembly.json`。

发起进程持有每条关系的在途、令牌和熔断状态，职责总在途上限继续生效。等待观察提前结束时，关系名额持续到发送实际阶段结束。熔断计明确的运输不可用和暂时发送失败，超时、业务声明错误和本地准入拒绝各自返回原结果。冷却后仅放行一个探测，成功恢复该关系。关系拒绝码为 `ZERO-SERVICE-CALL-IN-FLIGHT`、`ZERO-SERVICE-CALL-RATE-LIMITED` 和 `ZERO-SERVICE-CALL-CIRCUIT-OPEN`。调用仍只尝试一次。

0.x 沿用 v2。旧关系省略策略时保留原运行入口。通过画板清空所有治理参数或在 `configurePortRequest` 绑定中省略 `governance`，可保留关系 ID 及原选路。重新审查并再生会撤下治理专用受管代码和测试，用户扩展沿用归属保护。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5f-异步直连的关系治理)。

## 2026-11-11 R5e 租约目录等待与刷新

租约目录节点可分别设置 `watchCapacity` 和 `minRefreshMillis`。画板和 CLI `configureLeaseRegistryTarget` 使用相同字段。`watchCapacity` 允许 1–32 个并发等待，启用时 `requestTimeoutMillis` 至少 250 毫秒。`minRefreshMillis` 允许 100–60000 毫秒，限制同一发布者主动开始刷新工作的最小间隔。省略字段即可单独关闭对应能力。

发起职责通过 `resources.leaseDirectory().watch(cursor, waitMillis)` 等待当前目录的下一份快照。首次传空游标，之后可传回结果中的目录世代与版本。`waitMillis` 的上限是目录请求期限减去 100 毫秒。结果区分就绪、缺席、未变化、容量不足和关闭。注册、摘除与过期推进版本，续租保持版本。`Watch.cancel()` 会结束该句柄的实际 HTTP 交换，服务端在连接关闭时归还等待名额。

接收职责通过 `resources.leaseDirectory().refresh()` 主动续租或重新注册。刷新与心跳共用原租约、顺序号和实际在途工作。重复请求可加入正在执行的工作，最小间隔内的独立刷新会收到 `THROTTLED`。目录恢复可产生新世代，普通查询仍只读取快照。选中职责才可借用对应的控制入口。

0.x 沿用 v2。旧目录蓝图可按原配置重新审查和生成。使用旧版工具前，可在新版画板清空可选策略，保留目录与关系 ID，再导出。依赖 HTTP 的新生成工程同步带上现有 vendored 网络模块的可选断线信号。以旧模板维护的用户扩展保留归属保护。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5e-目录快照订阅与显式刷新)。

## 2026-11-11 R5d 自定义租约目录

v2 异步回环 TCP 的类型化只读关系可选择自定义租约目录。通过画板配置节点的 `serverAddr`、`leaseMillis`、`heartbeatMillis` 和 `requestTimeoutMillis`，或用 CLI `configureLeaseRegistryTarget`。关系绑定使用 `routing: leaseDirectory` 和 `discoveryRef`。租期至少为三个心跳周期，单次目录请求期限短于心跳。首批每个目录承担一条关系，接收职责无权威业务状态。

从生成工程以 `group.zn.zero.prototype.ServiceLeaseRegistry <节点ID> <覆盖文件>` 启动目录。`reports/service-assembly.json` 列出职责侧和目录侧的材料键。使用工程外的两份独立 32 字节密钥，调用方拥有查找权限，接收方拥有注册、续租和摘除权限。目录启动拒绝共用密钥。接收进程沿现有 `--process` 入口启动，在数据通道就绪后注册。

心跳复用原租约和顺序号。相同续租序号返回现有结果，租期仍由首次受理时间决定。目录查询不刷新租期。目录停止或租约过期时调用失败，进程活跃时会按退避重新注册。调用仍只发送一次业务请求，签名绑定实际端口与目标进程代际。运行 Java quality 前启动目录，并用 `-Dservice.test.settingsFile` 指向受保护的职责侧覆盖文件。

0.x 沿用 v2。切换时保留关系、端口和操作 ID，配置目录并重新审查来源后再生。取消选择时先修改请求选路，再移除已解除引用的节点，并重新审查生成。固定、静态和 Nacos 关系沿用各自材料。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5d-自定义租约目录)。

## 2026-11-11 R5c 显式 Nacos 直连目录

v2 异步回环 TCP 的类型化只读关系可选择 Nacos 目录。先为外部节点填写公开 `serverAddr` 和 `namespace`，再从关系的「调用目标来源」选中节点。CLI 可用 `configureNacosDirectoryTarget`，关系绑定设置 `routing: nacosDirectory` 和 `discoveryRef`。控制面引用与 TCP 数据通道分别保存。

每个参与职责的 `<职责ID>.nacosDirect.credentialsFile` 指向工程外的受保护材料文件。文件声明 `serverAddr`、`namespace`、`username` 和 `passwordFile`，地址和命名空间须与蓝图节点一致。接收监听和准入打开后发布临时记录，关闭时摘除。调用方只接受唯一匹配的健康启用记录，签名绑定实际端口与当前进程代际。查找和连接共用原请求期限及实际在途预算，目录故障按单次调用报告。Java quality 通过 `-Dservice.test.settingsFile` 读取有实际权限的部署覆盖文件。

0.x 沿用 v2。切换时保留端口、关系和操作 ID，选择 Nacos 节点后重新审查来源并确认再生。移除绑定后，可删除已解除引用的 Nacos 节点，再审查和生成固定直连。静态目录、固定直连和既有 Kafka/Nacos 入口继续使用各自的部署设置。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5c-类型化直连的显式-nacos-目录)。

## 2026-11-11 R5b 静态无状态副本组

v2 可在画板的部署进程配置 2 至 16 个稳定成员 ID。CLI 使用 `saveStatelessReplicaGroup`、`removeStatelessReplicaGroup`。接收职责独占进程，消费方使用静态目录的类型化异步回环 TCP 只读关系。首批接收职责无其他入口、出站关系、模块和状态归属。

调用方对组内成员按声明顺序轮询，在 `<调用职责ID>.discovery.staticFile` 对每个成员填写 `目标职责ID@成员ID=127.0.0.1:端口`。每份目标覆盖文件设置相同进程 ID 下的 `<进程ID>.replica.memberId` 以及本成员独立的 `<目标职责ID>.tcpRpc.port`，以 `--process` 启动。成功响应和请求均绑定成员 ID 与端口。每次请求尝试一个成员，离线或成员不符时沿用现有失败和期限处理。组属于无状态分流，目录不探测健康。

0.x 沿用 v2。固定直连和单端点静态目录按原配置运行。切换到副本组时保留关系和端口 ID，声明成员后显式重审来源并再生，更新目录和各接收进程的覆盖文件。移除组并再生时恢复单目标目录键，并撤下成员覆盖设置。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5b-静态目录的无状态副本组)。

## 2026-11-11 R5a 静态目录

v2 异步回环 TCP 请求可以在画板选择「从静态目录查找目标」，或使用 `configurePortRequest` 将 `binding.routing` 设为 `staticDirectory`。关系沿用同一只读契约、稳定 ID、签名材料及期限。接收职责以 `<目标职责ID>.tcpRpc.port` 监听。

部署方在调用进程的覆盖文件中为 `<调用职责ID>.discovery.staticFile` 提供工程外普通 UTF-8 properties 文件的绝对路径，大小上限 64 KiB。键须与该职责选择静态目录的目标 ID 集合一致，每个目标填写一次 `目标职责ID=127.0.0.1:端口`。端口须与接收进程的实际监听一致。组合根在业务工厂启动前加载并冻结映射。重启读取新清单，可达性由实际请求观察，失败继续遵循现有单次调用规则。

0.x 沿用 v2。已有关系可直接打开并使用原固定地址。切换时保留关系、端口及操作 ID，设置静态目录后显式重审来源并确认再生。需要恢复固定直连时，在画板关闭静态目录，或从 `binding` 移除 `routing` 后重审并再生。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r5a-显式静态目录与无注册直连)。

## 2026-11-11 R2l 职责模块摘要

职责设置和审查摘要按职责引用列出已声明的模块。规划实例带有「规划」标记，运行是否就绪继续由生成审查判定。0.x 沿用现有蓝图版本，已有模块在打开后直接进入摘要。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2l-职责摘要与-windows-冷启动复验)。

## 2026-11-11 R4i 类型化 CSV 启动表

v2 通用服务蓝图可以通过画板或 `setCsvConfigSchema` 声明项目表结构，再通过 `addCsvConfig` 或画板选择 `configuration.csv` 模块。CLI 表结构命令使用当前项目 ID 和 JSON 文本。各模块共用字段、主键和表间引用声明，独立设置文件字节、数据行数及单元格字节预算，生效值进入装配报告。

部署方为每个模块填写 `<moduleId>.config.csvDirectory`，指向工程外的绝对目录。目录提供表结构声明的普通 UTF-8 CSV 文件。全部所选实例通过表头、类型、主键、外键和预算检查后，业务工厂通过 `resources.csvConfiguration(moduleId)` 借用本职责的不可变 `GameConfig`。重新启动时读取当前目录内容。

0.x 沿用 v2。选择模块后显式审查 `zero-hot-update` 来源并确认再生。移除最后一个模块后，保留的表结构会阻断无表装配。需要生成无表工程时，在画板清除表结构，或用 `setCsvConfigSchema` 将 `schema` 设为 `null`。存在设计引用时先解除引用。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4i-类型化-csv-启动表)。

## 2026-11-11 R2j 大图绘制分块

画布节点或标签各自达到 256 个时，按现有顺序以 32 个为一组保留重绘边界。卡片、标签、位置和命中继续使用当前场景及布局对象。0.x 沿用现有蓝图版本和布局字段，已有工程可以直接重开。500 节点试验改善拖动与缩放的 UI 阶段，整体帧预算仍开放。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2j-大图稳定绘制分块)。

## 2026-11-11 R4h 本地结构化日志

v2 本地职责可显式添加 `observability.log` 模块，provider 为 `zero-log.in-memory-pipeline`。`runtime.observability.log.recordCapacity` 从目录、项目、职责及模块逐层覆盖，默认 128，范围 1 至 1024。装配报告列出每个实例的生效值。

业务工厂通过 `resources.logs(moduleId)` 借用本职责的 `ServiceLocalLog`，并通过 `append(record)` 提交 `ZeroLogRecord`。`LogSource` 的服务名和模块名须为对应稳定 ID。框架拒绝敏感内容并脱敏标识。`records()` 提供按写入顺序的安全处理记录快照，`droppedRecords()` 返回容量淘汰数。关闭职责后拒绝继续借用，新进程从空历史开始。

0.x 沿用 v2。通过画板或 `addLocalLog` 添加模块，显式审查 `zero-log` 来源并确认再生。移除时撤下该模块装配和配置。历史属于本进程，外部导出和耐久审计各有独立契约。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4h-本地结构化日志)。

## 2026-11-11 R4g 本地指标注册表

v2 本地职责可显式添加 `observability.metrics` 模块，provider 为 `zero-monitor.in-memory-registry`。`runtime.observability.metrics.sampleCapacity` 从目录、项目、职责及模块逐层覆盖，默认 256，范围 1 至 4096。装配报告列出每个实例的生效值。

业务工厂通过 `resources.metrics(moduleId)` 借用本职责的 `MetricRegistry`，显式注册定义并记录样本。每个模块独立保留历史，满时淘汰最早样本。框架标签约束仍生效。新进程从空注册表开始，职责关闭后拒绝继续借用。历史保存在进程内，远端导出和聚合由各自契约提供。

0.x 沿用 v2。通过画板或 `addLocalMetrics` 添加模块，显式审查 `zero-monitor` 来源并确认再生。移除最后一个选中的指标模块时再生会撤下生成的指标装配和设置。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4g-本地指标注册表)。

## 2026-11-11 R4f 本地启动配置

v2 本地职责可显式添加 `configuration.properties` 模块，provider 为 `zero-core.properties-snapshot`。`runtime.configuration.properties.maxFileBytes` 和 `runtime.configuration.properties.maxEntries` 依照目录、项目、职责及模块逐层覆盖，生效值列在装配报告中。

部署方在工程外的启动覆盖文件中设置 `<moduleId>.config.propertiesFile`，指向绝对路径下的普通 UTF-8 properties 文件。组合根检查路径、读取预算、编码、重复键和条目数量，在任一业务工厂启动前读完全部所选文件。业务通过 `resources.configuration(moduleId)` 借用本职责的不可变 `ZeroConfig`，每个条目的来源为 `FILE`。重新启动后读取当时的文件内容。

0.x 沿用 v2。通过画板或 `addStartupConfig` 增加模块，显式审查来源并确认再生。为每个所选模块准备配置文件和部署覆盖项。移除模块时同步撤下其覆盖项。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4f-本地启动配置模块)。

## 2026-11-11 R4e 本地周期维护任务

v2 本地职责可显式选择 `maintenance.periodic` 模块，provider 为 `zero-runtime-bootstrap.periodic-async`。触发间隔和排空期限独立继承，报告列出所选职责和生效值。业务工厂通过 `resources.periodicTask(moduleId).bind(action)` 绑定一次，动作返回实际完成阶段。所有工厂和所选资源就绪后开始触发。未绑定模块保持空闲。

每模块只允许一个实际动作在途。上一阶段挂起时跳过重叠触发。失败计入 `failureCount()`，后续触发继续。关闭先停止所有任务的后续触发，以各模块开始停机时的预算等待实际动作。晚完成后释放该模块的执行器和计时器。

0.x 沿用 v2。通过画板或 `addLocalPeriodicTask` 增加模块，然后显式审查来源并确认再生。原服务职责和用户源码继续保留，新增业务动作由用户绑定。持久触发和补跑保持独立契约。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4e-本地周期维护任务)。

## 2026-11-11 R4d 可选本地 Actor 执行域

v2 本地职责可显式添加 `execution.actor` 模块，provider 为 `zero-actor.local`。每个模块独立拥有线程、单 Lane 及全局未完成消息上限、处理批次、观察期限和关闭排空预算。配置由目录、项目、职责及模块继承，装配报告显示最终设置。

业务工厂使用 `resources.actor(moduleId)` 借用本职责的 `ActorScheduler`，注册自己的消息处理器，并以 `ActorMessage` 和 `LaneKey` 提交。观察超时隔离该 Lane，实际 handler 阶段结束后释放名额。组合根关闭时先停止所选 Actor 模块受理并拒绝排队消息，再等待实际处理，晚完成的模块会释放自己的执行器和计时器。

0.x 沿用 v2。通过画板或 `addLocalActor` 选择模块，设置预算并显式审查来源后再生。已有 `ExecutorActorScheduler.close()` 继续关闭准入，组合根可用新增 `closeAndDrain()` 观察真实排空。已固定旧 `zero-actor` 来源的工程采用这份框架增量时须重审。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4d-可选本地-actor-执行)。

## 2026-11-11 R4c MongoDB Repository 模块

v2 服务可显式添加 `repository.mongo` 模块，provider 为 `zero-data-mongo.repository`。模块消费端口使用 `mongoRepositoryBackend` 绑定外部 MongoDB 提供端口。节点以 `mongoRepositoryTarget` 声明公开回环地址和独占业务数据库。项目、服务和模块的操作期限与连接预算随实际配置来源进入报告。

业务继续用 `resources.repository(moduleId)` 和自己的 `RepositoryDefinition`。所选角色持有独立 MongoDB 客户端、业务池和工作队列。启动对目标库执行一次有界集合名称查询，成功后运行服务工厂。驱动保留确认写入并关闭自动重试，组合根关闭等待实际存储操作。逻辑命名空间和集合映射采用既有 MongoDB 适配器规则。

0.x 沿用 v2。通过画板或 CLI 的 `addMongoRepository`、`configureMongoRepositoryTarget` 和 `configurePortResource` 显式选择。替换 PostgreSQL 时可保留服务、模块和端口 ID，更新 provider、后端和对应配置，然后重审来源并确认再生。部署者在所选库准备独立身份，并在覆盖文件中为 `<模块ID>.mongo.credentialsFile` 提供工程外受保护的绝对路径，材料使用 `username`、`password` 两行 UTF-8。原库中的数据由部署者另行迁移。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4c-mongodb-repository)。

## 2026-11-11 R4b PostgreSQL Repository 模块

v2 服务可显式添加 `repository.postgresql` 模块，provider 为 `zero-data-postgresql.repository`。模块消费端口通过 `postgresqlRepositoryBackend` 关系绑定外部 PostgreSQL 节点的提供端口。节点使用 `postgresqlRepositoryTarget` 保存公开回环地址、数据库与 `public` 中的表。同一地址、数据库与表只允许一个模块拥有。运行参数及继承链在 `reports/service-assembly.json` 中列出。

业务工厂调用 `resources.repository(moduleId)` 借用本服务的 `RepositoryFactory`。每个选中模块使用独立连接池和有界执行队列。驱动原生期限分别作用于借用、连接和查询等阶段。关闭等待已进入存储的操作，借用的工厂和 Repository 随其 owner 关闭。写入失败可能留下未知结果。生成的 README 提供标准信封表结构、材料格式及质量门禁命令。

0.x 沿用 v2。通过画板或 `addPostgresqlRepository`、`configurePostgresqlRepositoryTarget` 及 `configurePortResource` 显式选择，保留既有服务 ID，然后重新审查来源并确认再生。部署者先用管理身份建表，再给各模块身份授予所选数据库和表权限。覆盖文件中的 `<模块ID>.postgresql.credentialsFile` 指向工程外的受保护绝对路径，文件用两行 UTF-8 声明 `username` 和 `password`。已固定旧 PostgreSQL 来源的工程要采用新增 `repositoryFactoryForExistingTable` 时须显式重审。既有工厂保留原建表行为。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4b-postgresql-repository-模块)。

## 2026-11-11 R4a Redis 缓存模块

v2 服务可显式添加 `cache.redis` 模块实例，provider 为 `zero-data-redis.cache`。每个实例用一个消费端口和 `redisCacheBackend` 关系引用外部 Redis 提供端口。Redis 节点的公开运行地址在单独字段中填写，首切为 `127.0.0.1:端口`。四项启动整数覆盖分别控制 TTL、原生连接/借用/读写期限、连接和在途上限、关闭排空。每个模块在报告中列出实际设置键与目录、项目、服务及模块的来源链。

业务工厂通过 `resources.redisCache(moduleId)` 借用本服务的异步 `get`、`put`、`invalidate`。键空间由项目命名空间及模块稳定 ID 决定，同一后端可有多个独立客户端。组合根先预检当前实例材料并实际 PING，关闭等待已受理操作后释放连接与执行域。原生超时作用于驱动阶段，操作观察可能受连接与读写多个阶段影响。失败的写入结果可能未知，Redis 自身继续管理已写入条目的 TTL。

0.x 沿用 v2。选择 Redis 时保留现有稳定服务和端口引用，新增 `addRedisCache` 及资源关系，给外部节点设置公开运行地址，然后显式审查来源并确认再生。启动覆盖的 `<模块ID>.redis.credentialsFile` 指向工程外受保护的绝对文件，内含单行 `uri=redis://用户:密码@127.0.0.1:端口/0`，必须匹配所选节点。现有同进程缓存继续使用原模块和接口。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r4a-redis-缓存模块与外部节点)。

## 2026-11-11 R3o Kafka 发布订阅

v2 `publishSubscribe` 关系可通过画板或 `configurePortMessage` 显式选择 Kafka、异步、可重新交付及外部节点。同一发布端口的订阅使用同一版本化载荷、Broker 和发布期限，分别引用目标提供端口。发布端口使用一个预建主题，每条订阅关系具有稳定、独立的消费组。发起和接收分别归属明确的在线进程，目标实际预算由接收职责持有。

`publishKafka(context, portId, payload)` 等待一次 Broker 生产确认。签名绑定发布端口、共享主题、原期限和完整载荷。实际消费组由本地注册和部署 ACL 绑定到订阅关系，接收工厂使用 `subscribe(linkId, handler, fallback)`。各组独立提交终态记录，未提交的记录可能在该组重投，发布确认不包含任何订阅处理结果。接收职责和数据权威归属独立，状态写入、收据和持久去重仍需额外契约。

0.x 沿用 v2。迁移已有发布关系时保留发布端口、订阅端口和关系 ID，给该端口的所有订阅明确选择同一 Kafka 节点和期限，再重审来源并确认再生。按报告提供共享主题的发起 Describe/Write、接收 Describe/Read 和各实际组的 Read 权限。发起工厂切换到 `publishKafka`，接收继续使用 `subscribe`。原同进程 `publish` 继续返回逐关系受理。旧 Kafka 工程采用更新后的共享适配器源码时须显式重审。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3o-显式-kafka-发布订阅)。

## 2026-11-11 R3n Kafka 类型化单向消息

v2 `oneWay` 关系可选择 `messageBinding` 的 `transport=kafka`、`execution=async`、`delivery=broker-redelivery` 及 `deadlineMillis`。两端保留同一版本化载荷契约和稳定端口 ID，分别放在两个明确的在线进程。关系的 `viaRef` 引用唯一外部 Kafka 节点。画板的“配置单向消息”和 CLI 的 `configurePortMessage` 使用同一编辑事务。跨进程订阅和持有已声明权威状态的接收方继续开放。

部署者按照装配报告预建每条关系的固定主题，发起者具备主题 Describe/Write，接收者具备主题 Describe/Read 和消费组 Read。两端各提供工程外的 Kafka 材料以及该服务允许的主体。启动先校验公开地址、部署材料和主题，接收服务取得分区后随组合根发布。签名绑定原期限、模式、关系、路由及完整载荷。`send` 等待 Kafka 生产确认。接收按目标实际预算处理，记录达到终态后才具备偏移提交资格。生产超时可能已写入。重平衡、故障或停机时未提交的记录可能再次交付，且可能重复产生业务副作用。持久去重、死信和收据未装配。

0.x 沿用 v2。把既有单向关系改为 Kafka 时，保留端口、关系和载荷 ID，先放置进程并选定 Broker，再重审来源和确认再生。依据报告配置测试环境的主题、组及材料，接入原类型化 `send`、`bind`。已经锁定 Kafka 源码的工程若要采用新的共享适配器源码，需要显式重审 `zero-rpc-kafka` 来源。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3n-显式-kafka-单向消息)。

## 2026-11-11 R3m 同机服务间 WebSocket 请求

v2 请求响应关系可为同机两个明确进程选择 `requestBinding` 的 `transport=websocket`、`execution=async` 和 `deadlineMillis`。两端选同一只读操作契约。路由需明确稳定 `channel` 和固定 `port`，可选两端材料别名。画板使用“回环 WebSocket”，共享 CLI 使用 `configurePortRequest`。

服务间监听使用 `<服务>.websocketRpc.port` 和固定握手路径 `/service-rpc`。客户端入口继续使用独立的 `websocket.port` 和 `/services`。WebSocket 二进制消息承载 ZeroBinaryFrame v1 签名请求和响应，支持有界分片。握手与不完整消息分别使用目标服务的 `initializationTimeoutMillis` 和 `partialReadTimeoutMillis`，后续片段不续期。完整消息按原帧准入期限与调用期限处理。发送超时或断开连接后，已准入的目标处理继续持有实际工作名额，关闭会封接入并按预算排空。

0.x 迁移沿用 v2 格式。选择 WebSocket 时保留关系和操作契约 ID，填入通道及独立端口，重新审查来源并确认后再生。按装配报告提供两端签名材料，并使用生成的调用与处理器。当前服务间 WebSocket 适用同机回环，跨主机的加密装配继续开放。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3m-显式服务间-websocket-请求响应)。

## 2026-11-11 R3l 同机服务间 TCP 请求

v2 请求响应关系可为同机两个明确进程选择 `requestBinding` 的 `transport=tcp`、`execution=async` 和 `deadlineMillis`。两端选同一只读操作契约。路由配置需要稳定 `channel`、固定 `port` 和可选的两端材料别名。通过画板“请求绑定”选择“回环 TCP”，共享 CLI 使用 `configurePortRequest`。

服务间监听使用 `<服务>.tcpRpc.port`，客户端 TCP 入口使用 `<服务>.tcp.port`。两者分别检查端口冲突。服务间请求使用 ZeroBinaryFrame v1，固定请求和响应标识分别为 910021 和 910022。运行沿用直连关系的两端主体许可、签名、关联和有限重放窗口。期限取发起上下文、关系、目标完整帧准入和服务上限中的最早值。到期后，已开始的接收处理继续持有工作名额，关闭会封接入并按目标预算排空。

0.x 迁移沿用 v2 格式。为已放置的两个服务选择显式 TCP 关系和独立端口，审查来源后再生，为两端提供部署签名材料并接入生成契约的调用及处理器。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3l-显式服务间-tcp-请求响应)。

## 2026-11-10 R3k 同进程类型化发布订阅

为同一发布消费端口创建多条 `publishSubscribe` 关系，每条连接一个订阅提供端口。两端引用同一版本化载荷。通过画板的“配置发布订阅”或 CLI 的 `configurePortMessage` 选择同进程异步投递。重复的发布端口和订阅端口配对会阻断生成。在线职责须明确归属同一进程。

发布职责使用生成载荷类的 `publish(context, sourcePortId, payload)`。阶段完成时按稳定关系 ID 返回 `ACCEPTED` 或 `REJECTED`。局部拒绝保留其他订阅已受理的工作，再次发布会重新尝试该端口的全部订阅。期限从同一次发布起算，并继承原上下文的上限。订阅职责用 `subscribe(linkId, handler, fallback)` 安装各关系处理器。实际阶段结束后释放目标预算，过期和失败通过订阅关系 ID 与固定诊断码记录。

0.x 迁移沿用 v2 格式。打开既有发布订阅草稿，选择两端的载荷契约、同进程投递和期限，再审查来源及再生。生成报告的 `publications` 按发布端口列出实际订阅关系。验收见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3k-同进程类型化发布订阅)。

## 2026-11-10 R3j 同进程类型化单向消息

在 v2 的 `architecture.protocols` 声明 `messagePayloadContract`。字段包括稳定 ID、版本、消息标识和有序载荷字段。消费端口和提供端口引用同一契约，在 `oneWay` 关系中用 `messageBinding` 选择同进程、异步、至多一次及毫秒期限。在线职责须明确归属同一进程。画板从契约工具添加载荷并配置两端端口及单向绑定。共享 CLI 用 `addMessagePayloadContract`、`configureMessagePayloadContract`、`removeMessagePayloadContract` 和 `configurePortMessage`。

发起 handler 使用生成的 `send(context, linkId, payload)`，返回的阶段表示目标执行器受理。接收职责在业务工厂用 `bind(handler, fallback)` 安装 handler。关系期限和原上下文期限取较早值。目标实际处理完成前持续占用预算，过期、处理失败或缺少接收 handler 会记录固定诊断码和关系 ID。容量用尽或已封入口时发送失败。关闭按目标职责配置排空。

0.x 迁移可直接重开 v2 草稿。为已有规划单向关系新建版本化载荷，绑定两端后再启用运行关系，重新审查来源后再生。旧 `architecture.messageContracts` 仍表示原消息路由声明。已引用的载荷须先解除引用才能移除，改动消息标识或载荷字段须提升版本。参见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3j-类型化单向消息)。

## 2026-11-10 R2h 画板布局提交

移动卡片后，画板重算端点位置变化的连线，并按当前布局重新排布所有边标签。路径未变化时复用已有几何，标签在槽位与选中状态相同的情况下复用控件。拖动卡片遮挡标签时，仍可点击重新排布后的标签进入原关系。

0.x 迁移可直接重开现有草稿，节点位置和展开状态仍由 v2 的 `editorView` 保存。实测范围及尚开放的大图帧预算见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r2h-大图布局提交与帧试验)。

## 2026-11-10 R3i 类型化 TCP/WebSocket 入口

v2 蓝图可连接外部客户端的消费端口与服务的提供端口。两端引用同一版本的只读操作契约，提供端口以 `transportBindingRef` 选择同一职责已有的 TCP 或 WebSocket 监听。通过关系的 `ingressBinding: {"kind":"listener"}` 显式启用异步入口。工作台使用“外部客户端”、“配置端口”和“配置客户端入口”，共享 CLI 使用 `configurePortIngress` 设置或清除绑定。

客户端复用现有二进制帧、认证令牌及 WebSocket 的 `/services` 路径。认证成功后，运行时按职责、实际监听和版本化操作分发，并校验请求和响应。生成契约提供 `bind(handler, fallback)`、`encodeRequest` 和 `decodeResult`。客户端检查含 `errorCode` 的框架错误帧，成功或声明错误交给 `decodeResult`。观察期限和原帧期限沿用监听配置，实际工作结束时才归还预算。

0.x 迁移沿用 v2 格式。为已有服务入口添加带监听引用的提供端口，连接外部客户端的消费端口并明确启用关系。重新审查来源后再生工程，按 `operationIngress` 报告配置目标服务凭据，接入业务 handler。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3i-显式类型化-tcpwebsocket-入口)。

## 2026-11-10 R3h 类型化 Kafka RPC

v2 请求响应关系可设置 `requestBinding` 的 `transport=kafka`、`execution=async` 和 `deadlineMillis`。在同一端口关系中用 `viaRef` 引用唯一的外部 Kafka 节点。两端服务分别归属不同进程，引用同一版本的只读操作契约。画板以两段边显示同一关系。在工作台先配置外部中介，再启用请求绑定。共享 CLI 分别使用 `configurePortLink` 和 `configurePortRequest`。

Kafka 运行使用固定目标消费组、SASL_SSL、部署签名材料和双方授权的业务主体。发送与接收均校验契约，关系期限继承较早的上游期限。接收方已开始的工作占用原名额直至实际完成，晚到请求可在消费分区排队时过期。类型化关系采用一次请求，接收方依照契约返回响应或声明的业务错误。

0.x 迁移沿用 v2 格式。切换现有类型化关系时保留关系 ID，选 Kafka 并指定中介，重新审查和确认来源后再生。为两个参与服务按报告配置 RPC 部署材料、主题和相应权限。既有旧式 Kafka 关系仍可按原蓝图生成。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3h-类型化-kafka-rpc)。

## 2026-11-10 R3g 类型化 gRPC 一元调用

v2 `requestBinding` 可选择 `transport=grpc`（h2c）或 `transport=grpcTls` 和 `execution=async`。路由需明确 `service`（可带包名）、`method` 和固定 `port`，可填写双端签名材料别名。h2c 限于同机回环的两个进程。TLS 还需明确 `listenAddress` 和证书覆盖的 `destination`，部署提供接收端身份和调用方的目标信任证书。跨节点沿用已有非回环准入。

业务契约继续定义操作、版本、字段和声明错误。既有一元 gRPC 用 Protobuf `BytesValue` 传递有界 JSON，并用签名元数据校验请求及成功响应。生成的客户端和 handler 沿用同一契约、期限和实际工作预算。装配报告列出路径、传输和生效材料键，同一接收职责的同名方法共用 `reports/grpc/` 下的定义。

0.x 迁移沿用现有 v2 格式。切换既有关系时保留 ID，选定传输并补齐服务、方法、端口及适用的 TLS 地址，重新审查并确认来源变化，再生后按报告提供部署材料。既有 HTTP、HTTPS 和旧式 gRPC 关系可原样再生。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3g-类型化-grpc-一元调用)。

## 2026-11-10 R3f 类型化 HTTPS POST

v2 `requestBinding` 可选择 `transport=https` 和 `execution=async`。路由明确固定 `path`、`port`、`listenAddress`、`destination` 以及可选签名材料别名。目标地址须为证书覆盖的主机名或具体 IP，接收端监听使用裸 IP 或 `localhost`。接收方由不同进程运行，跨节点部署要求两端地址符合现有非回环准入。

生成组合根从部署配置加载接收端 PKCS12 证书库与口令、调用方对该目标的信任证书和双端签名材料。TLS 校验通过后继续核验签名、授权主体、契约版本与字段。期限和实际工作名额沿用类型化直连。用户 handler 和客户端使用同一契约类，装配报告列出有效目标、监听和材料键。

0.x 迁移沿用原 v2 格式。将既有 HTTP 关系改为 HTTPS 时保留关系 ID，补齐地址，重审来源并确认 provider 变化，然后再生工程和提供 TLS 材料。现有回环 HTTP 输入可以原样再生。来源重审识别由注册器生成的直连和本地调用绑定，修改过的绑定仍须先修复。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3f-类型化-https-post)。

## 2026-11-10 R3e 本地缓存模块的资源端口

v2 设计可从职责的消费端口建立 `interaction=resourceAccess` 关系，指向归属该职责的已装配本地缓存实例的提供端口。在关系属性选择“本地缓存借用”，或用共享 CLI 命令 `configurePortResource` 提交 `binding` 为 `{"kind":"localCache"}`。两端使用内置 `CacheService<String, String>` 接口，需清除自定义契约和监听引用。跨职责和未装配提供方保留为设计缺口，并阻断运行工程生成。

生成的职责工厂通过 `resources.localCacheForLink(linkId)` 借用目标实例。它与 `localCache(moduleId)` 取得的是同一对象，容量、过期和值上限由原实例配置。组合根负责创建与关闭。`reports/service-assembly.json` 的 `resourceAccesses` 列出关系、两端端口、实例、职责、进程、接口、消费位置和启动键。

0.x 迁移沿用 v2 格式。为已有缓存增加提供端口和同职责消费端口，显式启用借用关系，审查并再生后，业务可将该处直接模块引用切换为稳定关系 ID。以 `null` 清除绑定会把连线恢复为待装配设计。切换目标时，关系 ID 和用户扩展继续保留。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3e-本地缓存模块的资源端口)。

## 2026-11-10 R3d 纯本地职责的受控同步等待

v2 `requestBinding.execution` 可显式选择 `async` 或 `sync`，与 `transport` 分开保存。同步等待目前装配两个纯本地职责之间的同进程只读契约。其他同步组合可以保存为设计，生成会指出具体关系的缺口。

外部调用方仍通过 `ServiceApplication.executeLocalAsync` 进入选定职责。仅当生成的本地职责虚拟线程正在执行该 handler 且持有该次请求的上下文时，类型化客户端 `callAndWait(context, linkId, request)` 才准入。把上下文传给其他线程或延续到 handler 返回之后无法取得等待权限。同步与异步关系可复用同一个协议，客户端必须匹配该关系选择的执行方式。

等待取入口剩余期限和关系期限中的较早者。业务声明的错误仍是类型化结果，目标执行异常保留在 `ExecutionException` 的原因中。`TimeoutException` 或 `InterruptedException` 结束调用方等待，后者保留线程中断标记。目标执行、实际在途名额和借用资源由其完成与排空决定。

0.x 迁移使用原 v2 蓝图和稳定关系 ID。要改为同步等待，在关系上显式选择 `sync`，重新审查来源及生成，再将该关系的业务调用改为 `callAndWait` 并处理三个检查型异常。既有 `async` 蓝图继续使用 `call`。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3d-纯本地职责的受控同步等待)。

## 2026-11-10 R3c 纯本地职责的同进程异步请求

两个不同的纯本地职责可用 v2 `requestBinding` 显式启用同进程只读操作。发起方通过 `ServiceApplication.forLocal(...)` 启动组合根，并使用 `executeLocalAsync(service, request)` 进入选定职责。入口固定使用主体 `local`。用户 handler 通过既有服务工厂注册，通过类型化客户端选择关系。直接传入绑定操作的原始信封会被拒绝。

`runtime.localCall.maxInflight`（默认 64）、`requestTimeoutMillis`（默认 1500 ms）及 `drainMillis`（默认 3000 ms）按项目继承和职责覆盖，仅为参与职责解析。关系期限与入口剩余期限取较早值。入口与收到的调用共用同一个职责的实际在途名额。观察超时后，实际阶段完成才归还名额。关闭先停止准入并等待实际阶段，排空到期报告失败，相关职责的资源在实际阶段结束后关闭。纯本地装配只引入受管执行资源，配置和源码不含网络监听或部署凭据。

0.x 迁移沿用同一 v2 持久化格式。需要启用该能力时，先在两个本地职责的端口绑定同一只读契约及 `transport=inProcess`、`execution=async` 和期限，再重新审查来源并生成。为参与职责接入 `executeLocalAsync`，替换对这些职责的 `executeLocal` 调用。未参与职责继续通过 `executeLocal` 执行。删除最后一条本地绑定时，移除失去消费点的 `runtime.localCall.*` 配置。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md#r3c-纯本地职责的同进程异步请求)。

## 2026-11-10 R3b 自定义操作的跨进程 HTTP POST

同一 v2 操作契约可从端口关系的 `requestBinding` 选择 `transport=http`。绑定仍使用 `execution=async` 和 `deadlineMillis`，另声明 `route.path`、固定 `route.port` 与可选 `route.outboundMaterial`、`route.inboundMaterial` 别名。它复用现有回环 HTTP POST 的监听、路由和签名材料，要求同机两个明确的在线服务进程。发送方校验版本和请求结构，接收方在验证签名与可信主体后再校验，响应通过契约校验后签名，发送方验证签名后再交给类型化客户端。用户 handler 继续通过同一服务工厂注入。

原请求期限和关系期限取较早值。超时结束调用方等待，接收方实际阶段仍占用预算直至完成。声明错误经类型化结果返回，未知错误、非法响应和授权拒绝沿用直连失败边界。未启用关系可保存，错误部署或路由阻断工程输出。

0.x 更新沿用现有 v2 持久化格式和明确的运行选择。同进程的三个绑定字段及旧直连蓝图继续按原语义再生。切换到 HTTP POST 时需补齐路由并审查新的生成来源及部署材料；材料内容由进程启动时读取。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-10 R3a 自定义操作契约与同进程请求

在 schema 2.0.0 的 `architecture.protocols` 中，`attributes.kind=operationContract` 声明操作 ID、整数版本、读写语义、请求字段、响应字段及错误码。字段按名称提供，每个版本允许字符串、64 位整数与布尔值，字段均为必需。运行按所选版本校验完整形状，沿用现有有界 JSON。端口用 `contractRef` 引用同一契约，端口关系的可选 `requestBinding` 分别声明 `transport=inProcess`、`execution=async` 和毫秒期限。启用条件是消费端口指向提供端口、两端所属的不同在线服务在同一明确进程、操作已声明只读。

生成项目提供类型化请求、响应、错误与异步 handler/client 适配。调用方从已授权服务的上下文选择关系，目标共享实际执行预算。普通外部入口拒绝直接调用该内部操作。期限取原请求剩余与关系期限中较短者，超时结束等待，实际阶段继续占用预算直至完成，不自动重试。用户 handler 通过服务工厂注入，报告 `serviceCalls` 列出端口、版本、生成 Java 类、字段和有效期限。默认未注册操作明确失败。

0.x 升级沿用 v2 的显式升级入口。旧关系和旧消息族按原解释保存，现有工程可按原输入再生。新操作契约要求 v2；编辑器修改操作、字段、语义或错误时须提高契约版本，旧蓝图由另存升级路径保留。跨进程自定义协议、同步、写入、纯本地职责及模块级运行绑定仍由后续切片实现。未绑定的设计关系继续给出装配缺口。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-10 R1 本地缓存实例

自定义服务的 schema 2.0.0 模块实例进入现有 `service.assembly-v1`、来源审查和受管写盘。每个已选缓存模块生成独立启动键与资源实例，按 ID 借用，组合根负责回滚和关闭。装配报告列出各模块的 owner、配置来源、启动键和实际消费点。没有选定缓存时不取得其资源。保留旧工程并按 [0.x 迁移说明](../migrations/20261110-module-instance-cache.zh-CN.md) 另存升级副本。具体验证范围以 plan027 本批记录为准。

## 2026-11-10 通用架构工具目标与现有交付的边界

当前产品目标见[完整需求](requirements.zh-CN.md)，新实现方案见[画布与装配设计](../planning/prototype-builder-composition-architecture.zh-CN.md)。工具只生成骨架和通用组件，不创建、推断或默认用户业务；业务由用户实现。图谱中的服务、模块实例、端口/协议、策略、外部资源与进程配置必须进入同一装配闭包。

运行交付需要所选完整工程的来源、依赖、配置消费、组合根、资源/生命周期、契约/技术探针、构建运行说明及用户扩展/再生成保护。未接线能力保留为可定位缺口，不静默跳过或回退旧业务 profile；资料包和显式子图导出不能冒充整个项目可运行。已有业务样本保持原契约并隔离维护，新空白不默认加入它们。

本轮是文档重定基，**不改变现有 schema、运行协议、writer 或已生成工程；无需迁移现有文件**。目标 schema 2.0.0 的升级预览、稳定 ID 映射、旧输入保护及 0.x 验证安排见实现设计第 14 节，尚未实施。下方带日期记录保持其原交付范围，不代表新目标已完成；不得据本节放宽当前运行准入。

## 既有交付记录与有效运行契约

2026-11-07 M26 画板使用同一 Blueprint、准入、来源审查及受管生成器。蓝图草稿和设计导出可含版本化视图；生成输出省略视图。逻辑服务中的 PostgreSQL 状态模块显示外部数据库绑定，连线选择同进程或 Kafka，并实际影响模块来源、配置和进程装配。删除导致的失效引用进入共享诊断。真实双路径、用户扩展、再生保护与不选依赖的有限证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

2026-11-10 M26 直连与 TCP/WebSocket 接入按监听地址和固定端口校验。同端口可用于互不覆盖的具体地址，共享接收服务与协议的并行请求仍使用同一个监听。冲突回执按实际重叠组列出 `relatedIds`。部署覆盖的实际地址由接收进程绑定。 [迁移说明](../migrations/20261105-demand-driven-architecture.zh-CN.md#按监听地址复用端口m26)

2026-11-10 M26 的多节点装配可声明各进程的 `nodeId`。全部归属明确时按节点划分监听空间，并将同节点回环和跨节点 TLS 分开审查。进程、服务和调用的节点归属随装配报告输出，启动仍按进程选择。 [迁移说明](../migrations/20261105-demand-driven-architecture.zh-CN.md#进程的部署节点m26)

2026-11-07 通用服务状态增量：职责页可在不选任何业务能力的情况下声明持久状态域，明确负责服务、稳定ID与代际；同一服务组合根接入PostgreSQL原子状态/原响应提交、版本与租约栅栏、共同在途预算、受管续约、启动回滚及排空关闭。业务通过resources.state(id).business(actions, Mutation)提供纯变更，不补provider/线程胶水。未选状态不读取PG材料，旧内存能力不会自动持久化。CLI单状态与本地/多进程混合两份独立工程原quality通过，前者用户扩展真实TCP/PG及再生保护通过；原生从空白建模、0预算拒绝后改2、保存/恢复/生成及其输出的真实TCP/PG、纯Mutation扩展、回滚/重启/关闭与再生保护均已有限通过。详见plan027的M04/service-links/state-editor；跨进程权威owner路由、持久空间治理及最终交付继续未完成。

## 当前需求驱动改造（2026-11-06，进行中）

本轮主任务为 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。五步骤主路径与独立玩法/状态/联网/可见性/房间/部署维度共用模型和准入；ServiceAssemblyPlan按服务职责、状态owner、入口、参数及来源闭包装配，不以已有profile限定自定义。聊天、推送、好友、排行、Boss验证和用户数据可独立选择或组合；无房间单进程回环TCP六能力组合、用户扩展、再生成保护以及独立选取/移除已有真实证据，本地userdata/statePush输出真实主线程演示且无线程/监听。

TCP/WS共享连接准入从握手前到实际关闭；初始化期限配置和可信认证完成已接生成层，框架原quality与新混合工程有限业务/容量/再生成通过，短期限变化探针仍在补验。未选择能力不取得相应资源；未知或未接线策略仍阻断。文字需求显式关联已选服务/能力与验收计划，确认意图不表示自由文本已实现，生成报告标未执行；实际案例证据保存在单独验收目录。覆盖与移除受管文件的拒绝语义分别使用稳定failureKind，保护/事务检查不变。

当前增量（2026-11-07）：本地模块、单进程及同机多个独立进程按明确owner选择装配。端点新增传输保护：旧蓝图缺security时为回环明文；plaintext/tls显式选择由共享元数据解释，null/未知值拒绝。安全模式写入生成的固定入口声明，外部配置不能增加未选监听或关闭TLS；仅TLS端点生成外部PKCS12和密码文件引用，不把材料放入蓝图或输出。全部所选进程服务的材料先于业务工厂、线程和监听预检；未选进程/明文入口不读TLS材料。TCP TLS和WSS共用原认证及初始化/资源预算，无明文回退。M04-C05的仓库外混合工程原quality与真实TLS认证/业务/关闭27项有限通过；额外真实进程扩展/再生与Windows从空白生成的独立数据工程原quality10、TLS TCP/WSS、认证/信任/名称/材料失败和关闭均有限通过；完整工具仅旧Flutter文字断言失败后全Flutter286复验通过，末次共享说明另有分析/7项与Windows复核。证据M04/tls-entry/result.md；不代表跨服务路由、多节点或最终候选。

跨服务自定义调用/owner路由、多节点、完整策略和性能/最终验收仍属本轮必做，不自动降为非目标。Windows最终流程和候选未完成，productionReady=false。以下带日期的旧profile范围与验证仅为历史，不证明本轮完成。

## 通用Mongo业务网络与持续交付收敛（2026-11-01）

显式 `network.handler-mongo-data-v1` 接通TCP、WebSocket或双传输的业务工厂与通用Mongo文档，不引入钱包或其他provider。单一有界client、真实启动读取、共享64在途预算、排空后释放、CAS/最后操作回放/墓碑及未知结果无自动重发，见[指南](../guides/network-mongo-data-generation.zh-CN.md)。持久化安全、草稿恢复、实际入口与资源预算、正式验收工具及0.x调用方影响统一见[本轮迁移](../migrations/20261101-prototype-builder-candidate-completion.zh-CN.md)。

当时持续Goal处于验收与交付收敛，不能把注册、生成、构建、运行或旧候选范围视为同一完成状态；当前必做矩阵和最终证据入口为[plan026](../../plans/plan026-prototype-builder交付候选收敛.md)。下表保留旧候选和历史专项范围，新增行不替代实际运行证据。

## 配置先行的异步RPC与认证JVM监控（2026-11-01）

network.handler-rpc-query-config-monitor-v1只接受显式规范蓝图、非空TCP/WS选择、CSV/监控双schema及精确来源/绑定。完整CSV先于任何监控/Kafka/业务资源，双端工厂借用各进程同一快照，唯一角色会话及原监控owner统一关闭，ready仅JVM新鲜；[指南](../guides/network-rpc-config-monitor-generation.zh-CN.md)和[0.x迁移](../migrations/20261101-network-rpc-config-monitor-composition.zh-CN.md)说明预检、工厂次序、快照/错误/资源边界。

## 异步网络RPC与CSV启动配置（2026-11-01）

network.handler-rpc-query-config-v1只接受显式规范蓝图、非空TCP/WS选择、CSV schema及精确来源/绑定。双端完整加载快照后才取得角色会话/监听；caller工厂借用配置与查询接口，provider仅QueryRuntime。配置/工厂/资源所有权、错误与关闭边界见[指南](../guides/network-rpc-config-generation.zh-CN.md)和[0.x迁移](../migrations/20261101-network-rpc-config-composition.zh-CN.md)。不自动转换或开放其他组合。

## 异步网络RPC与认证JVM监控（2026-11-01）

network.handler-rpc-query-monitor-v1只接受显式规范蓝图、TCP/WS选择、固定监控schema与准确来源/绑定。具名caller/provider预检、唯一会话资源、有序回滚关闭与JVM ready边界见[指南](../guides/network-rpc-monitor-generation.zh-CN.md)。复用既有网络/RPC/监控owner，旧输出保持，不隐式转换旧组合或宣称broker健康；详见[0.x迁移](../migrations/20261101-network-rpc-monitor-composition.zh-CN.md)。
## 业务网络到认证RPC查询（2026-11-01）

精确network.handler-rpc-query-v1只接受规范蓝图、TCP/WS选择、来源/绑定；异步QueryService、唯一caller/网络owner、状态前缀与4093字节成功正文、部署身份和关闭/远端未知结果边界见[指南](../guides/network-rpc-query-generation.zh-CN.md)。Kafka时间轮修复改变含RPC来源摘要；旧绑定继续拒绝漂移，需显式审查重建，不自动升级。详见[迁移](../migrations/20261101-network-rpc-query-composition.zh-CN.md)。
## 配置、持久业务与认证监控（2026-11-01）

network.handler-postgresql-config-monitor-v1仅接受规范显式蓝图、双schema、来源/绑定，TCP/WS/双传输复用唯一GameConfig/PG池/网络。完整配置先于任何监听和PG资源；双参数工厂借用同一配置/API，关闭先业务/池后监控。ready只表示JVM样本新鲜，未知结果不自动重试，具体预算/扩展/切换/证据见[指南](../guides/network-postgresql-config-monitor-generation.zh-CN.md)与[plan021](../../plans/plan021-配置持久数据与监控生命周期组合.md)。
## 持久数据业务与CSV启动配置（2026-11-01）

network.handler-postgresql-config-v1只接受规范显式蓝图、CSV schema、来源和绑定。TCP/WS/双传输共享GameConfig和PG API；完整配置校验后才取得数据资源、调用BiFunction业务工厂与监听，重启重载配置但保留数据。监控资源不启用，未知结果不自动重试。具体预算、切换和验证见[指南](../guides/network-postgresql-config-generation.zh-CN.md)及[plan020](../../plans/plan020-持久数据业务与CSV启动配置组合.md)。

## 持久数据业务与JVM监控（2026-11-01）

network.handler-postgresql-monitor-v1仅接受规范显式蓝图、schema、来源与绑定；TCP/WS/双传输共享PG API/池并启动认证JVM监控。监控ready只表示JVM样本新鲜，不反映数据库可用；数据库错误/恢复由真实业务查询确认，无自动写重试。工厂、预算、统一回滚/关闭和再生成保护见[指南](../guides/network-postgresql-monitor-generation.zh-CN.md)及[plan019](../../plans/plan019-持久数据业务与JVM监控组合.md)。

## 业务网络与PostgreSQL文档（2026-11-01）

显式network.handler-postgresql-data-v1接受TCP/WS/双传输，完整规范蓝图、绑定/来源精确匹配。固定documents/postgresql-v1，运行时外部PG配置、唯一8连接池、实际初始化后监听；64在途受管IO共享API，先排空后关闭池。默认请求2048字节，协议文本仍4096；CRUD/CAS/最后操作回放/墓碑及持久恢复复用原契约。未知结果不自动重试。使用、迁移、quality与真实证据见[指南](../guides/network-postgresql-data-generation.zh-CN.md)和[plan018](../../plans/plan018-业务网络与PostgreSQL文档组合.md)。

## 业务网络与有界内存文档（2026-11-01）

显式 `network.handler-memory-data-v1` 接受TCP、WebSocket或双传输；严格规范蓝图、绑定/来源及完整契约匹配后生成。单域documents、1000条含墓碑记录、2048字节信封；数据和用户工厂成功后才监听，所有连接共享同一API。既有910001文本字段承载JSON请求，复用单文档CAS/最后操作回放/墓碑与WRITE_UNKNOWN，重启丢失。用户文件保护、quality、生命周期和具体证据见[指南](../guides/network-memory-data-generation.zh-CN.md)及[迁移](../migrations/20261101-network-memory-data-composition.zh-CN.md)。不开放额外能力或外部provider混装。

## CSV配置引用重导入（2026-10-31）

独立CSV、CSV＋监控、配置运维的需求构建器按ID排序无序`configSetRefs`。规范蓝图导出的schema无修改重导入保持设计与实际生成文件稳定；旧引用顺序仍准入，重复、缺失或未知引用继续阻断。字段/CSV列/record参数和操作步骤保留顺序，不做全局字符串列表排序，不自动改写已导入旧蓝图或绕过来源绑定编辑限制。见[迁移](../migrations/20261031-config-reference-roundtrip.zh-CN.md)及[验证](../../plans/plan013-CSV配置引用重导入稳定性.md)。

## 认证 Kafka 查询与 JVM 监控（2026-10-31）

`rpc.kafka-query-monitor-v1` 是显式精确组合；来源包含已审查 RPC 和监控闭包，默认角色分别使用同一组合根，回环监控凭据和 RPC 安全材料从外部读取。旧独立需求混合继续拒绝。生命周期、ready 语义、迁移及证据见[组合迁移](../migrations/20261031-rpc-monitor-composition.zh-CN.md)和 [plan010](../../plans/plan010-认证RPC查询与JVM监控组合.md)。

## 有主资源双组合（2026-10-28）

ownership.kafka-static-v1 / ownership.kafka-nacos-v1 仅接受独立、已确认的有主资源需求，owner 为 role.owned-state，完整 failurePolicy 和七类验收不可弱化。未知配置、额外业务/架构/绑定、被改的生成路径及来源摘要均写前拒绝。Blueprint schema 不变。

来源闭包包含 ownership、RPC 桥接、PostgreSQL、Kafka、受管启动；只有 Nacos 组合包含 discovery 适配。输出独立 POM、OwnerStateMain、契约测试、设计资料、来源/归属和 ownership-implementation 报告，复用 quality 与 SafeProjectWriter，不依赖原仓库制品。凭据通过 ZERO_OWNER_CONFIG_FILE 的外部文件接入。

用户新增 Java 文件保留，受管文件手改阻断；绑定后的蓝图可在同源码快照重新生成。写命令严格提交后回执，接收检查不能替代事务 fence，超时不证明未提交。详情见[指南](../guides/owner-state-generation.zh-CN.md)和[迁移](../migrations/20261028-owner-routing-generation.zh-CN.md)。


## 2026-10-28 账号/房间四种能力装配

账号/房间基础由同一组合计划派生，启动 CSV 与 JVM 监控独立启停。合法矩阵为
`account-room-core-v1`、`account-room-config-v1`、`account-room-monitor-v1`、
`account-room-config-monitor-v1`。关闭项不输出专属文件，不取得其运行资源或凭据；
源码传递依赖按真实引用保留。变更选择前验证原设计，变化后重新审查来源绑定，
再生成按 ownership 清理旧能力文件并保留用户扩展。下方带日期的“两组合”记录为
历史切片；精确默认值、生命周期及迁移见[本轮说明](../migrations/20261028-blueprint-account-room-assembly.zh-CN.md)。

2026-10-28 设计资料交付补全：全部现有运行 profile 交付生成时目录快照。
七类原缺失输出与数据域复用同一设计资料贡献；共享仓库入口复用既有 codec
集合顺序，首次/重新导入生成的全部文件保持一致。固定验收和配置引用允许
集合重排，重复、缺失、内容变化与来源漂移仍拒绝；案例内部顺序不放宽。
生成支持范围与 schema 不变，见[迁移和验证入口](../migrations/20261028-generation-design-delivery.zh-CN.md)。

2026-10-28 蓝图往返补全：四种通用数据域（含 HTTP）交付 `blueprint.json` 与目录快照，
全部资料进入现有 ownership。运行生成可复用与本次真实来源和既有绑定规则完全一致的
已保存快照，差异在写盘前拒绝；账号/房间组合不会因验收集合合法排序被误阻断。
无新 schema、profile 或运行时契约，见[迁移](../migrations/20261028-generation-blueprint-roundtrip.zh-CN.md)。

2026-10-28 输出完整性续补：plan-only 必须完整交付本次计划中的非空资料并保留来源/需求归属；阻塞设计仍可导出。运行与资料包共用的 writer 在创建目录前拒绝大小写路径别名、文件/目录冲突及保留元数据目录。ownership 解析和只读验收共用校验，缺失/空清单不能作为“完整”证据；见[迁移说明](../migrations/20261028-generation-output-integrity.zh-CN.md)。

2026-10-28 既有链路补全：运行 renderer 的项目 ID 必须与蓝图一致，输出路径唯一，`CompositionPlan.bindings[].generatedFiles` 每项都须存在且非空；失败发生在 writer 前。钱包投递绑定指向实际 vendor 文件。通用数据域不再忽略未覆盖业务、额外架构、选择或配置，不能将 plan 域生成为 runtime，也不能把多个外部存储组件压成同一连接。被阻断设计仍可完整导出 plan-only；见[0.x 迁移与验证](../migrations/20261028-generation-pipeline-completion.zh-CN.md)。

gm.maintenance-local-v1采用固定schema/owner/契约和真实源码闭包，Flutter/CLI共享准入，额外架构和profile组合拒绝。独立构建、HTTP/进程和失败路径验收见[记录](../../tasks/archive/20261024-gm-generation/VERIFY.md)。

2026-10-23 已启用源码随工程交付：当前工作树的受控模块闭包、许可证、原始 POM、固定外部依赖和文件摘要进入输出；桌面生成先选来源再选目录。生成门禁、迁移和当前固定 profile 的具体边界见 [迁移说明](../migrations/20261023-repository-backed-generation.zh-CN.md) 及数据域迁移说明。账号配方生成独立登录/游戏进程；数据域 profile 验证必须使用对应真实 PostgreSQL/Mongo 环境，不以文件存在宣称可运行。

工具实现方向已确认为完整 Flutter/Dart：规划、校验、渲染、文件生成均在工具内完成，JDK/Maven 仅用于输出工程任务。前置选项与接口见[选型目录](options/README.md)。

需求与生成之间必须经过[组合层设计](../planning/prototype-builder-composition-architecture.zh-CN.md)定义的需求图、架构蓝图、装配图、能力契约和生成计划。provider、模块、制品来源和部署节点分开记录；缺少实现时生成缺口，不以文件存在或模块数量代替能力交付。

状态：这是新工具的总体交付契约，仍不是覆盖全部目录的完整生成器契约。P1–P3 的纯 Dart 模型/组合/Flutter 工作台已实现；2026-10-20 起，`CAP.ROOM_LIFECYCLE` 与本地 guest/session + 房间组合 profile 具备独立生成和仓库外验收证据。其它能力和 provider 仍按批次实现，当前模板产物和参数仍以[脚手架说明](../scaffold-templates.zh-CN.md)为准。

## 当前运行输出范围（2026-11-01 工作树核对）

当前工作树注册36个运行profile；主生成链与精确组合专项共同核对支持范围，两个owner profile另有专项测试。当前[维护源码候选](../releases/20261031-candidate24-maintenance.zh-CN.md)包含24个profile及plan011–014工具修复；旧23/24个profile归档保留原时点。数据HTTP变体和网络传输组合不增加profile数量。下面的“quality有”仅表示生成POM具备该门禁；实际通过范围仍以证据为准。没有quality的工程不能通过给Maven追加 `-Pquality` 获得相同检查。

共享 `quality` profile 在测试前清理上一次的 `target/jacoco.exec`，使用工程相对路径启动 JaCoCo。测试后须有本次数据才运行报告和原覆盖率检查。单独使用 `mvn test` 可执行普通测试。 [0.x 迁移与验证](../migrations/20261105-demand-driven-architecture.zh-CN.md)

Flutter在 `app/lib/main.dart` 调用已接入的能力应用用例，也可导入蓝图；组合审查展示共享 `GenerationReadinessUseCase`。钱包没有专用添加按钮，不能把CLI支持写成UI快捷创建支持。下表CLI位于 `packages/prototype-infrastructure/tool/`。两种入口最终进入同一个 `RepositoryGenerationService`，先readiness，再固定来源/绑定，再选择renderer和writer。主链测试 `repository_generation_pipeline_test.dart` 使用共享应用用例并验证profile、绑定文件、来源SHA256和导出蓝图再导入；owner由 `owner_state_renderer_test.dart` 单独验证。CLI的完整参数以各脚本用法和对应指南为准。

| profile / 变体 | UI需求 / CLI文件（省略.dart） | 运行前置与闭包边界 | quality | 用户扩展 / 运行证据边界 |
| --- | --- | --- | --- | --- |
| `room-lifecycle-websocket-json-v1`、`identity-room-websocket-json-v1` | 房间/guest示例；仓库来源guest用 `run_repository_acceptance` 生成并验收，纯房间仅UI/共享服务（`run_first_batch_acceptance`是非仓库首批模板验收） | 回环WS、内存owner；guest不引入PostgreSQL/Redis | 无 | Room/会话样本；2026-10-19/20首批专项，仓库来源见[迁移](../migrations/20261023-repository-backed-generation.zh-CN.md) |
| `account-postgresql-redis-room-v1` | 账号示例；`generate_account_example` | PostgreSQL账号、Redis token、内存房间；来源还包含既有持久化闭包，不据此开放任意数据组合 | 无 | Login/PrototypeServer；账号专项，不表示房间重启恢复已接通 |
| `account-wallet-mongo-replica-set-v1`、`account-wallet-outbox-kafka-v1` | 导入已确认蓝图；`generate_wallet_example`、`generate_wallet_delivery_example` | 账号前置+Mongo副本集；仅投递变体要求Kafka；游戏Mongo实现独立模块 | 无 | 钱包/投递入口；2026-10-24业务专项；S3迁移只验钱包闭包编译，不冒充新事务验收 |
| `account-room-{core,config,monitor,config-monitor}-v1`（4个） | 账号/房间组合开关；`generate_account_room_composition` | 账号前置；按选择取得CSV/monitor；GM不隐式加入 | 有 | 用户新包/入口；2026-10-28组合与指标专项；不表示未完成的恢复专项已验 |
| `data-domain.json-crud`、`data-domain.postgresql-json-crud`、`data-domain.mongo-json-crud`、`data-domain.redis-json-crud` | 数据域runtime/provider；`generate_{json,postgresql,mongo,redis}_data_example` | 单一provider；json为内存，其他分别要求对应连接环境；通用Mongo不含游戏模块 | 仅Mongo有 | `*JsonDocumentService` / JsonDocumentService；2026-10-24 provider专项、10-30 S3真实Mongo；PostgreSQL/Redis未在S5重跑外部服务 |
| 上述4个的HTTP变体 | 数据域HTTP开关；`generate_http_data_example` | 额外选中net、安全、受管runtime/HTTP模块，外部身份文件及provider连接；内存HTTP不要求Mongo | 仅Mongo有 | DocumentHttpMain/真实HTTP测试；S3 Mongo HTTP及内存对照，不能类推其他provider质量门禁 |
| `config.csv-startup-v1` | 配置表；`generate_config_csv` | 1–16表schema、真实CSV、hot-update/log/runtime；不取得GM/监控监听 | 无 | 生成类型/不可变GameConfig；10-30 S1加载/缺文件失败 |
| `config.csv-monitor-local-v1` | 启动配置与本机监控显式选择；`generate_config_monitor` | CSV schema + MonitorSchema + 运行Bearer，无GM/审批/在线发布 | 有 | ConfigMonitorMain/config()；S8/S9独立构建、真实进程/HTTP及扩展/保护，见[指南](../guides/config-monitor-generation.zh-CN.md) |
| `monitor.jvm-local-v1` | 本机监控；`generate_monitor` | schema及运行Bearer；core/monitor/runtime，无生产第三方JAR | 无 | 独立monitor入口/资产；10-30 S1真实认证HTTP；ready只表示采样 |
| `gm.maintenance-local-v1` | GM维护；`generate_gm` | operator/reviewer、审计文件、GM/net/security/runtime；无monitor | 无 | GmMain/GmComponent；GM专项；不是完整运营后台 |
| `ops.local-v1`、`ops.config-local-v1` | 本机运维/配置运维；`generate_operations`、`generate_config_operations` | 三个互异凭据、两个监听；config变体才要求schema/CSV和配置受管域 | 有 | LocalOperationsMain / ConfigOperationsMain.configView；10-30 S1及S5新专项入口；配置发布仍依赖原契约测试/专项 |
| `network.loopback-probe-v1` | 本机网络诊断；`generate_network_probe` | TCP/WS/UDP/KCP十五种非空组合，KCP需外部TLS/身份；net/protocol/runtime闭包，不含data/player | 仅纯TCP、纯WS、TCP+WS有 | 含TCP/WS才生成GreetingService/HandlerServer；10-30 S2只验tcp/both业务样本；其他传输引用原诊断专项 |
| `network.handler-config-v1` | 业务与CSV；`generate_network_config` | TCP/WS/双传输、完整CSV schema与样例；无在线重载 | 有 | NetworkConfigMain/强类型工厂；[plan016](../../plans/plan016-业务网络与CSV启动配置组合.md)的三工程quality/18组进程及扩展保护 |
| `network.handler-monitor-v1` | 业务与JVM监控；`generate_network_monitor` | TCP/WS/双传输、MonitorSchema及运行Bearer；无数据/GM | 有 | NetworkMonitorMain/GreetingService；[plan015](../../plans/plan015-TCP与WebSocket业务监控组合.md)的三工程quality/12组进程及扩展保护 |
| `network.handler-rpc-query-config-monitor-v1` | CSV、网络RPC与监控；`generate_network_rpc_config_monitor` | TCP/WS/双传输、双schema、RPC材料/monitor token | 有，完整验收须真实Kafka | NetworkRpcConfigMonitorMain具名caller/provider；[plan025](../../plans/plan025-配置先行的异步RPC与JVM监控组合.md) |
| `network.handler-rpc-query-config-v1` | 网络RPC与CSV；`generate_network_rpc_config` | TCP/WS/双传输，CSV schema及双端外部认证配置 | 有，完整验收须真实Kafka | NetworkRpcConfigMain具名caller/provider；[plan024](../../plans/plan024-异步网络RPC与CSV启动配置组合.md) |
| `network.handler-rpc-query-monitor-v1` | 网络RPC与监控；`generate_network_rpc_monitor` | TCP/WS/双传输，监控schema、外部RPC安全材料/token | 有，生命周期须真实Kafka | NetworkRpcMonitorMain具名caller/provider；[plan023](../../plans/plan023-异步网络RPC与JVM监控组合.md) |
| `network.handler-rpc-query-v1` | 网络到认证只读查询；`generate_network_rpc_query` | TCP/WS/双传输；外部SASL_SSL/ACL/HMAC身份 | 有，生命周期需真实Kafka | NetworkRpcQueryMain/provider与caller；[plan022](../../plans/plan022-业务网络接入认证RPC只读查询.md) |
| `network.handler-postgresql-config-monitor-v1` | CSV/持久业务/监控；`generate_network_postgresql_config_monitor` | TCP/WS/双传输，CSV+监控schema、外部PG及token | 有，完整测试需PG | NetworkPostgresqlConfigMonitorMain/双参数工厂；[plan021](../../plans/plan021-配置持久数据与监控生命周期组合.md) |
| `network.handler-postgresql-config-v1` | 持久文档业务与CSV；`generate_network_postgresql_config` | TCP/WS/双传输；完整CSV schema，外部PG，无监控 | 有，完整测试需PG | NetworkPostgresqlConfigMain/配置+API工厂；[plan020](../../plans/plan020-持久数据业务与CSV启动配置组合.md) |
| `network.handler-postgresql-monitor-v1` | 持久文档业务与监控；`generate_network_postgresql_monitor` | TCP/WS/双传输；外部PG与监控Bearer，JVM ready非数据库健康 | 有，完整测试需PG | NetworkPostgresqlMonitorMain/API工厂；[plan019](../../plans/plan019-持久数据业务与JVM监控组合.md) |
| `network.handler-postgresql-data-v1` | 业务与PG文档；`generate_network_postgresql_data` | TCP/WS/双传输；单域documents，外部PG配置，重启保留 | 有，完整测试需PG | NetworkPostgresqlDataMain/API工厂；[plan018](../../plans/plan018-业务网络与PostgreSQL文档组合.md)的独立quality、真实数据库/进程及扩展保护 |
| `network.handler-mongo-data-v1` | 业务与Mongo文档；`generate_network_mongo_data` | TCP/WS/双传输；单域documents、外部URI/库名、有界client，重启保留 | 有，完整测试需Mongo | NetworkMongoDataMain/API工厂；[指南](../guides/network-mongo-data-generation.zh-CN.md)与[plan026](../../plans/plan026-prototype-builder交付候选收敛.md)分开记录三变体生成/质量/真实运行/扩展/保护及故障证据 |
| `network.handler-memory-data-v1` | 业务与内存文档；`generate_network_memory_data` | TCP/WS/双传输；单域documents、有界内存、无外部凭据；重启丢失 | 有 | NetworkMemoryDataMain/API工厂；[plan017](../../plans/plan017-业务网络与有界内存文档组合.md)的独立quality、进程、用户扩展与再生成证据 |
| `rpc.kafka-query-v1` | RPC查询；`generate_rpc_query` | 外部认证Kafka配置，两端JVM；rpc/security/runtime；无Nacos/owner/数据库 | 有 | EchoQueryService/QueryService注入；10-31 S4真实双端、断开恢复、扩展/关闭 |
| `rpc.kafka-query-monitor-v1` | 认证查询与本机监控；`generate_rpc_monitor` | 两端各自提供认证Kafka配置及监控Bearer；仅回环监控 | 有 | RpcMonitorMain与QueryService注入；两份独立工程及用户扩展真实查询、端点认证、失败回滚和关闭；见[plan010](../../plans/plan010-认证RPC查询与JVM监控组合.md) |
| `ownership.kafka-static-v1`、`ownership.kafka-nacos-v1` | 有主资源；`generate_owner_state` | Kafka+PostgreSQL fencing，nacos变体额外要求Nacos；精确资源/实例路由 | 有 | OwnerStateMain；[2026-10-28专项](../guides/owner-state-generation.zh-CN.md)，S5只核注册/来源回归，无新外部运行声明 |

精确模块、POM与文件闭包由 `repository_generation.dart` 的选择分支、各 `*_sources.dart` 和输出 `reports/repository-source.json` 确定，不按上表简写推断传递依赖。未知配置、混合业务、未消费架构及来源冲突继续写前拒绝；独立CSV+独立monitor不等于既有含GM的配置运维组合。plan-only保留缺口，不是可运行工程。

S5发现及本批验证详见 [plan005](../../plans/plan005-交付与维护闭环.md)。未修改的S1–S4运行证据仅证明原有行为；S5新增入口的通过结果单独记录，不回写历史报告。

## 独立服务端工程的含义

输出工程具有自己的构建入口、业务代码、配置、测试和运行文档。开发者在输出目录内继续开发，不需要改 zeroServer 源码，也不需要手工拼装已承诺的业务链路。

独立不等于没有库依赖。依赖必须来自明确、可获取、版本可定位的制品来源或随工程提供的必要源码；不得隐式依赖生成器工作目录、绝对路径、未声明的本机 Maven 缓存或父级 checkout。当前已验收的 JSON 内存、PostgreSQL 和 MongoDB 数据域 profile 只使用 Maven Central，并把直接/传递 JAR 摘要和 POM/父 POM 许可证来源写入验收报告；通用多 profile 公共制品交付方案仍待后续批次决策。

生成的通用服务工程可在自身目录使用 Java 21 执行 `mvn -Pquality clean verify`。空 Maven 缓存的首次构建需要能访问 Maven Central，所选在线能力的测试材料按工程 README 提供。预先解析完整依赖后，可在相同缓存上加 `-o` 重构建。R2cw 用 Maven 3.10.0、隔离 settings 与空仓库，分别实测普通本地、Actor 和 CSV 双职责在线构建、离线重构建及独立运行。见 [plan027 R2cw](../../plans/plan027-需求驱动架构与运行闭环.md#交付验证--r2cw-空白工作台到独立-maven-构建2026-11-29)。

## 输出责任

仓库生成服务在蓝图准入后、快照读取前解析来源及输出的真实目录关系；输出不能是来源根目录或其祖先，目录别名不能绕过。缺失输出从最近已存在父目录解析，断链/解析错误失败且不创建输出。writer 继续独立校验归属和链接；来源 reader 的链接限制不变。见[迁移与验证](../migrations/20261031-repository-output-boundary.zh-CN.md)。

| 产物 | 必须回答的问题 |
| --- | --- |
| 需求与规格快照 | 本次实现了哪项业务需求，采用哪些假设 |
| 实现计划与来源记录 | 为什么选择这些实现，版本/摘要和依赖从何而来 |
| 项目源码 | 已承诺业务流程如何运转，用户应在哪里修改规则 |
| 协议与调用驱动 | 如何真实触发服务端行为并观察输出 |
| 配置与启动入口 | 本地如何运行，哪些服务和参数是必需的 |
| 场景与回归测试 | 正常、非法、重复、超时等约定如何验证 |
| 验证结果 | 哪些命令实际执行、结果是什么、哪些没有验证 |
| 缺口与后续说明 | 哪些需求未满足，是否阻塞本轮目标 |

首版机器格式采用版本化 JSON。产物的具体文件名、字段和迁移规则由新工具的 schema 契约确定；不能将本页示意当作当前 CLI 已支持的选项。依赖可来自当前本地项目或远端 GitHub 模块，并预留 Maven repositories，必须记录可复现来源。

## 每项需求的交付判断

实现可来自现有运行时、参数化业务配方或新增的业务代码。没有现成模块并不意味着需求无效。计划必须保留该需求并给出实现任务，或说明当前无法交付。

仅有接口、配置草案、TODO、空 handler、模拟返回或要求用户“自己接线”，不能满足标记为本轮必须完成的行为。用户明确接受的模拟可以用于原型，但需说明模拟替代了什么，验收不得将它当作真实服务集成。

未满足的必需需求阻塞“原型验收通过”。若用户选择先导出不完整工程，必须显著标注未完成范围；导出成功不等于原型成功。已有 `PROTOTYPE`、`LIMITED`、`generationAllowed` 和任务 `SUCCEEDED` 目前表达旧工具状态，不自动具备本约定语义。

## 验收层次

| 层次 | 通过条件 | 不能据此推导 |
| --- | --- | --- |
| 计划审阅 | 需求全量有去向，关键假设和缺口已确认 | 代码已实现 |
| 文件生成 | 输出完整、冲突可诊断、业务文件所有权明确 | 编译或业务通过 |
| 工程构建 | 在输出目录解析声明依赖并通过编译/测试 | 实际通信与需求满足 |
| 场景运行 | 真实启动服务，驱动输入，检查状态/响应和退出资源 | 生产容量与可靠性 |
| 需求验收 | 本轮每条必需需求的成功/失败场景有证据 | 未覆盖游戏类型可生成 |
| 继续开发 | 修改一条业务规则并通过对应测试，不需修改框架仓库 | 任意重生成可无损覆盖 |

验收必须记录规格修订、资源版本、环境、命令、退出码和未验证范围。独立构建应在仓库外的临时目录验证，使用受控依赖来源，并排除依赖开发者缓存才成功的情况。

第一阶段之后的硬验收还必须包括生成的最小协议测试客户端：客户端从输出工程协议端口发起真实请求，检查至少一个成功、一个非法或失败和一个关闭/恢复场景。客户端测试依赖不得被错误写入生产运行时依赖。

## 后续生成与所有权

`SafeProjectWriter` 使用所有权清单区分受管文件和用户文件。每次在输出锁内核对实际内容和归属，仅对新建、内容更新、缺失恢复和移除执行文件变更。内容相同的文件原位保留。清单按自身差异更新。暂存、备份和异常回滚继续适用于实际变更，断电或强杀后的恢复沿用原边界。Profile 切换仍按各装配准入与明确的来源确认处理。 [增量写入迁移](../migrations/20261105-demand-driven-architecture.zh-CN.md#受管再生成按实际差异写入m26)

2026-10-31 回滚维护：普通文件及ownership清单安装前固定staging摘要，安装后核对目标。安装后临时读取失败可按已记录摘要安全回滚；目标有外部修改或持续不可读时仍拒绝删除并保留备份。见[迁移](../migrations/20261031-writer-read-failure-rollback.zh-CN.md)，不扩大断电或并发写入保证。

2026-10-31 阶段冲突维护：备份后核对实际移走文件与预检摘要，ownership使用首次读取的原字节摘要；安装前目标须缺失。检测到暂存/备份期间的编辑或安装前新目标时停止并回滚，恢复受阻时保留现场及备份。缺失旧受管文件仍可重建，正常输出格式保持；生成期间应停止其他写入，有限检查不构成跨进程事务。见[迁移与验证](../migrations/20261031-writer-phase-conflicts.zh-CN.md)。

## B3a 固定钱包配方（2026-10-24）

B3a 钱包 profile 注册真实运行源码闭包、协议和启动配置；仓库外输出使用 JDK21/Maven 独立构建，不继承源仓库父 POM。事务验收和真实协议验收分别记证，不能以文件生成或编译通过替代。

完整字段、API 和验证边界见 [钱包迁移契约](../migrations/20261024-wallet-ledger.zh-CN.md)。

## B3b 显式钱包投递配方（2026-10-24）

`economy.wallet.delivery` 明确绑定 `account-wallet-outbox-kafka-v1`：独立 Kafka dispatcher/非资产观察 consumer、Mongo inbox 事务、持久重试/隔离和本地审计重放；普通钱包配方不自动启动消息链。配置、来源闭包、指标/日志和 0.x 离线迁移见 [B3b 契约](../migrations/20261024-wallet-outbox-delivery.zh-CN.md)。这不是通用数据域或所有 Kafka 候选已实现的声明。

## Redis 数据域（2026-10-24）

新增 `data-domain.redis-json-crud`，单组件主存储且无 TTL，配置仅声明 ZERO_REDIS_URI。生成工程的 Maven 构建与可重复 CLI 场景分别验收；不把缺少 JUnit 源码时的 verify 成功视为 CRUD 行为证据。边界见 [Redis 迁移说明](../migrations/20261024-generic-redis-data-domain.zh-CN.md)。


## 可选服务身份 HTTP 数据域输出（2026-10-24）

四个通用数据域 profile 的可选 `zero-data-json-http` 边界采用共享 renderer；显式 HTTP 选择进入依赖图、readiness、源码闭包与文件所有权清单。生成 NIO 运行时，原 zero-net 的 linux-native profile 经精确依赖审查后排除，不隐式启用原生库。已有纯进程内输出保持不变。

生成的 HTTP 入口必须设置外部身份文件及所选持久 provider 的连接环境变量，缺失即拒绝，不能采用驱动的本机默认回退。源码快照包含网络、安全与受管执行模块；配置文件是非敏感说明，不能误当作热加载凭据。参见[HTTP 迁移说明](../migrations/20261024-data-domain-http-auth.zh-CN.md)。

## 网络诊断运行产物（2026-10-24）

新增 network.loopback-probe-v1：源码快照包含 zero-net-probe、zero-net、zero-protocol-json 和受管 runtime；不包含 data/player 模块。交付 NetworkProbeMain、README、固定 Maven 依赖、repository-source、network-implementation、blueprint 与 file-ownership。Java CLI 支持 self-test、serve 和独立 client；Maven 编译成功不能替代真实异常网络测试。范围见 [协议说明](../migrations/20261024-network-probe-generation.zh-CN.md)。

## UDP 诊断进展（2026-10-24）

UDP 已接入 network.loopback-probe-v1 的源码/CLI/报告生成，仍复用 zero-net 和 zero-net-probe 闭包。新增单报文双向预算、不可靠交付说明与统一 transport/port 装配；七种非空组合分别独立构建和运行。契约见 [UDP 说明](../migrations/20261024-network-udp-generation.zh-CN.md)。

## 四传输诊断阶段（2026-10-24）

network.loopback-probe-v1 支持 TCP/WebSocket/UDP/KCP 十五种非空组合。选择 KCP 必须使用完整资源和安全契约；外部材料只声明环境变量，不写入蓝图/来源报告。all 表示四传输，原三传输须显式列出。

## 认证 Kafka RPC 查询生成（2026-10-24）

`rpc.kafka-query-v1` 从已确认的独立查询需求生成 Java 21 provider/caller；源码闭包包含 zero-rpc-query 及生产依赖，固定 kafka-clients 4.2.0。独立 POM 不依赖仓库 SNAPSHOT 制品。

未知选项、契约弱化、混入业务/架构/配置和未审查来源必须阻断。秘密仅通过 ZERO_RPC_CONFIG_FILE 指向外部受限文件，生成物保留源码/POM/hash/ownership 证据。见 [0.x 契约](../migrations/20261024-rpc-query-generation.zh-CN.md)。

2026-10-31：该 profile 生成独立 `EchoQueryService` 与注入入口，共享 quality 和 snapshot 冲突验证；业务通过 QueryService 扩展，不自行装配 broker/线程。provider 真实在途至完成才释放，关闭有界排空；RPC→TCP→RPC 切换移除未选源码和 Kafka 依赖，用户文件保留。两份独立输出的真实双 JVM、错误/关闭与继续开发证据见 [plan004](../../plans/plan004-多服务调用与来源装配.md)，旧绑定来源的升级步骤见[迁移](../migrations/20261031-service-query-assembly.zh-CN.md)。

S6提供仓库内RPC专项准备/运行CLI，显式新目录、只读外部配置和受控pause目标，可重现双端用户扩展、真实未知结果、断开恢复与失败/取消报告。未提供的负向/故障场景保持未执行，quality/缓存另行记证；没有自动改证书或更新账户。新输出的受管文件与S4逐字节一致，不改变此profile运行语义。见[S6迁移](../migrations/20261031-rpc-acceptance-entry.zh-CN.md)与 [plan006](../../plans/plan006-认证RPC专项验收入口复用.md)。

S7 RPC组合根增加SLF4J API/simple 1.7.36运行依赖及受管simplelogger.properties，默认WARN/stderr；来源10模块不变，生成层依赖另记rpc-implementation。第三方日志不提供框架TraceId，业务错误码仍由原CLI输出。生成/切换/冲突和原始输出安全边界见[S7迁移](../migrations/20261031-rpc-diagnostic-logging.zh-CN.md)与 [plan007](../../plans/plan007-RPC第三方诊断日志交付.md)；S6受管文件相同结论只针对S6时点。

## CSV 配置启动集合（2026-10-24）

`config.csv-startup-v1` 接受已确认的独立配置读取需求及 1–16 个显式 schema configSet；按表生成 Java record、typed decoder、不可变主键快照和全集合入口。所有表和同包标量引用校验成功后才能向业务返回，失败退出，CSV 修改后重启生效。未知属性、profile 混合、名称/路径碰撞及预算超限在对应生成或读取边界拒绝。

输出包含 `config-schema.json`、示例 CSV、JUnit、POM、README、`reports/config-manifest.json`、`reports/repository-source.json`、`reports/file-ownership.json` 和绑定后的蓝图。schema 摘要基于规范输出 UTF-8 字节，来源报告含每文件及整体 SHA-256；运行时清单编译进 Java，不重新解释输入 schema。供应源码和所有权须可追溯到配置需求，重生成保护用户改动。

独立新空缓存构建、离线构建和真实启动/失败/最大组合分别记证。本 profile 为本地配置加载，验收使用真实 CSV 及 Java 进程，无网络协议端点；不以其代替其他 profile 的协议客户端验收。完整规则见 [指南](../guides/csv-config-generation.zh-CN.md)，证据见 [VERIFY](../../tasks/archive/20261024-config-csv-generation/VERIFY.md)。

## 本机 JVM 监控（2026-10-24）

`monitor.jvm-local-v1` 仅接受固定 confirmed 需求、stateless owner、observability component、三键规范化schema及六种验收；未知原始JSON字段、对象/引用/绑定或混合profile写前阻断。源码闭包core/monitor/runtime/runtime-bootstrap，独立POM、Java入口/HTTP测试、schema、Prometheus配置/四规则/fixture、六面板及来源/所有权报告一并输出。凭据只在运行环境，不进入生成器。

独立空缓存在线/离线构建和真实抓取为验收条件；文本默认lint命名建议与解析结果分别记证，Grafana未实例导入不等于部署完成。操作见[指南](../guides/monitor-generation.zh-CN.md)，精确生成/API变化见[迁移](../migrations/20261024-monitor-generation.zh-CN.md)。


## ops.local-v1 固定组合（2026-10-25）

显式组合需求 ops.local，owner role.ops-local，两个 component ops.local.gm / ops.local.monitor 保存各自子配置，provider repository.zero-ops.local、contract contract.ops.local、template ops.local-v1，承载模块 zero-gm-rest。Flutter 与专用 CLI 共用严格准入，不自动合并旧蓝图。共享 GmComponent 与 MonitorService；唯一入口 LocalOperationsMain，两个回环认证监听，维护 probe 和采样 ready 语义独立。

本轮完成组合真实进程、Prometheus 抓取/规则、Grafana 实例导入读回；后续任意 profile 组合、远程、持久化与部署仍延后。见[指南](../guides/local-operations-generation.zh-CN.md)和[迁移](../migrations/20261025-local-operations-composition.zh-CN.md)。

## 配置运维组合（2026-10-25）

ops.config-local-v1 固定需求和双schema已接入：完整候选、精确审批、维护ON发布、单在途/单候选/256状态、认证结果查询与重启revision=1。旧配方不隐式合并，来源/文件/依赖冲突写前拒绝。

详见[配置运维指南](../guides/config-operations-generation.zh-CN.md)与[历史运行验证](../../tasks/archive/20261025-config-live-operations/VERIFY.md)。

## 两个运维组合的工程质量门禁（2026-10-26）

`ops.local-v1` 与 `ops.config-local-v1` 的生成 POM 显式提供 `quality` profile。普通 `mvn clean verify` 仍是编译/JUnit 流程，并包含本批新增 GM 契约用例；交付运行 `mvn -Pquality clean verify`，执行固定版本 Checkstyle、PMD EmptyCatchBlock（含测试源码）、SpotBugs High（主类，threshold/failThreshold 均为 High）和 JaCoCo。质量文件属于生成文件，路径为 `config/checkstyle/zero-checkstyle.xml`、`config/pmd/zero-pmd-ruleset.xml`，不依赖仓库父 POM。

JaCoCo 报告全部 vendored 与生成源码；check execution 以 `group/zn/zero/prototype/**/*.class` 筛选输入，在 BUNDLE 聚合 LINE ≥60%、BRANCH ≥50%。rule-level includes 匹配工程名而非包，不作为包过滤。配置热更业务只读取 schema 指定 CSV，质量配置子目录不参与加载。其他独立 profile 未在本批自动接入此门禁。

[0.x 迁移](../migrations/20261026-operations-generated-quality.zh-CN.md)记录输出与验证范围；当前证据见[本批 VERIFY](../../tasks/active/20261026-operations-quality-baseline/VERIFY.md)。


## 2026-10-28 两个账号/房间组合交付增量

产物包含第三方诊断日志绑定及 properties、依赖清单的 runtimeDependencies、manifest 的 diagnosticLogging，以及内部 ShutdownActions 和测试专用 CompositionProcessProbe。后者只用于组合根启动/关闭验收，不是远程协议入口。来源、冲突和唯一 owner 规则不变；其他 profile 不继承本增量。

组合根只能启动一次，启动失败与显式关闭均尝试回收全部资源，重复关闭安全，关闭后实例不可重启。真实验收报告在资源关闭成功后写入，不以强杀替代自然退出证据。迁移与限制见[交付补全](../migrations/20261028-account-room-generation-completion.zh-CN.md)。


## 账号/房间游戏接入指标（2026-10-28）

仅 account-room-monitor-v1 与 account-room-config-monitor-v1 显式装配 GameIngressMetrics → ServerEndpoint/GameMonitor；无蓝图新字段，无新增执行器或 HTTP 监听。ServerEndpoint 默认构造器用于登录且禁用计数；其余 profile 不自动启用。

固定三个 metric family / 六条 series：connections、requests_in_flight、requests_total{outcome=success/error/busy/invalid}，只计解码文本请求。空 stage/响应及处理异常统一为 error，并确保一次完成；断连不冒充完成。附加快照失败保留 JVM 并显式诊断，/ready 语义不变。身份契约、运行画像、生成 manifest 复用同一份 ingress 声明；gaps 保留 room, asset and settlement metrics。

生成受管文件包括指标实现、真实线缆测试及新增面板，沿用唯一 owner、手改拒绝覆盖、缺失补回和 profile 切换清理。迁移及详细计数口径见 [游戏接入指标](../migrations/20261028-account-room-ingress-metrics.zh-CN.md)。


### S1 配置与监控内部装配（2026-10-30）

独立配置、独立监控与配置在线运维复用内部基础来源声明及能力文件贡献；现有 CompositionPlan、应用层就绪规则和 ProjectRendererPort 继续作为 UI/CLI 与生成链入口。不新增 schema、profile 或隐式组合。文件贡献只生成类型、加载器、样例、测试或监控资产，资源由各入口组合根创建、回滚和关闭。独立 CSV + 独立监控直接混装继续拒绝；本批组合验收指既有 ops.config-local-v1，包含原 GM 审批契约。独立 renderer 也拒绝重复来源模块/文件及依赖漂移。切换能力后失选能力文件移除，用户文件保留；允许留下空目录。


### S2 TCP/WebSocket 业务扩展示例（2026-10-30）

`network.loopback-probe-v1` 的原诊断需求、准入、协议900001/900002及NetworkProbeMain保持。选择TCP或WS时额外交付独立的 `handler/HandlerServer` 组合根、`GreetingService` 扩展、协议/handler和真实网络测试；只有UDP/KCP时不交付该样例。业务样例只启动所选TCP/WS，与诊断主入口分开运行。它不是任意业务需求或公网接入的准入承诺。

样例固定loopback与端口0；WS路径 `/business`；业务协议910001、version1、flags0、无扩展，payload为大端8字节关联号和严格UTF8文本，输入/输出文本各最多4096字节。非法帧、超预算或业务异常关闭该连接，不重试。用户在独立包实现 `GreetingService` 并注入组合根，无需创建执行器；一次调用无业务副作用/持久状态保证，不把未知结果等同未执行。

1个IO owner（1接入/2工作线程）、1个受管业务执行域和共享64个在途名额服务所有选定连接/传输；提交前准入并保持到异步结果实际完成，调用者取消信号不提前释放预算。关闭停止新准入、最多等3秒业务，再反向关闭监听/IO/执行域并聚合失败、保留中断。3秒不是完整进程硬退出期限；已完成业务响应可能在连接关闭时未送达。无全局连接配额/空闲期限/认证/TLS/生产SLO承诺。

纯TCP/WS工程复用标准quality门禁（Checkstyle/PMD/SpotBugs/JaCoCo原阈值）。混合UDP/KCP保持原profile质量范围；未知组合继续写前阻断。来源重复模块/文件和外部依赖冲突统一拒绝；切换移除失选样例/测试/quality文件，保留用户文件，受管改动拒绝覆盖。迁移与证据见 [S2说明](../migrations/20261030-managed-handler-generation.zh-CN.md)。


### S3 中立Mongo来源与provider验收（2026-10-30）

通用Mongo只包含core/protocol/data/json/mongo与driver，不以排除wallet源码实现“通用”闭包。业务Mongo实现由zero-game-persistence-mongo独立供给，仅wallet明确选择时装配，原Java包/API与数据库格式保持。provider与HTTP选择共用现有DataDomainGenerationResolver、来源loader和writer；切换移除失选的provider/HTTP/测试/quality文件，用户扩展保留，受管修改拒绝覆盖。

Mongo进程内与HTTP产物提供真实provider测试及标准quality，要求外部URI/库与必要HTTP凭据；独立service创建client前拒绝缺失配置，不采用框架默认本机库，仍保留原延迟连接和操作失败语义。未选Mongo的内存HTTP不索取Mongo资源。HTTP关闭保留首个错误与中断cause，聚合后续清理失败。来源manifest外部依赖与POM同一严格去重/冲突规则。快照摘要漂移仍拒绝，迁移须显式审阅重新绑定，见[S3说明](../migrations/20261030-neutral-mongo-assembly.zh-CN.md)。

## S8 启动CSV与JVM监控精确组合（2026-10-31）

支持显式 `config.csv-monitor-local-v1`，唯一组合需求，独立CSV/monitor与含GM组合保持。旧两需求直接混合仍拒绝，额外能力/未知设计/冲突绑定写前阻断。组合通过config()/start()/close()装配，先配置后监听；ready仅表示配置加载与采样新鲜。新增quality复用原阈值，独立CSV/monitor仍无quality。来源闭包、资源与切换/保护详见[指南](../guides/config-monitor-generation.zh-CN.md)，证据见[plan008](../../plans/plan008-CSV启动配置与JVM监控无GM组合.md)。

## 基础能力可复用验收（2026-10-31）

独立CSV/monitor/无GM组合提供run_foundation_acceptance专项；读取既有ownership和蓝图，真实运行但不构建或改写工程，明确报告退出码、超时/取消/未执行。当前24个profile的来源/绑定/资料和往返由主pipeline22个加owner专项2个覆盖；这不代表24个profile都在本轮重跑真实外部服务。见[指南](../guides/foundation-acceptance.zh-CN.md)及[当前候选范围](../releases/20261031-candidate24-maintenance.zh-CN.md)。


### TCP/WebSocket业务与JVM监控组合（2026-10-31）

新增显式 `network.handler-monitor-v1`，支持TCP、WebSocket或二者；完整规范蓝图、唯一绑定/来源及契约匹配后才写盘。旧独立网络与监控需求直接混装继续拒绝，不清空其他设计。统一组合根复用GreetingService/HandlerServer，先校验全部输入，再启监控/业务，失败回滚、逆序关闭；ready仅表示JVM样本新鲜。未选传输不监听，闭包不引入诊断/KCP、RPC、数据或GM。来源、文件贡献、quality及安全writer复用既有边界；切换/用户文件保护与验收见[指南](../guides/network-monitor-generation.zh-CN.md)和[迁移](../migrations/20261031-network-monitor-composition.zh-CN.md)。

## 业务网络与CSV启动配置组合（2026-11-01）

显式 `network.handler-config-v1` 支持TCP、WebSocket或二者；规范需求、schema、所选传输、唯一绑定/来源须完整匹配。旧混合设计和额外能力在写盘前拒绝。先校验参数、完整加载并校验所有CSV表，再一次调用 `Function<GameConfig, GreetingService>`，最后取得监听。配置为进程期不可变快照；工厂与用户业务资源的所有权不转移。配置/工厂失败不创建网络资源，绑定失败回滚，关闭复用HandlerServer的预算和中断/失败语义。

来源使用既有配置与网络闭包，zero-log/monitor仅为源码依赖，不创建监控监听/凭据或采样任务。生成器复用配置/handler文件贡献、网络POM、quality和安全writer，单传输不会取得失选监听。CLI/schema预算为256KiB，沿用严格CSV规则；蓝图往返、能力切换和用户文件保护见[指南](../guides/network-config-generation.zh-CN.md)及[迁移](../migrations/20261101-network-config-composition.zh-CN.md)。

## 显式服务调用声明（2026-11-07 C06-B）

服务设计可在既有links中声明kind=serviceCall、sourceRef、targetRef、transport=inProcess和operations，配置/准入规则及0.x迁移见本轮迁移M04-C06-B。UI与CLI共享同一ServiceCallPlan。允许操作是业务Service契约的白名单，不生成具体游戏规则；固定目标负责状态，调用方只得到有界独立响应。生成根将可信主体、原期限、实际预算和关闭责任接到目标业务，不要求用户手工装配执行器。reports/service-assembly.json列出每条调用的状态owner、进程和预算；报告存在不是实际运行通过，验收证据单列。

移动到不同进程或选择其他传输时保留原声明并阻断，不能当成已经接通跨进程能力。无调用不生成路由资源。同进程有限独立运行证据见plan027/M04/service-links，整轮及跨进程验收仍未完成。

C06-C实施中：服务调用的transport/semantics是独立稳定字段；原inProcess且未写semantics的蓝图继续表示既有同进程行为，不推断操作是否只读。编辑及报告使用同一枚举名称元数据。跨进程Kafka声明当前仅可保存，实际装配未完成，UI/CLI共同阻断生成；详见本轮迁移“操作语义与可信委托前置”，不能把建模状态当运行能力。

### 自定义只读服务Kafka装配增量（2026-11-07）

已声明不同进程的serviceCall在readOnly、目标无声明权威状态时，使用ServiceRemoteRuntime组合zero-rpc-kafka；不是旧固定Query profile。十二项共享RPC预算、显式服务身份与六键部署材料、固定主题/操作、可信主体委托、原期限、实际在途与唯一资源owner随生成落地。无房间、内部目标无需TCP/WebSocket监听；没有选中链路则不创建Kafka资源。写/owner仍为本轮待完成装配，不能静默轮询权威状态或回退内存。

报告明确stateOwner为空的无状态远程路由、固定processOwner、请求主题/消费组/reply前缀和材料键；trace仅为关联传播。外部测试必须提供-Dservice.test.settingsFile所指受保护配置，缺前置失败，不以模拟替代。新组合CLI独立工程质量/双JVM/再生已取证，桌面与完整门禁按当前plan记录，不将文件生成当运行验收。迁移与准确证据见docs/migrations/20261105-demand-driven-architecture.zh-CN.md末段和M04/service-links/generated-wiring。
