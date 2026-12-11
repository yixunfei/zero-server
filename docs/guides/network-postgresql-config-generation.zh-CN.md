# 持久数据业务与CSV启动配置组合

更新：2026-11-01。显式network.handler-postgresql-config-v1，支持TCP、WebSocket及双传输。本组合不启用监控，复用既有CSV强类型快照与PG业务组件。

## 生成与配置

在tools/prototype-builder/packages/prototype-infrastructure执行：

```powershell
dart run tool/generate_network_postgresql_config.dart <repository> <output> tcp,websocket <config-schema.json>
```

传输也可为tcp或websocket。schema及引用规则复用[CSV配置指南](csv-config-generation.zh-CN.md)，严格校验大小/类型/字段，未知设计和隐式混装拒绝。工作台“持久数据业务与CSV启动配置”提交同一传输/schema选择；与既有配置编辑器共享草稿、载入和错误行为，不覆盖未应用草稿。

运行前准备Java21/Maven和可连接的PG数据库，通过外部环境设置ZERO_POSTGRESQL_URL、ZERO_POSTGRES_USER、ZERO_POSTGRES_PASSWORD，可选ZERO_POSTGRESQL_TABLE（默认zero_data_object、合法SQL标识符）。数据库须已存在，专用账户有建表/CRUD权限，不在URL、命令或工程内放秘密。

在输出目录执行：

```powershell
mvn -B -ntp -Pquality clean verify dependency:copy-dependencies
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkPostgresqlConfigMain config
```

POSIX classpath用冒号。唯一运行参数为CSV根目录，CONFIG_OK输出schema摘要及实际总行数，BUSINESS_READY给出回环端口，未选为-1；回车/EOF或Ctrl+C关闭。完整数据库测试需真实PG环境，缺配置时外部测试明确跳过，不能把跳过或打包当成通过。

生成config-schema.json、CSV样例、GameConfig及每表record/加载器。样例属于受管文件，建议复制到外部目录作为实际配置，以免修改后再生成触发冲突。加载时目录须保持静止；有逐文件预算，无整个启动IO硬期限。

## 双参数业务工厂

用户新包可借用同一配置及数据API：

```java
new NetworkPostgresqlConfigMain(Path.of("config"), HandlerServer.SELECTED,
    PostgresqlDriverSettings.fromSystemProperties(),
    (config, api) -> new MyGreetingService(config, api));
```

工厂在启动线程只调用一次，发生在全部CSV校验、PG初始化/探测之后及业务监听之前。返回线程安全GreetingService，业务运行在受管IO域；不重复加载配置、创建池/线程池。用户自有业务资源由用户关闭，框架不接管；关闭后配置仍可读，但不得再调用借用API。

例如默认schema中的 `config.items().find(1L)` 返回类型化record，可通过kindId查找 `config.kinds().find(...)`。用户可用这些字段决定文档内容，不必在业务内重新解析CSV。实际用户扩展及类型/持久读写证据见plan020。

默认业务保持原JSON文档API，CONFIG_OK只展示配置摘要，不自动把CSV映射成数据库表/凭据或迁移数据。文档协议、预算、错误、CAS/回放/墓碑复用[PG业务指南](network-postgresql-data-generation.zh-CN.md)：documents单域、postgresql-v1命名空间、持久bytea信封。默认请求2048 UTF8字节，协议文本4096/帧8192字节，超大返回保守WRITE_UNKNOWN；未知结果先查询，不自动重发写或回退内存。

## 顺序、所有权与重启

1. 校验参数，完整加载所有表，检查类型/主键/跨表引用；加载执行域在返回或失败前关闭。
2. 配置成功后委托NetworkPostgresqlDataMain创建唯一池、初始化表并读取信封列探测。
3. 工厂同时借用不可变GameConfig和线程安全JsonDocumentApi；工厂成功后才开放业务监听。
4. 关闭复用PG owner：停止准入、最多排空3秒，再关网络/执行域/池，失败聚合且保留中断。各资源另有期限，3秒不是进程硬退出期限。

配置失败不建表、不调用工厂、不监听；PG/工厂/绑定失败反向释放资源，不撤销已提交数据。配置快照按进程固定，改CSV不影响运行实例，重启加载新配置；PG数据与墓碑仍保留，二者作用域不同，无在线重载或跨配置/数据库事务。

稳态资源复用PG组合：8连接、64业务在途、1接入/2网络IO线程；连接等待3秒、驱动建连/读socket2秒、statement/lock_timeout2秒。TCP顺序队列16帧/8192字节，无全局连接配额或空闲期限。

zero-log/zero-monitor是CSV的真实传递源码，不创建监控采样器/HTTP监听，不要求监控token，也不输出观测资产。SLF4J API/simple2.0.17匹配Hikari7.1，默认WARN/stderr且关闭Hikari配置日志；入口/API只给稳定错误码，开启调试日志须重新核对秘密。

底层PG组件入口随工程交付，单独运行不加载CSV；组合使用ConfigMain。用户新增文件再生成保留，受管文件修改拒绝，显式切换按ownership移除关闭能力文件；原PG及配置组合继续保持。

## 验证与限制

当前命令与证据见[plan020](../../plans/plan020-持久数据业务与CSV启动配置组合.md)，行为迁移见[0.x说明](../migrations/20261101-postgresql-config-composition.zh-CN.md)。quality保持Checkstyle/PMD/SpotBugs及胶合LINE≥60%、BRANCH≥50%。仅可信本机样例，不包含业务认证/TLS、监控、GM、RPC、其他provider或自动HA；productionReady=false。旧24 profile源码归档保持原时点，未承诺全新缓存、物理Ctrl+C、容量/长稳或生产SLO。
