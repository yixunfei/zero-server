# zero-net-probe

[模块接入卡](../examples/module-access/zero-net-probe.md)给出依赖坐标、代码入口和验证命令。

独立本机诊断模块，复用 Netty TCP/WebSocket/UDP/KCP、ZeroBinaryFrame 与 JSON payload codec。

- `ProbeProtocol`：严格请求校验、ping/echo 与稳定协议错误；无业务状态。
- `ProbeServer`：仅监听 127.0.0.1；借用执行器，拥有监听与连接资源。
- `TcpProbeClient` / `WebSocketProbeClient` / `UdpProbeClient`：单次请求、3 秒总期限、有界响应校验及资源关闭。

生产依赖为 zero-net、zero-net-kcp、zero-protocol-json；zero-runtime-bootstrap 仅用于本模块测试，由生成组合根负责实际执行器生命周期。禁止反向依赖玩家、数据或 GM 模块。

协议和生成配置见 [0.x 契约](../docs/migrations/20261024-network-probe-generation.zh-CN.md)。TCP/WS/UDP 是无认证本机诊断；KCP 使用 TLS 服务身份控制面，均不作为生产业务接入方案。

UDP 使用 UdpProbeCodec 的 1200 字节单报文预算、ProbeTaskAdmission 的 64 个提交/运行名额，以及现有 UDP 地址上下文回收。ProbeServer 使用 Map<ProbeTransport, Integer> 显式组合传输。UDP 不重发、不排序、不去重，超时不代表未执行。详见 [UDP 迁移契约](../docs/migrations/20261024-network-udp-generation.zh-CN.md)。

KCP：KcpProbePolicy 固定预算，KcpProbeSettings 读取外部安全材料，ProbeServiceIdentity 校验摘要身份，KcpProbeServer 组合真实 TLS 控制面与数据面，KcpProbeClient 使用同一总期限并负责关闭。ProbeServer.port(KCP) 是 TLS 控制端口，kcpDataPort() 是 UDP 数据端口。详见 [KCP 迁移契约](../docs/migrations/20261024-network-kcp-generation.zh-CN.md)。
