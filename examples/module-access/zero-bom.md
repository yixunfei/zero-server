# zero-bom 接入卡片

## 依赖选择

该模块用于统一版本，放在 `<dependencyManagement>` 的 import 中。

```xml
<dependencyManagement><dependencies>
  <dependency>
    <groupId>group.zn.zero</groupId><artifactId>zero-bom</artifactId>
    <version>0.1.2-SNAPSHOT</version><type>pom</type><scope>import</scope>
  </dependency>
</dependencies></dependencyManagement>
```

## 接入入口

zeroServer 版本对齐。

核心 API：`dependencyManagement/import`。

构建配置示例；Parent/BOM/生成器通过 POM 接入，不是 Java 业务对象。

[独立消费者 POM](../modular-composition/pom.xml) 导入 BOM；minimal 子工程继承这里的版本管理。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

消费者可在 dependencyManagement 中导入此 POM，再对需要的框架依赖省略 version。导入 BOM 本身不会将驱动或运行时放到 classpath。

实现入口见 [pom.xml](../../zero-bom/pom.xml)。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -f examples/modular-composition/minimal/pom.xml test
```

本入口不需要外部中间件。验证通过只代表这里展示的本地流程或契约。

相关入口：[根示例索引](../README.md)、[模块图](../../docs/module-map.md)。
