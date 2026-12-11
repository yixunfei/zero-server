# prototype-builder 交付收敛的 0.x 迁移

2026-11-01，0.1.2-SNAPSHOT，未发布，productionReady=false。实施和最终验收状态以 [plan026](../../plans/plan026-prototype-builder交付候选收敛.md) 为准；本文记录调用方影响，不代表候选已交付。

## 蓝图持久化安全

`BlueprintCodec.encode/decode` 共用持久化检查，普通草稿保存、JSON导入导出及运行工程蓝图均遵守同一边界。此前导入可绕过的 `ConfigValue.sensitive/value`、密码/token/API key/private key等秘密槽位、内嵌URL凭据和来源本机绝对路径会在落盘前拒绝。错误只说明结构位置，不回显被拒绝值。

已有非法蓝图不自动改写或覆盖。先备份原文件，将秘密移至工程外受限配置，通过已有 `credentialRef` / `secretRef` 或 `source=env:变量名` 表达引用，敏感配置的 `value` 留空，再重新导入。环境变量名称和引用是设计资料，真实口令不进入蓝图。合法策略字段（如密码哈希方案、token TTL）继续是普通配置。

plan-only 仍允许保留缺口和未完成设计；敏感配置先按原规则脱敏，再通过共享持久化校验。资料导出不表示运行实现已完成。schema主版本、正常JSON格式和运行数据格式不变。

## Mongo 有界工厂及来源漂移

新增 `MongoDataAdapter.createBoundedClient(settings, timeout, maxConnections)`，供通用业务网络绑定使用。原 `createClient` 两个入口行为保持。新入口对每服务端池、并行建连、等待、选择/连接/socket及操作总期限施加显式预算，关闭driver自动读写重试，拒绝不确认写；认证、TLS、拓扑及确认写等级由原连接配置保留。资源所有权仍归取得client的组合根。

`zero-data-mongo` vendor源码改变会影响通用Mongo进程内/HTTP、钱包/投递及新网络Mongo的来源摘要。已有已绑定蓝图继续拒绝来源漂移；不能只替换摘要绕过审查。应保留旧工具/工程，审阅本轮vendor差异和来源清单，在新目录用原需求显式重新绑定并生成，按对应provider实际验收后再迁移用户扩展。原数据库信封格式、CAS、最后操作回放和墓碑未迁移。

新显式业务网络/Mongo组合不自动转换原数据域或PostgreSQL组合，不开放任意混装。用户工厂借用 `JsonDocumentApi`，不得关闭它、创建自己的中间件客户端或重试未知写入。使用命令与失败语义见[指南](../guides/network-mongo-data-generation.zh-CN.md)；实现、生成、独立构建和实际运行分别验收。

## 数据入口的期限、参数和 HTTP 扩展

新增 `PostgresqlPool.createBounded(settings, maximumConnections, timeout)`；原 `create` 保持。新工厂限制池容量为 1..1024、期限为 1 秒至 Integer.MAX_VALUE 毫秒，保持 URL 中更短期限、认证、TLS 和 schema；connect/login/socket/query/cancel 为原生秒期限，向下取整且至少一秒，TLS/GSS 握手为毫秒期限。它们分别限制各阶段，不是多条 SQL 的总事务期限。生成的数据服务采用有界池；Redis 生成服务使用明确的 8 连接池、借用和 IO 期限，保留认证、TLS 和数据库选择，不增加隐式重试。

`DataExample` 不再把未知参数当作写入命令；非法参数和 HTTP 非法端口在取得 storage 前拒绝。调用自动化应使用生成 README 列出的命令，检查非零退出，不能依赖错误参数产生默认写入。

四种数据域 HTTP 工程新增 `DocumentHttpServer.open(port, factory)`，其中 factory 类型为 `UnaryOperator<Function<String,String>>`，在监听前借用文档 API 并返回线程安全业务函数。原 `open(port)` 保持默认行为。业务函数仍受身份、期限和在途预算控制，不取得客户端、执行器或 storage 的所有权；工厂失败回滚已取得资源。用户文件放在独立业务包，使用该入口替换规则。

HTTP 响应现在必须是单个合法 JSON 对象，UTF-8 不超过 64KiB、深度不超过 32，拒绝重复属性和非法 Unicode；`ok` 必须为 JSON boolean，失败结果的 `errorCode` 必须为字符串。非法业务响应不再透传：读返回 500/INTERNAL，写返回 503/WRITE_UNKNOWN，均不重发。已有自定义函数应先修正输出并验证成功、拒绝和未知结果路径。默认合法响应格式、存储信封、CAS 与幂等数据格式不变。

## 房间、身份与账户工程的真实进程入口

房间与 guest 工程支持端口 0，并输出实际监听端口；stdin EOF、Enter 或进程关闭钩子按 owner 顺序排空和关闭。账户七家族的 `LoginServer` / `PrototypeServer` 也采用同一进程生命周期边界，增加 `LOGIN_SERVER_READY port=...` / `GAME_SERVER_READY port=...` 与对应 `_CLOSED` 标记。此前 EOF 后仍存活的行为已修复；通过 stdin 管理进程的脚本须在预期服务存活期间保持管道打开，关闭后检查自然退出和端口释放。参数、端口和所需监控参数先校验，启动中失败回滚；关闭失败返回非零，不能仅凭 ready 标记认定结束成功。

`PrototypeServer.profiles()` / `settlements()` 提供借用的 provider 中立持久门面，钱包两家族另有 `wallet()`。只能在 server 已启动且未关闭时取得和使用；资源、线程池、客户端由组合根持有。业务 Service 可接收这些接口实现规则，不需要复制 main 或组装数据库客户端。账户 principal、服务端解析的玩家 UID 和客户端输入须区分，客户端不能指定授权身份。

基础三家族补齐固定 SLF4J 1.7.36 runtime 绑定、`simplelogger.properties` 与诊断声明；四个组合原有日志绑定保持。投递工程抑制 Kafka 配置 dump，保留必要诊断。已有自行增加绑定的工程迁移时只保留一个兼容绑定，检查实际日志实现，不能接受 NOP 或把配置/凭据输出到普通日志。

账户房间推送修复两项身份错误：持久结算后继续保存原 token，绑定分别保存账号 principal 与持久玩家 UID，推送校验按 principal 对照。协议消息名称和服务端 UID 含义保持；正常 start/finish 现在能向两端真实推送。`room.stateChanged` 没有 requestId，客户端应与请求响应分开处理；每次推送重验 token，撤销凭据的连接收到明确身份错误，不再收到状态。客户端不得把异步错误当作某个未匹配请求的成功/失败，也不得忽略它并继续使用旧授权。

## 正式验收入口与进程适配器

当前可执行命令、严格settings与外部材料字段统一见[正式验收指南](../guides/prototype-acceptance.zh-CN.md)。其中诊断、账号/钱包与投递使用各自的配置和默认/受控边界；不存在所有runner共用的controlled开关。

账户和钱包的推荐用法改为在 infrastructure 包执行 `dart run tool/run_account_acceptance.dart --settings <绝对settings.json> <全新外部证据目录>`，或同参数调用 `run_wallet_acceptance.dart`。settings 只包含工程/外部环境文件/可选 classpath 与精确故障文件的引用，不保存秘密。旧位置参数仍使用继承环境并生成唯一外部证据目录；旧 `ZERO_ACCEPTANCE_COMPOSE` stop/up 用法明确拒绝，应改成完整容器 ID、Docker context、Compose project/service 均匹配的故障声明。只对声明且正在运行的本任务 Redis 做 pause，并在 finally 核对恢复。

验收只读工程 ownership、蓝图、来源及依赖，拒绝受管修改、来源漂移、链接和不安全输出位置；工具自有 fixture 不覆盖用户工程文件。子进程按选中角色过滤 `ZERO_*` 和 Java 注入选项；未选择的 provider 不读取其秘密。报告记录命令、工作目录、PID、退出码、摘要、失败和未执行阶段，不复制业务载荷、口令或身份 token。outbox profile 另要求稳定的 `ZERO_OUTBOX_SOURCE_ID`，普通账户/钱包不需要它。

`ManagedProcess` 的完成条件现在包含 OS 退出及 stdout/stderr 流尾排空；输出超过预算、流尾不完整、观察器失败或关闭失败均为明确失败，OS 退出 0 不能覆盖这些结果。调用方不得把 `dispose` 当作强制终止，应先使用该 profile 的排空/关闭入口，再核对物理进程和端口。

## 草稿恢复与标识（本任务实施项）

现有 `new-game.json` 等有效草稿原地保留，不自动重命名或删除。新项目使用独立且在该项目生命周期内稳定的ID；名称变更不改变ID，打开或导入后保留原ID，保存更新同一草稿。显式打开草稿时保护当前设计，读取错误/损坏文件不会替换当前蓝图。历史残留备份不被普通保存清理。

这改变新建项目的默认ID，调用方不得依赖所有桌面项目均为 `new-game`；应读取实际 `project.id`。未选择的草稿和旧交付候选不变。存储回滚会核对 rename 的实际结果；操作已生效但返回错误时保留可恢复原件，不凭异常类型猜测文件仍在原处。具体UI/存储及最终包的验收状态见主plan，不把本文当最终完成声明。

## 精确差异与迁移操作

账号七家族的持久`room.finish`已改为提交前准入：与普通房间命令共享claimed玩家、连接不可变身份、命令类型与容量判断，持久IO期间计入既有幂等预算；Mongo确认后应用原已准入命令，不再因预算或身份被二次拒绝。组合房间在提交期间暂存其既有成员的断连，提交/失败处理后再在同一owner处理，避免出现“已持久化但返回对手重连拒绝”。不同命令类型复用旧`commandId`返回原有`COMMAND_ID_REUSED`，不再错误重放其他类型响应。没有新增客户端权限、线程池或持久数据格式；用户应保留原`matchId`查询未知结果，不重发新结算意图。最终匹配源码与真实负向验收以主plan的F26为准。

`RoomOwner`借用专用单线程、`AbortPolicy`执行器。已准入持久操作的续段使用同一owner线程，最多1024个排队或执行中的续段、至多一个唤醒包络；不再因普通队列已满而丢弃确认后的收尾。关闭控制槽等待已接纳的普通任务和续段排空后清理状态；关闭后才到达的持久确认返回`GAME_WRITE_UNKNOWN`，不伪装成未写入。组合根仍负责停止网络及关闭IO、客户端和执行器。直接持有该内部owner的代码不得改为`CallerRunsPolicy`、并行执行器或自行投递任务；已终止且无在途任务的旧无参关闭保持幂等。普通room/guest也更新这个共享文件，不能只迁移账户模板。

普通room与guest房间新增`PrototypeServer(Predicate<String> roomAdmission)`。无参构造保留原允许合法创建的行为；用户Service可用方法引用提供roomId创建准入规则，规则在原owner内、完整输入和guest身份校验后执行，不取得资源所有权，须快速返回且不做IO。返回false或抛`RuntimeException`均以`ROOM_ADMISSION_REJECTED`拒绝，不输出异常内容、不创建房间；同一已完成命令的重放不再次调用规则。null在身份/网络/owner资源创建前拒绝。用户规则与启动类应放在独立包中，保留受管Room/SessionService默认实现并按新README再生成；此入口不扩展玩法或改变双玩家容量。

先保留旧工具、已生成工程及用户文件。根据该工程选中的 vendor 模块审阅来源差异，再显式重新绑定当前源码；不能只编辑 digest 绕过拒绝。源码包含 Mongo/PG/Redis/HTTP 改动的工程应重新执行所选 provider 的实际验收。用户业务包迁移到新的工厂或借用门面，不能把旧 provider 的业务 main 原样留作新 profile 启动入口。

本轮早期网络 PG 与内存三传输的共享贡献重构分别保持原 335/325 个受管文件字节；后续 PG 有界工厂变化单列为必要 vendor 变化。账户日志补齐仅改变基础三家族的 POM、锁、配置和诊断声明，四组合日志输出贡献保持原字节；推送修复则明确改变七家族的 RoomService，另有对应 README 与 ownership 摘要更新。数据 HTTP 新增工厂和参数前置改变组合根/说明，框架响应校验改变 vendor；不将这些必要变化称为旧输出完全不变。逐文件差异、再生成保留、受管拒绝和切换移除的证据由最终报告索引。

## 验证证据

桌面窄窗口的顶栏现按扣除侧栏后的实际可用宽度收缩；最新操作结果即时替换旧提示，并在界面销毁后停止通知。生成事务仍以整体异步完成为准，不能把ownership文件刚出现当成全部写盘完成。蓝图、CLI与生成工程协议保持；完整门禁保留了900px、提示替换/卸载和实际产物断言。

本轮日志根为 `.tmp-evidence/20261101-goal026/`。相关框架quality、最终Reactor quality及两个guard退出0；完整工具15步骤/1266项通过，原时限和门槛保持。真实生成工程/provider、普通用户扩展/保护与最终Windows两流程分别有证据；源码预验已在全新目录和全新Pub/Maven缓存恢复、Windows重建、两工程quality/用户运行/再生通过。最终文档冻结后的封包、解包使用、精确摘要和资源结论由[候选说明](../releases/20261101-prototype-builder-candidate.zh-CN.md)指向的集中报告确认，不将surefire默认排除的外部IT或未选可选场景称为通过。失败与未验边界原样保留。
