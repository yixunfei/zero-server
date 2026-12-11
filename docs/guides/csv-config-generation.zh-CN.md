# CSV 游戏配置工程生成

PowerShell 示例中的 `$env:ZERO_WORK` 指向你选择的工作目录，`$env:ZERO_DOCKER_ROOT` 指向外部服务数据目录。请按本机环境设置所需变量。

2026-10-24，profile `config.csv-startup-v1`。Flutter/Dart 根据显式 schema 生成独立 Java 21/Maven 工程，启动时读取全部 CSV，检查主键和引用后返回不可变 `GameConfig`。当前交付范围为启动快照；CSV 修改后重启生效。

## 定义表和字段

从独立空白蓝图进入需求页，展开“游戏配置表”，编辑表名、单层 CSV 文件名、主键、字段类型和引用目标，再应用草稿。“导入 / 复制 schema”支持以下 JSON；界面和 CLI 使用同一个应用层解析器。

```json
{
  "tables": [
    {
      "name": "kinds", "file": "kinds.csv", "primary": "id",
      "fields": [
        {"name": "id", "type": "int32"},
        {"name": "title", "type": "string"}
      ]
    },
    {
      "name": "items", "file": "items.csv", "primary": "id",
      "fields": [
        {"name": "id", "type": "int64"},
        {"name": "kindId", "type": "int32", "target": "config.kinds"},
        {"name": "name", "type": "string"},
        {"name": "enabled", "type": "boolean"}
      ]
    }
  ]
}
```

表和字段名匹配 `[a-z][A-Za-z0-9]{0,47}`，同时拒绝 Java、record、生成接口及 Windows 保留名和大小写折叠碰撞。文件名为同样标识符加 `.csv`。描述和字符串值可使用中文。schema 导入最多 256 KiB；未知键、类型、策略和不支持的混合业务均在写文件前阻断。

主键限 int32、int64、string。`target` 指向同次生成集合的 `config.<表名>`，字段类型必须与目标主键一致。外键保留标量；允许自引用和互相引用，不构造递归对象图。

## CLI 生成及运行

将示例保存为 UTF-8 `schema.json`。在 `tools/prototype-builder/packages/prototype-infrastructure` 执行：

```powershell
dart run tool/generate_config_csv.dart ../../../.. $env:ZERO_WORK/my-game-config $env:ZERO_WORK/schema.json
```

输出包含 record、每表解码器、`GameConfig`、`ConfigMain`、示例 CSV、JUnit 测试和独立 POM。替换示例数据后，在输出目录执行：

```powershell
mvn verify dependency:copy-dependencies '-DincludeScope=runtime'
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.config.ConfigMain config
```

Windows classpath 分隔符为 `;`。成功打印 `CONFIG_OK` 以及每表行数、version、原始文件 SHA-256 和加载时间。失败打印单行 `CONFIG_ERROR ZERO-CONFIG-...` 并非零退出；输出不含单元格值、绝对路径或底层异常栈。

业务可在启动入口调用：

```java
GameConfig config = GameConfig.load(Path.of("config"));
ItemsRow item = config.items().find(1001L).orElseThrow();
KindsRow kind = config.kinds().find(item.kindId()).orElseThrow();
```

`load` 同步阻塞，由内部受管 IO 顺序加载；调用处应处于服务启动阶段。全部表及引用检查成功后才返回，执行器在返回或失败前关闭。`find` 返回 Optional，`values()` 是按 CSV 记录顺序的不可变主键映射，`orderedValues()` 是不可变有序列表；表可以为空。生成 record 和快照可并发读取，查询无文件 IO。

## CSV 和资源边界

| 项目 | 固定规则 |
| --- | --- |
| 编码/格式 | 严格 UTF-8，可有一个初始 BOM；RFC4180，允许 LF/CRLF、转义引号及带引号的跨行单元格 |
| 表头 | 精确字段集合，大小写敏感、不 trim；可换序，缺列/多列/重复或空列名拒绝 |
| int32/int64 | Java int/long；十进制 `-?[0-9]+`，拒绝溢出、空白、加号、小数及指数 |
| boolean | 只接受小写 `true` / `false` |
| string | 保留原文，非主键允许空串，无 null 语义；字符串主键精确、区分大小写 |
| 主键 | 不能为空白；数字键按数值去重，所以 `01` 与 `1` 重复，0 和负数合法 |
| 数量 | 1–16 表，每表 1–32 字段、最多 10,000 数据记录 |
| 字节 | 每表最多 4 MiB 原始文件，每单元格最多 4096 UTF-8 字节，表头也受单元格限制 |
| 文件 | 操作者选择的静止目录下单层普通 `.csv`；拒绝文件名越界、符号链接及重解析跳转 |

只有表头的空表允许加载。坏 UTF-8、坏引号、列数不符、空记录、重复主键和悬空引用使整个启动失败；修正数据后重新启动，无自动重试或空表回退。实际读取过程执行字节预算。

已有对象不随文件改变，重新加载的 version 仍从 1 开始。schema 变化需重新生成并构建；运行时不会重新解释 `config-schema.json` 或报告。加载期间目录须保持静止，全集合开放只保证业务可见性，不提供文件系统配置包事务。

## 来源和继续开发

`reports/repository-source.json` 记录 233 个供应源码的路径、摘要及整体 SHA-256；`reports/config-manifest.json` 记录模块、表和 schema 摘要；`reports/file-ownership.json` 关联需求与文件。源码来自当前工作树并复制到 `vendor`，生成工程构建和运行不依赖原 checkout 或已安装的仓库 SNAPSHOT。外部依赖固定 Apache Commons CSV 1.14.1，测试依赖为 JUnit。

`SafeProjectWriter` 校验受管文件摘要。修改生成 Java 或示例 CSV 后直接重生成会拒绝覆盖；先保留业务改动、审阅新输出并迁移，不能删除所有权清单绕过保护。

未接入在线 reload/watch、远程权限/审批、集群发布、配置中心、其他来源/类型或多 profile 业务装配。本地磁盘 IO 无硬超时；未承诺抵御本机写权限者的恶意文件替换竞态，也未承诺总堆上限或生产容量。`zero-monitor` 仅作为日志依赖进入源码闭包，监控生成仍需后续实施。

共享 API 迁移见 [0.x 说明](../migrations/20261024-config-csv-generation.zh-CN.md)，完整证据见 [VERIFY](../../tasks/archive/20261024-config-csv-generation/VERIFY.md)。既有运行期单表热重载另见 [热重载指南](csv-config-hot-reload.zh-CN.md)。
