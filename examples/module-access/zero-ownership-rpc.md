# zero-ownership-rpc 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-ownership-rpc</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

OwnerRpcClient 先解析权威 owner 再将命令定向投递。超时需按原请求标识查询提交收据，避免改投另一实例造成重复意图。

构造器需显式提供路由解析器、transport、replyTopic、timeout、签名断言、执行器及在途上限。commit(command, traceId) 返回阶段；退出时观察 stop 的完成信号。

实现入口见 [OwnerRpcClient.java](../../zero-ownership-rpc/src/main/java/group/zn/zero/ownership/rpc/OwnerRpcClient.java)。调用示例或验收入口见 [OwnerRpcRoutingTest.java](../../zero-ownership-rpc/src/test/java/group/zn/zero/ownership/rpc/OwnerRpcRoutingTest.java)。另见 [owner-state-generation.zh-CN.md](../../docs/guides/owner-state-generation.zh-CN.md)。

## 验证

本地路由用例验证 owner 定位和定向投递；签名、截止时间和收据契约在同目录有专门用例。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-ownership-rpc -am "-Dtest=OwnerRpcRoutingTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

[全部模块卡片](README.md)
