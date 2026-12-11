# zero-boss 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-boss</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

先用可信主体申请战斗许可，再以相同提交标识查询 submit 的收据。HP、许可消费与收据由同一 owner 提交，客户端报告不能替代服务端的权限和战果校验。

客户端提交携带许可的战果，服务端调用 submit；回包丢失时复用原提交标识调用 querySubmission。调用 snapshot 只能看到当前状态。

实现入口见 [WorldBossService.java](../../zero-boss/src/main/java/group/zn/zero/boss/WorldBossService.java)。调用示例或验收入口见 [WorldBossServiceTest.java](../../zero-boss/src/test/java/group/zn/zero/boss/WorldBossServiceTest.java)。另见 [README.md](../../zero-boss/README.md)。

## 验证

在进程内验证战斗许可、生命周期、重复提交与状态快照。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-boss -am "-Dtest=WorldBossServiceTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

[全部模块卡片](README.md)
