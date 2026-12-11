# zero-game-persistence-mongo 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-game-persistence-mongo</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

MongoWalletOutboxStore 按事件 ID 和租约 token 更新状态。钱包事务依赖支持事务的 MongoDB 拓扑，组合根应先完成拓扑检查，再接受记账请求。

用应用账户的 MongoDatabase 构造 outbox store。claimDue 返回带租约的 claim，markPublished/markRetry 需要传回原 claim，避免旧 worker 覆盖新租约。

实现入口见 [MongoWalletOutboxStore.java](../../zero-game-persistence-mongo/src/main/java/group/zn/zero/data/mongo/wallet/MongoWalletOutboxStore.java)。调用示例或验收入口见 [MongoWalletTransactionsExternalIT.java](../../zero-game-persistence-mongo/src/test/java/group/zn/zero/data/mongo/MongoWalletTransactionsExternalIT.java)。另见 [MongoDriverSettings.java](../../zero-data-mongo/src/main/java/group/zn/zero/data/mongo/MongoDriverSettings.java)。

## 验证

外部用例会重置专用 wallet_b3a_accept 数据库，将 ZERO_MONGO_URI 指向隔离副本集的应用账号，设 ZERO_MONGO_DATABASE=wallet_b3a_accept。另设 ZERO_MONGO_ADMIN_URI 供 fixture 清理此库，并提供 ZERO_MONGO_STANDALONE_URI 给拓扑拒绝用例。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-game-persistence-mongo -am -Pexternal-tests "-Dit.test=MongoWalletTransactionsExternalIT" "-Dfailsafe.failIfNoSpecifiedTests=false" verify
```

[全部模块卡片](README.md)
