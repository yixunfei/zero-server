# 0.x迁移：配置先行的异步RPC与认证JVM监控（未发布）

新增显式`network.handler-rpc-query-config-monitor-v1`，支持TCP/WS/双传输、CSV与监控两个schema。工作台及`generate_network_rpc_config_monitor.dart`共同校验；旧CSV/RPC/监控设计不自动转换，未知混装与来源漂移仍拒绝。依赖闭包复用现有配置/RPC/网络/监控源码，无新runtime模块或依赖边。

新增`NetworkRpcConfigMonitorMain.caller(root, settings, ports, factory, monitorPort, token)`及`provider(root, settings, factory, monitorPort, token)`。全部输入先校验，完整CSV先于监控/Kafka/业务资源；双端工厂借用各进程同一GameConfig，caller另借用QueryService。caller工厂在监控/RPC取得后且业务监听前调用，provider工厂在CSV后且监控/RPC前调用；用户自有资源自行管理。入口参数为`caller/provider config-directory monitor-port`，安全文件/token仍在环境和受保护外部文件，不写工程。配置不在线重载、不承诺跨进程版本同步。

新根委托原NetworkRpcMonitorMain/RpcMonitorMain作为唯一资源owner；caller唯一网络RPC，provider仅QueryRuntime和监控。保持原失败回滚、先网络排空/释放RPC后关监控、幂等关闭及中断语义；ready仍仅JVM新鲜，不代表Kafka或业务健康。未改既有Java runtime公共API、网络协议、身份/持久格式、3秒期限/64在途或未知结果不自动重试契约。

原网络RPC监控有序文件贡献提取共用，旧生成输出需逐字节保持；CSV与监控双schema编辑器共用显式目标，保留原持久数据组合行为。新增用户文件保留、受管手改拒绝、切换移除旧能力贡献的写盘规则保持。

实际验证命令/结果、旧输出对照、正常/失败/关闭与继续开发证据见[plan025](../../plans/plan025-配置先行的异步RPC与JVM监控组合.md)，使用见[指南](../guides/network-rpc-config-monitor-generation.zh-CN.md)。未提交、发布或部署；0.1.2-SNAPSHOT、productionReady=false和旧24profile源码归档保持原时点，无容量/长稳/生产SLO承诺。
