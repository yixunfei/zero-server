# TCP/WebSocket 业务接入与 JVM 监控

PowerShell 示例中的 `$env:ZERO_WORK` 指向你选择的工作目录，`$env:ZERO_DOCKER_ROOT` 指向外部服务数据目录。请按本机环境设置所需变量。

更新：2026-10-31。精确 profile：`network.handler-monitor-v1`。它将现有无状态业务 handler 与本机 JVM 监控接入同一进程，支持 TCP、WebSocket 或两者；不开放其他能力混装。

在现有 Flutter 工作台的网络选择区选择 TCP/WebSocket，点击“添加TCP/WebSocket业务与JVM监控组合”，再进入组合审查。选择 UDP/KCP 时该操作禁用；已有其他需求不会被清空或隐式转换。监控 schema 沿用独立监控默认值，高级定制通过共享应用用例和 CLI 的 schema 输入。

也可在 `tools/prototype-builder/packages/prototype-infrastructure` 运行：

```powershell
# monitor-schema.json 内容可为 {}；来源与输出目录必须互不包含。
dart run tool/generate_network_monitor.dart ../../../.. $env:ZERO_WORK/my-server tcp,websocket $env:ZERO_WORK/inputs/monitor-schema.json
```

Java21/Maven 工程只依赖所复制的 vendor 源码和固定第三方依赖，不需要父级 checkout 或安装框架 SNAPSHOT。在生成目录运行：

```powershell
mvn -Pquality clean verify dependency:copy-dependencies
# 通过运行环境提供 ZERO_MONITOR_BEARER_TOKEN，不放入工程或命令参数。
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkMonitorMain 0
```

POSIX classpath 分隔符为 `:`。凭据为 32–128 位 URL-safe ASCII。`MONITOR_LISTEN` 输出实际监控端口，`BUSINESS_READY` 输出业务端口；未选传输为 -1。回车/EOF 或 Ctrl+C 关闭。三个监控端点 `/metrics`、`/health`、`/ready` 均要求 `Authorization: Bearer`；ready 仅表示 JVM 样本新鲜，不表示业务接入可用。Prometheus/Grafana 资产仅提供示例。

业务协议沿用 [网络接入指南](net-full-flow.zh-CN.md)：910001/version1/flags0/无扩展，payload 是大端 8 字节关联号加严格 UTF8 文本，输入输出各最多 4096 字节。TCP 带四字节长度前缀，WebSocket 为 `/business` binary frame，完整帧预算 8192 字节。无业务认证、TLS、自动重试、重连或持久状态承诺。

组合根在取得资源前校验端口、所选传输、业务对象和监控凭据，随后启动监控和 `HandlerServer`。共享一个网络 IO owner（1 接入/2 工作线程）、一个受管业务域和跨传输 64 在途预算。监控另拥有采样和 HTTP 执行器。任一步失败回滚已取得资源；关闭先停止业务准入并最多排空 3 秒，再关监听、IO、业务域、监控及监控执行器，聚合失败并保留中断。各资源还有自己的关闭期限，3 秒不是进程硬退出期限。监控 HTTP 预算使用 JDK 进程级属性，须在其他 JDK HTTP server 创建前装配。

在用户包中实现线程安全 `GreetingService`，注入 `new NetworkMonitorMain(HandlerServer.SELECTED, service, monitorPort, token)`；无需管理线程池。用户资源仍归用户，组合根只借用 service。业务异常或输出超预算关闭相应连接；关闭期间可能出现已执行但响应未送达的未知结果。

同一目录可使用各自规范蓝图生成独立网络、独立监控或本组合；切换清理失选能力受管文件，保留用户新增文件，手改受管文件会拒绝覆盖。来源闭包不包含诊断/KCP、RPC、数据 provider、日志或 GM 模块。quality 沿用 Checkstyle/PMD/SpotBugs 和生成代码聚合 LINE≥60%、BRANCH≥50%。

验收证据与限制见 [plan015](../../plans/plan015-TCP与WebSocket业务监控组合.md)，迁移见 [0.x 说明](../migrations/20261031-network-monitor-composition.zh-CN.md)。没有全局连接配额、服务端空闲期限、生产容量或长稳证明。
