# 交互式项目向导 v1 迁移说明

日期：2026-10-15。版本基线：`0.1.2-SNAPSHOT`。

本次新增当前仓库内独立维护的 `wizard/` Java 21 工程和 `wizard-flutter/` Flutter 桌面客户端。它们不改变 zeroServer 核心模块、协议 DSL、运行时 API 或生成项目的既有 manifest 格式。

## 新入口

- Java CLI：`java -jar wizard/target/zero-wizard-0.1.0-SNAPSHOT.jar --root .`
- REST 服务：追加 `--server --port 8765`。
- Flutter：在 `wizard-flutter/` 执行 `flutter pub get` 和 `flutter run -d windows`。
- 现有 `NewLocalGame`、`RunLocalPrototype` 和脚手架目录继续有效。

## 行为说明

向导 schema 会展示完整的通信、协议、登录、存储、架构、观测和热更新选项。状态为 `PLANNED`、`PROTOTYPE` 或 `LIMITED` 的选项会携带缺陷说明；当前生成器无法安全支持的选项会阻止生成并返回 `WIZARD-PLAN-BLOCKED`。

公共 GitHub 源只读取固定的 `wizard.catalog.json` 元数据，不执行远端代码。私有仓库、PAT、远程多用户服务和生产部署不属于 v1。

## 验证证据

- `mvn -q -f wizard/pom.xml test package`：通过。
- `flutter analyze`：无 error；当前 SDK 对 `RadioListTile` 的旧参数有 2 条弃用提示。
- `flutter test`：通过。
- CLI JSON plan：local 模板返回 `generationAllowed=true`。
- REST：schema 返回 9 组问题；WebSocket 选择返回 `UNAVAILABLE` 和明确缺陷。

