# 服务端原型生成

2026-11-10 当前入口：[工具规约](../../tools/prototype-builder/AGENTS.md)、[完整需求](requirements.zh-CN.md)、[画布与工程实现设计](../planning/prototype-builder-composition-architecture.zh-CN.md)。产品是只做骨架和通用组件的通用架构低代码平台，不创建、推断或默认业务；缺项先登记，优先补工具端配置/适配/生成。下方带日期的说明保留旧时点，当前优先级以[主路线](../planning/prototype-roadmap.zh-CN.md)为准。

2026-10-30 范围收敛：交付目标以[产品定位](../product-design.zh-CN.md)为准，重点是高度定制框架脚手架与模块组装。需求可记录任意玩法，但当前不承诺自动实现完整玩法；已有业务配方仅作接入验收样本。

[本机维护开关生成](../guides/gm-generation.zh-CN.md)：gm.maintenance-local-v1已支持独立回环HTTP、双人审批、dry-run、维护CAS、内存幂等、文件审计与探针。

2026-10-26 后续工作以当前 zero-server 的能力补全与引导接入为主线：需求/契约确认后，先核对和补齐必要模块/组件，再统合工具生成并独立验收。整体顺序见[主路线](../planning/prototype-roadmap.zh-CN.md)，执行方法见[接入开发流程](../planning/guided-integration-workflow.zh-CN.md)。[01–21 选型目录](options/README.md)继续保留完整需求表达范围。

当前 Flutter/Dart 工作台和固定生成切片见[工具入口](../../tools/prototype-builder/README.md)；通用生成能力仍按契约分批扩展。旧 CLI/REST 模板链见[快速上手](../quickstart.zh-CN.md)，不要混作新工具后台。

需求和技术选项之间由[组合层设计](../planning/prototype-builder-composition-architecture.zh-CN.md)承接：先形成需求图和架构蓝图，再生成装配图、能力契约、来源绑定、依赖/生命周期计划，最后写出独立工程。组合层缺少实现时保留缺口，不将已有模块库存当作需求边界。

## 从游戏需求开始

1. 描述本项目要实现的功能、玩家如何交互、流程如何推进、规则如何变化，以及需要保留哪些结果。可使用自定义或非标准流程，不要求先选场景类别。
2. 澄清人数、时序、状态所有权、断线行为、数据与运行环境约束；未知项保持可见。标准场景配方可选，用于补充问题和验收视角。
3. 确认原型规格：本次要验证的业务闭环、成功/失败场景和可接受的简化。
4. 为需要明确边界的功能补充输入、输出、状态 owner、执行域、失败策略和资源预算，审阅每项需求由什么实现承担，哪些可复用、哪些需要新增、哪些尚不能交付。
5. 生成独立服务端工程，获得业务代码、配置、协议/驱动、测试和运行说明。
6. 在生成工程内启动，按已确认功能和验收案例驱动服务端，检查结果并修改一条业务规则，验证可继续开发。场景配方只在适用时辅助组织验收。

用户不需要先选择 `zero-room`、Kafka 或某个 Starter。技术偏好可以作为约束输入，但不能代替业务需求。已存在的模块只在方案阶段参与实现决策。

## 阅读顺序

| 需要解决的问题 | 唯一入口 |
| --- | --- |
| 确认服务器架构选项与子项 | [完整候选目录](options/README.md)、[选项策略配置清单](options/catalog-complete.zh-CN.md) |
| 收集哪些信息、如何保留未知需求 | [需求与原型规格](requirements.zh-CN.md) |
| 什么算生成完成、什么算原型可用 | [生成交付与验收约定](generation-contract.zh-CN.md) |
| 工具与运行时各负责什么 | [总体架构](../architecture.zh-CN.md) |
| 代码和文档放在哪里 | [仓库组织](../planning/repository-organization.zh-CN.md) |
| 按什么顺序推进 | [阶段路线](../planning/prototype-roadmap.zh-CN.md) |
| 下一轮具体讨论什么 | [下一步方案](../planning/next-iteration.zh-CN.md) |

## 需求到工程的例子

以下为设计示例，不代表当前生成器已支持这些输入。

| 用户需求 | 规格要点 | 预期工程结果 |
| --- | --- | --- |
| 四人回合协作，每回合每人一次行动，掉线保留席位 | 回合推进条件、重复行动处理、重连窗口 | 对局状态机、行动协议、重连处理、重复与超时测试 |
| 单人离线成长，再次登录结算收益 | 时间来源、收益上限、重复结算、存档边界 | 成长规则、结算服务、存档模型、时钟与幂等测试 |

“都用 Java”不意味着两者应生成相同的登录—场景—移动模板。若四人协作的行动规则没有现成实现，保留该规则并规划业务实现；若尚不能交付，明确阻塞原型验收，不能悄悄替换成场景移动演示。

## CSV 配置启动生成（2026-10-24）

已接入独立 `config.csv-startup-v1`，可编辑 schema 并生成 Java record、同包引用检查及不可变启动集合。它只承诺当前 CFG 子集，在线发布保持后续范围；独立 JVM 监控见下节。入口及真实证据见 [指南](../guides/csv-config-generation.zh-CN.md)和[历史状态台账](../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)。

## 本机 JVM 监控（2026-10-24）

独立 `monitor.jvm-local-v1` 已支持 Flutter schema 编辑/应用/保存重开/生成与共享 CLI，输出当前 JVM 的受管采样、认证端点和外部观测资产。真实验收与延后边界见[指南](../guides/monitor-generation.zh-CN.md)和[历史台账](../archive/20261109-historical-planning/rpc-config-monitor-generation-status.zh-CN.md)，不代表全部 OBS 候选或跨 profile 组合完成。
