# 0.x：两个运维组合的生成工程质量门禁

## 适用范围

本变更只作用于 `ops.local-v1`、`ops.config-local-v1` 的新生成工程。旧输出没有自动升级或在线迁移；需要新门禁时，用同一已确认 schema 重新生成。独立 `config.csv-startup-v1`、`gm.maintenance-local-v1`、`monitor.jvm-local-v1` 及其他 profile 保持原构建行为，不宣称已具备相同质量门禁。

## 输出变化

新工程增加 `config/checkstyle/zero-checkstyle.xml`、`config/pmd/zero-pmd-ruleset.xml`，以及 POM 的 `quality` profile 和 manifest 的 `quality` 范围说明。两 renderer 复用 infrastructure 内部质量贡献；不引入新公共 SPI、仓库父 POM、绝对路径或私有 SNAPSHOT。

- `mvn clean verify` 保持原有编译/JUnit 流程，不启用质量插件；同时执行新增 GM 契约用例，因此测试数量增加。
- `mvn -Pquality clean verify` 执行 Checkstyle、PMD EmptyCatchBlock（均含测试源码）、SpotBugs High（主类，threshold/failThreshold 均为 High）和 JaCoCo，失败阻断交付。
- JaCoCo 报告 vendored 和生成源码，LINE ≥60%、BRANCH ≥50% 仅约束 `group.zn.zero.prototype.*` 的 BUNDLE 聚合比例。check execution 通过 `group/zn/zero/prototype/**/*.class` 筛选生成类；BUNDLE rule 内 includes 匹配工程名，不能用作包筛选。
- 两组合包含同一 `GmContractTest`，验证审批/幂等/失败语义并提供实际分支覆盖，不复制第二套 GM 测试模板。
- 插件固定版本；新受控缓存先在线解析，再用同缓存 `mvn -o -Pquality clean verify` 复验。

展开生成源码的星号 import 以满足相同 Checkstyle 规则。配置测试只枚举 `*.csv`，质量资产目录不参与业务表发现；实际生产加载仍按 schema 指定 CSV，不改变协议、权限、持久化或配置发布状态机。

## 继续使用与限制

旧工程继续使用原构建命令；采用新门禁需要重新生成，不要求修改运行时凭据、蓝图结构或 Java 业务 API。生成文件的用户修改仍由 SafeProjectWriter 检测并拒绝覆盖，业务扩展放在明确的用户文件中。继续开发可在 `src/main/java` 与 `src/test/java` 新增用户源码/测试，使用生成 API 而不修改生成文件；再生成保留未登记文件，生成文件被修改则拒绝覆盖。已验收的配置扩展示例为 `PublicItemCatalog` 按内部标记过滤 `config.items`，不修改生成的表和协议。配置根的子目录和非 CSV 文件不属于业务表。

当前验收与精确证据见[任务 VERIFY](../../tasks/active/20261026-operations-quality-baseline/VERIFY.md)，操作见[本机运维指南](../guides/local-operations-generation.zh-CN.md)和[配置运维指南](../guides/config-operations-generation.zh-CN.md)。该门禁不等于生产部署、远程运维、集群、容量或长稳验证。
