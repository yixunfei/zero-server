# 2026-10-24 KCP 安全诊断生成（0.x）

用户已确认本阶段完成 TCP/WebSocket/UDP/KCP 四传输诊断生成闭环，而非整个网络候选目录。KCP 默认关闭，勾选后生成独立 TLS 控制入口及加密 KCP 数据入口，仍只允许本机 ping/echo，不访问玩家或数据域。

## 控制协议及身份

- 固定 127.0.0.1、端口 0。`ProbeServer.port(KCP)` 与 CLI `client kcp PORT` 的端口均指 **TLS TCP 控制端口**；`kcpDataPort()`/READY 的 kcp_data 为实际 UDP 端口。
- 真实 TLS 1.2/1.3；客户端同时验证信任链与 IP SAN=127.0.0.1。没有 trust-all、伪造 TLS 属性或关闭 requireControlTls。
- 复用 ProductionNetworkLifecycle、SecurityChain、KcpServer.issueConnectInfo。首帧局部 ID 900010，payload 是 43..128 字符 base64url token ASCII；SecurityNetworkPolicy 先转 SHA-256 再交给网络专用身份 provider。认证成功仅授予 network.request。
- 服务身份 JSON 严格包含 subject、tokenSha256（64 位小写十六进制）、expiresAt（ISO-8601）。单身份、启动快照、最大 16 KiB，身份最长期限 365 天。墙钟与单调寿命共同约束，过期不复活。不提供玩家授权或热撤销/热轮换。
- 认证后 900010 响应为既有 ZKCI v1 二进制连接描述，包含密钥，只在 TLS 内发送。已认证连接发送空载荷 900010 可重签并撤销旧票据。900011 请求为大端 4 字节 conv，成功响应为空载荷，撤销前校验控制连接所有权。
- 控制头 version=1、flags=0、空扩展；TCP 四字节长度前缀，帧体最大 4096。未知/畸形控制命令关闭连接，不回显秘密。此 profile 局部 ID 不扩充全局业务 ID 注册表。

## 参数与失败语义

KCP 复用现有 BALANCED 引擎及 Java KcpClient，固定 ChaCha20-Poly1305、无 FEC、固定地址。算法 MTU 1200、数据报总预算 1472；最大业务帧 32768，每会话队列 16 帧、待确认分段 512，最多 64 会话/票据，总入站预算 4 MiB。

控制面 socket 上限 64（包括尚未完成 TLS 握手的连接）、每连接在途 4；TLS、应用握手和认证各限 3 秒。KCP 控制/诊断执行器的提交和运行任务共享 64 名额。此预算不替代底层 KCP 的字节/队列预算；TCP/WS/普通 UDP 原契约保持不变。

票据最长 60 秒，不超过身份有效期；KCP 绑定 3 秒、心跳 10 秒、空闲及无进展 30 秒。会话持续依赖控制连接的认证状态；控制连接关闭后，既有运行时在数据处理/调度检查中使会话失效。

客户端业务总期限 3 秒覆盖 TLS、票据、KCP 连接及应答；正常响应后撤销清理另限 1 秒，KCP/IO 关闭另限 5 秒，清理失败也报告失败。KCP 内部重传与分段不等于应用请求重试。无自动重连、TCP 回退或跨连接业务去重；超时不代表服务端未执行。

## 外部材料与生成迁移

服务端环境变量：ZERO_PROBE_KEYSTORE（PKCS12）、ZERO_PROBE_KEYSTORE_PASSWORD_FILE、ZERO_PROBE_AUTH_FILE。客户端：ZERO_PROBE_TRUST_CERT（X.509）、ZERO_PROBE_TOKEN_FILE。self-test 同时需要两组。生成器只输出变量名称与材料格式，不读取或写入实际秘密。

选择 KCP 的工程包含 tools/init-probe-security.ps1。用户执行后，在指定的全新外部目录创建当前 Windows 用户专属 ACL、随机 token/密码、PKCS12/IP SAN 证书和摘要配置；拒绝覆盖既有目录、拒绝工程内目录。身份 24 小时、证书 2 天，供本机验收；不是生产证书分发方案。其他平台按 README 准备同等材料。

蓝图增加 KCP 时须通过引导页“更新诊断需求”写入完整新契约。只手改 transports 而保留原资源/失败策略将被 readiness 拒绝。`generate_network_probe.dart all` 从三传输改为四传输；需要原三传输时显式传 `tcp,websocket,udp`；both 仍是 TCP+WebSocket。

ProbeTransport 增加 KCP，穷举 switch 调用方须补分支；ProbeServer 新增三参数构造器用于显式安全配置，原两参数构造器只用于不含 KCP 的选择。选择 KCP 却无安全配置会失败，不隐式读取环境或降级。

zero-net-probe 新增 zero-net-kcp 依赖。独立源码闭包统一包含该模块，即使未选择 KCP 也包含代码但不会启动资源或读取秘密；固定 kcp-base 1.6.2（传递包含 kcp-fec 1.6.2，父 POM 声明 Apache-2.0），原 POM 的 Netty/SLF4J/JCTools 排除同步到生成 POM。RepositoryDependency 增加可审查 exclusions，来源漂移必须阻断，不能因为需要排除而放开任意依赖。

通用 NettyTcpServer 新增显式 TcpAdmissionOptions：握手前 socket 上限及 TLS 握手期限。未传时维持原无配额、10 秒 TLS 期限；本阶段 KCP 明确设为 64/3 秒。新 socket 准入不改变既有帧格式与认证策略。

## 验收与后续

验证记录见 [VERIFY](../../tasks/archive/20261024-network-completion/VERIFY.md)。四传输生成支持十五种非空组合；不宣称公网、生产容量、长期稳定性、SI/Protobuf、业务会话/重连、通用 TLS/WSS 或 GUI 客户端完成。

后续会话按用户顺序推进 RPC/配置/监控 → GM/运维；网络其他候选保持待逐项审查，不能批量标记完成。
