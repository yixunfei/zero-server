# zero-server-starter-production 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-server-starter-production</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

生产便利组合。

核心 API：`ZeroProductionRuntimeFactory.productionBuilder、ZeroProductionRuntimeBuilder`。

可直接运行的独立应用示例：[接入步骤与常见场景](../module-recipes/production/README.md)。

从 [ProductionExample.java](../module-recipes/production/src/main/java/group/zn/zero/examples/recipes/production/ProductionExample.java) 的 **runFlow()** 开始；[完整 POM](../module-recipes/production/pom.xml) 展示实际组合依赖。单模块坐标用于选择能力，不等于整个场景所需依赖。

实际生产 Starter 配置诊断与脱敏失败，以及未安装外部 Adapter 的基础生命周期；不验证外部服务健康。

在 ZeroProductionRuntimeBuilder 提供网络策略、安全链和所选驱动参数后运行诊断。启用真实监听与中间件前核对所需凭据和启动预算。

实现入口见 [ZeroProductionRuntimeBuilder.java](../../zero-server-starter-production/src/main/java/group/zn/zero/starter/production/ZeroProductionRuntimeBuilder.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。首次运行或框架源码变化后先执行 `mvn -B -ntp -DskipTests install`。

```powershell
mvn -B -ntp -f examples/module-recipes/production/pom.xml test exec:java
```

`main` 输出不可变结果并退出，测试验证关键状态与拒绝路径。更底层的原契约入口仍可参考 [ZeroProductionRuntimeFactoryTest.java](../../zero-server-starter-production/src/test/java/group/zn/zero/starter/production/ZeroProductionRuntimeFactoryTest.java)。

相关入口：[七类接入示例](../module-recipes/README.md)、[全部模块卡片](README.md)、[模块图](../../docs/module-map.md)。
