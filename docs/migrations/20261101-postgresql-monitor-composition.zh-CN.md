# 0.x：持久数据业务与JVM监控组合

更新：2026-11-01；未发布，版本仍0.1.2-SNAPSHOT。

新增精确network.handler-postgresql-monitor-v1，支持TCP/WS/双传输。同进程复用已有PG业务组件和认证JVM监控，不改变协议、持久格式、CAS/最后操作回放/墓碑或未知结果语义。

## 使用与迁移

- 在空白工程显式选择新组合，额外架构/配置/能力混装继续拒绝，不自动合并独立需求。CLI/工作台及配置见[指南](../guides/network-postgresql-monitor-generation.zh-CN.md)。
- PG配置仍为ZERO_POSTGRESQL_URL、ZERO_POSTGRES_USER、ZERO_POSTGRES_PASSWORD与可选ZERO_POSTGRESQL_TABLE；另提供独立ZERO_MONITOR_BEARER_TOKEN和监控端口。秘密仅在外部运行环境。
- 运行入口为NetworkPostgresqlMonitorMain；底层NetworkPostgresqlDataMain仍随组件交付，单独运行不带监控。新工厂仍借用原JsonDocumentApi，组合负责池/网络/监控生命周期；用户自有资源不转移。
- ready只表示JVM样本新鲜，数据库故障时可仍为200，不是数据库探针或业务健康；使用真实业务查询判断数据服务恢复，不自动重试写。
- 新外层启动先监控，再委托PG初始化/探测与业务监听；关闭先排空业务/关池，再关监控/执行器，失败聚合。原PG profile生成结果保持逐字节相同。
- 没有数据格式或数据库迁移。同数据库/表/命名空间直接共享已有持久状态，建议独立工程用专用表；从内存组合切换不会自动搬数据。
- 继续生成需审查来源和绑定；用户新增文件保留，受管文件修改阻断，显式切换移除旧受管能力文件。其他profile日志/功能不变，旧24 profile源码候选保留原时点。

## 验证

实际命令、结果及边界由[plan019](../../plans/plan019-持久数据业务与JVM监控组合.md)维护，分别记录旧输出对照、三工程quality、真实业务与认证HTTP、数据库故障/恢复、关闭、用户扩展及再生成保护，不把跳过或打包算作外部验证。productionReady=false，不构成发布或生产容量声明。
