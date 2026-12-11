# zero-log-otlp-http 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-log-otlp-http</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

为本机 Collector 配置监听端口、服务标识和请求期限，观察 send 返回的阶段。停服先停止产生新 span，再关闭出口；HTTP 确认仅覆盖本次上报。

构造器分别接收上报期限与关闭期限。需要合批时使用带 maxBufferedSpans 的重载，并将 send 的完成阶段接入上层导出器。

实现入口见 [OtlpHttpTransport.java](../../zero-log-otlp-http/src/main/java/group/zn/zero/log/otlp/http/OtlpHttpTransport.java)。调用示例或验收入口见 [OtlpHttpTransportTest.java](../../zero-log-otlp-http/src/test/java/group/zn/zero/log/otlp/http/OtlpHttpTransportTest.java)。

## 验证

在本机启动临时 HTTP 端点，观察实际上报的路径、请求和失败传播。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-log-otlp-http -am "-Dtest=OtlpHttpTransportTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

[全部模块卡片](README.md)
