# zero-gm-rest 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-gm-rest</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

GM REST transport 边界。

核心 API：`GmRestTransportAdapter`；鉴权扩展 GmIdentityProvider 来自 zero-gm。

可直接运行的独立应用示例：[接入步骤与常见场景](../module-recipes/gm/README.md)。

从 [GmExample.java](../module-recipes/gm/src/main/java/group/zn/zero/examples/recipes/gm/GmExample.java) 的 **runFlow()** 开始；[完整 POM](../module-recipes/gm/pom.xml) 展示实际组合依赖。单模块坐标用于选择能力，不等于整个场景所需依赖。

真实 REST 适配到授权/审批/幂等/审计链，但使用本地身份 fixture 和内存请求，不监听 HTTP 端口。

在 HTTP 入口调用 GmRestTransportAdapter.handle，向适配器注入身份、授权与审计。缺少可信实现时可使用 failClosed，避免启动时意外开放管理命令。

实现入口见 [GmRestTransportAdapter.java](../../zero-gm-rest/src/main/java/group/zn/zero/gm/rest/GmRestTransportAdapter.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。首次运行或框架源码变化后先执行 `mvn -B -ntp -DskipTests install`。

```powershell
mvn -B -ntp -f examples/module-recipes/gm/pom.xml test exec:java
```

`main` 输出不可变结果并退出，测试验证关键状态与拒绝路径。更底层的原契约入口仍可参考 [GmRestTransportAdapterTest.java](../../zero-gm-rest/src/test/java/group/zn/zero/gm/rest/GmRestTransportAdapterTest.java)。

相关入口：[七类接入示例](../module-recipes/README.md)、[全部模块卡片](README.md)、[模块图](../../docs/module-map.md)。
