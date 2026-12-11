# 2026-10-15 向导结构化配置与交互迁移

## 变更与影响

适用于独立 Java `wizard/` 与原生 Flutter `wizard-flutter/`，不调整 zeroServer 运行时 API、协议或存储格式。问答 schema 版本从 2 升为 **3**；公共 GitHub `wizard.catalog.json` 是独立的来源元数据格式，仍使用 `schemaVersion=1`。

`ImplementationDetail` 新增：

- `configurationSpecs`：配置键、显示名、类型、默认值、必填、作用域、开发/生产值、敏感标记与说明。
- `dependencySpecs`：依赖 ID、名称、类型、必需性、关联配置键与说明。
- `variants`：实现方式、作用范围、配置/依赖规格、成熟度与缺口。

`WizardPlan` 新增 `missingCapabilities`（module/capability/status/scope/reason/suggestedModules）。`moduleDetails[].id` 改为稳定的问题 ID，例如 `storage` 与 `cache` 分别使用各自 ID，避免共享 `data` ID。原始配置键列表由结构化规格派生。

生成判断收紧：框架没有实现的能力使用 `PLANNED`，已有 API 但生成器未接入的选择形成 `UNAVAILABLE` 装配缺口，两者都禁止生成。调用方应显示表格和原因，不能用选项上的 `LIMITED` / `PROTOTYPE` 直接判断可生成。`POST /generate` 会重新计划并在阻塞时返回 409。详细汇总见[向导缺失能力表](../../tools/prototype-wizard/docs/FRAMEWORK-GAPS.zh-CN.md)。

热更新新增 `config-watch`、`config-cluster`，保留 `config` 表示显式授权的本地单张 CSV 表重载；活动热更改为 `PLANNED`，当前没有 ClassLoader 插件实现。`config` / `config-watch` 虽有框架 API，仍因缺少授权器、表定义和生成器装配而阻止生成。

存储与缓存选择现在驱动生成组件，例如 PostgreSQL + Redis L2 会生成 `--components cache,postgresql,redis`。CLI 展示命令与真实任务参数使用同一解析方法。`components` 请求回显仍保留调用者的显式输入。

配置按选项区分：连接治理使用 `ProductionNetworkConfig`，RPC 治理使用 `RpcCallOptions`，集群通信补充 Kafka/Nacos/节点身份；活动插件、集群配置与代码修复分别提供对应规划输入。远程配置、OIDC、GM HTTP/RPC 和 tracing 草案不复用无关模块的字段。

Flutter 改为扁平列表、桌面步骤侧栏及可滚动详情。模块总览、选项详情互斥展开；点击展开选项同步选中，收起不取消选择。计划页先显示缺失能力表，再显示选中模块的配置草案。窄窗口按纵向排列开发/生产值。

## 调用方迁移

1. Java 服务与 Flutter 客户端一起更新，重新加载 schema；自有调用方按上述结构展示详情和缺口。
2. 不再把“可选项”或“已有框架 API”视为可生成；以服务端 `generationAllowed` 为准。
3. 旧混合值 `observability=gm` / `hot-update` 已移除，迁入独立 `gm` / `hotUpdate` 字段；`observability` 保留为日志/指标/追踪的独立功能字段。
4. 配置规格只是当前选择的默认草案。`draft.*` 是建议的应用绑定，不是新框架属性；API 参数需显式绑定。不会自动注入数据库凭证、服务器身份或生产配置。
5. 环境配置不覆盖文件中已有的值：实际优先级是文件 > 系统属性 > 环境变量 > 默认值。需要环境注入的敏感键应从文件中移除。

## 验证与证据

- JDK 21：`mvn -q -f wizard/pom.xml test package`，24 项测试通过（此前 clean 构建亦通过）。覆盖结构化契约、按实现区分配置、选择推导组件、任务真实子进程参数，以及热更计划在 REST 生成入口返回 409。
- Flutter：`flutter analyze` 无问题；`flutter test` 14 项通过，覆盖模块/选项互斥、点击选中、窄窗口与阻止生成。
- Windows：`flutter build windows --debug`；最终构建结果记录在[任务验证](../../tasks/archive/20261015-wizard-ui-config-detail/VERIFY.md)。
- 可选本机视觉检查：先执行 Java 测试产出 `wizard/target/schema-preview.json` 和 `plan-preview.json`，再在 `wizard-flutter` 执行 `flutter test tool/capture_wizard_preview.dart`。它使用 Windows 微软雅黑与 Consolas，渲染 1440×1080 / 390×844 实际页面到 `wizard/target/ui-preview/`，不用于跨平台 CI。

测试的生成子进程替身只证明参数传递；不代表完成了 PostgreSQL/Redis 新工程或外部基础设施验收。没有运行根 Reactor 质量门禁、生产部署验证或 Release 打包。

## 回退

回退时同时恢复 Java 与 Flutter 的变更并重建 JAR/客户端，丢弃 schema/plan 临时输出后重新规划。配置草案未写入应用或数据库，不需要运行时数据回滚。回退会恢复旧的较宽松生成判断，应重新审阅依赖未装配能力的旧计划。
