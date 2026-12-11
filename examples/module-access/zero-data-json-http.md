# zero-data-json-http 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-data-json-http</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

向 DocumentHttpHandler 注入服务身份验证和独立 IO 执行域。请求超时后写操作可能仍在执行；停服先关闭准入并等待 drain，再销毁存储与执行器。

HTTP 层将 request 传给 handle 并异步转发其响应。close 停止准入，drain(budget) 返回 false 时仍有操作持有资源。

实现入口见 [DocumentHttpHandler.java](../../zero-data-json-http/src/main/java/group/zn/zero/data/json/http/DocumentHttpHandler.java)。调用示例或验收入口见 [DocumentHttpHandlerTest.java](../../zero-data-json-http/src/test/java/group/zn/zero/data/json/http/DocumentHttpHandlerTest.java)。

## 验证

验证服务端授权、请求期限与在途容量；真实 HTTP 回环另见同目录 DocumentHttpNetworkTest。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-data-json-http -am "-Dtest=DocumentHttpHandlerTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

[全部模块卡片](README.md)
