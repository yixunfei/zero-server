# zero-discovery-nacos 接入卡片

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

从 [NacosDiscoveryModuleDemoTest.java](../../zero-discovery-nacos/src/test/java/group/zn/zero/discovery/nacos/demo/NacosDiscoveryModuleDemoTest.java) 的 **nacosDiscoveryShouldBeCreatedFromExternalPropertiesConfig** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

组合根通过 NacosDiscoveryFactory 选择本地注册表或 Nacos。选择 Nacos 时显式提供命名空间、服务配置和超时，并按发现服务的生命周期启动和停止。

实现入口见 [NacosDiscoveryFactory.java](../../zero-discovery-nacos/src/main/java/group/zn/zero/discovery/nacos/NacosDiscoveryFactory.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -pl zero-discovery-nacos -am "-Dtest=NacosDiscoveryModuleDemoTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

该测试验证配置与对象构造，不连接 Nacos；真实注册查询可用 multi-server-player 的外部探针。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
