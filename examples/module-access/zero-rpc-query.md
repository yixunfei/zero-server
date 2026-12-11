# zero-rpc-query 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-rpc-query</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

将只读 QueryService 注入 QueryMain 的重载，在独立工程配置资源和外部凭据。调用端需要区分响应超时与服务端业务错误。

设置 ZERO_RPC_CONFIG_FILE 指向进程自己的配置。provider 模式提供 QueryService；caller 模式读取 caller text-file，文件内容须能按 UTF-8 解析且不超过 4096 字节。

实现入口见 [QueryMain.java](../../zero-rpc-query/src/main/java/group/zn/zero/rpc/query/QueryMain.java)。调用示例或验收入口见 [QueryMainWaitTest.java](../../zero-rpc-query/src/test/java/group/zn/zero/rpc/query/QueryMainWaitTest.java)。另见 [network-rpc-query-generation.zh-CN.md](../../docs/guides/network-rpc-query-generation.zh-CN.md)。

## 验证

用可控响应验证调用期限、取消和失败；双进程真实数据传输另需配置 provider、caller 和 broker。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-rpc-query -am "-Dtest=QueryMainWaitTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

[全部模块卡片](README.md)
