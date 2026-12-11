# zero-wizard Flutter 与端到端生成迁移说明

日期：2026-10-15。版本基线：`0.1.x` 开发预览。

## 行为变化

- Flutter 客户端不再把服务地址固定在源码中。默认仍为 `http://127.0.0.1:8765/api/v1`，可在设置中修改并通过 `shared_preferences` 持久化。
- schema、公共源、plan、generate 和 task 请求使用统一客户端；Java REST 的 `code/message/details` 错误会显示在页面，并提供连接或任务重试。
- 生成计划页显示 warnings、gaps、任务进度、终态、输出目录和最近日志；任务提交成功不会被当作生成成功。
- 共享请求校验现在拒绝 Java 关键字作为包名段，避免计划允许但后续 Java scaffold 生成失败。

## 使用动作

- 启动 Java 服务后运行 Flutter 客户端；首次启动使用 loopback 默认地址。
- 服务端口改变或使用受信任的本地服务时，在设置中输入完整的 `http://` 或 `https://` API 根地址并保存。
- 若任务查询暂时失败，可在计划页点击“重新查询任务”；不会重复提交新的生成任务。

## 验证证据

- `flutter analyze`：通过。
- `flutter test`：9 项 widget/API/设置测试全部通过，测试不访问真实网络。
- `flutter build windows --debug`：通过；补齐 Windows runner 后，README 中的桌面启动命令可执行。
- Java 21 REST E2E：local plan 为 `PROTOTYPE` 且允许生成；最终 task `SUCCEEDED`；`InspectLocalScaffold` 全部 PASS；生成项目 Maven `clean test` 和 `exec:java` smoke 通过，日志包含 `zero-scaffold-runner=ok`、`local-game=ok` 和 `tested=true`。
- 首次 E2E 使用 Java 关键字包段 `final` 并被真实生成器拒绝；共享校验器随后增加关键字校验。最新代码的最终验收输出：`wizard/target/wizard-e2e-20261015-verified`，manifest 标记 `prototype=true`、`productionReady=false`。

本次不增加认证、TLS、公网服务、任务持久化或外部中间件能力；跨平台桌面偏好存储和长稳生成队列仍未验证。
