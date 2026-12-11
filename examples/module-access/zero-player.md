# zero-player 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-player</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

登录、会话和玩家资料。

核心 API：`LocalPlayerService、PlayerService`。

本地可运行示例；按调用入口阅读业务流程与资源关闭。

从 [RpgMinimalApplication.java](../rpg-minimal/src/main/java/group/zn/zero/examples/rpg/RpgMinimalApplication.java) 的 **runDemo** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

登录会话和在线档案分别由 session lane 与 player lane 管理。对同一会话连续登录、加载或登出时，按上一步返回阶段完成后再发起下一步。

实现入口见 [LocalPlayerService.java](../../zero-player/src/main/java/group/zn/zero/player/LocalPlayerService.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -f examples/rpg-minimal/pom.xml test exec:java
```

本入口不需要外部中间件。验证通过只代表这里展示的本地流程或契约。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
