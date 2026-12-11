# zero-world 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-world</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

world/shard 和本地迁移。

核心 API：`LocalWorldService、Migration`。

本地可运行示例；按调用入口阅读业务流程与资源关闭。

从 [WorldShardApplication.java](../world-shard/src/main/java/group/zn/zero/examples/worldshard/WorldShardApplication.java) 的 **run** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

迁移和移动由同一实体 lane 串行处理。提交后事件失败时先查询迁移状态再决定下一步；避免在该 lane 内阻塞等待后续迁移阶段。

实现入口见 [LocalWorldService.java](../../zero-world/src/main/java/group/zn/zero/world/LocalWorldService.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -f examples/world-shard/pom.xml test exec:java
```

本入口不需要外部中间件。验证通过只代表这里展示的本地流程或契约。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
