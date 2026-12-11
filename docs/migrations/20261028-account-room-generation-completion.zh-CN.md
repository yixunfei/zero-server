# 2026-10-28：账号/房间组合生成交付补全

范围仅为 account-room-monitor-v1 与 account-room-config-monitor-v1。不改变蓝图 schema、业务协议、存储格式或运行时公共 API，其他配方不自动继承本次改动。此记录不表示发布。

## 生成内容变化

- 应用 POM 增加固定为 1.7.36 的 org.slf4j:slf4j-api 与 org.slf4j:slf4j-simple 运行依赖，对齐当前驱动使用的 API。src/main/resources/simplelogger.properties 默认把第三方诊断写到 stderr。依赖写入 verification/dependency-lock.json 的 runtimeDependencies；组合 manifest 增加 diagnosticLogging。仓库源码快照清单仍只描述仓库来源，不冒称这些依赖来自 zero-* 模块。
- 两进程的组合根按实例串行启动/关闭，一次启动尝试后不复用实例；启动失败会回收已获取资源。关闭会尝试全部步骤，并保留首个异常及后续 suppressed。网络入口增加重复关闭保护，避免已经终止的 Netty event loop 再次接收关闭任务。
- 新增内部 ShutdownActions、DeliveryContractTest，以及仅存在于测试类路径的 CompositionProcessProbe。后者通过 stdin 的 stop 调用实际组合根 close 并自然退出，不是远程管理 API，不进入生产主类路径。
- 既有真实账号验收器现在识别两个组合，传递监控凭据与启动配置，验证监控鉴权、采样就绪和关闭后的业务/监控端口释放。成功报告在资源清理成功后写入；不再用 Windows 强杀声称优雅关闭已验证。

## 迁移步骤

1. 使用现有引导工具重新生成原目录。用户扩展继续保留；手改受管文件必须先自行合并或恢复，writer 仍拒绝覆盖冲突。
2. 重新执行普通构建与显式 quality 构建，并重新生成运行 classpath。只复用旧 classpath 会缺少新的日志绑定。
3. 不要叠加第二个 SLF4J binding。日志级别可用 JVM 参数 -Dorg.slf4j.simpleLogger.defaultLogLevel=warn 等覆盖，无需修改受管的 properties 文件。
4. 嵌入调用方若曾在同一组合根实例上重复 start，应改为新建实例。新行为会明确拒绝重复启动和关闭后启动，避免遗失资源。

## 验证与限制

验收命令、报告、失败样本与最终计数见[本次 VERIFY](../../tasks/archive/20261028-account-room-generation-completion/VERIFY.md)。日志修复只覆盖第三方诊断，不等同于业务日志持久化、集中采集或业务指标。关闭验证是实际组合根关闭和自然退出，不宣称验证了 Windows 控制台信号触发的 JVM shutdown hook，也不覆盖存在长时间在途业务时的排空预算。

仍保留：惰性重连清扫、没有独立弃权结果、三人以上持久结算、房间重启恢复、远程监控、任意能力组合、多实例和生产部署等原有边界。
