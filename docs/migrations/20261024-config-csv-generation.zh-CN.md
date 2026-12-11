# 0.x CSV 配置生成与严格读取迁移

2026-10-24。用户已确认 `config.csv-startup-v1` 契约及直接迁移公共构造器；本次未发布版本。

## 变更和影响

新增 Flutter/Dart schema 编辑、就绪校验和独立 Java 21 工程生成。生成 record、主键快照及同包标量引用检查；全部表通过后才返回 `GameConfig`。失败退出，CSV 改动重启生效，schema 改动重新生成构建。完整格式、预算及使用方式见 [指南](../guides/csv-config-generation.zh-CN.md)。

共享 `zero-hot-update/config` 的破坏性变更：

- CSV UTF-8 解码改为严格失败，坏字节不再替换成 U+FFFD。初始加载失败；已有热重载服务拒绝候选并保留旧快照。
- `ConfigTableDefinition` 规范构造器增加最后一个参数 `ConfigCsvReadPolicy readPolicy`，由七参数变为八参数；不保留旧签名。仓库直接调用点已迁移。
- 静态六参数 `ConfigTableDefinition.of(...)` 保持原用法，选择 `ConfigCsvReadPolicy.defaults()`：16 MiB、必需列模式，仍允许额外列；其他预算取该默认策略值。
- 显式选择 `startupProfile()` 时采用 4 MiB、10,000 数据记录、32 列、4096 UTF-8 字节/单元格及完整表头。生成集合再限制最多 16 张表。

直接构造的迁移示意：

```java
new ConfigTableDefinition<>(name, source, keyColumn, requiredColumns,
        keyDecoder, rowDecoder, validator, ConfigCsvReadPolicy.defaults());
```

新增 `ConfigSnapshotLoader.load(definition)` 只构建 v1 候选，不发布、不开启 reload、不创建执行器。调用方须在受管 IO 中执行并保证值对象不可变；手写泛型 V 的深度不可变性不由框架推断。新增 `ConfigScalarValues` 提供严格标量转换，`ConfigSourcePaths` 提供本地单层路径边界。

## 验证和迁移步骤

1. 修复数据中非法 UTF-8；保留 CSV 的原始备份。
2. 将直接构造器增加显式策略；已有 `.of` 调用无需签名修改。
3. 按真实需求选择默认必需列或启动完整表头模式；不要把运行期单表热重载当成生成集合的跨表发布。
4. 根据 schema 生成到新目录，运行独立 Maven 测试及 `ConfigMain`；将业务读取改为生成的 typed API。
5. 审核来源/所有权清单。受管文件已修改时重生成拒绝覆盖，应保留并迁移改动。

已通过 Java quality reactor 137 项测试、Starter 4 项和独立例子 1 项；Dart 应用层 171 项、基础设施 38 项、Flutter 97 项回归；最终相关测试/分析复验通过。两套不同 schema 及最大 schema 的独立工程各 5 项测试通过；首次新空 Maven 缓存构建和后续离线构建通过。

实际 CLI 验证输入失败脱敏、恢复、Windows junction/文件 symlink 拒绝、来源摘要与重生成冲突。最大 64 MiB 输入组合在本机 `-Xmx1g` 下单次完成约 1.961 秒，采样峰值 RSS 739.75 MiB；这不是堆上限或生产容量结论。详细命令、日志和限制见 [验收记录](../../tasks/archive/20261024-config-csv-generation/VERIFY.md)。

## 回退和未覆盖边界

回退代码时需一起恢复构造器调用点和加载器实现，再重新构建；本次不改变 CSV 存储格式。非法 UTF-8 应修复，避免依赖旧解码器替换行为。本次没有执行版本回退演练。

源目录在加载期间必须静止；没有本地 IO 硬期限、恶意文件竞态防护、跨表文件系统事务、跨节点同步或在线重载。未测试 Linux/macOS、生产负载或长稳。生成器私有拥有执行器，未提供外部拒绝注入端口，因此没有执行 executor 拒绝注入验收。
