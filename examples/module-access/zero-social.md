# zero-social 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-social</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

固定 ACL 的聊天频道与双边好友关系使用不同服务。发送前认证主体；历史窗口报告 gap 时应处理缺口，不能把服务端接受消息当作客户端送达。

将授权主体、channel 和 operationId 传给 send；历史读取使用 history(subject, channel, afterSequence, limit) 分页处理。好友关系由同模块 FriendshipService 单独管理。

实现入口见 [ChatChannelService.java](../../zero-social/src/main/java/group/zn/zero/social/chat/ChatChannelService.java)。调用示例或验收入口见 [ChatChannelServiceTest.java](../../zero-social/src/test/java/group/zn/zero/social/chat/ChatChannelServiceTest.java)、[FriendshipServiceTest.java](../../zero-social/src/test/java/group/zn/zero/social/friends/FriendshipServiceTest.java)。

## 验证

分别验证频道权限、历史与收据，以及独立的双边好友关系。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-social -am "-Dtest=ChatChannelServiceTest,FriendshipServiceTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

[全部模块卡片](README.md)
