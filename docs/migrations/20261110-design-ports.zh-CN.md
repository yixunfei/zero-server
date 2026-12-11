# 0.x 迁移：蓝图 2.0.0 的设计端口

## 保存格式和旧蓝图

- v1 和没有设计端口的 v2 草稿继续按原结构读取。首次添加端口后，v2 蓝图写入可选的 `architecture.ports`。服务、内部模块、外部组件用原有稳定 ID 声明归属，模块的 `portRefs` 由同一编辑事务维护。
- 端口关系留在 `architecture.links`，以 `attributes.kind=portConnection` 标记，保存 `sourcePortRef`、`targetPortRef` 和独立的 `interaction`。请求方向由消费端口指向提供端口。并行关系各有 ID，响应属于原请求关系。
- 旧版工具遇到 `architecture.ports` 会拒绝导入。继续编辑这类草稿请使用支持设计端口的版本。需要回到旧版时，先备份草稿，在新版删除相关关系，再删除设计端口并另存副本。已有监听端点和旧连线无需迁移。v1 自定义服务先按[模块实例迁移](20261110-module-instance-cache.zh-CN.md)升级。

## 编辑和生成

从画板的服务、模块或外部组件属性添加设计端口。展开容器后，从消费端口拖向兼容的提供端口，也可以在端口属性中选择“添加端口关系”。折叠只改变连线锚点的投影，端口与关系 ID 继续用于查找、检查和恢复。

设计端口可以引用已声明契约或同一归属服务的监听端点。当前端口与端口关系均为设计声明。可以保存和导出草稿，生成运行工程时会以 `ARCH-PORT-UNBOUND` 定位尚无运行贡献的对象。添加内部端口不会开启网络或新增监听。

非交互入口沿用 `tool/edit_service_modules.dart replay`。命令依次携带从零起的 `baseRevision` 和稳定 `id`。新增或配置端口时附带 `name`、`ownerRef`、`direction`，可附带 `contractRef` 和 `transportBindingRef`。新增或配置端口关系时附带 `name`、`sourcePortRef`、`targetPortRef`、`interaction`。对应操作为 `addPort`、`configurePort`、`addPortLink`、`configurePortLink`。用 `removePortLink` 和 `removePort` 顺序解除引用。

CLI 真实生成拒绝、旧输入生成字节对比及画板控件验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 通用规划模块

- v2 中可从服务的模块属性添加规划模块。使用现有 `moduleInstances` 结构，`definitionRef` 为 `design.module`，`providerRef` 为 `unbound`，`configuration` 留空。改名保持稳定 ID、owner 和端口清单。删除前先解除端口及关系。
- 规划模块可保存、重开并连接设计端口。生成在 `architecture.moduleInstances.<id>.providerRef` 报告 `MODULE-PLAN-UNBOUND`。已有缓存实例和旧图仍按其有效契约读取。需要回到只支持旧模块类型的版本时，保留当前草稿，先用当前工具解除关系及端口，再移除规划模块并另存副本。
- CLI `replay` 新增 `addPlanningModule`（`id`、`ownerRef`、`name`）和 `renamePlanningModule`（`id`、`name`），移除沿用 `remove`。每步携带 `baseRevision`。验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

## 端口关系的外部中介

- 关系属性可选择唯一外部组件作为中介。两段画板连线共用一条 `portConnection` 及其交互语义，消费端口和提供端口保持原引用。`attributes.viaRef` 保存中介 ID，`refs` 同时列出两个端口和中介。直连沿用只有两个端口的原结构。
- CLI `addPortLink` 和 `configurePortLink` 可选 `viaRef`。修改时省略该字段表示恢复直连，删除中介前先解除关系引用。旧版工具只能识别直连的双端引用。若需在旧版继续编辑，请保留当前草稿，使用支持中介的版本解除该引用并另存副本。
- 经中介的设计关系仍按 `ARCH-PORT-UNBOUND` 阻断运行生成。既有运行 Kafka 调用关系保持原契约。实际回放、生成和两段控件验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。
