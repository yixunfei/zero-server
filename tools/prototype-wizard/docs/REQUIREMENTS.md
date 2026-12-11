# 项目创建工具：当前边界与后续需求

> 新工具不再保留 Java 后台。本页旧 CLI/REST 契约仅说明当前实现；后续目标统一由[选型目录](../../../docs/prototype/options/README.md)和[Dart 接口职责](../../../docs/prototype/options/tool-contracts.zh-CN.md)维护。

更新：2026-10-18。产品目标已转向需求驱动的服务端原型生成。本页区分现有工具契约与下一阶段要求；旧 schema v3 需求及其过时能力判断已[归档](../../../docs/archive/20261018-framework-first/wizard-requirements.md)。

## 当前实现边界

- Java CLI、REST 和 Flutter 共用当前 schema、请求校验、计划及任务状态。
- 输入仍包含模板、通信、登录、存储、缓存、架构、治理等技术选择。
- 计划包含模块、依赖、配置草案、外部服务、warning、缺口与生成命令。
- `plan` 不写输出；`generate` 重新解析并执行当前生成门禁，任务提交不等于执行成功。
- 本地源和公共 GitHub catalog 是元数据来源，不执行远端代码。
- REST 默认 loopback；错误 envelope、资源限制和输出冲突保护继续适用。
- 当前可生成组合及业务绑定限制以[能力缺口表](FRAMEWORK-GAPS.zh-CN.md)和实现测试为准；不再沿用旧需求页中“WebSocket/Protobuf 一律未实现”的描述。

当前 API、目录和操作方法见[项目说明](PROJECT.md)。本轮源码位置改为 `tools/prototype-wizard/`，没有新增请求字段、endpoint 或 schema 版本。

## 下一阶段职责

| 编号 | 需求 | 验收方向 |
| --- | --- | --- |
| W1 业务输入 | 收集流程、规则、状态、约束和验收例 | 用户无需先懂模块/模板 ID |
| W2 澄清与规格 | 保留原始需求、未知项、假设和规格修订 | 技术目录里没有的需求也完整保留 |
| W3 业务规划 | 在技术装配前形成业务结构与实现任务 | 每条需求可追踪到代码职责、复用素材或缺口 |
| W4 缺口表达 | 分清缺实现、缺接线、缺配置与缺验证 | 必需行为未满足时不能报原型验收通过 |
| W5 生成交付 | 消费固定计划，生成可继续开发的独立工程 | 仓库外构建、启动和业务测试有证据 |
| W6 工具内部一致 | Flutter UI 调用纯 Dart 应用/领域接口 | 规划、校验与生成规则不放进 Widget，不依赖 Java REST |

选项、字段结构和 Dart 接口在 S1/S2 逐项确认时确定。本页不要求先把全部高级技术选项补齐再生成原型。

## 完成定义

当前生成成功只表示旧工具的任务结果；有些选择只输出适配契约。新目标以[工程交付与验收](../../../docs/prototype/generation-contract.zh-CN.md)为准，必须证明本轮业务需求已经在生成工程中落实。

具体开发顺序统一见[路线图](../../../docs/planning/prototype-roadmap.zh-CN.md)，首个规格与最小实施方案见[下一步讨论](../../../docs/planning/next-iteration.zh-CN.md)。
