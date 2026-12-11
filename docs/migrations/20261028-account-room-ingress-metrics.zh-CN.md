# 0.x 迁移：账号/房间游戏接入指标（2026-10-28）

用户已确认本切片的附加只读快照接口、固定计数语义、失败隔离和两组合验收。范围仅为 account-room-monitor-v1 与 account-room-config-monitor-v1。

## 变更与接入

- zero-monitor 的 MonitorService 新增接收 List<MetricDefinition> 和 Supplier<List<MetricSample>> 的构造器。定义在构造时冻结，拒绝重复、JVM/内部诊断重名与超预算；旧构造器继续只导出 JVM，空定义不调用附加采样器。
- 附加采样在既有受管 HTTP 执行器的认证抓取中进行，供应方必须线程安全、只读内存、无阻塞/IO。合并结果继续遵守64定义、64样本、64KiB文本上限；不新增线程、依赖或监听端点。
- 附加采样/校验失败时保留 JVM 帧，输出 zero_monitor_additional_metrics_up=0 和 zero_monitor_additional_metrics_failures_total；恢复后 up=1。失败消息不回传。JVM 自身导出失败与致命 Error 不伪装成附加指标回退；/ready 仍只取 JVM 探针与新鲜度。
- 游戏组合根持有唯一 GameIngressMetrics，同一实例传入 ServerEndpoint 与 GameMonitor。默认登录入口不计数，登录进程不新增监控端点。其他生成 profile 不自动启用游戏计数。
- 同步观测资产：在六个 JVM 面板后追加连接、在途、四类结果速率、附加快照有效性、失败次数面板；不预设生产业务告警阈值。

## 固定语义

| 指标 | 语义 |
| --- | --- |
| zero_game_connections | 获准接入的游戏 TCP/WebSocket 连接数；连接 close future 减少一次 |
| zero_game_requests_in_flight | 信封有效且通过每连接单在途准入，尚未完成处理的请求数 |
| zero_game_requests_total{outcome="success"} | 业务响应 ok=true |
| zero_game_requests_total{outcome="error"} | 业务响应 ok=false 或处理异常，含空 stage/空响应 |
| zero_game_requests_total{outcome="busy"} | 每连接已有在途请求，入口拒绝准入 |
| zero_game_requests_total{outcome="invalid"} | JSON 或信封非法；校验先于忙拒绝 |

每个已解码文本请求只归入一个最终结果；尚未完成的请求仅反映在途。ping/pong、原始 TCP 与解码前超限帧不计请求。业务返回 SERVER_BUSY 属于 error，只有入口单在途拒绝属于 busy。断连不等于业务取消：连接数下降后，在途可能仍大于零，直到处理完成。计数进程重启归零；没有玩家、房间、IP、token、requestId 等动态标签。

## 现有产物操作

已有两组合蓝图无需新增字段；使用当前生成器重新生成，使 vendored zero-monitor、游戏接入、监控、manifest 与观测资产一致更新。生成规则采用当前实现，无旧指标格式迁移分支。受管文件被用户修改时仍拒绝覆盖；先审阅并迁移扩展，不能直接覆盖手改工程。生成工程无额外凭据或环境变量，继续使用 ZERO_GAME_MONITOR_BEARER_TOKEN。

原有业务协议、存储格式、线程池与 /health、/ready 的语义不变。房间/资产/结算指标、远程 TLS/RBAC、跨进程聚合、生产容量与告警阈值仍未交付。生成清单只把笼统 business metrics 缺口收窄为 room, asset and settlement metrics。

验证证据汇总于 tasks/archive/20261028-account-room-ingress-metrics/VERIFY.md；完整本机产物位于 L:/zero-acceptance/20261028-ingress-metrics。无 Git 提交或发布操作。
