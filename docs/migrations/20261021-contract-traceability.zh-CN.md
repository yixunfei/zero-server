# 功能契约追踪迁移说明

日期：2026-10-21

## 用户可见变化

- 需求编辑器新增可选能力契约字段：输入、输出、执行域、失败策略和资源预算。
- 组合审查新增“需求 → 契约 → 端口 → 实现”追踪区，直接显示实际组合计划中的契约、装配端口、provider 或 gap。
- 契约字段继续服务于自定义功能，不要求选择标准场景配方。

## 数据与兼容性

契约继续保存在已有 `RequirementNode.attributes.contract` map 中，仅增加可选键，不改变 `zero.prototype.blueprint` 顶层 schema。没有契约字段的旧蓝图仍使用组合器的默认输入/输出和失败策略；已有蓝图无需迁移。未知 contract 键在编辑时保留。

契约编辑不等于 provider 实现。没有 provider 的需求仍显示实现 gap，生成 profile 门禁和通用 plan-only 行为不变。

## 验证证据

- Flutter `analyze` 通过。
- Flutter `test` 通过，18 项测试全部通过，覆盖契约表单往返和追踪显示。
- prototype-domain、prototype-application、prototype-catalog、prototype-infrastructure 的 `dart analyze` 与 `dart test` 均通过。
- 未重跑仓库外 Java profile 验收；本批不改变生成器、协议或输出工程。
