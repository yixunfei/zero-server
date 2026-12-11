# 通用 PostgreSQL 数据域生成迁移说明

日期：2026-10-24，适用于 0.x 开发阶段。

## 变更

新增 `data-domain.postgresql-json-crud` 生成 profile。绑定 `store=PostgreSQL`、`implementationRef=zero-data-postgresql` 的 runtime 数据域会生成独立 Java 工程，复用 `zero-data-json` 的严格 JSON CRUD API 和 `zero-data-postgresql` 的 JDBC envelope store。存储格式为现有通用对象表的 `bytea` payload，使用单文档 CAS、operationId 幂等和删除墓碑。

生成配置只声明 `ZERO_POSTGRESQL_URL`、`ZERO_POSTGRES_USER`、`ZERO_POSTGRES_PASSWORD`、`ZERO_POSTGRESQL_TABLE` 的来源，不写入实际凭据。当前仍是可信进程内 API，不生成 HTTP listener、鉴权或跨文档事务。

## 影响与回滚

未改变既有 envelope 表结构和固定账号/钱包 profile。回滚时不要选择该 profile，改用已支持的 JSON 内存 profile 或保留为未绑定 gap；数据库中的 envelope 数据不会被自动迁移或删除。

## 验证

- Dart application/infrastructure 测试与分析通过。
- `mvn -B -ntp -pl zero-data-postgresql -am test` 通过。
- 仓库外生成工程在 Java 21 下 Maven 构建通过。
- Docker `postgres:16.6` 隔离实例通过 create、幂等重放、update、CAS 冲突、delete 墓碑、独立 JVM 读取和容器重启后读取。

## 未覆盖风险

尚未承诺 JSONB 字段查询、跨文档事务、多节点故障切换、HTTP/授权接入和生产容量指标；这些能力需单独审查。
