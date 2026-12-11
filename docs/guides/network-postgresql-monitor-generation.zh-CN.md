# 持久数据业务与JVM监控组合

更新：2026-11-01。显式network.handler-postgresql-monitor-v1，支持TCP、WebSocket与双传输。复用既有PostgreSQL文档业务和认证JVM监控，限定同进程装配。

## 生成与配置

在tools/prototype-builder/packages/prototype-infrastructure执行：

```powershell
dart run tool/generate_network_postgresql_monitor.dart <repository> <output> tcp,websocket <monitor-schema.json>
```

传输也可为tcp或websocket，schema示例为 `{}`，字段及界限复用[监控指南](monitor-generation.zh-CN.md)。工作台需求页“添加PostgreSQL业务与JVM监控组合”复用TCP/WS选择，UDP/KCP时禁用。重开同组合并调整传输时保留其已导入的监控schema，来源绑定的设计仍须重新审查后再改。

运行前准备Java21、Maven及可连接的PostgreSQL。环境配置：

| 变量 | 作用 |
| --- | --- |
| ZERO_POSTGRESQL_URL | jdbc:postgresql://127.0.0.1:5432/example 等外部连接URL，勿内嵌凭据 |
| ZERO_POSTGRES_USER / ZERO_POSTGRES_PASSWORD | 专用数据库账户及密码；数据库须已存在，账户有建表/CRUD权限 |
| ZERO_POSTGRESQL_TABLE | 可选SQL标识符，默认zero_data_object；新项目建议专用表 |
| ZERO_MONITOR_BEARER_TOKEN | 独立监控凭据，32–128位URL-safe ASCII，仅放进程环境 |

秘密不进入蓝图、生成工程或命令参数。PG配置沿用PostgresqlDriverSettings系统属性优先规则，但不要通过命令行传秘密。监控参数/凭据与数据库作用域独立。

在输出目录执行：

```powershell
mvn -B -ntp -Pquality clean verify dependency:copy-dependencies
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkPostgresqlMonitorMain 0
```

POSIX classpath分隔符为冒号。唯一参数为监控端口，0自动分配。MONITOR_LISTEN/BUSINESS_READY报告实际回环监听，未选业务传输为-1；回车/EOF或Ctrl+C关闭。完整数据库测试需真实PG环境，无配置时明确跳过，不能把跳过或打包当成外部能力验收。

## 业务与监控边界

文档业务复用[PG组合契约](network-postgresql-data-generation.zh-CN.md)：910001文本业务协议、documents单域、postgresql-v1命名空间、持久bytea信封、单文档CAS、最后一次相同操作回放、墓碑及未知结果不自动重试。默认请求2048 UTF8字节，协议文本4096/帧8192字节；大返回保守WRITE_UNKNOWN，不等于未写入。

/metrics、/health、/ready均强制Authorization: Bearer。ready只表示JVM样本新鲜，数据库停止时仍可能为200，不能当作数据库可用、业务准入或整体服务健康。数据库故障通过业务READ_FAILED/WRITE_UNKNOWN观测；恢复后发出新的查询确认，不自动重发写或回退内存。当前不提供数据库探针、业务指标或混合ready。

observability资产复用原Prometheus配置/规则/测试及dashboard；用户需填入真实监控地址和token引用，不自动部署。monitor-schema.json只有采样/告警配置，无凭据。

## 扩展与资源生命周期

用户新文件可通过工厂借用同一线程安全JsonDocumentApi：

```java
new NetworkPostgresqlMonitorMain(HandlerServer.SELECTED,
    PostgresqlDriverSettings.fromSystemProperties(),
    api -> request -> NetworkPostgresqlDataMain.executeDocument(api, request),
    0, token);
```

可以替换为自己的线程安全GreetingService。工厂启动时调用一次、先于业务监听；不创建重复连接池/线程池，用户自有资源由用户关闭，组合关闭后不得再用借用API，自定义输出仍需遵守4096字节预算。

外层组合根只持有既有PG组合和监控owner。全应用唯一最多8连接池、64受管业务在途、1接入/2网络IO线程；JDBC在受管虚拟线程域执行。监控单独拥有受管采样器及2HTTP线程/16队列。连接等待3秒，驱动建连/读socket2秒，statement/lock_timeout2秒；TCP队列16帧/8192字节，无全局连接配额或空闲期限。

先校验全部输入，再启监控，然后委托PG组件实际连库、初始化表、探测信封列、创建业务和监听。监控绑定失败不创建PG表；PG/工厂/业务绑定失败反向释放已取得资源，不撤销已提交数据。

关闭先封业务准入并最多排空3秒，关网络/执行域/池，再关监控与监控执行器；期间监控可观测排空中的进程。失败聚合且保留中断，各资源另有期限，3秒不是进程硬退出期限。

底层NetworkPostgresqlDataMain及其测试一起交付，单独运行该组件入口不带监控；组合运行使用本页MonitorMain入口。PG组件文件贡献在两种profile间复用，旧PG三变体各335个生成文件逐字节保持。

SLF4J API/simple2.0.17匹配Hikari7.1，单binding，默认WARN/stderr并关闭Hikari内部配置日志；入口/API只输出稳定错误码，自行开启第三方调试须重新核对敏感信息。quality沿用Checkstyle/PMD/SpotBugs与胶合LINE≥60%、BRANCH≥50%。用户新增文件再生成保留，受管文件修改拒绝，显式切换按ownership清理旧能力文件。

## 验证与限制

当前结果与命令见[plan019](../../plans/plan019-持久数据业务与JVM监控组合.md)，迁移见[0.x说明](../migrations/20261101-postgresql-monitor-composition.zh-CN.md)。仅可信本机示例，不包含业务认证/TLS、GM/CSV/RPC、其他provider或自动HA；productionReady=false。旧24 profile源码归档保持原时点，不包含本批。未承诺全新Maven缓存、物理Ctrl+C、容量/长稳或生产SLO。
