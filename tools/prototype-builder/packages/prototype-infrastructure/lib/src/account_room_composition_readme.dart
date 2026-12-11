/// 组合工程的运行说明增量；基线说明保留，只补充配置、监控与关闭顺序。
String accountRoomCompositionReadme(
        {required bool config, bool monitoring = true}) =>
    '''
## 账号/房间组合：按蓝图选择能力

本工程在同一对进程中装配账号、房间${config ? '、启动 CSV 配置' : ''}${monitoring ? '与本机 JVM 监控' : ''}；启用的配置与监控都属于游戏进程。
### 运行期依赖说明

运行工程固定包含 SLF4J API 与 slf4j-simple 1.7.36，第三方 Netty/Mongo/Jedis 诊断写入 stderr。
配置在 src/main/resources/simplelogger.properties；可通过 JVM 的 -Dorg.slf4j.simpleLogger.defaultLogLevel=warn 等系统属性覆盖，无需修改受管文件。不要再添加第二个绑定。
业务日志仍由既有 zero-log 与稳定错误标记负责；日志持久化或集中采集仍未实现；${monitoring ? '游戏接入指标见下节。' : '本组合不生成指标桥接。'}
两进程的启动失败会回收已取得资源；关闭逐一执行全部步骤，首个失败保留后续 suppressed。实例关闭后不可重启，应新建实例。
测试类 CompositionProcessProbe 通过 stdin 的 stop 调用真实组合根关闭并自然退出；仅在测试类路径可用，不属于业务协议或远程管理入口。
### 协议边界

入口只提供 `/ws`：非 `/ws` 的 HTTP 请求不会被处理，也不会收到任何响应（连接保持到对端关闭）。
单个文本帧上限 8192 字节，超限直接断开连接且不回错误帧；服务进程不受影响，新连接照常接入。
同一连接上第二个在途请求被拒绝为 `SERVER_BUSY`，且该拒绝**可能先于**前一个请求的响应到达；
客户端必须按 `requestId` 关联响应，不能按到达顺序配对。
${config ? '''
### 启动配置

游戏进程在绑定任何端口前读取 `ZERO_GAME_CONFIG_ROOT` 指向的目录，要求其中存在 `roomrules.csv`（表 `room`，主键 `mode`）。
`default` 行的 `maxPlayers` 决定**新建房间**的成员上限（2-8），`reconnectWindowMillis` 决定断线席位保留窗口（1000-3600000 毫秒）；
已存在房间保留创建时的容量与窗口。
全表必须通过 UTF-8/RFC4180、类型、预算与主键校验，随后由 `RoomRulesTable.load` 派生规则；任一步失败都以
`CONFIG_ERROR <code>` 非零退出，不绑定业务端口、不写数据库、不产生部分视图。修改文件后重启生效，不提供热更。
''' : '''
本变体不带启动文件配置：房间成员上限固定为 2，断线保留窗口固定为 30000 毫秒；未读取 ZERO_GAME_CONFIG_ROOT。
'''}
### 断线保留与重连

连接断开后席位保留到窗口到期：`room.*` 快照的 `disconnected` 数组列出当前断开成员，其他人的 `room.join` 会因座位仍被占用被拒。
同一账号在窗口内重新连接后，任一 `room.*` 命令都会先恢复成员身份（响应带 `resumed: true`），再执行原命令；
恢复只还原成员身份，准备状态需要客户端重新提交。

到期清扫是惰性的：下一次 owner 命令访问该房间时才释放超窗席位，不新增定时器线程。
清扫只对**候场**房间生效；对局进行中的断线席位即使超窗也保留，不会把断线成员移出参与者。

对局结算有门禁：对手断线但仍在窗口内时，`room.finish` 被拒绝为 `OPPONENT_RECONNECTING`，且不写结算；
窗口过后由在线参与者再次提交 `room.finish` 才完成结算。结算结果固定为 `finished`——持久层只接受该值，
因此「对手未归」不是一个独立结果字面量，只能由窗口已过这一事实与 `disconnected` 快照共同表达。
没有服务端定时判负，也没有自动结算。
候场房间若再也没有任何命令，其席位会保留到进程停止。

窗口判定与清扫共用同一时间源（`RoomService` 注入的 `LongSupplier`），断线登记在 owner 内执行，
不阻塞 Netty IO 线程；登记失败时输出稳定标记 `ROOM_DISCONNECT_REJECTED`。
${monitoring ? _monitorReadme : _disabledMonitorReadme}
### 关闭顺序

`ServerEndpoint`、${monitoring ? '`GameMonitor`、' : ''}`RoomService`、owner 执行域、认证执行域、`RedisTokenStore`、`MongoGamePersistence` 依次关闭。
关闭只停止准入，不持久化房间；重启后房间不可恢复，账号与配置快照仍可从存储与文件恢复。

### 构建与质量门禁

普通 `mvn clean verify` 只做编译与 JUnit；质量插件仅在显式 profile 下启用：

```powershell
mvn -B -ntp -s verification/maven-settings.xml "-Dmaven.repo.local=verification/maven-repository" clean verify
mvn -B -ntp -s verification/maven-settings.xml "-Dmaven.repo.local=verification/maven-repository" -Pquality clean verify
```

`quality` profile 执行 Checkstyle（换行、文件/方法长度、星号 import、public 类型文件名）、PMD `EmptyCatchBlock`（均含测试源码）、
SpotBugs（threshold 与 failThreshold 均为 High）与 JaCoCo，任一失败阻断交付。JaCoCo 报告覆盖 vendored 与生成源码，
阈值只约束 `group.zn.zero.prototype.*` 的 BUNDLE 聚合：LINE ≥ 60%、BRANCH ≥ 50%，按 `group/zn/zero/prototype/**/*.class` 筛选生成类。
规则文件在 `config/checkstyle/zero-checkstyle.xml` 与 `config/pmd/zero-pmd-ruleset.xml`，不继承父 POM、不引用绝对路径或私有 SNAPSHOT。
质量门禁只证明本机静态与覆盖结论，不代表真实依赖、外部监控、部署或容量验收。
''';

/// 只有启用监控时才交付的运行说明。
const _monitorReadme = r'''### 进程内监控

监控随游戏进程启动，先于业务端口绑定；默认端口 18082，可用第二个参数或 `ZERO_GAME_MONITOR_PORT` 覆盖，`0` 表示系统分配。
运行凭据来自 `ZERO_GAME_MONITOR_BEARER_TOKEN`（32-128 个 URL 安全字符），与 Redis/Mongo 凭据没有任何复用关系。
`GET /metrics`、`/health`、`/ready` 全部要求 `Authorization: Bearer <token>`；端点只监听 127.0.0.1，不提供 TLS、写接口或跨进程聚合。
`/ready` 表示「最近一次采样成功且未过期」，不表示 Redis/Mongo 可达：首个采样完成前返回 503，采样失败或帧过期后回落为 503，恢复后自动回到 200；`/health` 只表示进程存活。
监控绑定失败（端口占用、凭据非法）以 `GAME_MONITOR_ERROR <code>` 非零退出，并回滚已打开的 Mongo、Redis、房间与执行域。
采样间隔、heap 告警比率与持续秒数固化在 `monitor-schema.json`；外部 Prometheus/Grafana 资产在 `observability/`。指标覆盖 JVM/进程/监控自身，并新增游戏接入的 `zero_game_connections`、`zero_game_requests_in_flight`、`zero_game_requests_total{outcome}`（success/error/busy/invalid）。详细计数与失败语义见 observability/README.md；房间/资产/结算指标仍未提供。

''';

/// 关闭能力的真实运行边界。
const _disabledMonitorReadme = '''### 监控未启用

本组合不创建监控采样器、HTTP端点或接入指标桥接；无需 ZERO_GAME_MONITOR_BEARER_TOKEN。
PrototypeServer 只接受业务端口，不读取 ZERO_GAME_MONITOR_PORT；不生成 monitor-schema.json 和 observability 资产。
重新启用监控需要修改蓝图并重新生成、构建与启动。

''';
