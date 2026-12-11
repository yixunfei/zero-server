# 0.x：TCP/WebSocket 业务与 JVM 监控组合

更新：2026-10-31；未发布，版本仍为 0.1.2-SNAPSHOT。

新增显式 `network.handler-monitor-v1`，支持 TCP、WebSocket 和双传输变体。新增蓝图需求 `network.handler-monitor`、严格契约和 `NetworkMonitorMain` 受管入口；来源绑定为 `repository.zero-network-handler-monitor`，复用 `zero-net`、`zero-monitor` 和 `zero-runtime-bootstrap` 闭包。生成工程 Maven artifactId 为 `network-handler-monitor`。

旧 `network.loopback-probe-v1` 和 `monitor.jvm-local-v1` 保持原行为、协议与输出；抽取 handler 文件贡献和网络 POM 构建函数只供复用。旧混合设计仍拒绝，不会自动升级成新 profile。不改变运行时 API、模块依赖、存储格式或蓝图 schema 版本；不增加迁移兼容层。

需要此组合时，从空白设计使用工作台显式动作，或调用 `NetworkMonitorRequirementUseCase` / `generate_network_monitor.dart`；已有受管工程先保存用户扩展，通过新的规范蓝图显式切换到相同输出目录。受管文件被修改时先手工迁出扩展再生成；不要绕过冲突保护。运行时配置外部监控 token；具体步骤和生命周期见 [指南](../guides/network-monitor-generation.zh-CN.md)。

新工程增加监控监听及执行器，ready 只表示 JVM 样本新鲜。业务无认证/TLS，不适用于未经补齐安全策略的公网接入。关闭中的业务结果可能未知，不自动重试。

本批构建、真实通信、失败回滚、用户扩展与再生成证据由 [plan015](../../plans/plan015-TCP与WebSocket业务监控组合.md) 维护；本批未重打包旧 24 profile 源码候选，也未提交、发布或部署。
