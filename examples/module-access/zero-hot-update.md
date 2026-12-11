# zero-hot-update 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-hot-update</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

热更等级和请求模型。

核心 API：`HotUpdateLevel、HotUpdateRequest`。

本地可运行示例；按调用入口阅读业务流程与资源关闭。

从 [ConfigHotReloadLocalApplication.java](../config-hot-reload-local/src/main/java/group/zn/zero/examples/config/ConfigHotReloadLocalApplication.java) 的 **runDemo / assemble** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

启动前注册所有配置表定义；用 reloadAsync 的结果确认整批候选是否通过校验并安装。读取方消费已发布的快照，避免绕过服务读取半更新文件。

实现入口见 [LocalConfigHotReloadService.java](../../zero-hot-update/src/main/java/group/zn/zero/hotupdate/config/LocalConfigHotReloadService.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -f examples/config-hot-reload-local/pom.xml test exec:java
```

本入口不需要外部中间件。验证通过只代表这里展示的本地流程或契约。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
