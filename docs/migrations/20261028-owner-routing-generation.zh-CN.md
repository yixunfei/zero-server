# 0.x 迁移：有主资源 RPC 与生成组合

日期：2026-10-28。开发预览增量，不发布版本；接口和生成契约已由用户确认。

## 新接口及依赖

- zero-ownership-rpc → zero-ownership、zero-rpc：OwnedStateCommand、OwnerRpcEnvelope/Codec、OwnerRpcRouteResolver、StaticOwnerRpcRoutes、OwnerRpcClient/Receiver、OwnerLeaseSession。
- zero-ownership-prototype → 桥接、zero-ownership-postgresql、zero-rpc-kafka、zero-runtime-bootstrap；OwnerPrototypeRuntime 是唯一组合根。
- zero-ownership-nacos → 原型、zero-rpc-discovery、zero-discovery-nacos；可选 NacosOwnerPrototypeDirectory，不增加 core/ownership 中间件依赖。
- 新模块进入 Reactor 和 BOM。既有 RpcActorRouteResolver 轮询及 oneway gateway 不变，不能据本轮自动获得存储 fencing。

## 行为变化

ownership 无 owner、旧 fence、版本/请求冲突及 SQL 不可用路径改用 ZERO-OWNERSHIP-* 机器码，包括 schema 初始化失败。调用者若解析原通用码应更新匹配；异常类型沿用 OwnershipException，无额外兼容分支。

内部 owned-state 信封版本 1，严格 UTF-8、长度/尾随检查；只有明确选择此新协议的双方使用，既有 Kafka 外层 envelope 不变。新客户端不自动重试；超时结果未知，不能据错误重新分配 requestId。

PostgreSQL 沿用既有 lease/state/receipt/route 表与原子事务，不迁移业务数据。新原型使用独立 namespace/tablePrefix，每 incarnation 独占请求 topic，不得复用共享消费 topic 假装定向。

## 引导工具输出

新增 ownership.kafka-static-v1 / ownership.kafka-nacos-v1，UI/CLI 共用纯 Dart 计划。单一需求、精确 owner、七类验收、完整失败语义与来源绑定是准入条件。未知配置、弱化 fence、混合业务、被改的生成文件列表拒绝。Blueprint schema 不变；旧生成器不识别新 profile，需要当前工具。

工程包含质量配置与第三方日志绑定，凭据只接受外部绝对路径。扩展放在新增源码文件，SafeProjectWriter 保留；受管文件手改仍阻断。

## 验证与边界

命令、源码状态、两份独立工程、真实 Kafka/PostgreSQL/Nacos 多 JVM 场景及失败修复见[VERIFY](../../tasks/archive/20261028-owner-routing-generation/VERIFY.md)。
本切片不意味着账号/房间状态迁移、自动 HA、全局顺序、硬取消或生产认证完成；这些仍需独立契约。操作见[生成指南](../guides/owner-state-generation.zh-CN.md)。
