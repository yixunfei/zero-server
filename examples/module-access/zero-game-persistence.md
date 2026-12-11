# zero-game-persistence 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-game-persistence</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

由组合根周期调用 dispatchOnce 并限制每轮认领量。发布结果未知时，同一事件可能再次投递；消费端应以事件 ID 去重。

OutboxDispatcher 的构造参数包括 store、publisher、clock、owner、lease 与 batchSize。dispatchOnce 是同步调用，返回本轮取得 broker 确认的数量。

实现入口见 [OutboxDispatcher.java](../../zero-game-persistence/src/main/java/group/zn/zero/game/persistence/OutboxDispatcher.java)。调用示例或验收入口见 [OutboxDispatcherTest.java](../../zero-game-persistence/src/test/java/group/zn/zero/game/persistence/OutboxDispatcherTest.java)。

## 验证

用可控 store 和 publisher 验证认领、重试与失败结果处理。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-game-persistence -am "-Dtest=OutboxDispatcherTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

[全部模块卡片](README.md)
