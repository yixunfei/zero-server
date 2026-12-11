# zero-runtime 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-runtime</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

组件选择、依赖图和生命周期。

核心 API：`RuntimeComposition、RuntimeAssembler`。

可直接运行的独立应用示例：[接入步骤与常见场景](../module-recipes/runtime-basics/README.md)。

从 [RuntimeBasicsExample.java](../module-recipes/runtime-basics/src/main/java/group/zn/zero/examples/recipes/basics/RuntimeBasicsExample.java) 的 **runFlow()** 开始；[完整 POM](../module-recipes/runtime-basics/pom.xml) 展示实际组合依赖。单模块坐标用于选择能力，不等于整个场景所需依赖。

配置、装配诊断、受管逻辑任务及关闭。执行器由 runtime 管理；主线程限时等待。

按优先级添加 configSource，显式选择 provider 与需要的能力。先 diagnose 查看缺失项，再 build；每次 build 的资源都由其返回的运行时管理。

实现入口见 [RuntimeAssembler.java](../../zero-runtime/src/main/java/group/zn/zero/runtime/assembly/RuntimeAssembler.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。首次运行或框架源码变化后先执行 `mvn -B -ntp -DskipTests install`。

```powershell
mvn -B -ntp -f examples/module-recipes/runtime-basics/pom.xml test exec:java
```

`main` 输出不可变结果并退出，测试验证关键状态与拒绝路径。更底层的原契约入口仍可参考 [MinimalConsumerTest.java](../modular-composition/minimal/src/test/java/group/zn/zero/examples/composition/MinimalConsumerTest.java)。

相关入口：[七类接入示例](../module-recipes/README.md)、[全部模块卡片](README.md)、[模块图](../../docs/module-map.md)。
