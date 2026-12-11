# zero-runtime-discovery 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-runtime-discovery</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

发现 runtime provider。

核心 API：`DiscoveryRuntime.module`。

可直接运行的独立应用示例：[接入步骤与常见场景](../module-recipes/discovery/README.md)。

从 [DiscoveryExample.java](../module-recipes/discovery/src/main/java/group/zn/zero/examples/recipes/discovery/DiscoveryExample.java) 的 **runFlow()** 开始；[完整 POM](../module-recipes/discovery/pom.xml) 展示实际组合依赖。单模块坐标用于选择能力，不等于整个场景所需依赖。

本地注册、分组/集群/健康与业务标签选择、健康切换和注销；不创建网络监听，不证明远程可达。

DiscoveryRuntime.module 将同一个本地注册表与 RPC resolver 接入组合根。服务发布和解析须使用相同的注册表实例才能看到彼此。

实现入口见 [DiscoveryRuntime.java](../../zero-runtime-discovery/src/main/java/group/zn/zero/runtime/discovery/DiscoveryRuntime.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。首次运行或框架源码变化后先执行 `mvn -B -ntp -DskipTests install`。

```powershell
mvn -B -ntp -f examples/module-recipes/discovery/pom.xml test exec:java
```

`main` 输出不可变结果并退出，测试验证关键状态与拒绝路径。更底层的原契约入口仍可参考 [DiscoveryConsumerTest.java](../modular-composition/discovery/src/test/java/group/zn/zero/examples/composition/DiscoveryConsumerTest.java)。

相关入口：[七类接入示例](../module-recipes/README.md)、[全部模块卡片](README.md)、[模块图](../../docs/module-map.md)。
