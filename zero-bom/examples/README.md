# zero-bom 示例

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

从 [pom.xml](../../examples/modular-composition/pom.xml) 的 **dependencyManagement / import** 开始。保留完整示例或测试中的 imports、依赖和资源关闭逻辑。
上述单模块坐标用于选择能力；复制整个场景时请同时参考它的 POM，按实际组合声明其他模块。

## 验证

在仓库根目录使用 JDK 21、Maven 3.9+。独立 examples 首次运行前先执行 `mvn -B -ntp -DskipTests install` 安装当前框架依赖。

```powershell
mvn -B -ntp -f examples/modular-composition/minimal/pom.xml test
```

本入口不需要外部中间件。验证通过只代表这里展示的本地流程或契约。

本模块的接入约束与实现入口见[模块接入卡](../../examples/module-access/zero-bom.md)。

相关入口：[根示例索引](../../examples/README.md)、[模块图](../../docs/module-map.md)、[接入卡片](../../examples/module-access/zero-bom.md)。
