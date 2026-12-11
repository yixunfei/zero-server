# 通用 Redis 数据域生成迁移说明

日期：2026-10-24；适用于 0.x 开发阶段。

## 变更与契约

新增 `data-domain.redis-json-crud` profile。runtime 数据域选择 Redis、绑定 `implementationRef=zero-data-redis`、有效 `componentRef` 和区域边界后，可生成独立 Java 21 工程。Redis 数据域 ID 使用 1..128 位 ASCII 字母/数字/点/下划线/连字符，首字符为字母或数字，与 JSON Repository 校验一致。单个工程仅支持同一 Redis 组件；不将多个端点或混合 provider 静默合并。

复用 `JsonDocumentApi`、`JsonDocumentRepository`、`RedisDriverEnvelopeStore` 和默认 key 策略。源码闭包为 zero-core、zero-protocol、zero-data、zero-data-json、zero-cache、zero-data-redis；其中 cache 仅为 Adapter 传递依赖，不启用缓存层。现有 Java 模块 API/POM/信封二进制格式均不改变。

- Redis 是主存储；命名空间 `redis-v1`，collection 为数据域 ID；不同项目应使用隔离 Redis 实例/库，避免相同域名共享数据。
- 单文档 Lua CAS；十进制版本；删除写 `deleted=true` 的信封并递增版本，不执行物理删除，不回收 ID。
- operationId 只回放最后一次相同意图；后续写会覆盖该记录，不提供历史全量幂等收据。
- 数据/墓碑无 TTL，无自动清理。服务端需配置持久化及 noeviction；应用不自动修改 Redis 运维参数。
- Redis 内有界 journal 不是完整 WAL/备份；本 profile 不启用 LocalDiskDataJournal 或自动重放。
- 未知写结果返回 `WRITE_UNKNOWN`，不自动重试；调用方查询原文档并核对 operationId/版本。
- 同步可信进程内 API，无 HTTP 或鉴权；调用方管理 IO 执行域。

## 配置与秘密

只读取 `ZERO_REDIS_URI`；允许 URI 携带 ACL 身份、库号和 rediss TLS 选项，缺少变量直接失败。生成配置只声明变量名，不保存真实 URI。该生成服务不使用 `RedisDriverSettings.fromSystemProperties()` 的本地默认回退；既有 Adapter 和账号配置规则保持不变。配置文件 `configuration/data-domains.json` 是来源/布局说明，不是含秘密的配置覆盖文件。

服务负责关闭 Jedis client，构造期间失败也释放资源。标准 JSON API 不返回底层异常和凭据。

2026-11-08 起，信封存储的写入要求 standalone Redis 7 或更新版本。按业务 namespace 授权对象/版本 `zero:data`、桶索引 `zero:index`、集合目录 `zero:indexes`、日志 `zero:journal`，并为对应操作允许脚本及其内部命令。写入在同一条 Lua 命令中校验类型、权限和版本，再登记集合目录及更新对象。原来只有对象读权限或缺集合目录权限的身份，须核对范围后给实际数据进程补齐所需权限。脚本 ACL 检查要求 Redis 7。 [Redis Lua API](https://redis.io/docs/latest/develop/programmability/lua-api/#redisacl_check_cmdcommand-arg)

## 0.x 迁移与回退

蓝图 schema 不变；原 Redis runtime 阻断项现在可绑定此明确 profile，旧输出工程不会自动获得支持。重新生成遵循文件所有权冲突检查；用户改动必须保留。回退为 plan 模式或其他明确 provider 不自动迁移/删除 Redis 数据。既有账号/token/cache 的存储结构和钱包配方不变。

原键布局和已有有效数据保持。若旧版本中曾发生集合目录写失败，以对象 ID 读取原数据与版本，核对桶索引和集合目录后由受权的现有写入口修复。批量继续逐条处理，发生错误时以原结果查询核对可能已提交的其他条目。恢复前按现有规则备份并停止旧写入进程。

## 验证入口与限制

输出自带 `RedisJsonDocumentExample`，验证 CRUD、CAS 冲突、最后意图回放、幂等冲突、墓碑、无 TTL 和重启恢复；`verify <RESTART_SUFFIX>` 可由独立 JVM 重跑。没有生成 JUnit 测试源码，Maven verify 单独成功不能代替该行为验收。

本阶段仅覆盖 standalone Redis；不承诺 Sentinel/Cluster、跨文档事务、查询索引、HA、备份恢复、生产容量或 RPO/RTO。AOF everysec 容器正常重启证据不等于断电零丢失。最终命令、退出码和证据见[归档验证记录](../../tasks/archive/20261024-generic-redis-data-domain/VERIFY.md)。

2026-11-08 的旧 Redis 7.4.2 环境使用禁用的默认账户，实际重启记录了 AOF 回放的 EXEC 权限拒绝。该实例用于原 12 项真实适配器验收，通过时未执行 Redis 重启。隔离的官方 Redis 8.4.4 保持默认账户禁用，实际 AOF 重启前后验收库均为 49 键。新 JVM 重新读取原文档、墓碑和操作回执，TTL 检查通过。部署依赖持久化恢复时，应选择包含修复的 Redis 版本，并在应用使用的 ACL 配置下验证重启。 [Redis 8.4.4 发布说明](https://github.com/redis/redis/releases/tag/8.4.4)
