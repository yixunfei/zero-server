# 商业级快速开局与容量基线（2026-10-21）

## 变更范围

`tools/prototype-builder` 的快速开局新增容量、可用性和部署目标输入，并把这些输入落到部署副本、实例组、资源预算、环境上限、目录选择和配置初值。变更只影响工作台输入和纯 Dart 架构草案，不新增运行 profile、目录选项或 provider。

## 用户可见行为

- 商业规模可以保留单进程拓扑，不再被界面强制改为网关+逻辑；单进程用于单服或小规模商业起点。
- 可设置目标峰值 CCU、容量余量、可用性档位（单实例、标准高可用、跨可用区高可用）和部署目标（本地进程、Compose、Kubernetes）。
- 副本由容量推算和可用性下限共同决定；实例组数量与部署副本一致。
- 自定义节点可覆盖副本数、CPU、内存和单实例容量；留空按定位默认值和容量计划自动推算。定位变化时，如果传输/验证仍是旧定位默认值，会自动更新为新定位默认值。
- 商业非单进程拓扑在开启观测时生成独立观测部署和“业务到观测”链路；单进程拓扑不生成独立观测部署。
- 关闭身份与会话时不再生成 `role.auth`、登录部署、`link.login` 或登录执行域。
- 架构总览增加目标 CCU、副本依据、单实例容量、跨可用区、区域数和容量/可用性/恢复目标基线项。
- 修正热更机制选择使用不存在的候选值的问题：`HOT.METHOD` 选择“快照切换”，并补充 `HOT.DISTRIBUTE` 的中心发布/节点确认。

## 容量模型

所有数字都是设计假设，不是压测结论或生产 SLO 承诺：

- 设计容量 = 峰值 CCU ×（1 + 容量余量）。
- 多区商业按区域数分摊设计容量，部署副本和环境预算是“每区域”口径。
- 单实例容量假设：网关 8,000 连接、登录 4,000、房间/实时业务 2,000、世界/异步业务 4,000、支撑 10,000、中心 50,000；单进程取接入、登录和业务的最小值。
- 单进程固定 1 副本，不把多个独立进程伪装成高可用；需要多副本时显式覆盖副本或拆分拓扑。
- 副本 = max(可用性下限, ceil(每区域设计容量 / 单实例容量))；管理、后台任务和观测不按玩家容量扩容。
- 资源预算按单副本写入部署对象，环境上限为部署预算汇总加 30% 环境开销；具体数值仍需按真实负载和故障演练校准。

## 兼容性

- `QuickStartRequest` 新增字段全部可选；旧调用保持原有默认值。
- `extensions.quickStart` 从 `1.0.0` 升为 `1.1.0`，新增 `peakConcurrentPlayers`、`headroomPercent`、`designCcu`、`regionalCcu`、`regionCount`、`availability`、`deploymentTarget`、`capacityBasis` 以及节点级覆盖字段。旧读取方可以把新字段当作普通扩展忽略。
- 蓝图顶层 schema、目录 schema、目录版本、生成 profile、协议和 Java 输出未改变。
- `ServerSlot` 新增 `replicas`、`cpu`、`memoryMiB`，默认 `0` 表示自动；旧构造调用不需要修改。
- 客户端组件 `QuickStartPanel` 的构造参数未改变。

## 非目标与限制

- 多区域仍以单个环境对象和 `regionRefs` 表达每区域放置，不复制整套部署对象；这不是多区域运行实现。
- 容量模型只覆盖业务实例、接入、登录和资源预算，不覆盖存储容量、IOPS、网络带宽、数据库连接池上限或真实延迟；这些仍需在数据、部署和验收阶段单独确认。
- 运行工程仍只覆盖已交付的房间/身份房间 profile；其他形态输出架构草案和 plan-only 资料包。
- 容量、可用性目标和 RPO/RTO 是待审阅设计值，可能被组合审查标为实现缺口或需要负载证据。

## 验证

- `prototype-application`：`dart analyze` 无问题；`dart test` 39 项通过，新增容量/可用性矩阵、商业单进程、身份关闭、节点覆盖与容量覆盖、多区域分摊和观测部署断言。
- `app`：`flutter analyze` 无问题；`flutter test` 37 项通过，新增容量输入、部署目标、商业单进程、旧扩展兼容和既有快速开局回归。
- 详细记录见 `tasks/archive/20261021-prototype-builder-commercial-starter/VERIFY.md`。

## 回滚

回滚时恢复 `architecture_starter.dart`、`architecture_starter_topology.dart`、`quick_start_panel.dart` 和 `architecture_overview.dart`，删除 `architecture_starter_capacity.dart`；旧蓝图中的 `quickStart` 扩展会被现有 JSON 读取逻辑当作普通扩展保留，不影响组合或生成。
