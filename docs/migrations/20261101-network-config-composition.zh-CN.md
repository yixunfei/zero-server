# 0.x：业务网络与 CSV 启动配置组合

更新：2026-11-01；未发布，版本仍为 0.1.2-SNAPSHOT。

新增显式 `network.handler-config-v1`、需求 `network.handler-config` 和绑定 `repository.zero-network-handler-config`，入口为 `group.zn.zero.prototype.NetworkConfigMain`。TCP/WS/双传输共用既有 handler 与强类型 CSV 贡献，完整加载后通过 `Function<GameConfig, GreetingService>` 注入业务，再开放监听。默认响应包含配置总行数。

需要此组合时，从空白设计在工作台显式应用 schema/传输，或调用 `NetworkConfigRequirementUseCase` / `generate_network_config.dart`。已有工程先保存用户扩展，用新规范蓝图显式生成到相同目录；受管文件被修改时先迁出扩展，不绕过冲突保护。CSV 的键、引用、字节预算、失败语义与不可变快照不变，修改后重启。

不改变运行时 API、业务协议、Maven 模块依赖或蓝图 schema 版本。既有独立网络/CSV/监控等 profile 保留；旧混合设计仍拒绝，不隐式转换。新生成 artifactId 为 `network-handler-config`；配置闭包包含日志/监控源码依赖，但不开放监控端口或索取凭据。

工厂只在启动线程调用一次，配置/工厂失败不开放监听；用户 service 的资源仍由用户负责。构造含阻塞配置 IO，没有整个启动硬期限。网络仍是本机无认证/TLS 无状态样例，不新增公网或生产容量承诺。

验证命令与实际结果由 [plan016](../../plans/plan016-业务网络与CSV启动配置组合.md) 维护；运行方法见 [指南](../guides/network-config-generation.zh-CN.md)。工作树为26个精确 profile；本批不重打包旧24 profile候选，不提交、推送、发布或部署。
