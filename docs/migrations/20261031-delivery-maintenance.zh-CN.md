# 0.x 交付说明与运维验收入口（未发布）

本次只改生成README和工具专项验收入口，不改变蓝图schema、Java API、协议、配置字段、依赖、资源预算或数据库格式。quality范围与阈值不变。支持范围以[生成契约](../prototype/generation-contract.zh-CN.md#当前运行输出范围2026-10-31-s5-核对)为准。

## 输出与操作

- ops.local / ops.config-local的README给出完整构建、runtime依赖复制、主类、参数、凭据引用、ready、关闭及用户新文件入口。
- JSON/PostgreSQL/Mongo进程内样本补可执行命令；HTTP变体沿用追加说明。JSON/PostgreSQL无quality，Mongo具有quality且测试要求真实Mongo，不能省略前置后宣称通过。
- 工具README移除“UDP/KCP待接入”的过期说法，明确十五种诊断传输与纯TCP/WS业务样本的不同范围。

已有工程不需要数据迁移。若仅需运行，可按新说明构建旧产物；若要更新受管README，先保存旧工程，在副本或新目录生成并审阅。相同来源/绑定允许安全再生成；旧来源摘要漂移仍须明确重新审查/绑定，不自动改provenance，也不删除ownership。用户新文件保留，受管编辑继续拒绝覆盖。

## 运维专项入口

在工具prototype-infrastructure包执行：

```powershell
dart run tool/run_operations_acceptance.dart <已构建运维工程> <新证据目录> [超时秒数]
```

先按生成README执行quality及runtime依赖复制。本工具只接受两个运维组合，复用S1真实检查及既有进程适配器，不负责构建、配置发布或中间件。生成随机子进程凭据，不落入参数/报告；日志落盘前脱敏。检查ownership、监听、认证、GM/配置查询、自然退出、端口释放、缺凭据拒绝。失败和未执行分别记录；报告含来源/蓝图摘要、命令、退出码、PID与日志。

成功0、失败1、参数/已有证据目录2；Ctrl+C请求取消时清理本次直接Java PID，报告cancelled并返回130。超时也清理本次PID，保留失败报告。Windows停止子进程不能冒充JVM优雅关闭；正常场景另验自然退出。操作系统强杀仍无法保证finally、报告或子进程清理。

`verify_generated_project.dart`仍只读检查受管文件hash，允许用户未登记文件；它不验证构建或运行。S2–S4专项脚本仍作为历史证据保存，本次未宣称它们已变成可复用工具。

## 验证范围

当前命令、证据目录、成功/失败与未验项统一见 [plan005](../../plans/plan005-交付与维护闭环.md)。不重复启动未改动的Mongo/Kafka环境；数据README的代码/依赖无变化以字节对照和生成回归核对，原S3/S4运行证据保持原日期。未做生产性能、全新缓存、发布或部署。
