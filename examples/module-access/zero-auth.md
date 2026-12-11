# zero-auth 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-auth</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

在组合根将账号 Repository、TokenStore 和有界执行器传入 AccountService。register 与 login 接收可信连接地址参与限流，返回阶段完成后才向客户端确认。

新账号名称先经过 normalize 再作为仓库键。“注册后登录”可由调用方将 register 返回阶段与 login 串联，避免在账号保存前签发会话。

实现入口见 [AccountService.java](../../zero-auth/src/main/java/group/zn/zero/auth/AccountService.java)。调用示例或验收入口见 [AccountServiceTest.java](../../zero-auth/src/test/java/group/zn/zero/auth/AccountServiceTest.java)。

## 验证

用内存账号仓库与 token 端口验证注册、登录与错误返回。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-auth -am "-Dtest=AccountServiceTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

[全部模块卡片](README.md)
