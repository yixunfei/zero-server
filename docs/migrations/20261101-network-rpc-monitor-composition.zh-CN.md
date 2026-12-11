# 0.x：异步网络RPC与认证JVM监控组合

日期：2026-11-01；版本0.1.2-SNAPSHOT，未发布。

新增精确network.handler-rpc-query-monitor-v1，TCP/WS/双传输和完整监控schema一次选择。新组合入口NetworkRpcMonitorMain参数为caller/provider与监控端口（0自动分配），外部提供ZERO_RPC_CONFIG_FILE与ZERO_MONITOR_BEARER_TOKEN。旧网络RPC/独立RPC监控不会自动升级；在新目录或空白工程显式选择本组合，审阅来源后迁入用户自有文件，勿修改受管main/vendor或拼接多个main。

caller用户入口改用NetworkRpcMonitorMain.caller(settings, ports, factory, monitorPort, token)，工厂仍借用原QueryService；provider用.provider(settings, service, monitorPort, token)。provider只有一个RPC和监控，无业务网络。两者共用RpcMonitorMain会话owner，caller会话为唯一NetworkRpcQueryMain，provider会话为唯一QueryRuntime。新根不暴露受管资源关闭权限，业务自有资源自行管理，组合关闭后不再调用借用接口。

全部角色/工厂/配置/端口/token在资源之前校验；先监控，再真实RPC/业务工厂/监听，失败反向回滚。关闭先网络封准入/有界排空并释放RPC，再关监控与其执行器；provider先原RPC排空，再监控。聚合关闭失败并保留中断，不承诺进程硬退出或远端硬取消。

/metrics、/health、/ready均须Bearer。ready仅JVM样本新鲜，broker暂停或业务超时仍可200；不新增混合健康或自动重试。业务网络仍可信本机无认证，所有请求借用部署caller身份，不是玩家/租户权限透传。RPC保持SASL_SSL/ACL/HMAC、期限和只读接口；协议ID/状态前缀/正文4093字节等原契约保持。

原网络RPC文件提取为共享贡献，旧四工程及原RPC监控输出逐字节保持，无新runtime模块/依赖边或Java runtime源码修改。沿用plan022期限修复与来源校验，旧候选保留原时点。使用、实际验证与边界见[指南](../guides/network-rpc-monitor-generation.zh-CN.md)和[plan023](../../plans/plan023-异步网络RPC与JVM监控组合.md)。productionReady=false，未提交/发布，不含PG/CSV/GM/发现/owner、在线配置或容量/SLO承诺。
