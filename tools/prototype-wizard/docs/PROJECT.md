# zeroServer Interactive Wizard 项目说明

> 后续方向已确认：先完成[架构选项与接口](../../../docs/prototype/options/README.md)，再完整使用 Flutter/Dart 重写引导工具。规划、校验、模板渲染和工程写入全部 Dart 实现，JDK/Maven 只用于输出工程构建、测试和运行。以下内容描述当前待替代实现，本轮没有重写或删除源码。

> 定位更新（2026-10-18）：本页描述现有实现及维护入口。整体产品已转向[游戏需求驱动的服务端原型生成](../../../docs/product-design.zh-CN.md)，当前模板/技术选项模型是过渡基础；后续需求与规格职责见[工具需求](REQUIREMENTS.md)。源码已迁至 `tools/prototype-wizard/`，桌面端位于 `tools/prototype-desktop/`。

## 1. 项目定位

`zero-wizard` 是 zeroServer 的独立项目创建向导。它把“选择业务场景、通信方式、协议、登录流程、存储、缓存、服务器架构和运维能力”转换为一个可审阅的项目计划，再决定是否调用现有 zeroServer 脚手架生成工程。

向导本身是工具层，不是 zeroServer 运行时模块。它不承载 Actor、网络、数据库、RPC 或登录实现，也不把生成成功解释为生产就绪。当前实现把现有模块、模板和能力边界呈现给 CLI、REST 调用方和 Flutter UI；后续在纯 Dart 工具中按已确认架构建立需求规格与业务规划职责。

当前代码位于仓库内，但保持独立 Maven 工程边界，未来可以拆到独立仓库。它只通过文件、命令和明确的数据模型使用 zeroServer 脚手架能力，不加入根 Reactor，不改变核心模块依赖方向。

## 2. 目录与职责

```text
tools/prototype-wizard/
  pom.xml
  src/main/java/group/zn/zero/wizard/
    WizardModels.java       # 请求、问题、能力状态、计划、任务快照
    WizardSchema.java       # v3 问题、选项和成熟度目录
    WizardConfigurationCatalog.java # 结构化配置草案、依赖与实现范围
    ComponentSources.java   # 本地源和公共 GitHub catalog
    WizardEngine.java       # 选择校验、模块解析和 plan 生成
    WizardTasks.java        # 异步生成任务和有限日志
    WizardService.java      # loopback REST 服务
    WizardCli.java          # 交互 CLI、JSON plan 和服务启动入口
  src/test/...              # 引擎行为测试
tools/prototype-desktop/
  lib/main.dart             # 桌面问答、源选择、plan 和任务 UI
  lib/wizard_shell.dart     # 响应式步骤导航
  lib/wizard_detail_view.dart # 配置草案、依赖和实现范围渲染
  test/widget_test.dart     # Flutter smoke test
wizard.catalog.json         # 公共 catalog 格式示例
```

主要依赖只有 JDK 21、Gson 和 JDK 自带的 `HttpServer`。服务默认只绑定 `127.0.0.1`，避免 v1 在没有身份认证的情况下成为远程写盘接口。

## 3. 能力状态

所有客户端都应显示选项的成熟度：

| 状态 | 含义 | 生成行为 |
| --- | --- | --- |
| `IMPLEMENTED` | 已有实现 | 可以计划；生成还需通过装配检查 |
| `LIMITED` | 有最小实现，但仍需应用配置、外部服务或额外验证 | 显示限制；未装配时阻止生成 |
| `PROTOTYPE` | 可用于本地原型或 smoke | 已装配才可生成；不得解释为生产能力 |
| `PLANNED` | 设计方向已展示，当前没有完整实现 | 计划标记缺陷并阻止不安全生成 |
| `UNAVAILABLE` | 当前请求无法被现有生成器安全处理 | 生成被阻止 |

例如，WebSocket、OAuth/OIDC、Protobuf 和集群热更新会在 schema 中展示，但当前引擎会在生成 handler 或外部 Adapter 未接通时返回缺陷并将 `generationAllowed` 设为 `false`。Kubernetes 作为 `LIMITED` 部署目标可生成 Helm chart；镜像、容量和集群验证仍由应用负责并显示为 warning。

已有 API 而生成器未接入的选择也会返回 `UNAVAILABLE` 装配缺口，不能仅列 Maven 依赖后静默忽略。完整分类见[待补全能力表](FRAMEWORK-GAPS.zh-CN.md)。

## 4. 一次完整流程

```text
选择源
  -> 读取 schema/catalog
  -> 填写 WizardRequest
  -> WizardEngine.plan()
  -> 查看模块、依赖、配置、外部服务、缺陷和命令
  -> 计划通过后调用 generate
  -> WizardTasks 启动 RunLocalPrototype.java
  -> 查询任务状态和有限日志
  -> 读取生成工程的 BUSINESS_GUIDE.md / NEXT_STEPS.md
```

`plan` 是只读操作，不写目标目录，也不创建外部客户端。生成任务沿用现有 `RunLocalPrototype.java` 的生成、安装、测试和 smoke 行为；生成器自身负责 ownership/conflict 保护。

## 5. Java CLI

构建独立工程：

```powershell
$env:JAVA_HOME = 'D:\env\jdk21'
mvn -q -f tools/prototype-wizard/pom.xml clean test package
```

交互模式：

```powershell
java -jar tools/prototype-wizard/target/zero-wizard-0.1.0-SNAPSHOT.jar --root .
```

JSON 计划模式：

```powershell
java -jar tools/prototype-wizard/target/zero-wizard-0.1.0-SNAPSHOT.jar `
  --root . `
  --json '{"projectName":"my-game","packageName":"group.example.game","template":"local","transport":"none","applicationProtocol":"binary-dsl","loginFlow":"local-demo","dataStore":"none","cache":"none","architecture":"single","communicationGovernance":"none","configuration":"file","observability":"basic","gm":"none","hotUpdate":"none","components":[],"sourceId":"local","outputDir":"target/my-game","runVerification":false}' `
  --json-output
```

启动 REST 服务：

```powershell
java -jar tools/prototype-wizard/target/zero-wizard-0.1.0-SNAPSHOT.jar --root . --server --port 8765
```

CLI 的 `--generate` 会等待任务完成并返回最终状态；服务模式下生成任务由 REST 查询。

## 6. REST API

服务默认地址为 `http://127.0.0.1:8765`。

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| `GET` | `/api/v1/schema` | 返回 v3 问题目录和结构化实现详情 |
| `GET` | `/api/v1/source/local` | 扫描当前 checkout 的模板和内置组件 |
| `POST` | `/api/v1/source/github` | 请求体 `{ "url": "https://github.com/owner/repo" }`，读取公共 `wizard.catalog.json` |
| `POST` | `/api/v1/plan` | 请求体为 `WizardRequest`，返回 `WizardPlan` |
| `POST` | `/api/v1/generate` | 重新解析 plan；通过时返回 `202` 和 `TaskSnapshot`，阻塞时返回 `409` 和 plan |
| `GET` | `/api/v1/tasks/{id}` | 返回任务状态、进度、输出目录和最多 500 条日志 |

`WizardRequest` 的核心字段为：`projectName`、`packageName`、`template`、`transport`、`applicationProtocol`、`loginFlow`、`dataStore`、`cache`、`architecture`、`communicationGovernance`、`configuration`、`observability`、`gm`、`hotUpdate`、`components`、`sourceId`、`outputDir` 和 `runVerification`。旧的混合 `observability` 选项（`gm`/`hot-update`）已移除；新的字段各自对应独立功能模块。

`WizardPlan` 会返回 `modules`、`dependencies`、`configuration`、`externalServices`、`gaps`、`warnings`、`moduleDetails`、`missingCapabilities`、`status`、`generationAllowed` 和可复制的 `command`。`moduleDetails` 用问题 ID 区分已选功能，记录实现范围、结构化配置规格、依赖、外部服务和边界；配置键列表由规格派生。

配置规格区分真实运行时键、API 参数和 `draft.*` 应用绑定建议，包含默认值、必填、作用域、开发/生产草案及敏感标记，不自动注入启动配置。存储/缓存会推导脚手架组件；命令和任务使用同一解析结果。启动配置的实际优先级为文件 > 系统属性 > 环境变量 > 默认值，不提供环境反向覆盖文件。

请求边界由 CLI 和 REST 共用校验器处理。REST 不把解析异常直接暴露给调用方：malformed JSON 使用
`400/INVALID_JSON`，字段或枚举不合法使用 `422/INVALID_REQUEST`，body 超过 1,000,000 字节使用
`413/REQUEST_TOO_LARGE`。未知 endpoint/task 使用 `404`，方法不匹配使用 `405` 并返回 `Allow`。
任务日志最多保留 500 行且单行最多 4096 个字符；成功任务的 `result` 为规范化输出目录，失败任务不会报告成功。

## 7. 组件源

本地源读取仓库 `templates/` 和内置组件目录，生成源摘要用于诊断。GitHub 源只读取公共仓库固定路径下的 `wizard.catalog.json`，并检查：

- URL 必须是 `https://github.com/{owner}/{repo}` 或带公开 revision 的 tree URL。
- catalog `schemaVersion` 必须为 `1`。
- 响应大小不超过 512 KiB。
- 网络连接和读取有超时。
- 远端内容只作为元数据解析，不执行 Java、脚本或工厂表达式。

当前 v1 不支持私有仓库、PAT、GitHub Enterprise、组织凭据、代理配置或远端模板代码执行。远端 catalog 失效时，客户端必须显示来源错误，不能静默退回另一份来源。

## 8. Flutter 客户端

Flutter 客户端位于 `tools/prototype-desktop/`，默认连接本地 Java 服务：

```powershell
cd tools/prototype-desktop
flutter pub get
flutter analyze
flutter test
flutter run -d windows
```

UI 只负责显示 schema、收集选择、调用 plan/generate 和轮询任务，不复制 Java 引擎中的依赖或能力判断。桌面使用步骤侧栏与扁平列表，窄窗口纵向显示环境草案；模块/选项详情互斥展开，展开选项自动选中，收起保留选择。计划页显示缺失能力表、模块配置草案、生成命令和任务状态。

客户端默认使用 loopback 地址，但服务根地址现在可在桌面设置中修改并持久化。客户端把连接、schema、plan、generate 和 task 轮询错误统一显示为可重试状态；这仍不提供服务端认证或公网安全能力。

## 9. 扩展方式

新增问题或选项时，应同时修改：

1. `WizardModels` 的请求或响应契约（如果有新字段）。
2. `WizardSchema` 的问题、状态和缺陷说明。
   `WizardConfigurationCatalog` 的真实配置键、API/草案区分、依赖关联和实现范围。
3. `WizardEngine` 的校验、依赖和生成映射。
4. CLI 交互默认值与 JSON 示例。
5. Flutter 的字段映射和展示。
6. Java/Flutter 契约测试、README 和需求文档。

新增组件源时，应实现与 `ComponentSources` 等价的受限读取契约，提供来源身份、revision、digest、状态和错误信息。不得让来源直接获得生成器的任意代码执行权限。

## 10. 当前限制与生产边界

- 向导没有用户认证、RBAC、审计和多租户隔离。
- REST 服务只适合本机开发和桌面客户端，不适合直接暴露公网。
- 任务状态保存在内存中，服务退出后不可恢复。
- 生成任务日志最多保留 500 条，未持久化到数据库。
- 当前向导以现有模板和可选能力生成；部分外部能力只输出适配契约。它尚不按完整游戏规格自动实现账号、业务规则、schema/索引或恢复链路。Kubernetes 已能生成部分部署资源，其运行边界见能力缺口表。
- 生成项目的 `PROTOTYPE`/`LIMITED` 状态和 `NEXT_STEPS.md` 必须作为后续开发输入。

