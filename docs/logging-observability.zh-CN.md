# 日志与可观测性设计

## 2026-11-07 自定义 Service 调用追踪

生成 Service 可为 Kafka 参与服务选择有界内存记录。跨进程父上下文随请求签名，接收侧经过可信门后恢复。逻辑调用、原收据、owner 定位、消息传输和目标执行按实际路径记录。已选择的进程可读取有界快照，关闭观察在业务排空之后进行。真实 Kafka/PostgreSQL 已验证父子链、异步续段、签名拒绝和关闭。源端采样为 0 时，接收端仍保留不采样标志。实际证据和外部出口进度见 [plan027](../plans/plan027-需求驱动架构与运行闭环.md)。

## 2026-11-06 RPC有界诊断选择（Goal027实施中）

生成RPC工程的`runtime.rpc.trace.enabled`默认false；选中后QueryRuntime独占内存出口和QueryTracing，借用自定义出口与自动取得冲突会在资源前拒绝。采样是本地上限，0仅传播不记录，上游未采样不会被重新开启。活跃span、实际导出和保留记录各自有界，满额/淘汰有计数；关闭依次观察活跃与导出阶段，各有配置的资源关闭预算。

关闭时最多一次未完成报告和一次完成报告输出到stderr，固定记录含父子标识、时间和结果分类，汇总含实际活跃/遗漏/淘汰/失败；按span ID识别重复记录，不打印载荷、身份材料、任意属性或异常原文。输出失败不能伪装成功，标准流借用不关闭；不承诺OS写入墙钟硬期限。此出口是有限诊断记录，不是OTLP、外部平台或完整历史。基础及生成接线已验，实际跨进程链路仍未验，见plan027/M19/shared-config。


2026-10-11：GameRuntime.healthSnapshot 提供缓存状态的 READINESS，STARTUP 保留为历史。Production Adapter 报告的 runtime/settings 字段提供安全原因码、在途数及有效预算；读取不触发 IO，降级/恢复中不报告就绪。

## 2026-10-07 告警 YAML 导出边界

`PrometheusAlertRuleExporter` 在导出时拒绝 ISO 控制字符、Unicode 行/段分隔符、YAML 禁止的 U+FFFE/U+FFFF 和孤立 UTF-16 代理项，指标和标签键必须是合法 PromQL 标识符。组名、告警名、表达式和摘要均输出带引号的 YAML 字符串；标签值先做 PromQL 转义，再随表达式做 YAML 转义。按码点校验保留合法补充字符（如 emoji）；中文、引号、反斜杠及 `: #` 文本保留原语义。配置含非法 Unicode、换行或非法标识符需修正后重新导出，不能把完整 PromQL 表达式填入 metricName。

## 2026-10-05 Kafka 成功事件开销

默认 production `KafkaProductionTelemetryObserver` 在创建日志记录前省略 STARTED/SUCCESS，成功调用与 pending 状态由既有 transport snapshot 计数观测。失败、超时、拒绝和降级仍同步进入 LogPipeline，绑定 ErrorCode，不记录业务异常原文或 payload。处理器前后两次安全校验保护不同信任边界，继续保留。

本次没有新增异步批量 sink；失败事件的同步开销仍需控制异常风暴容量。需要逐调用成功日志时显式装配受控 observer，迁移及真实 broker 验证见[说明](migrations/20261005-performance-issues.zh-CN.md)。

## 2026-09-28 KCP 遥测

可选 zero-runtime-kcp 对接已有 MetricRegistry，每秒在后台执行域采样。zero_kcp_* 覆盖授权/绑定数、数据报、错误、固定关闭/拒绝原因、算法更新/flush 和预算。
标签仅为配置级 listener 和固定 reason；禁止 conv、身份、地址或密钥。上游全局 Snmp 不作为实例/连接统计。示例仪表盘和告警见 examples/kcp-tcp-login/observability。

本文描述 zeroServer 当前已经实现的日志与监控公共模型。完整 API、接入示例和生产晋升边界见 [可观测性最小运行时](guides/observability-runtime.zh-CN.md)。

当前状态：`minimum-slice-implemented / confirmed=true / productionReady=false`

## 1. 设计原则

- 业务、observer、GM 和示例只依赖 `LogAppender`。
- `LogSink` 仅是顶层装配使用的终端 SPI，不能绕过 `LogPipeline` 成为业务入口。
- 所有日志共享 `ZeroLogRecord`，审计日志不使用平行专用 record。
- 错误轴或非成功结果必须绑定真实 ErrorCode；开始与成功结果禁止携带 ErrorCode。
- 日志安全门不可关闭，业务扩展策略只能收紧。
- 指标 schema 在注册时冻结，样本必须完全匹配；高基数信息进入日志，不进入 Prometheus 标签。
- TraceId 由入口或调用方显式传入；日志模块不读取 ThreadLocal，也不宣称自动传播到全仓。

## 2. 日志分类

`LogType` 当前包含：

- `RUNTIME`：组件状态、生命周期和装配。
- `BUSINESS`：业务流程和结果。
- `PLAYER_BEHAVIOR`：玩家行为和数据中台事件。
- `AUDIT`：GM、配置和运营操作留痕。
- `ERROR`：协议、RPC、数据、缓存或系统失败。
- `PERFORMANCE`：关键路径耗时、队列和积压。
- `SECURITY`：鉴权、限流、敏感内容或权限拒绝。

日志类型只描述用途，不替代安全策略、ErrorCode 或业务幂等判断。

## 3. 首版固定字段

`ZeroLogRecord` 的 `schemaVersion` 固定为字符串 `"1"`。标准字段按稳定顺序输出：

```text
schemaVersion
time
level
logType
serviceName
instanceId
module
operation
result
traceId
errorCode
message
fields
```

其中：

- `serviceName / instanceId / module` 由不可变 `LogSource` 提供。
- `operation / result / errorCode` 由不可变 `LogOperation` 提供。
- `fields` 是按 key 自然序冻结的不可变 Map，也是统一扩展字段入口。
- `LogRecordFormatter` 用于本地和测试的稳定单行格式，不冻结为生产文件、JSON 或 Kafka 线格式。

首版预算为最多 32 个字段、字段名 64 字符、单字段值 4096 字符、message 4096 字符、message 与字段名值合计 16384 字符、固定标识 128 字符。

ErrorCode 唯一判定式为：

```text
requiresErrorCode = level == ERROR
                 OR logType == ERROR
                 OR result IN {FAILURE, REJECTED, TIMEOUT, DEGRADED}
```

`STARTED / SUCCESS` 不允许 ErrorCode，也不能与 `ERROR` level/type 组合。非法结构绑定 `LogErrorCode.INVALID_RECORD`。

## 4. 安全写入链路

```text
ZeroLogRecord
  -> LogAppender
  -> LogPipeline
       -> 结构、预算、ErrorCode 组合校验
       -> processor 前不可关闭安全门
       -> 有序 LogProcessor 与逐次复验
       -> sink 前不可关闭安全门
  -> terminal LogSink
```

默认策略拒绝 token、密码、secret、各类 credential、raw command、带 user-info 的 URI 和连接串凭据；默认脱敏 IP、operator、accountId、playerId、targetId。控制字符被转义为单行文本。默认脱敏值为 `[REDACTED]`，需要安全关联时可以显式使用带 keyId、至少 32 字节部署密钥的 HMAC-SHA-256 redactor。`LogIdentifierRedactor` 是 sealed 安全边界，只允许这两种框架实现，业务不能注入 passthrough 或无盐摘要实现。

HMAC redactor 把每次输入都视为不可信原值并重新计算，不会因为字符串已经符合 `hmac-sha256:keyId:64hex` 外形就原样放行。只有同一次 `append` 中首次安全门在相同消息/字段位置生成的完全相同安全值，才可凭管线内部的“位置 + 值” provenance 在终端门复用；该 provenance 不进入公开记录、字段或 sink。调用方输入、processor 新增、换位置或伪造的 HMAC 外形字符串都会重新脱敏。

processor 无法绕过终端复验；附加 `SensitiveFieldPolicy` 只能增加拒绝或脱敏规则。附加策略异常属于处理敏感原值时产生的不可信诊断，管线只暴露框架生成的安全失败，不复制原异常 message、cause、suppressed 或可注入的 stack trace 字段。processor/sink 失败仍分别绑定 `PROCESSOR_FAILED` / `SINK_FAILED` 并按其独立契约保留 cause，管线不递归记录自身失败。

当前内置 `InMemoryLogSink` 和 `SystemLoggerLogSink` 适合本地原型、测试和启动日志。生产文件滚动、Kafka sink、批量、背压、失败重试与降级尚未实现。

## 5. 指标与告警

当前监控公共模型包括：

- `MetricDefinition(name, description, unit, labelNames)`：显式有序标签 schema，最多 8 个标签。
- `MetricSample`：值、标签和值发生时间；标签必须与定义 schema 完全匹配。
- `MetricRegistry` / `InMemoryMetricRegistry`：定义注册、样本记录和不可变快照。
- `SystemMetricCollector`：显式采集 JVM 内存、线程、GC、CPU、磁盘和网络接口状态。
- `PrometheusExporter`：确定性 Prometheus 文本导出；`PrometheusHttpEndpoint`：显式 bind/stop 的 JDK HTTP `/metrics`、存活 `/health` 与业务就绪 `/ready`，使用外部管理的异步执行器，支持 Bearer token；非回环必须配置 token。TLS 由部署入口提供。
- `GrafanaDashboardTemplate`：最小 dashboard JSON 模板生成。
- `AlertRule` / `AlertEvaluator` / `AlertSink`：本地告警评估与落地扩展点。
- `PrometheusAlertRuleExporter`：Prometheus alert rules YAML 导出。
- `MonitorRuntime`：组合本地注册表、系统采集、导出器和告警评估器；不创建后台线程。

同名同定义注册幂等；同名不同定义拒绝。全局策略禁止 TraceId、SpanId、玩家/账号/连接/请求/房间/场景/目标/操作者/审批标识、token、IP 和 remote address 类标签，也禁止完整 IPv4/IPv6 标签值。`MetricLabelPolicy` 只能收紧该底线。

`PrometheusExporter` 按定义中的标签顺序输出，显式处理 `NaN / +Inf / -Inf`，不会静默忽略非法样本。每次抓取对同名、同标签序列只输出样本时间最新的一条；时间相同则以较晚记录为准，本地注册表的有界历史保留。`MonitorRuntime.collectOnce()` 返回包含系统探针报告和告警事件的 `MonitorCollectionResult`；单探针失败只保留探针枚举和异常类型名。

`AlertEvaluator` 仅在整条事件交付给全部 sink 后标记已告警。sink 抛错会使当前评估失败；条件持续满足时，下次评估重试整条事件。已成功的前序 sink 可能收到重复事件，接入方需按告警身份自行处理重复。

推荐本地调用链：

```text
MonitorRuntime.createDefault(rules, sinks)
  -> collectOnce()
  -> exportPrometheus()
  -> exportGrafanaDashboard(title, metrics)
```

严重监控告警通过 `MonitorAlertLogSink` 写入 `LogAppender`，绑定真实 `MonitorErrorCode.CRITICAL_ALERT_TRIGGERED`，不再使用通用系统失败占位码。

## 6. GM 审计

`GmAuditAttributionFactory` 在事件构造前把 operator、来源、approval 和 target 转换为固定脱敏或域分隔 HMAC 安全引用。`GmAuditEvent` 不持有原 context、raw command、参数值、原身份/target、roles、permissions、attributes 或原异常 message。

`GmAuditRecordFactory` 把事件转换为 `LogType.AUDIT` 的 `ZeroLogRecord`，`LoggingGmAuditHook` 只依赖 `LogAppender`。非成功 GM 结果携带真实 ErrorCode，并使用四态提交语义：

- `NOT_APPLICABLE`：dry-run。
- `NOT_COMMITTED`：handler 前失败或明确无副作用拒绝。
- `COMMITTED`：handler 成功返回；后置审计失败也保持该状态。
- `UNKNOWN`：handler 抛错、返回 null 或非法结果，无法证明是否提交。

`COMMITTED` 和 `UNKNOWN` 禁止自动重试。该能力不包含 RBAC、IP 白名单、完整审批流或后台鉴权。

## 7. 生产连接生命周期遥测

`zero-net` 继续只暴露中立的 `ConnectionLifecycleObserver`，不依赖 `zero-log` 或 `zero-monitor`。`zero-runtime-net` 中可选的 `ProductionNetworkTelemetryObserver` 组合调用方提供的 `LogAppender` 与 `MetricRegistry`。网络默认使用 no-op，安装日志/监控模块本身不会启用网络遥测；通过 `networkObserver(...)` 或 `NetworkRuntime.module(policy, limiter, securityChain, observer)` 显式注入。仅使用该可选工具的消费者需要声明 optional 的 `zero-log`、`zero-monitor` 依赖。

每个 Netty production 连接在共享受管 observer executor 之前维护一个轻量有序 drain：同一连接最多提交一个活动 drain，并按会话提交顺序执行 observer 事件；不同连接仍可由共享执行器并发处理。这保证延迟或多线程执行器不会把同一连接的 close 遥测执行到此前的 accept 遥测之前。当前单连接 observer 待执行队列没有独立容量上限、背压或丢弃策略，慢 observer 仍可能造成积压，因此该顺序保证不构成容量、长稳或 production ready 证明。

连接日志可以记录显式 TraceId、脱敏引用、受控状态/事件/结果、拒绝原因、限流范围和阶段耗时；不得记录 token、密码、密钥、完整 IP、玩家对象、房间或场景原值。拒绝与限流进入安全日志，执行失败进入错误日志，握手/鉴权成功进入性能日志；失败绑定真实 `NetErrorCode`。

网络指标标签固定为 `listener / protocol / event / result / reason / scope` 的低基数组合。TraceId、playerId、connectionId、完整 IP、token、roomId 和 sceneId 不进入指标标签。

## 8. 本地接入与验证

无 Docker 正反路径示例：

```powershell
mvn -q -DskipTests install
mvn -q -f examples/observability-local/pom.xml test
mvn -q -f examples/observability-local/pom.xml exec:java
```

可复制片段位于 `templates/observability-snippet`。业务代码只保存 `LogAppender`，指标定义必须显式声明 `labelNames`。

仅需性能证据时，显式启用叶子模块：

```powershell
mvn -Pbenchmarks -pl :zero-benchmarks -am -DskipTests package
```

`zero-benchmarks` 使用 JMH 1.37，不进入默认 reactor，也不设置 CI 阈值。production network observer 的 current/candidate 只共享外层场景、输入、JDK 和 JMH 参数；current 直写 terminal `LogSink`，candidate 经过真实 `LogPipeline`，内部工作量实质不同，只能方向性观察新增安全语义成本，不能计算回退/改善比例。现有结果不能证明吞吐、p99、容量、长稳、SLA 或 production ready。

## 9. 当前边界

当前没有 production file/Kafka sink，没有 Prometheus 认证/TLS、远程写、容量或长稳证明，没有 SLO/SLA，也没有完整 GM 安全治理。因此该切片虽然已经实现最小运行时，仍明确为 `productionReady=false`。


## 2026-09-17 报告核实修订

InMemoryMetricRegistry 是本地样本历史，默认保留最近 4096 条，支持配置 sampleCapacity；满时淘汰最早样本并增加 droppedSamples。它不提供生产计数器聚合语义，历史导出仅覆盖保留窗口。

## 存活与业务就绪

PrometheusHttpEndpoint 的 /health 只证明 HTTP 端点存活，不能证明业务可以接流量。新增 /ready：注入的 BooleanSupplier 返回 true 时 200，否则 503；探针抛异常时以稳定 ZERO-MONITOR-SYSTEM-PROBE-FAILED 错误码返回 503。旧构造器未提供探针，/ready 默认 503。三条路径使用相同 Bearer 认证。

应用应把运行时、listener 和所需依赖的检查结果汇总为一个线程安全快照；探针仅读取，不能在 HTTP 请求中连接数据库或阻塞等待。例如在组合根接入应用自己维护的 AtomicBoolean：

~~~java
AtomicBoolean acceptingTraffic = new AtomicBoolean(false);
PrometheusHttpEndpoint endpoint = new PrometheusHttpEndpoint(
        bindAddress, registry, managedHttpExecutor, bearerToken, acceptingTraffic::get);
// runtime/listener 启动且应用依赖检查通过后设置 true；失联和排空前设为 false。
~~~

该标记由应用生命周期与既有健康采样更新；框架不会自动替你检查所有依赖。本地模板另通过 LocalGameLifecycle 的就绪文件供开发入口管理，不自动创建上述 HTTP 端点。

## 文本输出边界（2026-10-07）

日志除 C0/DEL/C1 外，还转义 Unicode 行/段分隔符及双向控制符。Prometheus HELP 与 label 共用转义规则，反斜杠、换行及 label 引号按文本格式处理；CR/LF 都变为字面量 `\n`。MetricContract 仍在模型入口拒绝控制字符，输出层转义属于纵深防御。

本地统一入口默认保持单行错误；`ZERO_DEBUG=1` 开启 Java/PowerShell 栈诊断。停止后清理令牌控制文件，保留日志以支持诊断，见 [迁移说明](migrations/20261007-full-code-audit-remediation.zh-CN.md)。

## 当前 JVM 独立生成（2026-10-24）

`monitor.jvm-local-v1` 已交付固定11定义/最多17series、不可变采样帧、单调3×interval新鲜度及本机三端点强制Bearer；新入口无显式timestamp，旧export保留timestamp但按family连续输出。未知样本省略，失败组不沿用旧值，过期只保留服务状态，不接入旧历史registry推导counter或进程内告警器。

生成四条Prometheus规则及六面板，真实抓取/PromQL/规则firing和恢复已验证。默认lint的两个_count gauge命名建议保留，Grafana未实例导入。JVM ready不代表业务接流量；业务埋点、跨profile、远程/TLS/RBAC、部署通知、容量/SLO延后。见[指南](guides/monitor-generation.zh-CN.md)和[迁移](migrations/20261024-monitor-generation.zh-CN.md)。

本机运维固定组合 `ops.local-v1` 的生命周期为 GM 业务/审批/CAS 准入关闭 → monitor 采样/发布/监听和执行域关闭 → GM 网络和执行域关闭。Netty 5 秒、GM 3 秒、monitor 累计 3 秒为等待预算，不是进程硬退出期限；维护 ON 不改变 monitor ready。审计与进程内状态语义沿用独立 GM。见[组合指南](guides/local-operations-generation.zh-CN.md)。


## 游戏接入固定指标（2026-10-28）

账号/房间两个现有组合现在在游戏进程的受 Bearer 保护 /metrics 中输出固定六序列：zero_game_connections、zero_game_requests_in_flight，以及 zero_game_requests_total 的 success/error/busy/invalid 四类 outcome。只统计已解码文本请求；ping/pong、原始 TCP、解码前超限帧不计请求。连接关闭只减少连接计数，已准入请求等待处理完成后才减少在途。进程重启归零，不增加动态身份标签。

MonitorService 的可选定义/只读快照由构造器显式注入；合并仍限制64定义、64样本、64KiB。附加失败保留 JVM，输出 zero_monitor_additional_metrics_up=0 与累计 zero_monitor_additional_metrics_failures_total，恢复时 up=1；禁止附加样本冒充 JVM 或诊断序列。采样使用已有 HTTP 执行器，不新增线程或读取业务 owner 状态。

本组合 /ready 仅说明 JVM 采样新鲜和探针成功，附加失败不改变它；不得据其推导依赖健康或流量准入。面板显示业务入口计数，不预设生产告警阈值；房间/资产/结算指标及跨进程聚合仍待独立契约。迁移与验证见 [游戏接入指标](migrations/20261028-account-room-ingress-metrics.zh-CN.md)。旧日期的“业务埋点未实现”是该时点的历史范围。

## 2026-11-06 TraceContext基础边界

TraceContext是标准长度小写hex的trace/span标识及显式sampled，区别于日志中的自由格式关联ID。TraceSampler.never输出未采样标志；外部标志不能授权身份。作用域按后开先关关闭，非法名称在取得scope前拒绝，导出模型/提交失败不遗留pending观察。原quality及0.x调用方影响见[本轮迁移](migrations/20261105-demand-driven-architecture.zh-CN.md)。当前RPC仍仅有traceId关联，真正父子span/异步和有界安全导出还在M19实施，不能称已完整分布式追踪。
# 2026-11-06 查询追踪装配进展（非完整跨进程验收）

QueryRuntime可显式借用QueryTracing，旧构造仍只提供关联标识。父上下文经RPC可选字段和Kafka v2传播，未启用时v1字节保持；必须先升级接收端。身份和权限仍独立校验，非法父不作为可信上下文。用户异步任务使用TraceRuntime.capture显式传播，框架不能自动绑定任意future续段。

QueryTracing只记录固定标签/失败分类，原业务stage不变，导出失败独立计数。活跃span与真实导出在途分别有界，没有后台队列；关闭先等活跃span实际结束再排空出口，各阶段最多C，合计观察等待最多2C，出口同步代码须自身有界。容量满/关闭遗漏以计数呈现；关闭超时保留责任，后续补清理仍报告首次失败。组合根先关闭QueryRuntime再关闭拥有出口的QueryTracing。

受控线程和独立本进程业务替换已验证，真实Kafka双JVM、共享配置入口及外部出口未验；旧OTLP中立接口不因此变成可运行外部实现。详见plan027及M19/query-tracing/result.md，productionReady=false。

## 2026-11-07 通用 Kafka 服务的本机 OTLP/HTTP

按角色启用调用链诊断和本机 OTLP 出口后，生成工程装配 `zero-log-otlp-http`。通过 `127.0.0.1:<端口>/v1/traces` 发送已采样 span。每角色最多 32 个 span 共用一份资源、scope 和 HTTP 请求。现有 `trace.maxInflight` 约束等待及发送中的总数，批满时立即调度，低流量时按导出期限三分之一且至多 500 ms 的等待目标调度。字段限稳定服务名、框架 span、W3C 标识、时间和固定结果分类。Collector 部署可在接收后继续转发。见 [OTLP 规范](https://opentelemetry.io/docs/specs/otlp/) 和 [Collector Docker 文档](https://opentelemetry.io/docs/collector/install/docker/)。

批次的等待及实际交换由首个 span 的 `runtime.rpc.trace.otlp.exportTimeoutMillis` 限制，响应体最多 4096 字节。真实回执后完成对应出口阶段。Collector 只返回部分拒收的数量，因此整批按出口失败计数。原业务阶段独立完成。业务排空后组合根关闭追踪，再在 `runtime.rpc.closeMillis` 预算内关闭该服务拥有的 HTTP 客户端及期限调度器。通过 `ServiceApplication.traceSnapshot` 查看有限 span 和实际导出失败数。

CLI 与 Windows 的独立工程已用官方 Collector 和真实 Kafka 对照两个 JVM 的父级 ID。关闭 Collector 时确认业务成功与业务拒绝均照常返回，导出失败分别计数。导出启停、端口及 0.x 迁移见[本轮说明](migrations/20261105-demand-driven-architecture.zh-CN.md)。productionReady=false。

上述 Kafka 和官方 Collector 回执对应逐条发送版本。批量候选已用生成组合根和本机测试接收器验证多 span 请求、实际回执和关闭，真实批量 Kafka/Collector 及正式性能仍待验证。
