# 2026-10-24 B3b 钱包 Outbox 投递与消费者幂等（0.x）

本变更将 B3a 钱包事务产生的事实接入独立 Kafka Adapter。Outbox 存储升级为 v2，外部 `WalletChanged` 为 v1；钱包账户、账本和交易收据格式保持 B3a。保证是至少一次传输及 Mongo inbox/观察投影事务内幂等。PUBLISHED 仅表示 broker 确认及本地确认记录，不表示消费者已应用。

## 实现与进程

- `zero-game-persistence` 定义事件、摘要、OutboxStore/Dispatcher/Observer、稳定错误码与重放请求；不依赖 Mongo/Kafka。
- `zero-data-mongo` 实现 majority claim、Mongo server-time 租约、token fencing、每轮重试预算、DEAD/审计重放，以及 inbox/非资产观察投影事务。历史 accountVersion 也有唯一收据约束，乱序不回退最新余额。
- `zero-outbox-kafka` 独立于 Kafka RPC，依赖领域端口及统一 `zero-log`/`zero-monitor`。强制 all ack、producer 幂等、稳定 group/source 和手动 offset；启动检查 topic 已存在且 cleanup.policy=delete。无提交位点的新分区从当前保留起点开始，已有提交位点越界失败，禁止自动 reset。
- delivery profile `account-wallet-outbox-kafka-v1` 生成两个独立入口：`WalletOutboxRuntime dispatcher`、`WalletOutboxRuntime consumer`。消费者有独立受管 IO 池，同分区顺序处理、暂停期间持续 poll；重平衡撤销的工作不再提交 offset。普通钱包 profile 不自动启用 delivery。

## 事件规范

UTF-8 JSON 恰好包含 19 个字段：eventSchemaVersion、eventType、sourceId、eventId、aggregateId、occurredAt、traceId、realmId、playerUid、currencyId、transactionId、direction、amountMinor、reasonCode、sourceRef、requestHash、balanceAfter、accountVersion、eventHash。拒绝重复/未知/缺失字段、非法 UTF-8/Unicode、非规范整数、非 UTC 毫秒精度时间和超出 64 KiB 的载荷。

除 schemaVersion 为整数 1，其余数字字段为规范 int64 十进制字符串；eventType 固定 WalletChanged。eventId 保留原 outbox `_id`。aggregateId 沿用 B3a 的 Java UTF-16 长度前缀账户键，Kafka key 再对 sourceId/aggregateId 做同样无歧义组合。重试与重放不改变 envelope。

SHA-256 输入顺序为：eventSchemaVersion、sourceId、eventId、aggregateId、occurredAt（Instant.toString）、traceId、realmId、playerUid、currencyId、transactionId、direction、amountMinor、reasonCode、sourceRef、requestHash、balanceAfter、accountVersion。每项编码为 `UTF-8 字节数:原值` 后连接；不包含 eventHash、自身 delivery 字段或固定 eventType。输出小写 64 位十六进制。requestHash 保持 B3a 规范，不用它替代 eventHash。

固定测试向量见 `WalletChangedEventCodecTest.event(7)`：source=`source|域`、sourceRef=`奖励😀`、epoch、trace=`trace`、amount/balance=7、requestHash=64 个 a，结果 `f609565878106761a8e728d85264c3c964f08b441fb4ef96608f7e8489fedbfa`。此向量另用 Python UTF-8 字节长度编码核对。

当前无调用端 trace 注入时用 `wallet:<requestHash>` 生成稳定短 trace，Mongo 元数据 traceOrigin=generated；迁移为 `migrated:<requestHash>`、traceOrigin=migrated。traceOrigin 是存储元数据，不属于 v1 wire/hash 字段；不声称恢复历史调用链。

## 状态、预算与故障

PENDING/RETRY_WAIT 到期后原子 CLAIMED；每次领取增加 lifetime 和本轮次数。收到 broker ack 且当前未过期 token 条件更新成功后 PUBLISHED；结果未知或暂时失败进入 RETRY_WAIT，永久错误/本轮 10 次后 DEAD。过期 claim 有界回收，旧 token 不能 ack/retry/dead。损坏的存储事件保留为 DEAD，不发送。

生成默认值：250ms 轮询、dispatcher 单槽、60s lease；Kafka max.block=10s、request=10s、delivery=20s、close=10s，Mongo 客户端操作预算 10s。发送与确认预算小于 lease。每轮最多一个新发送，避免预领批次串行等待造成租约过期。退避 full jitter，基数 1s、上限 60s。provider 全局配置/认证失败停止新 claim 并退出，由进程管理器告警恢复。

消费者每条 Kafka record 在 `wallet_consumer_failures` 保存原位置、原始 hash、key、受限证据、尝试次数/下次时间。临时故障暂停对应分区并持续心跳；Mongo 不可用时不把本地退避冒充持久次数，也不推进 offset。最多 10 次后持久隔离；非法 schema/完整性冲突直接隔离。原文最多保留 64 KiB，证据携带原长度，null 与空字节分开。截断证据不可直接重放。

inbox+投影同事务；投影更新与 Kafka offset 不属于同一事务。应用后 offset 失败允许原事件再次到达，收据避免重复副作用。每个首次观察事件计数一次，observedEventCount 不等于最新 accountVersion。

## 可信本地运维

生成 `WalletOutboxAdmin`，使用环境 Mongo 配置，不开放网络管理接口：

- `status <source> <event>`：分别查询 outbox、inbox 和至多 100 个原 Kafka record 状态，输出 atomicSnapshot=false。
- `metrics`：数据库状态计数、积压年龄、未知/冲突/inbox 数；为独立查询的 gauge，不能当事务快照。
- `replay-dead <source> <event> <hash> <generation> <requestId> <operator> <reason>`：默认仅 DEAD。
- `replay-published` 使用相同参数，显式允许 PUBLISHED 原事件重投，用于经人工核对的 retention 恢复；不是重新发放资产。
- `replay-consumer <failureId> <rawHash> <requestId> <operator> <reason>`：从持久原文校验/解码，经同一投影事务应用，解决状态与审计同事务提交。

producer replay 原子更新事件文档及追加审计，CAS 检查 generation/原 hash，重复 requestId 必须匹配同一意图；本轮次数归零、lifetime 保留。每事件最多 100 个审计 generation，达到上限拒绝，归档策略属 B3d。原 brokerReceipt 保留为最近一次已知确认；必须结合当前 status/generation 解释。消费者永久非法原文保持 UNRESOLVED，不自动修补内容或删 inbox。

## 配置与可观察性

必须设置 ZERO_MONGO_URI、ZERO_MONGO_DATABASE、ZERO_OUTBOX_SOURCE_ID、ZERO_OUTBOX_KAFKA_BOOTSTRAP、ZERO_OUTBOX_KAFKA_TOPIC、ZERO_OUTBOX_KAFKA_GROUP_ID、ZERO_OUTBOX_WORKER_ID；游戏 writer 与 dispatcher 必须使用同一稳定 source。topic 预建且管理凭据需要 Describe/DescribeConfigs 权限。

`ZERO_OUTBOX_KAFKA_PROPERTIES_FILE` 可引用本机受限 UTF-8 properties 文件提供 TLS/SASL 等属性，不复制进蓝图。关键身份/可靠性设置不允许冲突。未配置时仅适用于明确的无认证隔离夹具；生产认证部署未实测。

`ZERO_OUTBOX_METRICS_FILE` 可指定每进程独占的 Prometheus textfile 路径，父目录预建；原子替换输出固定 signal 计数、发布累计耗时和 Kafka 最大 lag，进程计数重启归零。数据库状态由 Admin metrics 单独采样。日志经统一安全管线记录 traceId/eventId/consumerId/errorCode，不记录 sourceRef/原始正文；指标不含玩家/eventId 标签。`ZERO_OUTBOX_RUN_SECONDS` 仅用于有限时验收，默认 0 持续运行。

## 离线迁移与回退

B3a 环境不自动迁移。先停止旧 writer/dispatcher/consumer，备份并核对 wallet_accounts、wallet_ledger、wallet_receipts 的完整文档 count/hash。`WalletOutboxMigrationTool` 默认 dry-run，显式 `--apply` 才更新。预检所有文档：v1 必须 PENDING；v2 必须原 source/schema/hash 合法；未知格式停止。只改 outbox，按原 `_id` 条件更新，可在批次中断后续跑；前后核对权威集合摘要。

新 writer/dispatcher 发现旧格式即阻断，新 writer 也检查 source 一致。迁移完成再启动新版本，必须停止旧 writer，不能仅依靠新版本守卫约束旧二进制。无 v1/v2 双格式运行时或自动降级。既有 B3b 草稿 inbox/failure 数据不是兼容承诺；B3a 不含这些集合，首次启用创建新消费者集合。不得将 PUBLISHED 静默降成 PENDING。

## 验证边界

隔离 B3b 使用单成员 Mongo 7.0.14 和单 broker Kafka 3.9.1（loopback，无认证）；与 B3a 认证副本集证据区分。已取得真 broker 投递、重复/重启消费、broker 暂停恢复、应用边界 ack 丢失、租约 fencing、乱序历史冲突、非空权威数据迁移续跑和仓库外独立进程证据。详细命令、最终源码轮次和剩余项目以 `tasks/archive/20261024-b3b-outbox-delivery/VERIFY.md` 为准。

不声明多成员故障切换、生产 TLS/ACL、备份恢复、RPO/RTO、生产容量或跨文档资产副作用。重平衡 owner 撤销与慢分区心跳已有受控 consumer 协议测试；生成工程还验证两个真实同组消费者均获得分区。真实 in-flight 撤销的全部竞态仍未穷尽。

consumer record 的 APPLIED 表示该原 Kafka record 已通过 inbox 核验，包括重复事件；首次副作用次数以 inbox/observedEventCount 为准，不能把多个 APPLIED record 当作多次发放。
