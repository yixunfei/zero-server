# zero-parent 接入卡片

## 依赖选择

该模块用于工程继承，放在应用 POM 的 `<parent>`，不写入 `<dependencies>`。

```xml
<parent>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-parent</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</parent>
```

## 接入入口

Java 21、测试和质量插件。

核心 API：`parent、pluginManagement`。

构建配置示例；Parent/BOM/生成器通过 POM 接入，不是 Java 业务对象。

从 [pom.xml](../rpg-minimal/pom.xml) 的 parent 元素查看继承方式。插件配置集中在框架父 POM。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

独立工程将此 POM 配为 parent 以继承构建约束；仓库外引用时用空 relativePath 从制品仓库解析。业务模块需要的依赖仍应显式声明。

实现入口见 [pom.xml](../../zero-parent/pom.xml)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -f examples/rpg-minimal/pom.xml test
```

本入口不需要外部中间件。验证通过只代表这里展示的本地流程或契约。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
