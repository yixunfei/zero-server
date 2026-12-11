# 2026-10-24 网络诊断生成（0.x）

新增 `network.loopback-probe-v1`，用于独立空白工程中的本机传输诊断。它不替换现有账号长连接、HTTP 文档接口或玩家协议；现有帧格式和存储格式无迁移。若已有业务声明使用 900001/900002，诊断生成会阻断，不能覆盖原注册表。

## 引导与生成

项目与需求页新增“本机网络诊断”，可选 TCP、WebSocket 或两者。应用层写入已确认诊断需求、无业务状态的资源 owner、显式失败契约和四类验收。再次应用只更新诊断需求，不清空已有业务；混入其他架构/数据域/技术选择会阻断生成。

生成选择必须使用 `127.0.0.1`、`zero-binary-v1` 帧和 `json-gson` payload。运行时端口为 0，启动后输出真实端口。未知 transport、codec、配置键、未确认需求或缺少验收均拒绝；不因选项枚举存在而声称实现已支持。

新模块 `zero-net-probe` 依赖 `zero-net`、`zero-protocol-json`。`ProbeServer` 借用受管执行器，生成组合根使用 `ZeroRuntimeExecutors` 创建并关闭资源。生成物包含固定第三方版本、vendor 源码、来源哈希、实现报告、蓝图与文件所有权；不依赖原项目 SNAPSHOT 或原 checkout。

## 局部协议契约

| 项目 | 契约 |
| --- | --- |
| TCP | 四字节大端帧体长度 + 原有 ZeroBinaryFrame |
| WebSocket | `/probe`，binary message，可分片，拒绝 text |
| 预算 | 共用帧体最多 65532 字节；TCP 含前缀 65536 字节 |
| 协议 | 900001 ping、900002 echo；版本 1、flags 0、空扩展 |
| ping | 请求 `{"requestId":"r1"}`；响应 `{"requestId":"r1","pong":"pong"}` |
| echo | 请求和响应 `{"requestId":"r2","text":"hello"}` |
| requestId | `[A-Za-z0-9][A-Za-z0-9_.-]{0,127}` |
| text | 合法 Unicode，UTF-8 最多 4096 字节，允许空串 |

JSON 校验先于 Gson DTO 解码，拒绝重复/未知字段、非字符串、非法 UTF-8、尾随 JSON、未配对代理项及字节预算超限。

可解码错误沿用请求协议 ID，响应版本 1、flags 0，payload 只包含 `errorCode`：`ZERO-PROBE-UNKNOWN-PROTOCOL`、`ZERO-PROBE-UNSUPPORTED-HEADER` 或 `ZERO-PROBE-INVALID-PAYLOAD`。非法 framing、非空扩展（codec 拒绝）、WS 文本或超大 message 关闭连接。错误路径不能完成 `/probe` 握手，客户端在期限内失败；不承诺额外 HTTP 404 管理入口。

## 客户端与生命周期

`TcpProbeClient` 用 NIO selector 将连接、写入和拆包读取纳入 3 秒总期限。`WebSocketProbeClient` 使用 JDK HttpClient、注入执行器和有界分片累计缓冲，握手/发送/读取共享 3 秒总期限。客户端逐次创建独立连接并校验协议头、requestId、pong/回显内容；不重试、不复用超时连接，也不承诺会话恢复。失败与完成都回收资源。

生成 `NetworkProbeMain` 支持 `self-test`、`serve` 和 `client tcp|websocket PORT ping|echo REQUEST_ID [TEXT | --text-file PATH]`。`serve` 按回车或 stdin EOF 正常关闭；所选服务监听端口始终动态分配。启动失败会停止已启动监听。可执行命令见生成 README。

Windows JDK 命令行参数受本机字符集影响时，使用 `echo REQUEST_ID --text-file PATH` 从严格 UTF-8 文件读取完整 Unicode。输入读取有 4096 字节预算，保留换行，非法编码在发请求前拒绝。

## 验证与剩余范围

验收记录见 [VERIFY](../../tasks/archive/20261024-network-protocol-clients/VERIFY.md)。生成物的 Maven `No tests to run` 不计行为证据，独立 `self-test` 和跨 JVM CLI 才验证运行行为；仓库 JUnit 负责异常帧、超时和资源边界。

本切片没有玩家/数据域访问，不能据此声称已完成公网鉴权、TLS、GM、全局连接配额、服务端空闲连接期限、吞吐/长稳、UDP/KCP、其他 codec、自动重连或 GUI 客户端。HTTP 服务身份接口保持已有独立边界。后续按 NET/PROTO/TEST 台账逐项推进，不将整族标记完成。
