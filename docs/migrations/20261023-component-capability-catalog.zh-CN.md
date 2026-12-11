# 2026-10-23 组件层、业务能力与目录补全

## 变更

- 蓝图顶层结构从 `1.1.0` 升到 `1.2.0`，新增 `architecture.components` 集合。组件对象 `kind=component`、`scope=component`，携带 `category`、`runtime`、`deploymentRef`、`port`、`security`、`health`、`dependencies` 与 `operationalCost`。
- 新增 12 个通用组件定义：PostgreSQL、MySQL、MongoDB、Redis、对象存储、Kafka、配置中心、API 网关、Prometheus、日志后端、追踪后端、支付网关。自托管组件绑定部署；托管/外部组件不伪造项目内部署。
- 新增 8 个业务能力：`player.profile`、`economy.inventory`、`economy.wallet`、`mail.box`、`chat.channel`、`social.graph`、`quest.progress`、`commerce.checkout`。能力复用已有角色 ID 时只合并能力与状态所有权，不重复创建角色。
- 新增目录选项：`COMPONENT.CATALOG`、`COMM.SCHEMA`、`DATA.BACKUP`、`OBS.INCIDENT`、`BUILD.CICD`、`TEST.CONTRACT`；`ROLE.CORE` 与 `ROLE.CAPABILITY` 候选扩充。目录版本 `2026.10.23.1`，选项族从 191 增至 197。
- 数据域新增 `componentRef`；可靠事件新增 `brokerComponentRef`；外部支付集成写 `componentRef` 与 `requiresComponent=true`。
- 新增 `COMPONENT-00..06` 缺口诊断；`DATA-01` 只在持久化数据域没有组件绑定时报告。

## 兼容性

- schema 主版本仍为 1。旧 `1.0.0`/`1.1.0` 蓝图缺少 `components` 时按空列表读取；重新生成后写 `1.2.0`。
- 现有能力 ID、消息 ID、角色 ID、数据域 ID 不变。
- `QuickStartRequest.components` 默认空列表；`deriveDefaultComponents` 默认 `true`，旧调用方不传时按持久化、观测、运营和消息基线推荐组件。
- 手写蓝图不写组件时，`COMPONENT-01/02/03` 是非阻断缺口；不会把缺组件当成已闭合。
- 目录新增选项不删除旧选项；旧目录快照仍可读取。

## 行为变化

- 商业持久化蓝图默认生成关系库/文档库/缓存/对象存储等组件；开启观测默认生成指标、日志、追踪；有可靠事件时默认生成 Kafka；选择商店结算时生成支付网关。
- 选择 `component.none` 语义通过 `deriveDefaultComponents=false` + 空组件列表表达；不要用空列表表达“关闭默认推荐”，否则会被解释为自动推荐。
- `ROLE.CORE` 的显示候选从 22 增至 26；目录选项总数从 191 增至 197。
- `MESSAGE-02` 允许外部集成（`integration.*`）作为生产者/消费者，但语义 owner 仍必须是角色。

## 验证

- `prototype-domain`：89 项通过。
- `prototype-application`：108 项通过。
- `prototype-catalog`：21 项通过。
- `prototype-infrastructure`：16 项通过。
- `app`：72 项通过。
- `dart analyze`（domain/application/catalog）与 `flutter analyze`（app）无问题。

## 回滚

- 代码回滚到上一提交；旧蓝图仍可读取。组件对象是新增集合，不删除已有对象。
- 目录版本回滚会移除新增 6 个选项；已有选择值保留在蓝图中，未知目录选项显示为未登记候选。
- 不涉及真实数据库、消息代理、对象存储或支付 provider 的迁移；本轮没有运行时资源变更。

## 未覆盖

- 真实 PostgreSQL/Redis/Kafka/对象存储/观测后端的 provisioning、连接池、备份和故障切换。
- Java 生成工程对组件对象的消费；当前只生成设计对象和计划。
- 组件依赖环的阻断（后续 `COMPONENT-07`）、每区域组件副本、组件资源预算与真实健康探针。
- 玩家档案、背包、货币、邮件、聊天、好友、任务和商店结算的运行时实现。
