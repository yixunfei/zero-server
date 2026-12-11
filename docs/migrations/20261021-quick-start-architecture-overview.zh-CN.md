# 快速开局与架构总览（2026-10-21）

## 变更范围

`tools/prototype-builder` 的空白蓝图首屏新增“快速开局”，并提供架构总览对话框。该变更只增加设计工作台的输入起点和视图，不改变蓝图 schema、目录 schema、组合规则、生成门禁或任何已交付运行 profile。

## 用户可见行为

- 可选择一个游戏形态：回合制房间、实时对局、持续世界、异步/放置。
- 可选择原型验证、单区商业或多区商业规模，并启用或关闭身份会话、持久化、观测告警、管理接口和热更。
- 生成结果包含区域、职责、部署/实例组、端点、链路、协议、数据域、配置集、执行域、池、任务、集成和环境。
- 同时生成一条核心玩法需求、可选身份需求及各自的五类验收、目录选择、配置初值和场景参考。
- 生成后自动打开架构总览：四层拓扑、链路与协议、需求所有权、商业基线检查和跳转入口。
- 已有草案点击快速开局时会先要求确认；确认后替换架构结构与目录选择，保留项目名称和原始需求描述。概览面板提供“重新快速开局”。

## 状态与来源

快速开局写入的对象、需求和目录选择均保持“待确认”，并记录：

- `extensions.quickStart`：schema、版本、形态、规模、开关和目录版本。
- `extensions.scenarioSuggestions`：带目录版本来源的场景参考。
- 需求属性中的 `quickStartArchetype` 和 `reviewStatus=draft`。

因此快速开局不会让通用组合计划变成可生成；现有 `GenerationReadinessUseCase` 仍是唯一的运行工程门禁。商业基线检查只是设计覆盖提示，不代表 provider、实现、容量或验收通过。

## 兼容性

- 蓝图顶层字段未变；`extensions.quickStart` 是可选扩展，旧蓝图无需迁移。
- 目录和选项 ID 未变；快速开局只通过现有目录解析候选值。
- 生成 profile、Java 输出和 plan-only 资料包结构未变。
- 未新增运行时或真实 provider；商业规模中的 PostgreSQL、Redis、Kafka、Kubernetes 等仅是设计选择，未绑定实现。

## 非目标与已知限制

- 快速开局不是完整需求理解；核心玩法需求是待替换的示例模板。
- 实时对局、持续世界和异步形态没有对应的运行工程生成 profile；它们仍只产生架构草案和缺口。
- 架构总览的“商业基线检查”是设计级启发式检查，不是安全、容量、RPO/RTO 或生产就绪审计。
- 对象的资源预算、执行域和任务参数是起点建议，需按真实负载和故障演练调整。

## 验证

- `dart analyze`（`packages/prototype-application`）：无问题。
- `dart test`（`packages/prototype-application`）：31 项通过；新增 `architecture_starter_test.dart` 覆盖商业房间完整性、四种形态 × 三种规模的结构有效性、项目名称/描述保留和原型阶段单进程内存基线。
- `flutter analyze`（`app`）：无问题。
- `flutter test`（`app`）：33 项通过；新增快速开局生成、架构总览打开、替换确认、形态/规模保持、跨步骤选择保持和既有工作台回归测试。
- `dart analyze`/`dart test`（domain/catalog/infrastructure）：均通过；4/21/16 项测试。
- `flutter build windows --release`：通过，产物为 `app/build/windows/x64/runner/Release/app.exe`；Release 进程启动烟测保持运行。

## 回滚

该变更是工具 UI 和纯 Dart 用例的增量修改。回滚时删除 `ArchitectureStarterUseCase`、快速开局面板和架构总览入口即可；旧蓝图中的 `quickStart` 扩展会被现有 JSON 读取逻辑当作普通扩展保留，不影响组合或生成。
