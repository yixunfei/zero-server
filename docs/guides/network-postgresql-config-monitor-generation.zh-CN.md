# 配置、持久数据与认证JVM监控组合

更新：2026-11-01。精确 `network.handler-postgresql-config-monitor-v1` 支持TCP、WebSocket及双传输；完整CSV加载先于任何监听/PG资源，复用唯一池和业务网络，不自动开放任意组合。

## 生成与运行

在 `tools/prototype-builder/packages/prototype-infrastructure` 执行：

```powershell
dart run tool/generate_network_postgresql_config_monitor.dart <repository> <output> tcp,websocket <config-schema.json> <monitor-schema.json>
```

传输也可为tcp或websocket。配置schema遵循[CSV配置指南](csv-config-generation.zh-CN.md)，预算256KiB；监控schema遵循[监控指南](network-postgresql-monitor-generation.zh-CN.md)，预算16KiB，可用`{}`接受默认采样/告警参数。未知字段、来源、绑定、额外设计和隐式混装写盘前拒绝。工作台“配置、持久数据与JVM监控”一次提交传输和双schema；蓝图变化不会覆盖未应用草稿。

外部环境提供ZERO_POSTGRESQL_URL、ZERO_POSTGRES_USER、ZERO_POSTGRES_PASSWORD，可选ZERO_POSTGRESQL_TABLE；另需ZERO_MONITOR_BEARER_TOKEN（32–128位URL-safe ASCII）。数据库须已存在且专用账户具备建表/CRUD权限，秘密不放URL、命令或工程。

```powershell
mvn -B -ntp -Pquality clean verify dependency:copy-dependencies
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkPostgresqlConfigMonitorMain config 0
```

Java21/Maven；POSIX classpath改冒号。两个运行参数为CSV目录与回环监控端口（0自动分配）；CONFIG_OK/MONITOR_LISTEN/BUSINESS_READY显示配置摘要和实际端口，未选业务传输为-1；回车/EOF或Ctrl+C关闭。数据库单测使用随机表且只清理自己的表；缺PG配置明确跳过，完整验收需真实PG且无跳过。

## 接入与生命周期

```java
new NetworkPostgresqlConfigMonitorMain(Path.of("config"), HandlerServer.SELECTED,
    PostgresqlDriverSettings.fromSystemProperties(),
    (config, api) -> new MyGreetingService(config, api), 0, token);
```

业务工厂在启动线程仅调用一次，同时借用强类型GameConfig/JsonDocumentApi，返回线程安全GreetingService，业务在受管IO域并发执行。用户可用`config.items().find(1L)`和关联表访问器决定持久业务，无需加载CSV/创建池/线程池；自有业务资源由用户关闭，框架不接管，关闭后借用API不可再用。

1. 校验全部参数，完整加载CSV并校验类型/主键/跨表引用，加载执行域返回或失败前关闭。
2. 新外层根委托已有NetworkPostgresqlMonitorMain启动监控，再委托NetworkPostgresqlDataMain创建唯一池/初始化表/探测信封列。
3. 工厂借用同一快照/API，成功后监听所选业务传输。
4. 关闭先停止业务准入并最多排空3秒，释放网络/执行域/池，再关监控与监控执行器；聚合失败并保留中断，各资源另有期限。

配置失败不调用工厂、不建表、不取得任何监听；后续失败反向释放，不撤销已提交数据。GameConfig在进程内不可变，改CSV不影响当前快照，重启加载新配置而保留PG文档/墓碑。加载时目录须静止，有逐文件预算，无整个启动IO硬期限。CSV不是数据库连接配置或数据迁移。生成样例属受管文件，实际配置可复制至外部目录。

默认文档协议、CRUD/CAS/最后操作回放/墓碑和未知结果遵循[PG业务指南](network-postgresql-data-generation.zh-CN.md)：documents/postgresql-v1、单文档持久bytea信封，WRITE_UNKNOWN可能已提交，先查询原键，不自动重发写或回退内存。文本4096/帧8192、默认请求额外2048UTF8字节；超大输入INVALID_REQUEST不执行，超大返回保守WRITE_UNKNOWN。

## 监控语义与资源

/metrics、/health、/ready均需Authorization: Bearer。ready仅表示JVM样本新鲜，数据库故障仍可能200；数据库可用性须用真实业务查询确认。没有混合ready、在线配置、自动写重试或内存回退。observability只交付Prometheus/Grafana资产，用户补充实际token/端口，不自动部署。

唯一8连接PG池、1接入/2网络IO线程、64业务在途；池等待3秒、驱动建连/socket2秒、statement/lock_timeout2秒。TCP队列16帧/8192字节，超载关闭，无全局连接配额/空闲期限；监控独有采样器、2HTTP线程/16队列，不用业务执行域做采样。

SLF4J API/simple2.0.17单binding，默认WARN/stderr且关闭Hikari配置日志，入口只输出稳定错误码。用户自行打开第三方调试日志须核对秘密。底层PG/监控入口随工程交付，单独运行不加载CSV，组合使用ConfigMonitorMain。

新增用户文件再生成保留，受管文件修改拒绝，显式切换按ownership移除旧能力文件；旧PG/PG监控/PG配置组合保留原输出。实施与实际证据见[plan021](../../plans/plan021-配置持久数据与监控生命周期组合.md)，迁移见[0.x说明](../migrations/20261101-postgresql-config-monitor-composition.zh-CN.md)。

quality保持Checkstyle/PMD/SpotBugs及胶合LINE≥60%、BRANCH≥50%。可信本机样例，不含业务认证/TLS、GM/RPC、其他provider、自动HA、容量/长稳/生产SLO；productionReady=false。旧24profile源码候选保持原时点，未发布。
