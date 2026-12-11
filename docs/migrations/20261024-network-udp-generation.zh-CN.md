# 2026-10-24 UDP 诊断生成（0.x）

`network.loopback-probe-v1` 新增 UDP，可单独使用或与 TCP/WebSocket 任意组合，仍是无玩家/数据域访问的本机诊断。复用 NettyUdpServer、既有二进制帧和严格 ping/echo，不提供 KCP、业务鉴权或可靠消息保证。

## 报文与资源契约

- 一个 UDP 数据报 payload 是一个完整 ZeroBinaryFrame，**没有 TCP 四字节长度前缀**。协议 900001/900002、版本 1、flags 0、空扩展和 JSON 字段含义保持不变。
- 请求与应答编码后分别最多 **1200 字节**；字符数、原始文本 UTF-8 长度和最终 JSON 转义长度不能互相代替。沿用 text 的 4096 字节字段限制，但 UDP 额外的帧限制通常更小。
- 客户端发送前检查请求和预期应答预算。合法原始 JSON 的转义可能放大应答，服务端对此丢弃响应。空、畸形、超长数据报或额外尾随内容丢弃；可解码的协议错误返回既有稳定 ErrorCode。单个报文非法不会关闭整个 listener。
- 单次发送、3 秒总期限覆盖发送和接收；无应用重发、分片/重组、去重或排序。超时只表示本次没有收到合法应答，不表示服务端没有处理请求。
- 客户端只连接指定 127.0.0.1 远端，错误源端口由 socket 过滤；错误关联/畸形应答使本次失败并释放 socket。
- 服务端固定 127.0.0.1，端口 0；最多 256 个地址上下文，容量满按 LRU 淘汰，30 秒空闲后由既有周期扫描回收。扫描不是精确定时器，实际观察到回收可能在下一扫描周期。
- UDP 待执行和运行任务合计最多 64 个，在提交前预留；超预算直接丢弃。关闭取消未运行任务，已经运行的任务实际退出后释放名额。借用执行器仍由组合根管理。

1200 字节是诊断预算，不保证所有网络路径不会发生 IP 分片；本轮没有公网、吞吐或长稳验收。

## API 与生成配置迁移

`ProbeServer` 的布尔参数构造器改为 `ProbeServer(Map<ProbeTransport, Integer> ports, Executor executor)`，端口查询改为 `port(ProbeTransport)`，未选 transport 返回 -1。调用方显式声明 transport/port，避免增加更多布尔参数。0.x 直接同步迁移，不保留旧重载。

例如 `Map.of(ProbeTransport.TCP, 0, ProbeTransport.UDP, 0)` 启动 TCP+UDP。所有监听按固定枚举顺序启动、反向关闭，失败清理时保留原始异常并附加清理异常。

旧的 TCP/WS 蓝图仍使用原固定契约。添加 UDP 时，在引导页选择 UDP 并“更新诊断需求”，用例写入 UDP 的预算和失败规则；仅手工把 `udp` 填进 transports、仍沿用原契约会被拒绝。

生成报告增加所选 UDP 的 `datagramBytes`、`peerContexts`、`idleMs`、`inFlight`、`deadlineMs` 与不可靠交付说明。生成 CLI 增加 `client udp PORT ping|echo REQUEST_ID [TEXT | --text-file PATH]`；完整 Unicode 推荐 UTF-8 文件输入。

生成脚本第三个参数支持 `udp`、`tcp,udp`、`websocket,udp`、`all`，原 `tcp`、`websocket`、`both` 仍表示各自明确选择。重新生成已存在工程须保留用户文件冲突检查，不能直接覆盖手工修改。

## 通用 UDP 接收修复

NettyUdpServer 的接收分配器改为 `min(maxFrameLength + 1, 65536)` 字节，避免默认较小的缓冲截断合法大帧，也避免把超长报文的合法前缀误认为完整帧。预算加一使用 long 运算避免溢出。该修复影响通用 UDP listener，不影响 TCP/WS framing。

默认 maxFrameLength 较大时接收分配上限为 64 KiB，可能比旧默认接收缓冲占用更多内存；诊断 UDP 明确配置为 1200，对应 1201 字节接收缓冲。尚未进行吞吐/内存压测，不能据修复声称性能提升。

## 验证与后续

实际网络、准入/地址回收、七种独立生成组合及质量门禁见 [验收记录](../../tasks/archive/20261024-network-udp-generation/VERIFY.md)。

KCP 仍需独立审查认证 TLS 控制面、票据生命周期和密钥下发，不能复用无认证诊断入口或关闭现有 requireControlTls。其他 codec、重连、业务身份和 GUI 客户端仍有缺口；网络后续再按既定顺序推进 RPC/配置/监控、GM/运维。
