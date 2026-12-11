# 0.x迁移：异步网络RPC与CSV启动配置（未发布）

新增显式`network.handler-rpc-query-config-v1`，支持TCP/WS/双传输。工作台和`generate_network_rpc_config.dart`同时提交传输与CSV schema；不自动把旧网络RPC、独立CSV或其他设计转换为新组合。旧绑定来源摘要仍严格校验，受管文件手改仍拒绝。

新增`NetworkRpcConfigMain.caller(root, settings, ports, factory)`和`provider(root, settings, factory)`，分别借用强类型不可变配置与原只读查询接口。配置完整校验先于Kafka会话/业务监听；caller复用原网络RPC owner，provider仅原QueryRuntime，无业务监听。命令入口参数为`caller/provider config-directory`，外部安全材料仍由`ZERO_RPC_CONFIG_FILE`提供。运行中CSV修改不生效，重启重载；跨进程版本同步由使用方负责。

没有修改Java runtime公共API、业务网络协议、Kafka身份或持久格式。既有3秒期限/64在途、未知远端结果无自动重试、有界排空与关闭顺序保持。依赖闭包增加CSV能力及其必要传递来源；这些源码不等于启用了JVM监控或GM。

本批验证命令、实际结果、旧组合逐字节比较、用户文件保护及剩余限制集中在[plan024](../../plans/plan024-异步网络RPC与CSV启动配置组合.md)。使用见[指南](../guides/network-rpc-config-generation.zh-CN.md)。未提交、发布或部署；版本`0.1.2-SNAPSHOT`、`productionReady=false`及旧24profile源码归档保持原时点。不把本机验收视为容量、长稳或生产SLO证据。
