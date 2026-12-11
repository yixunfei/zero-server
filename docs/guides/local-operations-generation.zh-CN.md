# 本机运维组合生成

`ops.local-v1` 生成一个 Java 21 独立工程，在同一 JVM 内运行维护开关与 JVM 监控。入口为 `group.zn.zero.prototype.ops.LocalOperationsMain`，启动后输出 `OPS_LISTEN gm=... monitor=...`。

生成配置最多 16KiB，仅接受 `gm.httpPort`、`monitor.httpPort`、`monitor.sampleIntervalMillis`、`monitor.heapWarningRatio` 和 `monitor.alertHoldSeconds`。两个非零端口必须不同。运行时分别从 `ZERO_GM_OPERATOR_TOKEN`、`ZERO_GM_REVIEWER_TOKEN`、`ZERO_MONITOR_BEARER_TOKEN` 读取三份互不相同的 32–128 字符 Bearer；凭据不进入蓝图、命令行、审计或观测资产。

GM 沿用 `/gm/maintenance`、`/gm/operation`、`/gm/audit`、`/probe/traffic` 和双人审批规则。监控沿用 `/metrics`、`/health`、`/ready`；`ready` 只表示本 JVM 采样新鲜且必需探针成功，不表示业务流量可接入。维护 ON 时 probe 返回 503，但 monitor ready 可以继续为 200。

关闭先永久拒绝 GM 业务、审批和维护 CAS，再停止 monitor 采样/发布/监听及其执行域，最后停止 GM 网络和执行域。任一组件启动失败都会回滚已取得资源。独立 profile 仍可单独生成；任意 profile 组合、持久化维护状态、远程/TLS/SSO、业务指标和部署继续延后。

CLI：`dart run tool/generate_operations.dart <repository> <output> <local-operations-schema.json>`。生成后在工程目录运行 `mvn clean verify` 执行编译/JUnit；交付门禁使用 `mvn -Pquality clean verify`，再运行 `dependency:copy-dependencies` 并设置三个环境变量启动 `java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.ops.LocalOperationsMain`。

`quality` 使用工程内 `config/checkstyle/zero-checkstyle.xml` 和 `config/pmd/zero-pmd-ruleset.xml`，Checkstyle/PMD 包含测试源码，SpotBugs threshold/failThreshold 均为 High 且检查主类，JaCoCo 执行生成胶合覆盖率检查。JaCoCo 报告覆盖 vendored 与生成源码，LINE ≥60%、BRANCH ≥50% 的聚合门槛仅针对 `group.zn.zero.prototype.*`：check execution 分析 `group/zn/zero/prototype/**/*.class`，不在 BUNDLE rule 内误用包 includes。插件使用固定版本，不依赖仓库父 POM；首次在线解析后，以同受控缓存执行 `mvn -o -Pquality clean verify`。普通构建不附加这些质量 execution；其他独立 profile 不自动获得本门禁。

## 继续开发

业务扩展使用新的用户源码和测试，不直接修改生成文件；Maven 自动编译 `src/main/java`、`src/test/java` 下的用户代码。质量 profile 的 Checkstyle/PMD 包含用户测试源码，SpotBugs 检查主类。再生成按 ownership 摘要比对，保留未登记的用户文件，生成文件被修改则拒绝覆盖；冲突先备份到另一目录，不通过删除 ownership 规避。

配置的 null、重复键、未知字段、错误类型均拒绝，两个 0 端口由操作系统分配。运行参数只接受一个 runSeconds（0–3600，默认 0 持续运行）。OPS_LISTEN 说明两个监听器启动成功，首轮采样前 /ready 返回 503 正常。

生成的 observability/prometheus.yml.example 中 REPLACE_PORT 必须替换为 OPS_LISTEN 的 monitor 端口；credentials_file 指向产物目录外的凭据文件。使用 promtool check config、check rules、test rules 后启动 Prometheus。Grafana 导入 dashboard.json 时选择 Prometheus 数据源；维护 ON 不影响采样 ready。源码与配置摘要见 reports/ops-manifest.json，文件归属见 reports/file-ownership.json。

首版组合蓝图结构有修正，重新生成方法和实际验证限制见[迁移说明](../migrations/20261025-local-operations-composition.zh-CN.md)。

2026-10-31起，按生成README构建并复制runtime依赖后，可从工具prototype-infrastructure包运行 `dart run tool/run_operations_acceptance.dart <工程目录> <新证据目录>`。专项验证真实认证/查询、自然关闭、端口释放与缺凭据拒绝，失败也保存报告；它不替代quality或配置发布验证。参数、退出码和取消边界见[S5迁移](../migrations/20261031-delivery-maintenance.zh-CN.md)。
