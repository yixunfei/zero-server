# zero-frame-sync 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-frame-sync</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

固定帧输入与提交。

核心 API：`FrameMatchRuntime、FrameInput`。

本地可运行示例；按调用入口阅读业务流程与资源关闭。

从 [FrameSyncDemo.java](../frame-sync/src/main/java/group/zn/zero/examples/framesync/FrameSyncDemo.java) 的 **runFlow** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

将输入交给 submit，由比赛 lane 的 tick 推进权威帧。停服观察 closeAsync 完成后再释放外部调度资源；广播回调不能反向阻塞该 lane。

实现入口见 [FrameMatchRuntime.java](../../zero-frame-sync/src/main/java/group/zn/zero/framesync/FrameMatchRuntime.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -f examples/frame-sync/pom.xml test exec:java
```

本入口不需要外部中间件。验证通过只代表这里展示的本地流程或契约。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
