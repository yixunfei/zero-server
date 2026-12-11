# zeroServer 网络完整链路说明

需要在同一进程装配TCP/WebSocket业务与JVM监控时，使用[显式组合指南](network-monitor-generation.zh-CN.md)；旧独立网络诊断profile不隐式获得监控监听。

本文档说明阶段 2B 当前从协议生成到网络接入、业务分发和 session 管理的完整链路。该链路用于固定模块边界和使用方式，不代表生产级登录、鉴权、限流或 GM API 已完成。

已有 `local + net` Server 模板（当前新生成工程装配编译受阻）和 `ZeroServerTcpApplication` 生命周期门面，具体命令见[快速上手](../quickstart.zh-CN.md#3-生成并运行业务原型)。下文保留 `zero-logic` 示例与生产生命周期的接线边界。

## 2026-11-06：服务连接准入与初始化

可组合无房间服务的 TCP/WebSocket 入口由同一服务组合根拥有 `NettyConnectionAdmission`。N 为握手前至实际关闭的共享准入数，每个监听器另有一个接入/拒绝临时槽；用户态已接受 channel 最多 N+监听器数，操作系统 backlog 另计。`stopAccepting()` 结束新接入并确认父级交接静止，已有连接随后排空；完整 `termination()` 才证明资源结束。

`NettyInitializationOptions` 从 parent 接受连接起使用单调绝对期限，包含 worker 注册等待，后续字节不续期。旧构造默认10秒 `TRANSPORT_READY`：无TLS的TCP注册就绪、有TLS须握手成功、WebSocket须实际Upgrade。TLS的 `ConnectionListener.onOpen` 在成功握手之后触发。需要自有认证协议时显式选择 `APPLICATION_AUTHENTICATED`，在可信身份与同连接主体校验之后、业务派发之前调用 `ConnectionInitialization.completeInitialization()` 并检查返回值；它不负责验证身份，false 表示已过期/关闭/缺少受管记录，不能继续派发或重启期限。

生成 `ServiceNetwork` 已承担上述认证接线，用户业务无需补内部胶水。`runtime.network.initializationTimeoutMillis` 默认10000毫秒，范围1–300000；项目/服务/运行覆盖的最终值及来源见装配报告。到期请求关闭但不提前释放仍未实际关闭的连接名额；worker与业务执行前重查绝对时刻，迟到调度不能使过期连接重新有效。初始化不等同部分消息读取、响应写出或全请求期限；后几项仍在 plan027 实施。

框架原quality127项包含真实TCP/WS、注册/关闭交汇与TLS回调时序；新仓库外混合工程通过原quality20项及六能力业务、共享容量恢复和再生成保护。证据范围见[本轮迁移](../migrations/20261105-demand-driven-architecture.zh-CN.md)；生成层短期限变化探针仍在补验，框架TLS验收不表示可组合输出已经接入公网TLS。

## 1. 模块边界

```text
.si / protoId.txt
  -> zero-codegen
  -> generated DTO / codec / ProtocolIds / dispatcher / BO
  -> zero-protocol ProtocolFrame / ZeroBinaryFrameCodec
  -> zero-net IServer / IConnection / ServerFrameHandler
  -> zero-logic LogicSessionManager / generated BO implementation
```

当前职责划分：

- `zero-codegen` 只负责生成协议产物，不参与服务器运行时。
- `zero-protocol` 负责协议定义、payload codec、frame codec 和二进制 reader/writer，不依赖 Netty。
- `zero-net` 只负责传输层 server、connection、frame 收发和 HTTP 最小请求响应，不保存玩家、账号或场景业务 session。
- `zero-logic` 承载业务示例、业务 session 示例和跨模块 smoke flow，可依赖 `zero-net`、`zero-protocol` 和 test scope 的 `zero-codegen`。

IO 资源由 `zero-net` 的 `NettyIoResources` 统一创建和回收。默认构造保持每服务独占，
需要 runtime 管理时在组合根安装 `NetworkRuntime.ioModule(options)`，server provider 声明
`require(NetworkRuntime.IO_RESOURCES)` 并通过新增构造参数借用资源；业务 BO 不接触 EventLoop。
共享组的服务器各自跟踪并关闭自己的连接，IO 资源最后由 runtime 释放。完整 API 与停止语义见
[资源治理迁移说明](../migrations/20260923-performance-third.md)。

## 2. 当前完整请求流程

1. 使用 `.si` 和 `protoId.txt` 定义协议。
2. `ProtocolCodegenRunner` 生成 Java DTO、payload codec、`ProtocolIds`、`XXXEventBO` 和 `GeneratedProtocolDispatcher`。
3. 客户端或测试侧用生成 codec 把 DTO 写成 payload。
4. payload 被封装为 `ProtocolFrame`。
5. TCP 场景下，`NettyTcpServer` 外层使用 4 字节长度字段处理粘包/拆包，内部用 `ZeroBinaryFrameCodec` 编解码 `ProtocolFrame`。
6. `ServerFrameHandler` 在业务 executor 中执行，不在 Netty IO 线程中跑业务逻辑。
7. handler 使用 `LogicSessionManager.open(connection)` 创建或获取业务 session，记录请求次数、最近请求时间、渠道等属性。
8. handler 调用 `GeneratedProtocolDispatcher.dispatchFrame(frame)`，直接读取帧持有的稳定 payload，避免先调用 `frame.payload()` 复制数组。
9. dispatcher 解码完整 payload，拒绝对象外尾随字节后调用已注册的 `XXXEventBO`；未知协议号返回 `false`。
10. handler 根据业务处理结果编码响应 `ProtocolFrame` 并通过 `IConnection.sendFrame` 写回。
11. TCP 连接关闭时通过 `ConnectionListener.onClose` 清理业务 session。

## 3. 切换与使用说明

### 从旧网络 API 切换

- `NetServer` 已迁移为 `IServer`。
- `NetServerOptions` 已迁移为 `ServerOptions`。
- `TransportType` 已迁移为 `ServerType`。
- `NetCodecType` 已迁移为 `ServerCodecType`。
- `NetFrameHandler` 已迁移为 `ServerFrameHandler`。
- `zero-net.session.*` 不再承载业务 session；业务 session 示例位于 `zero-logic.session`。

### 生成物放置规则

启动阶段完成 BO 注册，再将 dispatcher 安全发布到业务 executor；注册与分发不得并发。业务执行域仍负责 BO 状态的线程安全。已有数组调用方可继续使用 `dispatch(protocolId, payload)`，调用期间保持数组稳定；两种入口均在畸形输入时抛出带协议错误码的异常，不执行 BO。

重新执行原协议生成命令即可更新 dispatcher 和 codec。`--genBoImpl true` 仅创建缺失的实现模板，保留已有 BOImp；如果 DSL 修改了接口，需手工适配业务实现并编译验证。脚手架 `--apply` 管理其 ownership 清单，不会自动重生成普通协议产物。完整步骤见 [codegen 对接迁移](../migrations/20260923-codegen-integration.md)。

生成的 dispatcher 会 import 生成 BO 接口和 DTO codec。因此：

- 不要把业务协议 dispatcher 放进框架核心 `zero-net` 模块，否则会让 `zero-net` 反向依赖业务 BO。
- 推荐把 DTO、codec、ProtocolIds 放在协议模块或业务协议包。
- 推荐把 BO、BOImp、dispatcher 放在业务模块、游戏服装配模块或示例 `zero-logic` 中。
- 如果要拆分输出目录，可使用 `--outJavaDto`、`--outJavaProtocol`、`--outJavaBo`、`--outJavaDispatcher` 和对应 `--java*Pkg` 参数，但必须检查依赖方向。

### 传输类型切换

- TCP：当前核心主线，适合长连接请求；外层 4 字节长度字段只属于 `zero-net` TCP 包帧，不改变 `zero-protocol` frame 格式。
- UDP：当前为一报一帧的最小无连接语义，`NettyUdpConnection` 是单次远端地址上下文，不代表可靠业务 session。
- HTTP：当前是 Netty `codec-http` 最小请求/响应模型，不提供生产 REST 路由、GM 鉴权或审计。
- KCP：显式选择 `zero-net-kcp` Adapter，已实现 java-Kcp + TCP 登录票据闭环；设计、认证包格式与资源约束见 [KCP 契约](../reference/kcp-transport-contract.zh-CN.md)。
- WebSocket / JSON / Protobuf：当前只保留 `ServerType` / `ServerCodecType` 扩展口，未实现具体 server 或 codec。

### session 使用边界

- `IConnection.attributes()` 只放连接级、传输层临时属性。
- `LogicSession` 才是业务 session 示例，可记录请求频率、请求间隔、渠道编码等业务相关信息。
- TCP session 可按连接生命周期打开和关闭。
- UDP 没有真实连接生命周期，不能直接套用 TCP session 语义。
- KCP 以已认证 TCP 签发的 conv/密钥/有效期和首次 UDP 地址建立独立绑定；回退必须校验原控制连接拥有权，不自动重放请求。

## 4. 当前验证

`zero-logic` 新增 `CodegenProtocolNetSessionFlowTest`，覆盖：

- 临时 `.si` / `protoId.txt`。
- `ProtocolCodegenRunner` 生成 Java 协议产物。
- 动态编译并加载生成 DTO、codec、BO、dispatcher。
- 生成 codec 编码 payload。
- `ZeroBinaryFrameCodec` 编解码 `ProtocolFrame`。
- `NettyTcpServer` 启动、收包、回包和关闭。
- `LogicSessionManager` 记录渠道与请求计数。
- `GeneratedProtocolDispatcher` 调用生成 BO。

## 5. 后续风险

- 业务 executor 可通过 `ZeroRuntimeExecutors` 统一管理并由应用关闭；Netty IO 由 `NettyIoResources` 统一管理，默认独占或由 runtime 显式装配。业务 executor 由调用方传入。
- 生成 dispatcher 当前同步调用 BO，响应生成仍由 handler 或业务层负责。
- KCP 的独立设计与针对性测试见上述契约；WebSocket、JSON/Protobuf 和生产 HTTP 路由仍需独立 Design Proposal 与验证。
- 如果后续修改 dispatcher 返回值、异步语义或协议线格式，属于高风险协议契约变更，必须单独确认。

## 6. 显式启用生产 TCP 生命周期

local/prototype 路径保持原有语义：未传入 `ProductionNetworkLifecycle` 时，TCP 连接建立后立即触发 `ConnectionListener.onOpen`，首个 `ProtocolFrame` 直接投递业务 executor。生产路径必须同时满足以下条件：

1. 配置 `zero.net.lifecycle.enabled=true`。
2. 对 `ZeroProductionRuntimeBuilder` 显式调用 `networkPolicy(...)`；按需调用 `networkRateLimiter(...)`、`securityChain(...)` 和 `networkObserver(...)`。未注入限流器不限制速率，未注入安全链由 `ProductionNetworkPolicy` 自己完成鉴权，未注入 observer 使用 no-op。
3. builder 必须使用 remote IO 不会内联的 `ZeroRuntimeExecutors`，否则在构建组件图前 fail-fast。
4. 从已构建 runtime 调用 `require(NetworkRuntime.NETWORK_LIFECYCLE)` 取得生命周期组合；该键位于 `zero-runtime-net`。
5. 调用带 `ProductionNetworkLifecycle` 参数的 `ServerFactory.tcp(...)` 或 `NettyTcpServer` 构造。

显式启用后的连接流程：

```text
ACCEPTED
  -> HANDSHAKING（首帧只做有界、非阻塞校验）
  -> AUTHENTICATING（投递到受管 remote IO executor）
  -> 重连协调端口（需要修改玩家状态时只发 player actor 消息）
  -> ESTABLISHED
  -> 业务 executor / generated dispatcher
```

握手、鉴权、心跳、队列预算或限流失败时，连接绑定 `NetErrorCode`、发出 observer 事件并关闭；首轮实现不会新增客户端错误响应 frame，因此不改变现有协议线格式。默认握手/鉴权超时分别为 5 秒和 10 秒，心跳检查默认关闭，启用后间隔 15 秒、允许丢失 2 次，重连窗口 30 秒，单连接入站 frame 预算 1024；这些值均可配置，正式部署必须按游戏类型和容量测试覆盖。

当前切片只覆盖 TCP 最小治理，不包含真实账号/token 鉴权、TLS、WAF、DDoS 防护、完整网关、UDP/KCP/WebSocket 生命周期或生产容量承诺。

## 7. 将 IO 资源交给组合根

已有 server 构造无需修改。需要多个服务显式共享 IO 时，应用组合根可以使用以下 provider 模式。
`frameCodec`、`handler`、`listener` 和 `managedLogicExecutor` 来自应用现有装配；BO 不访问资源句柄。

```java
var options = ServerOptions.tcp("127.0.0.1", 9000).withIoThreads(1, 4);
var serverKey = ComponentKey.single("app.tcp", NettyTcpServer.class);
var serverProvider = RuntimeProviders.create(
        ComponentDescriptor.builder(ComponentId.of("app.tcp"))
                .provide(serverKey).require(NetworkRuntime.IO_RESOURCES).build(),
        context -> {
            var server = new NettyTcpServer(options, frameCodec, handler, listener,
                    managedLogicExecutor, null, null,
                    context.require(NetworkRuntime.IO_RESOURCES));
            return ComponentContribution.builder().bind(serverKey, server)
                    .lifecycle(server).build();
        });
var runtime = ProductionAssembly.builder(config)
        .install(NetworkRuntime.ioModule(options))
        .install(RuntimeModule.of("app.tcp", List.of(serverProvider), serverKey))
        .build();
runtime.start();
```

应用退出时调用 `runtime.close()`。依赖声明让 runtime 先停止 server、关闭它接受的连接，再释放 IO 组；
创建后续组件失败也会回滚。需要生产鉴权/TLS 时仍显式传入既有 lifecycle/TLS 参数。
`ioModule` 是可选扩展，最小 local/bootstrap 不会因此自动增加 Netty 线程。
直接嵌入使用 `NettyIoResources.open(options)` 时，由组合根按相同顺序关闭所有借用服务器和 IO 资源。
# 2026-09-28 报告核实补充

网络接入必须先选择传输契约：生产 TCP 传入 `ProductionNetworkLifecycle`；自带安全协议的低层 TCP 才使用 `tcpUnmanaged`；UDP 需要地址上下文时使用带 `ConnectionListener`/`UdpSessionOptions` 的重载。KCP 使用独立 `KcpServer`，不通过裸 TCP/UDP 工厂隐式启用；[Java 联调例子](../../examples/kcp-tcp-login/README.zh-CN.md)覆盖登录、收发和回退。

## KCP 场景化接入

通过可选 zero-runtime-kcp 的 KcpRuntime.module 安装，KcpClient 自动建链/心跳，KcpRecovery 显式恢复或回退；控制面下发权威配置而不是手抄参数。[场景与配置指南](kcp-scenarios.zh-CN.md)列出五个预设、预算和业务边界。

## TCP/WebSocket 受管业务入口（2026-10-30）

需要跨连接/传输限制异步业务在途时，用 `BoundedFrameHandler(delegate, runtime.remoteIoExecutor(), 64)` 共享准入。预算覆盖提交前到委托结果实际完成，封装不创建执行器或内部队列；调用方取消结果不会取消业务或释放尚在执行的名额。Netty外层可用直接执行器调用此轻量准入，再由封装切到受管业务域；不要在封装外先无界提交。受管执行器必须不内联。

关闭由组合根先 `handler.close()` 停止准入，再有界等待 `handler.drained()`，最后关闭监听、IO owner与执行域；排空只代表业务完成，不代表响应已送达。超时或中断应继续清理、聚合失败并保留中断。关闭后准入使用 `ZERO-NET-HANDLER-CLOSED`，溢出使用 `ZERO-NET-INBOUND-OVERFLOW`；具体连接如何报告失败由传输契约决定。

生成器的独立TCP/WS业务样例、协议与扩展方式见[生成契约](../prototype/generation-contract.zh-CN.md)和[迁移说明](../migrations/20261030-managed-handler-generation.zh-CN.md)。该loopback样例不替代认证、连接配额、持久状态或公网生产接入。
