# zero-runtime-net 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-runtime-net</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

网络 runtime provider。

核心 API：`NetworkRuntime.module`。

可运行测试入口；同时阅读 fixture、依赖注入与断言，不是独立服务程序。

从 [NetworkRuntimeTest.java](../../zero-runtime-net/src/test/java/group/zn/zero/runtime/net/NetworkRuntimeTest.java) 的 **independentModuleCarriesResolvedSettingsIntoTheCreatedLifecycle** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

通过 ioModule 装配可共享的 Netty IO，通过 module 接入网络策略及执行域。监听器依赖 IO 的生命周期，停服时应先排空监听器。

实现入口见 [NetworkRuntime.java](../../zero-runtime-net/src/main/java/group/zn/zero/runtime/net/NetworkRuntime.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -pl zero-runtime-net -am "-Dtest=NetworkRuntimeTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

验证模块装配和解析配置，未启动监听端口。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
