# TCP/WebSocket 业务与有界内存 JSON 文档

PowerShell 示例中的 `$env:ZERO_WORK` 指向你选择的工作目录，`$env:ZERO_DOCKER_ROOT` 指向外部服务数据目录。请按本机环境设置所需变量。

更新：2026-11-01。精确 profile 为 `network.handler-memory-data-v1`，支持 TCP、WebSocket、双传输。复用既有文本业务协议与 JSON 文档 API，单域 `documents`；内存数据按应用实例隔离，重启丢失。实施和验证见 [plan017](../../plans/plan017-业务网络与有界内存文档组合.md)。

## 生成与运行

在 `tools/prototype-builder/packages/prototype-infrastructure` 执行：

```powershell
dart run tool/generate_network_memory_data.dart ../../../.. $env:ZERO_WORK/zero-acceptance/my-memory-data tcp,websocket
```

第三个参数也可为 `tcp` 或 `websocket`。工作台需求页提供“添加TCP/WebSocket业务与内存文档组合”，复用上方传输选择；UDP/KCP 不支持本组合。使用空白工程或本组合未绑定设计，额外需求、配置、来源、绑定及未知组合在写盘前阻断。

在输出目录执行：

```powershell
mvn -Pquality clean verify dependency:copy-dependencies
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkMemoryDataMain
```

需要 JDK21、Maven 和可解析依赖。POSIX classpath 使用冒号。`BUSINESS_READY` 输出实际回环端口，未选为 -1；回车/EOF 或 Ctrl+C 关闭。

## 请求与一致性

使用既有业务协议 910001/version1/flags0/无扩展。载荷为大端 int64 关联号加严格 UTF8 文本；TCP 加四字节帧长，WebSocket 使用 `/business` binary message。输入输出文本各 4096 字节、完整帧 8192 字节。默认文本请求直接交给 `JsonDocumentApi.execute`，响应保持关联号。

创建后查询：

```json
{"operation":"create","domain":"documents","id":"one","expectedVersion":"0","operationId":"create-one","document":{"message":"你好"}}
```

```json
{"operation":"read","domain":"documents","id":"one"}
```

`update` 和 `delete` 使用当前 `expectedVersion` 字符串和新的稳定 `operationId`；delete 无 document，read 无写参数。响应为 `ok/result` 或 `ok/errorCode`。沿用单文档 CAS、最后一次相同意图回放、相同 operationId 不同意图冲突和删除墓碑；不提供历史收据、跨文档事务或重启恢复。

单域 1000 条记录包含墓碑，每信封 2048 字节，元数据也占用预算，保证默认成功响应落在协议文本预算内。墓碑不回收容量且不允许复用 id。容量/字节超限沿用 `ZERO-DOCUMENT-WRITE-UNKNOWN`；查询原键确认，不自动重试，不把超时视为未执行。

## 业务扩展与生命周期

在用户自己的包新增实现和入口：

```java
try (var app = new NetworkMemoryDataMain(
        HandlerServer.SELECTED, api -> new MyGreetingService(api))) {
    // MyGreetingService 实现 GreetingService，在 greet 中按需调用 api.execute。
}
```

工厂在启动线程调用一次，数据和业务创建成功后才监听；多个连接与传输共享同一个线程安全 API。`GreetingService` 是既有文本扩展接口名称，本组合的请求语义为 JSON 文档。业务在受管 IO 域执行，无需管理线程池或拼装 store。此组合固定内存 provider，外部数据库需独立装配和验收。

框架拥有内存状态及 HandlerServer；用户借用 API，不得在应用关闭后继续调用。内存 store 无外部关闭资源，由 GC 回收；用户业务额外资源由用户关闭。工厂失败不监听，绑定失败回滚；关闭先封准入、最多排空 3 秒，再释放监听、共享 IO 与业务执行域，聚合失败并保留中断。其他资源有独立期限，3 秒不是进程硬退出期限。

网络继续使用 1 接入/2 IO 线程、64 在途预算、TCP 顺序队列 16 帧/8192 字节；超载关闭连接。仅可信本机样例，无业务认证/TLS、全局连接配额/空闲期限或生产容量承诺。`productionReady=false`。

## 继续生成与证据

用户新增文件保留；修改受管文件会拒绝。可显式切换独立网络与本组合，按 ownership 移除关闭能力的受管文件。保存的蓝图可在同来源快照往返，不自动合并旧独立数据/网络设计。

输出带来源摘要、设计/目录、文件归属和 `reports/network-memory-data-implementation.json`。quality 复用 Checkstyle、PMD、SpotBugs 及胶合源码 LINE≥60%/BRANCH≥50%。本轮的具体测试、失败记录和未验证边界见 [plan017](../../plans/plan017-业务网络与有界内存文档组合.md)，迁移见 [0.x 说明](../migrations/20261101-network-memory-data-composition.zh-CN.md)。
