# TCP/WebSocket 业务与 CSV 启动配置

PowerShell 示例中的 `$env:ZERO_WORK` 指向你选择的工作目录，`$env:ZERO_DOCKER_ROOT` 指向外部服务数据目录。请按本机环境设置所需变量。

更新：2026-11-01。精确 profile 为 `network.handler-config-v1`，支持 TCP、WebSocket 或双传输。业务实现使用完整校验后的同一不可变 `GameConfig`，不需要自行创建线程池、加载配置或装配网络。

工作台展开“业务网络与CSV启动配置”，选择传输、编辑 schema 后点击“应用业务网络与CSV配置组合”，再进入组合审查。schema 沿用 [CSV 契约](../prototype/generation-contract.zh-CN.md)：1–16 张表，显式类型、主键与标量引用。空表合法；加载期间配置目录必须保持静止，修改 CSV 后重启。

也可在 `tools/prototype-builder/packages/prototype-infrastructure` 运行：

```powershell
dart run tool/generate_network_config.dart ../../../.. $env:ZERO_WORK/my-server tcp,websocket $env:ZERO_WORK/inputs/config-schema.json
```

最小 schema 示例：

```json
{"tables":[{"name":"messages","file":"messages.csv","primary":"id","fields":[{"name":"id","type":"int32"},{"name":"title","type":"string"}]}]}
```

来源与输出目录不能互相包含。工程包含固定 vendor 源码、配置类型、CSV 样例、契约测试与 quality，不需要仓库父 POM 或预装框架 SNAPSHOT。在生成目录运行：

```powershell
mvn -Pquality clean verify dependency:copy-dependencies
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkConfigMain config
```

POSIX classpath 分隔符为 `:`。`CONFIG_OK` 表示完整配置已加载，随后 `BUSINESS_READY` 输出实际回环端口；未选传输为 -1。默认响应包含配置总行数。回车/EOF 或 Ctrl+C 关闭。协议、帧预算、共享 IO、64 个异步在途限制及未知结果语义沿用 [业务网络接入](net-full-flow.zh-CN.md)。没有业务认证/TLS、全局连接配额、空闲期限或生产容量声明。

在自己的包实现线程安全 `GreetingService`。工厂在启动线程调用一次，可捕获 schema 生成的强类型快照：

```java
try (var app = new NetworkConfigMain(Path.of("config"), HandlerServer.SELECTED,
        config -> name -> config.messages().find(1).orElseThrow().title() + name)) {
    System.in.read();
}
```

业务配置键是否必需由用户工厂校验；此例缺少键时启动失败。`app.config()` 返回同一不可变快照，可并发读取，关闭后仍可读。用户业务资源由用户拥有和关闭；框架借用工厂返回的 service。

组合根先校验参数、完整加载所有表并校验引用，再创建 service，最后创建 `HandlerServer`。配置加载的临时受管 IO 在返回或失败前关闭；配置/工厂失败没有网络资源。监听绑定失败由 HandlerServer 回滚。关闭先停止准入、有界排空，再释放监听/网络 IO/业务域，保留失败与中断；3 秒排空不是整个进程硬退出期限。配置有逐文件读取预算，没有整个启动 IO 的硬超时。

配置的源码闭包固有包含 zero-log/zero-monitor，但不会创建采样器、监控监听或索取监控凭据。新组合不包含诊断/KCP、数据库/RPC/GM，也不开放任意混装。需从空白或本组合未绑定设计显式应用，不会清空其他设计。

向同一输出目录生成各自规范的独立网络、独立 CSV 或本组合可切换，移除关闭能力的受管文件；用户新增文件保留，修改受管文件则拒绝。生成后 `blueprint.json` 可原样重导入再生成。quality 保持 Checkstyle/PMD/SpotBugs 及生成胶合 LINE≥60%、BRANCH≥50%。

证据、未验边界和续接见 [plan016](../../plans/plan016-业务网络与CSV启动配置组合.md)，迁移见 [0.x 说明](../migrations/20261101-network-config-composition.zh-CN.md)。
