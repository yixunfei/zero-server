# 0.x：持久数据业务与CSV启动配置组合

更新：2026-11-01，未发布；版本仍0.1.2-SNAPSHOT。

新增显式network.handler-postgresql-config-v1，TCP/WS/双传输复用CSV强类型快照与PG业务组件。协议、持久格式、CAS/最后操作回放/墓碑和写未知结果语义不变。

## 使用与影响

- 空白工程显式选择新组合，CLI新增config-schema.json参数，运行入口NetworkPostgresqlConfigMain唯一参数为CSV目录；PG仍用既有ZERO_POSTGRESQL_URL、ZERO_POSTGRES_USER、ZERO_POSTGRES_PASSWORD和可选ZERO_POSTGRESQL_TABLE。详见[指南](../guides/network-postgresql-config-generation.zh-CN.md)。
- 工厂签名为BiFunction<GameConfig, JsonDocumentApi, GreetingService>。完整配置校验后才取得PG资源，再调用工厂、监听；业务同时借用类型化快照和同一API，池/执行器归原PG组合根。
- 修改CSV不会修改已有实例，重启重载配置但保留数据；本组合不提供在线重载、CSV到数据库迁移或跨配置/数据事务。
- 默认文本业务仍执行JSON文档操作，CONFIG_OK提供配置摘要。用户扩展可以读取类型化字段决定持久业务，不自动把CSV当连接配置或任意SQL。
- 无监控采样器/端口/token或观测资产；zero-log/zero-monitor源码是CSV传递依赖。SLF4J2.0.17沿用PG组件，不改变其他profile日志。
- 生成CSV样例受管，真实配置可复制到外部目录。再生成保留用户新文件，受管修改明确阻断；切换按ownership移除关闭能力文件。
- 原PG及CSV/网络组合行为保持，旧24 profile源码候选不纳入新组合。不需要数据库格式迁移；复用相同数据库/表/命名空间会读取已有数据，新工程建议专用表。

## 验证

实际命令、结果及限制见[plan020](../../plans/plan020-持久数据业务与CSV启动配置组合.md)，分别记录旧输出对照、三工程quality、配置失败不取得数据资源、快照/重启、持久业务/故障/关闭、用户扩展及再生成保护。缺外部环境而跳过或只打包不算通过。productionReady=false，不构成发布或生产容量声明。
