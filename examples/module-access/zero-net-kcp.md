# zero-net-kcp 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-net-kcp</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

KCP 会话和分片。

核心 API：`KcpSession、KcpResponseBatch`。

本地可运行示例；按调用入口阅读业务流程与资源关闭。

从 [KcpDemoApplication.java](../kcp-tcp-login/src/main/java/group/zn/zero/examples/kcp/KcpDemoApplication.java) 的 **main** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

从授权连接签发 issueConnectInfo，再启动数据通道。算法状态由 socket 事件循环推进，业务回调使用非内联执行器；关闭时按独占或借用模式释放 IO。

实现入口见 [KcpServer.java](../../zero-net-kcp/src/main/java/group/zn/zero/net/kcp/KcpServer.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -f examples/kcp-tcp-login/pom.xml compile exec:java "-Dexec.args=--demo ALL"
```

启动本机 TCP/UDP 并在演示结束时关闭。该场景没有独立单元测试，仅执行 test 不会运行链路。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
