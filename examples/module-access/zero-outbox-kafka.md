# zero-outbox-kafka 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-outbox-kafka</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

将 KafkaWalletChangedPublisher 作为 OutboxPublisher 注入 dispatcher。publish 的收据表示 broker 确认追加；消费端应在持久处理成功后推进对应分区的位点。

用 KafkaOutboxSettings 创建 publisher，关闭前先停止 dispatcher 的新一轮认领，等本轮实际发布结束，再关闭 publisher。

实现入口见 [KafkaWalletChangedPublisher.java](../../zero-outbox-kafka/src/main/java/group/zn/zero/outbox/kafka/KafkaWalletChangedPublisher.java)。调用示例或验收入口见 [KafkaWalletConsumerPumpTest.java](../../zero-outbox-kafka/src/test/java/group/zn/zero/outbox/kafka/KafkaWalletConsumerPumpTest.java)。另见 [run_wallet_delivery_acceptance.dart](../../tools/prototype-builder/packages/prototype-infrastructure/tool/run_wallet_delivery_acceptance.dart)。

## 验证

MockConsumer 验证不同分区独立推进及分区撤销。真实 broker 的交付和恢复见下方验收入口。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-outbox-kafka -am "-Dtest=KafkaWalletConsumerPumpTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

[全部模块卡片](README.md)
