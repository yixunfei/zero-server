# 工作台选项组织、文案与规划重构

日期：2026-10-21

## 用户可见变化

- 18 步导航按“需求 / 架构 / 运行 / 交付 / 审查”五个阶段分组，并显示每步的真实进度（未涉及、n 项已选、缺 n 项等）。页头提供上一步/下一步和当前步骤目的。
- 步骤编号与目录主题编号分开显示，修复“场景参考”错误映射到 `18 默认参数`、页内 `01 / SPECIFICATION` 与侧边栏编号冲突的问题。
- 目录选项使用中文名称和用途说明（如“身份来源”“会话凭据”“序列化格式”），不再把 `AUTH.SOURCE` 这类裸 ID 当作标题；ID、选择关系、配置路径、来源和四维状态收进“技术细节”。
- 目录选择关系、作用域、设计状态、实现状态、验收状态、来源类型、配置类型、变更方式和错误严重度统一为中文标签。
- 场景参考页只保留“垂直能力”和“流程与配方”两个参考视图；不再重复展示 01–22 技术目录。场景建议可以添加，也可以移除。
- 需求编辑改为直接打开表单：需求描述、设计状态、状态负责人和验收案例分组编辑；新增验收案例管理，编辑一条验收不会丢失其余案例。空描述和重复 ID 会给出可操作的错误提示。
- 架构对象表单只让用户确认设计状态；实现/验收状态由目录和生成结果决定，避免手工伪造“已实现”。新对象自动生成稳定 ID 建议，删除对象前会提示引用影响。
- 组合审查重构为“就绪度 → 下一步 → 需求与实现追踪 → 实现缺口 → 生成文件预览 → 导出与生成 → 技术附录”。阻断项显示原因、建议和可跳转的处理位置。
- 运行工程按钮在条件不足时禁用，并说明缺少的具体条件下；界面不再把“生成承诺”显示成没有解释的“允许/阻止”。
- 第 22 项保留主题不再作为普通主题入口展示；完整目录快照仍包含该空位，后续命名后可直接接入。

## 数据与兼容性

- `zero.prototype.blueprint` 顶层 schema、字段和版本未改变；已有蓝图无需迁移。
- `zero.prototype.catalog` schema 版本和字段未改变，但内置选项的 `title` 与 `description` 值改为面向用户的文案。选项 ID、关系、作用域、候选、配置路径和状态均未改变；按 ID 消费快照的工具不受影响。
- `scenarioSuggestions` 结构和来源格式未改变；新增的“移除参考”只删除该建议，不触碰需求、选择或架构。
- 两个运行 profile（`room-lifecycle-websocket-json-v1`、`identity-room-websocket-json-v1`）、协议、Java 输出和验收命令未改变。
- 应用层新增 `GenerationReadinessUseCase`；`GeneratePrototypeProjectUseCase` 改为复用同一门禁，避免界面与生成器各维护一份规则。新增 `ScenarioPresetUseCase.remove`。
- 删除应用内按位置索引的 `architectureCollectionsByStep`，步骤、主题和架构集合改由 `workflow.dart` 单一声明。

## 对开发者的影响

- 直接构造 `CompositionReviewStep` 或 `ScenarioCatalogStep` 的测试/工具需要传入 `step`、`stepIndex`、`readiness` 和示例回调；这些是 `app` 内部 widget API，不属于蓝图或生成契约。
- 选项展示文案不是稳定业务标识，请使用 `CatalogOption.id` 做引用。
- 目录快照的下游如果对 `title` 做精确匹配，需要改用 ID 或接受本次文案变化。

## 验证证据

- `prototype-catalog`：`dart analyze` 无问题；`dart test` 11 项通过（新增“每个选项都有展示名和用途”）。
- `prototype-application`：`dart analyze` 无问题；`dart test` 27 项通过（新增生成就绪度与场景建议移除）。
- `prototype-domain`：`dart analyze` 无问题；`dart test` 4 项通过。
- `prototype-infrastructure`：`dart analyze` 无问题；`dart test` 16 项通过。
- `app`：`flutter analyze` 无问题；`flutter test` 25 项通过，覆盖工作台分组、需求/验收、契约、目录选择、场景参考、架构对象、作用域、配置、来源、导入导出、阻断诊断和窄窗口布局。
- Windows Release 构建与 `scripts/package-windows.ps1` 打包通过；ZIP SHA-256 核对一致。runner 标题为 `zeroServer 服务端原型工作台`，默认窗口 1440×900。
- 未重跑仓库外 Java profile 验收；本轮未修改生成器输出、协议或 Java 工程。
