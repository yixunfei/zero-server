# 业务网络与PostgreSQL文档组合

更新：2026-11-01。精确profile `network.handler-postgresql-data-v1`；支持TCP、WebSocket及双传输，复用既有文本业务协议与JsonDocumentApi，不开放任意能力/provider混装。

## 生成与运行

在 `tools/prototype-builder/packages/prototype-infrastructure` 执行：

```powershell
dart run tool/generate_network_postgresql_data.dart <repository> <output> tcp,websocket
```

末参数也可为tcp或websocket。工作台需求页使用“添加TCP/WebSocket业务与PostgreSQL文档组合”，复用上方传输选择，UDP/KCP选择时禁用。导入blueprint.json恢复设计，来源/绑定仍需精确匹配。

运行前准备JDK21、Maven及可连接的PostgreSQL，给专用账户提供该数据库内建表及CRUD权限。通过进程环境提供ZERO_POSTGRESQL_URL（例如jdbc:postgresql://127.0.0.1:5432/example）、ZERO_POSTGRES_USER、ZERO_POSTGRES_PASSWORD；可用ZERO_POSTGRESQL_TABLE选择独立SQL表名，默认zero_data_object。复用既有PostgresqlDriverSettings的系统属性优先规则，勿把密码写到命令行、URL、工程或日志。

在输出目录执行：

```powershell
mvn -B -ntp -Pquality clean verify dependency:copy-dependencies
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkPostgresqlDataMain
```

POSIX classpath分隔符为冒号。构建中的数据库契约测试使用随机表并只删自己的表；需要同一环境配置，完整验收应检查无跳过。缺配置时数据库测试明确跳过，不能据此宣称数据库已验收。quality保留Checkstyle、PMD、SpotBugs及原LINE≥60%/BRANCH≥50%胶合代码门槛。

BUSINESS_READY给出实际端口，未选为-1；回车/EOF或Ctrl+C关闭。只绑定127.0.0.1，不提供业务认证/TLS或生产部署。

## 文档请求与持久性

协议保持910001/version1/flags0/无扩展；TCP四字节长度前缀，WS binary路径/business，载荷为大端int64关联号及严格UTF8文本，响应沿用关联号。完整帧8192，文本输入输出各4096字节；默认文档业务再限制请求2048 UTF8字节。超出输入预算返回INVALID_REQUEST，不执行数据库操作。

文本示例：

```json
{"operation":"create","domain":"documents","id":"one","expectedVersion":"0","operationId":"create-one","document":{"message":"你好"}}
```

随后发送 `{"operation":"read","domain":"documents","id":"one"}`；update/delete需当前expectedVersion及新operationId，delete不带document。版本为十进制字符串。响应为ok/result或ok/errorCode，不暴露后端异常。

单域documents和namespace postgresql-v1固定，使用原PostgresqlDriverEnvelopeStore bytea信封；相同数据库/表/命名空间跨连接、传输与进程共享，重启保留数据和墓碑。单文档CAS；删除不复用id，仅回放最后一次相同operationId与相同意图，相同ID不同意图冲突，不保证历史收据或跨文档事务。

读取失败返回READ_FAILED；写入阶段异常转为WRITE_UNKNOWN，连接中断或超时可能已提交，先查询原键，不自动重试或回退内存。外部写入超大文档或自定义工厂绕过默认请求预算时，默认业务对超出4096字节的返回保守映射WRITE_UNKNOWN；小响应不代表原数据未写入。需要访问大文档时另行明确协议/预算契约。

## 业务扩展与资源所有权

用户新文件可注入业务实现：

```java
new NetworkPostgresqlDataMain(HandlerServer.SELECTED,
    PostgresqlDriverSettings.fromSystemProperties(),
    api -> request -> NetworkPostgresqlDataMain.executeDocument(api, request));
```

工厂在启动线程调用一次，先于监听；可替换为自己的线程安全GreetingService，借用同一JsonDocumentApi。自定义业务须遵守响应上限，不重复创建连接池/线程池，不在关闭后使用借用API。自有业务资源由用户关闭。新增用户文件再生成保留，受管文件修改时明确拒绝；显式切换组合会按ownership移除旧受管文件。

组合根拥有唯一最多8连接的池。等待连接3秒、建连/读socket各2秒、statement/lock_timeout各2秒；连接初始化实际执行建表及信封列读取探测后才创建业务与监听。JDBC在既有受管虚拟线程域，共享64在途；网络IO不阻塞执行JDBC。全应用1接入/2IO线程，TCP顺序队列16帧/8192字节；过载关闭连接，无全局连接配额或空闲期限。

配置/连接/工厂/绑定失败反向释放；不撤销已提交数据。关闭停止准入、最多排空3秒，再关闭监听/IO/执行域，最后池；聚合关闭失败并保留中断。超期业务可能被中断，提交结果未知，各资源另有期限，3秒不是进程硬退出期限。

日志仅本组合选用SLF4J API/simple2.0.17，匹配Hikari7.1且单binding；默认WARN/stderr，关闭Hikari内部日志，入口/API给出稳定错误码。覆盖第三方日志级别后须自行核对敏感信息。

## 验证及边界

实际证据与命令见[plan018](../../plans/plan018-业务网络与PostgreSQL文档组合.md)，行为迁移见[0.x说明](../migrations/20261101-network-postgresql-data-composition.zh-CN.md)。本批使用既有Maven缓存和隔离PG16.6；新profile不进入旧24 profile源码归档。productionReady=false，未承诺全新缓存、物理Ctrl+C、容量/长稳/SLO、认证/TLS、任意provider混装或发布。
