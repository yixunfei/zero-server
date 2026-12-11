# 本机运维组合迁移说明

这是 0.x 新增配方，不改变既有 GM 或监控独立 profile。新增 profile ID 为 `ops.local-v1`，生成入口和文件所有权见 `docs/guides/local-operations-generation.zh-CN.md`。

迁移时把分别启动的两个独立工程改为生成一个组合工程，并为同一 JVM 设置三份互不相同的环境凭据。Prometheus 只抓取组合工程的 monitor 端口；GM 维护状态仍只在当前进程内有效，重启恢复 OFF/revision 0。不要把 monitor `/ready` 当作业务流量准入信号，继续使用 `/probe/traffic`。

本切片没有引入持久化格式、远程暴露、TLS/SSO、Kafka、数据库或部署行为。旧独立工程可继续运行；组合工程的关闭等待预算和审计格式沿用基础切片契约。

## 首版组合产物的修正与迁移

本轮属于 0.x 开发期契约修正：显式 null（包括 gm/monitor 对象及其字段）现在拒绝；缺省字段仍使用原默认值。组件 schema 改为各自子配置：ops.local.gm 只保存 gm 对象，ops.local.monitor 只保存 monitor 对象。旧首版组合蓝图不自动转换，应从保存的 local-operations-schema.json 重新应用组合并生成到新目录；保留旧工程及审计文件用于人工核对，不覆盖手工改动。

独立 GM 入口保留 GmMain，生命周期实现提取到 GmComponent；组合仅输出 GmComponent 与唯一 LocalOperationsMain。关闭顺序明确为 GM 业务/审批/CAS 准入 → monitor 采样/发布/监听及执行域 → GM 网络及执行域。Netty 5 秒、GM 3 秒、monitor 累计 3 秒是 await 预算，不是整个退出的硬期限。

ops-manifest.json 增加 schemaSha256（规范化配置文件 UTF-8 字节）、sourceManifestSha256、固定组合契约与能力归属；来源中的 url/ref/credentialRef/repositoryId 被拒绝。CLI 至多读取 16385 字节判断超限。审计磁盘格式不变；重启维护仍为 OFF/revision 0，审批与幂等不恢复。

本轮验证包含组合 9 项 Java 测试、独立 GM 7 项和 monitor 1 项、新 Maven 缓存在线/随后离线构建、真实进程及 Prometheus 抓取、Grafana 实际导入读回。详见[验证记录](../../tasks/archive/20261025-local-operations-composition-verified/VERIFY.md)。不据此承诺远程、生产部署、长稳容量或任意 profile 组合。
