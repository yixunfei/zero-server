# 通用 MongoDB 数据域生成迁移说明

日期：2026-10-24，适用于 0.x 开发阶段。

## 变更

新增 `data-domain.mongo-json-crud` 生成 profile。绑定 `store=MongoDB`、`implementationRef=zero-data-mongo` 的 runtime 数据域会生成独立 Java 21 工程，复用 `zero-data-json` 严格 JSON CRUD API 和 `zero-data-mongo` 的 Mongo driver envelope store。存储继续使用现有 BSON 字段与 namespace/collection 编码，不改钱包文档布局。profile 支持单文档 CAS、operationId 幂等和删除墓碑。

Mongo URI 和数据库名只从 `ZERO_MONGO_URI`、`ZERO_MONGO_DATABASE` 读取；生成配置不包含实际连接串或凭据。源码快照明确排除 `zero-data-mongo` 的 wallet 子包和 `zero-game-persistence` 专用依赖，避免把固定钱包实现外推为通用 provider。

## 影响与回滚

新增 `zero-data-mongo` 对 `zero-data-json` 的显式依赖，用于保证通用 JSON API 的源码闭包。既有钱包依赖和 BSON 结构保持不变。回滚时不要选择该 profile，或将数据域保留为未绑定 gap；不会自动迁移或删除 Mongo 数据。

## 验证

- Dart application/infrastructure 测试与分析通过，包含 Mongo renderer 源码切片测试。
- `mvn -B -ntp -pl zero-data-mongo -am test` 通过。
- 仓库外生成工程在 Java 21 下 Maven 构建通过。
- 隔离 `mongo:7.0.14` 项目通过 create、operationId 幂等重放、update、CAS 冲突、delete 墓碑、独立 JVM 读取和容器重启后读取；root/app 账户 ping 通过。

## 未覆盖风险

本阶段不承诺 HTTP/鉴权、JSON 查询索引、跨文档事务、副本集故障切换、钱包跨文档事务外推或 Redis provider。Mongo operation 的未知写结果继续按 JSON API 的不自动重试边界处理。
