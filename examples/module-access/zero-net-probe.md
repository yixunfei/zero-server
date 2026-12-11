# zero-net-probe 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-net-probe</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

ProbeServer 只监听回环地址。以端口 0 启动后用 port 读取实际端口；KCP 的数据端口另读 kcpDataPort。退出时先关探针再释放注入的执行器。

TCP 示例可用 `new ProbeServer(Map.of(ProbeTransport.TCP, 0), executor)`，再用 `port(ProbeTransport.TCP)` 读取端口。选择 KCP 时改用含 KcpProbeSettings.Server 的构造器。

实现入口见 [ProbeServer.java](../../zero-net-probe/src/main/java/group/zn/zero/net/probe/ProbeServer.java)。调用示例或验收入口见 [ProbeNetworkTest.java](../../zero-net-probe/src/test/java/group/zn/zero/net/probe/ProbeNetworkTest.java)。另见 [README.md](../../zero-net-probe/README.md)。

## 验证

用临时回环端口验证网络探测。UDP 与 KCP 各自的网络用例在同目录。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-net-probe -am "-Dtest=ProbeNetworkTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

[全部模块卡片](README.md)
