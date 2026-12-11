# zero-discovery-nacos 示例

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-discovery-nacos</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

Nacos 服务发现 Adapter。

核心 API：`NacosDiscoveryFactory、NacosDiscoveryAdapter`。

可运行测试入口；同时阅读 fixture、依赖注入与断言，不是独立服务程序。

从 [NacosDiscoveryModuleDemoTest.java](../src/test/java/group/zn/zero/discovery/nacos/demo/NacosDiscoveryModuleDemoTest.java) 的 **nacosDiscoveryShouldBeCreatedFromExternalPropertiesConfig** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -pl zero-discovery-nacos -am "-Dtest=NacosDiscoveryModuleDemoTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

该测试验证配置与对象构造，不连接 Nacos；真实注册查询可用 multi-server-player 的外部探针。

本模块的接入约束与实现入口见[模块接入卡](../../examples/module-access/zero-discovery-nacos.md)。

相关入口：[根示例索引](../../examples/README.md)、[模块图](../../docs/module-map.md)、[接入卡片](../../examples/module-access/zero-discovery-nacos.md)。
