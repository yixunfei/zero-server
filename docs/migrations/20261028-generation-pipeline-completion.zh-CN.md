# 现有生成链路补全（2026-10-28）

本轮延续 Flutter/Dart 引导工具与既有 Java 21/Maven profile，不新增业务协议、存储格式或公共 SPI。用户已确认修复现有生成链路的校验、绑定、来源与输出缺口。

## 行为变化

- 钱包 Outbox 的 `KafkaWalletChangedConsumer.java` 实现绑定改为真实的 `vendor/zero-outbox-kafka/src/main/java/...` 路径。源码本身此前已复制，错误发生在绑定与实际文件不一致。
- 运行生成在 writer 前核对项目 ID、唯一文件路径及每项有效 provider 绑定承诺的文件。缺失或空白实现报出契约、provider 与文件路径，不提交残缺工程。
- 通用 CRUD 配方复用需求覆盖检查，拒绝未实现的普通业务需求；未接入的额外架构对象、目录选择、显式配置和自定义契约不再被静默忽略。
- 有 runtime 数据域时，不能混入 plan 域或未绑定域；纯 plan 蓝图仍可保存并导出资料包。JSON/PostgreSQL/Mongo/Redis 的运行支持判定要求所选域明确为 runtime。
- PostgreSQL/Mongo/Redis 的独立配方只消费一套外部连接配置，多个数据域必须声明同一存储组件；不同组件不能被折叠为单个端点。共享同一存储组件的多个数据域继续可生成。
- JSON renderer 同其他数据 renderer 一样检查阻断诊断，直接调用也不会跳过数据域冲突。

## 旧蓝图与输出

蓝图 schema 和文件 ownership schema 不变，不增加兼容层。既有合法配方继续使用。此前被静默忽略的配置/业务或混合数据域设计现在会明确阻断运行生成：请保留原设计并导出 plan-only 资料包，再为实际需求补实现，不要为了通过门禁删除需求。

钱包投递工程可从原始未绑定蓝图重新生成，以更新绑定报告。若已手改受管文件，继续按原 ownership 机制拒绝覆盖；先保留用户修改，再按既有生成工作流处理。已有运行数据无需迁移，本轮未修改 Java 运行时语义。

## 验证口径

新增18个既有 profile、22种运行变体的完整 `RepositoryGenerationService` 检查（含四种数据 provider 的 HTTP 开关），逐项核对绑定文件、来源字节 SHA-256、ownership 与实际文件；另验证拒绝发生于读取来源/写盘之前，plan-only 仍保留被阻断设计。

精确执行命令、独立工程构建及限制以[任务验证记录](../../tasks/archive/20261028-generation-pipeline-completion/VERIFY.md)为准。本次4份独立产物完成8次在线/离线构建，两种组合 quality 通过；JSON HTTP完成真实行为验收。贯通生成不等于22种变体全部重做数据库、网络或生产验收；钱包外部验收跳过，未实现的自由组合继续阻断。本轮不发布。
