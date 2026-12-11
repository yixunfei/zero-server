# 2026-10-24 B3a 玩家货币账本（0.x）

状态：用户已确认 MongoDB 副本集事务方案；已实现并进行分层验收。验证记录位于 tasks/active/20261024-b3a-player-currency-ledger/VERIFY.md。
本页定义当前持久化格式、公开端口、生成配方和运维边界；不是生产发布声明。

## 影响与迁移

- zero-game-persistence 新增 WalletCommand、WalletTransactionPort、PersistentWallet 等领域契约；zero-data-mongo 依赖该领域模块并提供 MongoWalletTransactions。
- MongoWalletTransactions 构造必须提供 client、数据库名、不可为空的币种白名单。所有 WalletTransactionPort 实现必须实现两种 find 查询；不保留默认“不支持”兼容分支。
- 新生成 profile 为 account-wallet-mongo-replica-set-v1。原账号 profile 不装配钱包；模块级 vendor 快照可能包含钱包类。
- 钱包不复用旧内存 CurrencyAccount 的余额，也不把背包/结算记录自动转换为货币事实。现有 Mongo 档案、稳定 UID 和对局结算 schema 不变；账号继续属于 PostgreSQL，token 继续属于 Redis。
- 全新钱包库首次查询显示 0；首次成功交易在同一事务创建账户、账本、收据和 outbox。已有钱包试验数据若不符合本 schema，不能原地混用：先审计并备份，在新库重放经核实的业务交易并对账，再切换连接。没有自动迁移器，也不自动删除旧库。
- 生产切换/数据重放需要业务单独审查；本任务未提交、合并或发布。

## 身份、金额与业务键

账户键为 (realmId, playerUid, currencyId)，幂等键再追加 transactionId。
_id 按各字段 Java UTF-16 长度前缀编码：长度 + 冒号 + 原值；UID 用十进制字符串。
此编码可包含普通分隔符、不可用于授权。禁止控制字符；realm/currency/transaction 最大长度 64/32/128；UID 必须为正。
requestHash 是 SHA-256，小写十六进制；同一长度编码顺序为 realm、UID、currency、transaction、direction、amount、reasonCode、sourceRef。
业务必须为同一意图保存稳定 transactionId；跨币种、玩家、区服的相同 transactionId 相互独立。

amountMinor 是 1..Long.MAX_VALUE 的 int64；CREDIT/DEBIT 表达方向。
balanceMinor 是 0..Long.MAX_VALUE；version 从 1 开始递增，余额或版本算术溢出记稳定拒绝。
生成配方区服固定 realm.primary；ZERO_WALLET_CURRENCIES 是逗号分隔的启动白名单，默认 gold，默认单位为整数枚（精度 0）。
改币种名称、区服或最小单位会影响账户身份/数值含义；不得当作无影响配置更新。移除币种将使旧收据查询失败，因此保留仍需查询的历史币种。
未注册币种在存储前返回 WALLET_UNKNOWN_CURRENCY，不写收据；非法结构/金额也不写收据。
JSON 数值为 int64；超出 JavaScript 安全整数范围的客户端必须采用保持整数精度的解析器。

## Mongo 集合 schemaVersion=1

所有集合 _id 为字符串且唯一，使用 Mongo 原生 _id 索引。没有 TTL 索引或自动过期。

| 集合 | 字段 | 约束 |
| --- | --- | --- |
| wallet_accounts | _id、realmId、playerUid(int64)、currencyId、balanceMinor(int64)、version(int64)、schemaVersion(int32)、updatedAt(BSON Date) | 账户首次 insert；后续以旧 version 条件 replace |
| wallet_ledger | _id=幂等键、身份和命令字段、requestHash、deltaMinor、balanceBefore、balanceAfter、versionBefore、accountVersion、schemaVersion、createdAt | 仅成功交易追加；通过端口不能改写或删除 |
| wallet_receipts | _id=幂等键、身份字段和命令字段、requestHash、status、balanceAfter、accountVersion、reasonCode、schemaVersion、createdAt | status 为 APPLIED 或 REJECTED；reasonCode 为最终结果码，原原因参与 requestHash，成功原命令可在 ledger 查看 |
| wallet_outbox | _id=幂等键、身份和命令字段、requestHash、eventType=WalletChanged、status=PENDING、balanceAfter、accountVersion、schemaVersion、createdAt | 每笔成功交易一条；当前没有投递器 |

命令字段为 direction、amountMinor、reasonCode、sourceRef；receipt 的 reasonCode 被最终结果码覆盖。
账本的 balanceBefore + deltaMinor = balanceAfter，版本连续递增；账户余额应与按版本重放的账本一致。
不可变是服务端接口语义，应用 readWrite 数据库权限本身不阻止直接删改；运维修改必须单独审计。
createdAt/updatedAt 是应用系统时钟，仅作诊断，交易次序以 accountVersion 为准；不同集合时间不要求一致。
账户和任意一张账本/收据/outbox 的独立直写均不属于支持 API。

## 事务、并发与未知结果

构造通过 hello.setName 拒绝 standalone；要求可用副本集。读 primary，事务 snapshot + majority write concern；commit maxTime 为 5 秒。
maxCommitTime 不是全调用超时。驱动 withTransaction 的重试窗口受驱动控制；网络选择/套接字超时由 URI 显式配置。
单节点副本集 majority 不等于多节点容灾；本机 directConnection=true 仅适用于单节点验收，生产需要可路由成员地址和正式拓扑。

执行顺序：收据查重 → 读账户 → 计算结果 → 更新账户 → ledger → receipt → outbox → commit。
相同键相同 hash 返回首次收据，余额字段仍是当时余额；相同键不同 hash 抛 WALLET_IDEMPOTENCY_CONFLICT。
余额不足或算术溢出只写 REJECTED 收据；后续入账不会改变这一拒绝。此拒绝按事务 snapshot 排序，不能理解为永远没有足够余额。
驱动重试 transient transaction；额外至多 3 次处理首账户/收据 duplicate-key 竞争。callback 不执行外部副作用。
Mongo 提交失败后先查原收据；可确认则返回原结果；仍无法确认返回 WALLET_WRITE_UNKNOWN，不能换新键重试。
明确验证器/权限/唯一键失败且没有可用收据时映射 GAME_DATA_UNAVAILABLE；编程异常不被 Adapter 捕获为 Mongo 提交未知。
余额查询 primary/majority，无缓存；不承诺 linearizable 或多个独立查询的统一快照。服务读取失败返回 GAME_DATA_UNAVAILABLE。

## 协议与权限

- wallet.query：带 Redis sessionToken 和 currencyId，返回 balanceMinor/accountVersion/currencyId；玩家 UID 由已认证 principal 的 Mongo 映射确定，客户端 playerId 不参与钱包查找。
- wallet.result：带 token/currencyId/transactionId，返回原收据 status/balanceAfter/accountVersion/reasonCode。不存在收据返回 WALLET_RESULT_UNKNOWN；这不证明交易失败，可能尚未提交或暂不可见。
- wallet.grant：任何客户端调用均 FORBIDDEN；可信业务通过 MongoGamePersistence.wallet().apply(WalletCommand) 调用。没有新增 GM 或公共发币入口。
- WalletChanged 仅持久化 outbox；至少一次投递、消费者幂等、跨服通知、重放工具和支付/退款对账仍是 gap。
- 读取/变更经受管 IO executor；不在 Netty IO 或房间 owner 上阻塞 Mongo。

## 生成选项、配置与源码闭包

economy.wallet 需求通过 WalletLedgerRequirementUseCase 添加，并要求账号身份和房间固定配方。
GenerationReadinessUseCase、RepositoryImplementationBinding、RepositoryGenerationService 的 renderer 注册共同绑定实际源码；仅选 MongoDB 不会自动增加钱包业务。
DATA.STORE 的 PostgreSQL/Redis/MongoDB 工程级单项约束可识别；该 profile 固定装配三者的上述职责，不能把单项选择解释成替换其他存储。目录的任意 dataDomain 多存储装配仍未支持，显式未绑定架构被阻断。
生成物包括 contracts/wallet-ledger.json、configuration/runtime-profile.json、MongoGamePersistence、RoomService、统一错误映射和 vendor 依赖闭包。
ZERO_MONGO_URI/ZERO_MONGO_DATABASE 真实用于 Mongo；ZERO_WALLET_CURRENCIES 真实用于构造白名单，凭据不进入蓝图。
来源 SHA256、逐文件来源、外部坐标和 MIT 许可证随输出交付；仓库原 POM 仅溯源，不继承本地父工程或依赖预装 zero 制品。

在仓库外生成目录使用 JDK 21：
mvn -B -ntp -s verification/maven-settings.xml "-Dmaven.repo.local=<isolated-cache>" clean verify
mvn -B -ntp -s verification/maven-settings.xml "-Dmaven.repo.local=<isolated-cache>" dependency:build-classpath "-Dmdep.outputFile=verification/runtime-classpath.txt"

真实依赖必须另行验收；仅 Maven 或产物检查通过不代表 Mongo 事务已运行。
本次隔离环境及停止命令见 M:/docker_space/containers/zero-wallet-b3a-20261024/ENVIRONMENT.md；凭据仅在其 secrets 中。
真实测试分别覆盖模块事务、仓库外 WebSocket 与进程恢复。未测主节点选举、生产 RPO/RTO、长时间分区、提交中强杀的全部窗口或外部事件投递。
