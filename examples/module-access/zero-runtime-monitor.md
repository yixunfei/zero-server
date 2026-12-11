# zero-runtime-monitor 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-runtime-monitor</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

监控 runtime provider。

核心 API：`MonitorRuntimeComponent`。

本地可运行示例；按调用入口阅读业务流程与资源关闭。

从 [RpgMinimalApplication.java](../rpg-minimal/src/main/java/group/zn/zero/examples/rpg/RpgMinimalApplication.java) 的 **runDemo** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

MonitorRuntimeComponent.module 提供 MONITOR_RUNTIME 绑定。组合根负责安排采样周期；业务复用该实例的 registry，避免指标分散在多个注册表。

实现入口见 [MonitorRuntimeComponent.java](../../zero-runtime-monitor/src/main/java/group/zn/zero/runtime/monitor/MonitorRuntimeComponent.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -f examples/rpg-minimal/pom.xml test exec:java
```

本入口不需要外部中间件。验证通过只代表这里展示的本地流程或契约。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
