# zero-rpc-discovery 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-rpc-discovery</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

发现结果到 RPC endpoint 的映射。

核心 API：`ServiceDiscoveryRpcServiceResolver`。

可运行测试入口；同时阅读 fixture、依赖注入与断言，不是独立服务程序。

从 [NacosRpcMetadataMapperTest.java](../../zero-discovery-nacos/src/test/java/group/zn/zero/discovery/nacos/NacosRpcMetadataMapperTest.java) 的 **serviceDiscoveryResolverShouldResolveRpcInstance** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

每次 resolve 根据当前发现快照选实例。将 rejectedInstances 指标用于排查实例元数据问题；快照内没有合适实例时应处理路由失败。

实现入口见 [ServiceDiscoveryRpcServiceResolver.java](../../zero-rpc-discovery/src/main/java/group/zn/zero/rpc/discovery/ServiceDiscoveryRpcServiceResolver.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -pl zero-discovery-nacos -am "-Dtest=NacosRpcMetadataMapperTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

测试位于 Nacos 模块，但本方法使用 InMemoryServiceDiscovery；验证路由解析，不连接外部 Nacos。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
