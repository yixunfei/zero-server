# zero-auth-redis 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-auth-redis</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

用一致的 application 名称和会话数据源配置签发端与验证端。RedisTokenStore 用 Redis 时间校验到期并管理自有客户端；关闭业务准入后调用 close。

签发端调用 issue(playerId) 并将返回的 token 交给客户端。业务端用只读凭据调用 verify(token)，注销由有写权限的签发端调用 revoke(token)。

实现入口见 [RedisTokenStore.java](../../zero-auth-redis/src/main/java/group/zn/zero/auth/redis/RedisTokenStore.java)。调用示例或验收入口见 [RedisTokenStoreExternalIT.java](../../zero-auth-redis/src/test/java/group/zn/zero/auth/redis/RedisTokenStoreExternalIT.java)。

## 验证

该外部用例需要同一隔离 Redis 的 ZERO_LOGIN_REDIS_URI 和 ZERO_GAME_REDIS_URI，分别提供签发和只读账号；其中任一项缺失时用例跳过。核对 Failsafe 报告里的执行数。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-auth-redis -am -Pexternal-tests "-Dit.test=RedisTokenStoreExternalIT" "-Dfailsafe.failIfNoSpecifiedTests=false" verify
```

[全部模块卡片](README.md)
