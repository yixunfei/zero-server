# zero-game 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-game</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

游戏请求上下文和 Actor 网关。

核心 API：`GameRequestContext、GameActorGateway`。

可直接运行的独立应用示例：[接入步骤与常见场景](../module-recipes/event-actor/README.md)。

从 [EventActorExample.java](../module-recipes/event-actor/src/main/java/group/zn/zero/examples/recipes/events/EventActorExample.java) 的 **runFlow()** 开始；[完整 POM](../module-recipes/event-actor/pom.xml) 展示实际组合依赖。单模块坐标用于选择能力，不等于整个场景所需依赖。

内部事件通过 GameActorGateway 投递玩家 lane，保留 traceId；非法积分被拒绝且后续请求继续处理。

把解析与投递交给 ManagedGameActorGateway 并观察返回阶段。并发解析可能改变抵达顺序；对顺序敏感的同 lane 命令应在调用端串联。

实现入口见 [ManagedGameActorGateway.java](../../zero-game/src/main/java/group/zn/zero/game/ManagedGameActorGateway.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。首次运行或框架源码变化后先执行 `mvn -B -ntp -DskipTests install`。

```powershell
mvn -B -ntp -f examples/module-recipes/event-actor/pom.xml test exec:java
```

`main` 输出不可变结果并退出，测试验证关键状态与拒绝路径。更底层的原契约入口仍可参考 [GameActorGatewayTest.java](../../zero-game/src/test/java/group/zn/zero/game/GameActorGatewayTest.java)。

相关入口：[七类接入示例](../module-recipes/README.md)、[全部模块卡片](README.md)、[模块图](../../docs/module-map.md)。
