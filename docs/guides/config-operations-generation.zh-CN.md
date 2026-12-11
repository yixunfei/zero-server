# 配置在线重载与本机运维组合

固定配方 ops.config-local-v1 输出独立 Java 21 工程，单 JVM 的 ConfigOperationsMain 同时拥有 CSV 配置集合、GM 与 JVM 监控。Flutter 在“项目与需求 → 配置在线重载与运维组合”编辑两份 schema；CLI 在 prototype-infrastructure 目录执行：

    dart run tool/generate_config_operations.dart <repository> <output> <config-schema.json> <local-operations-schema.json>

输入分别最多256 KiB和16 KiB；类型、null、重复键、未知字段、来源和完整蓝图形状严格校验。使用独立空白蓝图，旧配方不自动合并。输出包含完整 vendor 来源、摘要、文件所有权、JUnit 验收和 Prometheus/Grafana 资产。

## 构建与运行

在输出目录运行 mvn clean verify 执行普通编译/JUnit；交付前运行 mvn -Pquality clean verify，再运行 dependency:copy-dependencies。quality 使用输出工程的 Checkstyle/PMD 配置，两者包含测试源码；SpotBugs threshold/failThreshold 均为 High 且检查主类，JaCoCo 执行生成胶合覆盖率检查；vendored 与生成源码均保留报告，LINE ≥60%、BRANCH ≥50% 的 BUNDLE 聚合门槛仅约束生成包，check 输入为 group/zn/zero/prototype/**/*.class；report 仍分析全部编译源码。插件版本固定，无父 POM 或绝对路径依赖，可用同受控缓存执行 mvn -o -Pquality clean verify 复验。普通构建不增加质量 execution。

三份凭据只在运行环境设置：ZERO_GM_OPERATOR_TOKEN、ZERO_GM_REVIEWER_TOKEN、ZERO_MONITOR_BEARER_TOKEN，必须互异且各为32–128位 URL-safe ASCII。不得写入源码、命令行或审计。配置根只有 schema 指定的 CSV 是业务表；`config/checkstyle/`、`config/pmd/` 是构建资产，不参与热更。

    java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.ops.ConfigOperationsMain config 0

参数为配置目录和0–3600运行秒数；默认 config、0（持续运行），Linux classpath 分隔符为冒号。启动完整校验后发布 revision=1，再绑定 monitor 与 GM，成功输出 OPS_LISTEN 两个127.0.0.1地址。初始配置失败不会开放 GM。

构建并复制runtime依赖后，可从工具prototype-infrastructure包运行 `dart run tool/run_operations_acceptance.dart <工程目录> <新证据目录>`，验证真实认证、启动配置查询、自然关闭和失败。此入口不提交配置；发布/审批仍使用下述流程及原契约测试。报告与取消边界见[S5迁移](../migrations/20261031-delivery-maintenance.zh-CN.md)。

## 准备、审核与发布

所有写入走 GM 端口 POST /gm/operation，Content-Type: application/json，Authorization: Bearer 后接对应环境凭据。JSON 严格字段如下；命令使用斜线前缀，target 固定 server：

    {"command":"/config prepare","traceId":"trace-1","correlationId":"request-1","target":"server","idempotencyKey":"prepare-1","dryRun":false,"approvalToken":"","secondReviewer":"local-reviewer"}

1. operator 执行 /config prepare，立即取得 taskId；GET /gm/config/tasks 查询 PREPARING、READY、NO_CHANGE 或 FAILED。taskId 同时是候选 ID，响应丢失时按准备幂等键查找。
2. reviewer 查看候选的 schema/content 摘要、baselineRevision、candidateTables 来源摘要和行数，执行 /config approve <taskId> <contentDigest> <baselineRevision> <publicationKey>，保存响应中的 approvalToken。
3. 按既有维护契约执行 /maintenance approve ON <reason> <maintenanceRevision> <maintenanceKey>，再由 operator 执行 /maintenance set ON <reason> <maintenanceRevision>。维护和配置审批不可互换，配置 revision 也不是维护 revision。
4. operator 执行 /config publish <taskId> <contentDigest> <baselineRevision>；请求 idempotencyKey 必须等于 publicationKey，并携带配置 approvalToken、secondReviewer=local-reviewer。发布要求维护 ON、未过期候选、精确版本与未消费审批。
5. GET /gm/config 确认 revision、内容和表摘要；任务应为 PUBLISHED。显式放弃使用 /config discard <taskId>。

dryRun=true 不创建任务、签发审批、消费审批或发布，publish 预演也要求维护 ON。相同幂等键与完整指纹重放，改变指纹拒绝；审批10分钟以内有效且不晚于候选期限。准备、审批和发布分别使用不同幂等键。结果未知时先查询，不盲目更换 key 重试。

## 继续开发

业务扩展放在新的用户源码和测试中，通过 `GameConfig` 的不可变快照读取配置；不修改生成表、协议或状态机。Maven 编译 `src/main/java` 与 `src/test/java`，质量 profile 的 Checkstyle/PMD 包含用户测试。再生成保留未登记的用户文件，发现生成文件摘要变化则拒绝覆盖；用独立目录解决生成升级与用户修改冲突，不删除 ownership 绕过检查。

## 状态、失败和资源边界

最多一个在途准备、一个候选、256条状态历史；无队列，历史满后拒绝新任务，不驱逐未知结果。准备失败保留当前集合，NO_CHANGE 不生成候选或递增版本。过期为 EXPIRED，丢弃或关闭迟到任务为 DISCARDED。服务不持有历史配置值；业务可继续持有旧 view，因此不承诺全进程堆上限。

业务一次操作先捕获一个 ConfigView，再通过 view.config() 读取所有表。单个 volatile 指针替换保证集合可见性，表自身 version 与集合 revision 分别表达。发布只使用已审核对象，审核后的磁盘变化不会偷换候选。加载期间保持目录静止；不提供磁盘多文件事务或抵御本机恶意替换的保证。CSV 限制沿用16表、32字段/表、10000行/表、4 MiB/表、4096 UTF-8字节/单元格。

前置审计失败阻止变更；提交后审计失败保留提交事实并隔离后续写入。两个配置 GET 端点仍要求认证，审计故障时返回事实并附 x-zero-audit-status: ZERO-GM-AUDIT-UNAVAILABLE；不泄露 CSV、路径、cause 或凭据。正常查询仍尝试记录入口审计。

重启从磁盘重新加载，revision从1开始，不恢复候选、审批、幂等记录或上次发布指针。磁盘可能不同于上次内存发布内容。回退需恢复旧CSV并重新准备、审核、发布。schema变化需重新生成和构建。

关闭先封闭 GM/维护/配置准入，再停止 monitor，最后停止 GM 与配置执行域。Netty5秒、GM3秒、monitor累计3秒、配置3秒是受管等待预算，不是进程硬退出期限。配置 IO 阻塞期间 GM 状态查询与维护探针不等待 CSV 完成。

监控资产操作沿用[本机运维指南](local-operations-generation.zh-CN.md)。monitor ready只表达JVM采样，维护ON不改变该语义。本配方不增加配置业务指标、watcher、远程/TLS/SSO、集群、自动回滚或持久化发布。
