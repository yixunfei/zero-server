# zero-ownership 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-ownership</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

ownership、epoch fencing 和迁移。

核心 API：`OwnershipStore、FencedStateStore`。

可直接运行的独立应用示例：[接入步骤与常见场景](../module-recipes/ownership/README.md)。

从 [OwnershipExample.java](../module-recipes/ownership/src/main/java/group/zn/zero/examples/recipes/ownership/OwnershipExample.java) 的 **runFlow()** 开始；[完整 POM](../module-recipes/ownership/pom.xml) 展示实际组合依赖。单模块坐标用于选择能力，不等于整个场景所需依赖。

内存租约与状态共用时钟，演示 CAS、幂等、主动交接及旧租约拒绝；不代表跨进程持久化恢复。

将已认证的主体、命令标识和资源定位交给 OwnedStateService。提交结果未知时用 lookup 取历史收据；同步调用应在受管 IO 执行域运行。

实现入口见 [OwnedStateService.java](../../zero-ownership/src/main/java/group/zn/zero/ownership/OwnedStateService.java)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。首次运行或框架源码变化后先执行 `mvn -B -ntp -DskipTests install`。

```powershell
mvn -B -ntp -f examples/module-recipes/ownership/pom.xml test exec:java
```

`main` 输出不可变结果并退出，测试验证关键状态与拒绝路径。更底层的原契约入口仍可参考 [OwnershipContractTest.java](../../zero-ownership/src/test/java/group/zn/zero/ownership/OwnershipContractTest.java)。

相关入口：[七类接入示例](../module-recipes/README.md)、[全部模块卡片](README.md)、[模块图](../../docs/module-map.md)。
