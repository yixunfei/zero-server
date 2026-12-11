# 0.x：业务网络与PostgreSQL文档组合

更新：2026-11-01；未发布，版本仍0.1.2-SNAPSHOT。

新增显式network.handler-postgresql-data-v1，TCP/WS/双传输业务接入借用同一PostgreSQL JsonDocumentApi。已有内存、独立PG数据域和网络profile行为保持；旧24 profile源码候选保留原时点，新组合只在当前工作树。

## 使用与迁移

- 在空白工程用新用例/CLI/工作台明确选择；不把独立网络+PG需求自动升级为组合，额外能力继续拒绝。
- 运行时提供ZERO_POSTGRESQL_URL、ZERO_POSTGRES_USER、ZERO_POSTGRES_PASSWORD、可选ZERO_POSTGRESQL_TABLE。实际键和命令见[指南](../guides/network-postgresql-data-generation.zh-CN.md)。不写凭据进蓝图或输出。
- API域documents、namespace postgresql-v1。持久格式复用原PG bytea信封，无数据库格式迁移；从内存组合切换不会自动搬运旧进程状态。使用相同数据库/表会读取已有命名空间数据，建议新项目使用专用表。
- 默认请求上限2048 UTF8字节，区别于内存组合的2048信封限制；超出请求直接INVALID_REQUEST。协议输入输出仍4096文本/8192帧；超大返回保守WRITE_UNKNOWN，不能认定未提交。
- 工厂接收线程安全API；组合根拥有池、启动探测、反向回滚及先排空后关池。工厂不转移用户自有资源，调用方不得在关闭后使用借用API。
- 本组合SLF4J2.0.17匹配Hikari7.1，依赖及配置受管。其他profile已有日志版本保持；不自行混放多binding。
- 正常再生成保留用户文件；手改受管文件阻断。显式切换时按ownership移除旧文件；来源变化需要重新审查。

## 验证证据

[plan018](../../plans/plan018-业务网络与PostgreSQL文档组合.md)记录当前命令、结果、失败及边界；生成、quality、真实数据库/协议、重启、故障/关闭、业务替换与再生成分别验收，不把打包或跳过测试当成通过。无生产就绪或发布声明。
