# zero-aoi 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-aoi</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

单 owner AOI 索引。

核心 API：`AoiIndex、InMemoryAoiIndex`。

本地可运行示例；按调用入口阅读业务流程与资源关闭。

从 [AoiStateSyncDemo.java](../aoi-state-sync/src/main/java/group/zn/zero/examples/aoisync/AoiStateSyncDemo.java) 的 **runFlow** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

在场景所属的串行执行域调用 add、update 和 observe。只需一次查询时用 visible；销毁长期观察者时调用 forgetObserver 释放观察基线。

实现入口见 [InMemoryAoiIndex.java](../../zero-aoi/src/main/java/group/zn/zero/aoi/InMemoryAoiIndex.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -f examples/aoi-state-sync/pom.xml test exec:java
```

本入口不需要外部中间件。验证通过只代表这里展示的本地流程或契约。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
