# zero-net 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-net</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

TCP/UDP/HTTP 与 IO 生命周期。

核心 API：`NettyIoResources、NettyTcpServer`。

本地可运行示例；按调用入口阅读业务流程与资源关闭。

从 [RpgTcpGeneratedApplication.java](../rpg-tcp-generated/src/main/java/group/zn/zero/examples/rpgtcp/RpgTcpGeneratedApplication.java) 的 **runDemo / createFrameHandler** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

停止接入时先调用 stopAccepting，再按预算等待 drainRequests。用 termination 观察实际关闭，避免仍有请求时提前释放共享 Netty IO。

实现入口见 [NettyTcpServer.java](../../zero-net/src/main/java/group/zn/zero/net/netty/NettyTcpServer.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -f examples/rpg-tcp-generated/pom.xml test exec:java
```

本入口不需要外部中间件。验证通过只代表这里展示的本地流程或契约。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
