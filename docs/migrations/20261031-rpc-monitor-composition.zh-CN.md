# 认证 Kafka 查询与 JVM 监控组合迁移

新增精确 profile `rpc.kafka-query-monitor-v1`；旧独立 RPC 和监控蓝图、协议、外部认证配置及生成行为不变。旧两个独立需求混合不会自动升级为本组合，需要明确创建新蓝图并审查输出。生成器安全写入规则继续保护用户文件与已修改的受管文件。

Flutter 工作台可显式添加该组合（使用监控默认 schema）；CLI 使用 `dart run tool/generate_rpc_monitor.dart <repository> <output> <monitor-schema.json>`，schema 与独立监控相同。生成工程提供 `RpcMonitorMain`、只读业务样本、监控资产与 `rpc-query-setup.md`。同一工程可供 provider 和 caller 分别构建/运行；每个进程通过外部 `ZERO_RPC_CONFIG_FILE` 和 `ZERO_MONITOR_BEARER_TOKEN` 配置，凭据不进入蓝图。

组合根先校验配置、启动回环监控，再取得 RPC runtime；失败逆序回滚。关闭先停止 RPC 准入与排空，再关闭监控和受管执行器。监控 ready 仅代表 JVM 样本新鲜，不代表 Kafka 或业务就绪。caller 示例为一次性进程，监控只在该进程存续期可用；常驻 caller 可在用户新文件中持有组合根。保留 RPC 的至少一次投递、3 秒业务期限、结果未知和不自动业务重试边界。

未引入远程监控 TLS、业务指标、自动部署、发现、owner 或生产容量承诺；完整验证和限制见 [plan010](../../plans/plan010-认证RPC查询与JVM监控组合.md)。
