# 向导模块详情与治理拆分迁移说明

日期：2026-10-15。版本基线：`0.1.x-SNAPSHOT`。

本次将向导中混合的 `observability` 运营选项拆为独立的 `communicationGovernance`、`configuration`、`observability`、`gm` 和 `hotUpdate` 字段。通信传输、应用协议、配置来源、观察性、GM/后台和热更新现在分别描述自己的实现边界。

## 请求迁移

旧请求：

```json
{"architecture":"single","observability":"gm"}
```

应改为：

```json
{"architecture":"single","communicationGovernance":"none","configuration":"file","observability":"basic","gm":"rest","hotUpdate":"none"}
```

旧的 `observability=hot-update` 应改为 `hotUpdate=config` 或 `hotUpdate=activity`；旧的 `observability=production` 保持为 `observability=production`。本次按用户确认移除旧混合字段映射，未携带新字段的 REST/CLI 请求会被 `INVALID_REQUEST` 拒绝。

## 响应变化

schema 版本提升为 2。问题和选项增加 `module`、`detail` 字段，`detail` 包含实现方式、配置键、依赖模块、外部服务和边界说明。计划增加 `moduleDetails`，记录已选模块的状态、实现详情、缺口和提示。

## 验证证据

- `mvn -q -f wizard/pom.xml test package`
- `flutter analyze`
- `flutter test`
- REST 契约测试覆盖新字段、模块详情和旧请求拒绝行为

## 未覆盖风险

模块详情是向导元数据，不会自动实现远程配置中心、Tracing exporter、GM 鉴权审批、集群热更新或代码热补丁。`PLANNED` 能力仍阻止生成，`LIMITED`/`PROTOTYPE` 只提供明确提示。
