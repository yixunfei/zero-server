# zero-state-sync 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-state-sync</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

snapshot/delta 和 baseline。

核心 API：`InMemoryStateSync、SyncEnvelope`。

本地可运行示例；按调用入口阅读业务流程与资源关闭。

从 [AoiStateSyncDemo.java](../aoi-state-sync/src/main/java/group/zn/zero/examples/aoisync/AoiStateSyncDemo.java) 的 **runFlow** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

按场景和观察者保存各自的基线。消费端检查 accept 的结果，缺少相应基线时应请求新快照；观察者退出时调用 remove 释放状态。

实现入口见 [InMemoryStateSync.java](../../zero-state-sync/src/main/java/group/zn/zero/statesync/InMemoryStateSync.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -f examples/aoi-state-sync/pom.xml test exec:java
```

本入口不需要外部中间件。验证通过只代表这里展示的本地流程或契约。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
