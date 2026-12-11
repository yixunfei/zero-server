# zero-ownership-prototype 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-ownership-prototype</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

生成工程把固定的 static 或 nacos 模式传给 OwnerPrototypeMain.run，从 `ZERO_OWNER_CONFIG_FILE` 加载配置。commit 的响应未知时保留 requestId，通过 receipt 子命令查询。

provider 模式启动服务进程；commit 的参数依次为 requestId、expectedVersion、value；receipt 只接收原 requestId。检查 run 的退出码，并按同一请求定位历史结果。

实现入口见 [OwnerPrototypeMain.java](../../zero-ownership-prototype/src/main/java/group/zn/zero/ownership/prototype/OwnerPrototypeMain.java)。调用示例或验收入口见 [OwnerPrototypeSettingsTest.java](../../zero-ownership-prototype/src/test/java/group/zn/zero/ownership/prototype/OwnerPrototypeSettingsTest.java)。另见 [owner-state-generation.zh-CN.md](../../docs/guides/owner-state-generation.zh-CN.md)。

## 验证

本地用例验证配置解析与拒绝路径。真实跨进程 fence 另见同目录 OwnerPostgresqlFenceExternalIT。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-ownership-prototype -am "-Dtest=OwnerPrototypeSettingsTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

[全部模块卡片](README.md)
