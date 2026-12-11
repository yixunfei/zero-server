# 0.x 受管异步游戏网关

日期：2026-10-28。新增 `zero-game/ManagedGameActorGateway`，无协议、存储格式或
现有生成 schema 变化，不自动迁移所有消费者。

## 选择与装配

原 `GameActorGateway` 直接调用同步 resolver，适用于本地轻量解析。若使用 Nacos
等可能阻塞的发现，应显式采用新入口并注入已有非内联受管 remote IO 执行器。
网关复用旧入口的消息构造、lane 校验和本地/远程分发，不重复实现 RPC codec。
构造参数还包括正整数 maxInFlight，由组合根按实际下游容量选择，不设隐藏无限队列。

可信 SecurityContext 在提交时捕获，在解析及发送准备作用域内恢复后清理；
traceId 仍来自 GameRequestContext。没有身份不会从工作线程意外继承其他身份。

## 行为与限制

- 在途预算包含 executor 排队、解析、发送准备及实际完成；满载绑定 CAPACITY_EXCEEDED。
- close 线性化关闭新准入，返回 SCHEDULER_CLOSED；此前已准入继续完成，借用资源不关闭。
- executor 拒绝绑定 EXECUTOR_REJECTED；非法路由沿用 ROUTE_NOT_FOUND，发现错误保留其原 ErrorCode。
- 其他未知故障绑定 SYSTEM_ERROR，固定安全说明及原 cause；不修改外部异常。
- 内部结果不暴露可写 future；转换副本取消或改写不撤回业务、不提前归还名额。
- 每次调用至多一次完成/归还；通用阶段只通过 whenComplete 观察。注册故障终止并报告，
  不能据此推断已经开始的业务未执行。非法 executor 静默丢弃任务不属于受支持合约。
- 未增加硬取消、自动重试、全链路截止时间、跨调用 FIFO 或 exactly-once。
  传输超时仍从发送阶段起算，发现使用自身 SDK 超时；oneway 仅承诺传输接收。

## 依赖与验证

无新 Maven 模块、无生产依赖方向变更。zero-game 与 zero-rpc-kafka 增加
zero-runtime-bootstrap 的 test 依赖，仅用于受管线程集成验证。

验收覆盖闸门阻塞的发现、真实受管执行域、身份恢复/清理、本地/远程分支、在途
预算、关闭、拒绝、迟到执行、异常阶段及真实 Kafka/Nacos 双 JVM 链路。完整记录见
[任务验证](../../tasks/archive/20261028-distributed-routing-foundation/VERIFY.md)。

新入口没有被自动开放成新的工具生成 profile。原有账号/房间源码闭包复制新增类
后单独回归，但仍使用原有本地组合。owner 定向路由、接收端和存储端 fencing、
玩家/房间跨实例迁移以及对应生成规则继续保留为下一批明确缺口。
