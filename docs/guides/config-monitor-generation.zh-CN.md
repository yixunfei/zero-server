# CSV启动配置与JVM监控无GM组合

新增显式profile `config.csv-monitor-local-v1`，唯一需求 `config.csv-monitor-local`；CSV schema与MonitorSchema分别保存。适用于只需要启动配置和JVM采样/认证HTTP的本地服务，不要求GM凭据、端口、审批或审计。

在 `tools/prototype-builder/packages/prototype-infrastructure` 执行：

```powershell
dart run tool/generate_config_monitor.dart <repository> <output> <config-schema.json> <monitor-schema.json>
```

Flutter需求页的“启动配置与本机监控”可显式选择仅CSV、仅JVM监控或无GM组合；合法旧设计先严格验证再切换，未知设计和旧混合两需求不会被静默转换。关闭能力时不解析其编辑草稿、不读取对应运行凭据或文件；writer清理旧受管贡献，用户新文件保留，已编辑受管文件阻止整个变更。

仓库外工程运行 `mvn -Pquality clean verify`，再运行 `mvn dependency:copy-dependencies`。quality复用既有Checkstyle/PMD/SpotBugs High/JaCoCo阈值（生成胶合LINE≥60%、BRANCH≥50%），独立CSV/monitor仍没有quality profile。

设置运行环境 `ZERO_MONITOR_BEARER_TOKEN` 为32–128位URL-safe ASCII，禁止写入版本库或命令参数，然后执行：

```powershell
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.config.ConfigMonitorMain config 0 0
```

参数为CSV目录、端口0–65535、可选运行秒数0–3600（0持续）。POSIX classpath使用冒号。先验证参数/凭据，经受管IO完整加载并验证不可变GameConfig，释放启动IO后才创建监控执行器和开放认证HTTP。CSV失败不开放监听，绑定失败回滚；关闭先永久not-ready、停止HTTP/采样，再累计3秒await执行器，聚合错误。无在线发布，修改CSV后重启。

`/metrics`、`/health`、`/ready`全部要求Bearer。ready表示配置已加载且JVM采样新鲜，不表示业务/外部依赖已就绪。监控复用固定延迟采样、过期移除旧值和下周期恢复；资源预算1采样线程、最多2HTTP线程/16排队/32连接、64KiB响应，JDK额外线程另计。JDK HTTP全局参数用于独立入口，不承诺硬IO期限。

用户在新Java包/文件中创建自己的入口，用try-with-resources管理 `ConfigMonitorMain(Path, int, String)`，调用 `start()`，通过 `config()`读取同一不可变集合；不自建线程池、不编辑vendor或生成文件。`port()`供启动后查询，`ready()`供采样就绪检查。

observability目录提供Prometheus示例/规则/测试和Grafana dashboard，部署凭据留在工程之外。没有本轮Prometheus/Grafana实际部署/导入证据；不承诺远程TLS、生产容量或任意provider混装。来源闭包复用foundation与CSV模块（monitor本已是log的源码依赖），不新增runtime模块，不导入GM模块、Kafka日志binding或数据库。

验收与限制见 [plan008](../../plans/plan008-CSV启动配置与JVM监控无GM组合.md)。
