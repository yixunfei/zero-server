# zero-boss：本地战斗、远端验证

[模块接入卡](../examples/module-access/zero-boss.md)给出依赖坐标、代码入口和验证命令。

本模块仅依赖 `zero-core`，提供单个进程内权威 owner 的世界 Boss 状态和有限动作验证参考实现。玩家彼此不可见，不进入房间；主要战斗仍由本地运行。服务不创建监听、线程池、定时器或外部存储客户端。`productionReady=false`。

## 业务入口

```java
var boss = new WorldBossService(
    BossLimits.defaults(),
    List.of(new BossDefinition("world", QuotaActionValidator.RULE_VERSION, 10000)),
    serverOwnedAccessPolicy, // 从已认证主体查服务端权限、属性和额度；禁止直接使用请求属性
    QuotaActionValidator.defaults(),
    Clock.systemUTC());

BossPermit permit = boss.issue(trustedSubject, "world");
// 本地执行后提交有限动作记录，relativeElapsedMillis只是证据，不能替代服务器真实经过时间。
BossSubmission request = new BossSubmission(permit.epoch(), permit.attemptId(), operationId,
    permit.bossVersion(), new BossEvidence(List.of(new BossAction(1, "strike", 100))));
BossReceipt result = boss.submit(trustedSubject, request);
BossSubmissionStatus observed = boss.querySubmission(trustedSubject, permit.epoch(), operationId);
```

组合根拥有服务。`BossAccessPolicy`、`BossResultValidator` 和快速、非阻塞 `Clock` 均为线程安全借用对象；服务不关闭它们。同步入口在调用方受管业务执行域执行，不放进 IO 线程。`close()` 封新 `issue/submit/snapshot`，已经准入的操作继续形成确认终态；观察 `drained()` 的实际完成后才可释放借用规则资源。取消 `drained()` 的副本或取消等待业务响应不会释放实际在途额度。

## 可信边界与参考规则

- 网络适配负责认证 `trustedSubject`，服务负责 Boss 授权。请求仅含 epoch、许可 ID、操作键、预期版本及有限动作；不得接受客户端 damage、HP、装备、身份和权限作为权威值。严格拒绝网络未知字段由适配层负责。
- 随机许可为 256 bit，绑定主体、Boss、epoch、规则版本、状态基线、服务端授权属性、时间和额度。签发和提交均在锁外读取服务端 policy；提交属性/授权版本须与许可一致。该授权是本次准入采样，不宣称与外部权限源的并发撤销形成跨组件原子事务。
- 默认 `quota-action-v1`：`strike` 消耗 1、伤害系数 10、最短间隔 100 ms；`heavy` 消耗 3、系数 25、间隔 300 ms。伤害由动作表系数乘服务端 `attackPower` 推导。动作顺序、相邻间隔、总消耗、总伤害、服务器实际经过时间均核验。最终击杀可截断到剩余 HP。
- 替换 `BossResultValidator` 可换实际业务规则；验证发生在状态锁外。返回的 effect 再检查非空、非负、许可伤害额度、剩余 HP、许可过期和状态版本。没有可用证据时应拒绝，不直接信任上报伤害。
- 本参考规则只验证有限动作额度与边界，不能证明客户端确实游玩、未改包或完整战斗正确。它不是完整反作弊或完整战斗模拟。

## 提交、未知结果与恢复

HP、版本、许可消费和不可变收据在同一锁内原子提交。相同主体/操作键/输入先回放原收据，再考虑当前状态；改输入冲突。不同键不能重复消费同一许可；同许可并发只能登记一个验证。不同许可竞争同一基线时只有一个 CAS 成功，另一份确定拒绝；重新获取快照和新许可属于新的业务决定，不由框架自动重试。

锁外授权和验证之前即保留在途与收据槽，查询返回 `IN_PROGRESS`。已登记失败保留 `REJECTED` 收据且不消费许可或改变 HP；早于登记的非法输入/准入拒绝抛 `ZeroException`。收据不静默驱逐，满额拒绝新提交。状态查询须按可信主体隔离，不能从客户端 owner 字段选择主体。

网络超时、取消和响应丢失都不证明未执行：保留原 epoch/key 并查询。`COMMITTED` 给出实际影响及版本；`IN_PROGRESS` 等待；`REJECTED` 给出原拒绝。当前同 epoch 没有已登记操作时才返回 `NOT_RECORDED`；它不授权无条件换键补偿仍可能在网络中的请求。进程重启 epoch 变化时返回 `UNKNOWN_EPOCH`，不伪装未执行或自动重发。

提交成功后的推送/排行属于独立后续责任；通知失败不能撤销已提交结果，适配层须明确“已提交、通知失败”并允许通过收据/当前快照恢复。模块不暗中跨能力提交或回退。

## 预算与边界

| BossLimits 字段 | 默认 | 合法范围 |
| --- | ---: | --- |
| maxBosses | 16 | 1..1024 |
| maxSubjects | 10000 | 1..1000000 |
| maxOpenAttempts | 4096 | 1..1000000 |
| maxOpenAttemptsPerSubject | 4 | 1..1024，且不大于总许可数 |
| maxReceipts | 65536 | 1..1000000 |
| maxReceiptsPerSubject | 256 | 1..65536，且不大于总收据数 |
| maxInflight | 64 | 1..65536，且不大于总收据数 |
| maxEvidenceActions | 64 | 1..4096 |
| attemptTtlMillis | 30000 | 100..300000 ms |
| minIssueIntervalMillis | 100 | 1..60000 ms |
| minSubmitMillis | 25 | 1..60000 ms，且严格小于 TTL |

预算作用于一个 `WorldBossService` owner，先校验再构造资源。数量含实际在途保留；已成功签发过许可的主体槽在 epoch 内保留，以保留速率/收据责任。过期且未在途的许可按签发调用惰性回收，不创建定时任务。历史收据与已消费许可索引受收据总额约束，完成后只保留输入摘要，不保留整段动作证据。

标识上限 128 个 ASCII 字符，动作标识 32，动作协议硬上限 4096 项；先验证再进行有界复制。HP/最大伤害 1..10^15、攻击力 1..10^6、额度 1..10^9；参考动作表 1..64 项。固定数据互通上限不等于需要用户填写的运行参数。

服务器时钟逆退、负值、TTL 溢出以及 `now == expiresAt` 均保守拒绝；不以客户端时间替代。可阻塞或永不返回的自定义 policy/validator 会继续占用真实在途槽；服务不自建线程或通过取消包装器伪称排空，组合根负责执行域、关闭等待期限及异常上报。

## 0.x 接入与验证范围

这是新的可选模块，没有替换现有 room/world/player API，不要求增加这些模块。生成器须显式加入源码闭包、预算配置、严格请求适配、可信权限提供器和按 Boss 授权的快照桥接；仅有此模块不代表 Windows/CLI 已接通。多节点必须路由到同一 owner，不能轮询独立内存副本。

当前内存实现不保证重启耐久、自动 HA 或跨节点多主一致；容量耗尽时不能清空原收据后继续伪装同 epoch。性能预算还须按实际装配负载测量，不从单元测试耗时推导生产容量。

模块门禁：`mvn -B -pl zero-boss -Pquality verify`；仓库依赖须先由统一 Reactor/安装流程准备。具体本轮命令和结果见 `.tmp-evidence/20261105-goal027/M11/`。
