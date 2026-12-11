# 2026-10-18 服务端原型生成方向与目录迁移

适用范围：`0.1.2-SNAPSHOT` 开发工作区。此次调整产品目标、文档组织与两个创建工具的源码位置；新需求规格/规划链路尚未实现。未发布新版本。

## 变化与使用影响

项目主目标转为从用户游戏需求生成独立、可运行、可继续开发的服务端原型。当前模板、模块和 Adapter 作为可选实现基础；下一步先形成需求规格、业务计划和验收场景。

| 原位置 | 当前位置 | 使用者需要调整 |
| --- | --- | --- |
| `wizard/` | `tools/prototype-wizard/` | IDE 工程、Maven `-f` 参数、JAR 路径 |
| `wizard-flutter/` | `tools/prototype-desktop/` | Flutter 工作目录、启动和打包脚本路径 |
| `docs/optimization-roadmap.zh-CN.md` | `docs/planning/prototype-roadmap.zh-CN.md` | 使用新阶段顺序；旧优先级已归档 |
| `docs/optimization-implementation-plan.zh-CN.md` | 阶段路线与 `docs/planning/next-iteration.zh-CN.md` | 从需求样本和规格开始讨论 |
| 旧产品、架构、评估、Room 计划与向导需求 | [归档索引](../archive/20261018-framework-first/README.md) | 历史内容不作为当前能力/优先级依据 |

构建工具的 artifactId、Java 包、Flutter 包、REST endpoint、schema 和现有生成规则保持原契约。`zero-codegen/`、`templates/` 与运行时模块路径仍可使用。旧工具路径直接退出，不增加兼容别名。

桌面端源码 JAR 查找改为新工具目录；便携包内仍使用 `service/zero-wizard.jar` 和 `service/zero-server/`。Windows 打包脚本同时修正仓库根定位，并显式返回成功码，避免 robocopy 的成功码 `1` 被上层误判为失败。

## 新入口

- [产品设计](../product-design.zh-CN.md)、[整体架构](../architecture.zh-CN.md)。
- [需求与规格](../prototype/requirements.zh-CN.md)、[生成交付与验收](../prototype/generation-contract.zh-CN.md)。
- [源码与文档职责](../planning/repository-organization.zh-CN.md)、[阶段路线](../planning/prototype-roadmap.zh-CN.md)、[下一步讨论](../planning/next-iteration.zh-CN.md)。
- [运行时参考](../reference/server-runtime-architecture.zh-CN.md)、[当前能力](../capability-matrix.zh-CN.md)。

## 迁移后验证方式

在仓库根准备 JDK 21，再运行：

```powershell
./mvnw.cmd -B -ntp -f tools/prototype-wizard/pom.xml clean test package
java scripts/ZeroArchitectureGuard.java
cd tools/prototype-desktop
flutter pub get
flutter analyze
flutter test
./scripts/build_windows.ps1 -SkipPubGet -SkipServiceBuild
```

`SkipServiceBuild` 仅用于本次已经构建 JAR 的验证顺序；日常完整打包可以不传该参数。

## 实际验证证据

验证日期：2026-10-18，Windows，JDK 21，仓库 Maven Wrapper，Flutter 3.44.1。验证基于当前含既有未提交改动的工作区，不代表发布版本。

| 检查 | 实际结果 | 证明范围 |
| --- | --- | --- |
| Java 创建工具 clean/test/package | 28 项测试通过，JAR 构建成功 | 迁移后独立工程、计划/请求/REST/任务原有测试 |
| Flutter analyze/test | 静态检查无问题，14 项测试通过 | 当前客户端交互与服务错误处理回归 |
| Windows Release 打包 | 退出码 0，生成便携 ZIP 与 SHA-256 | 新仓库根定位、JAR 和生成资源装包 |
| ZIP 与构建清单 | ZIP 完整，1767 项文件的大小/SHA-256 全部匹配 | 包内容一致性，不等于全部功能验收 |
| 实际服务联调 | 从新桌面源码目录自动发现 JAR，启动真实 Java 服务，读取 13 项 schema，plan 通过，REST 生成成功 | 未指定 JAR/root 环境覆盖；验证源码目录的自动定位 |
| 生成工程验证 | runtime 工程 7 项测试通过，Runner 验证成功；服务关闭后端口释放 | 原有 runtime 模板链路，不代表新需求模型或任意业务生成 |
| 架构守卫 | 62 模块、22 规则，0 违规、0 警告 | 当前静态模块/源码/文档边界 |
| 历史缺口工具路径 | formal-runtime-implementation 描述检查 10/10，包括新路线图路径 | 旧台账能读取新入口；不提升能力状态 |
| 文档与迁移完整性 | 本轮修改文档无失效本地文件链接；7 份归档正文除通知/链接迁移外保持完整；53 个工具文件均在新位置 | 文档导航、归档可追溯和源码迁移完整性 |

最终验证包 SHA-256：`429677f7ba4da9bf81fd33e3386dd7f4c54007e74b493aa10465f7170a67a6fe`。这是本地验证构建，未作为发行版发布。

本机原 Pub 缓存缺少 `shared_preferences_windows` 内容，首次解析曾警告。最终验证使用工作区隔离 `PUB_CACHE` 重新取得锁定依赖，警告消失，未修改依赖版本；Flutter 旧 build/.dart_tool/ephemeral 缓存保留在工作区 `target/prototype-reorganization-cache/`。需要在相同机器复验时可设置 `PUB_CACHE` 为 `target/prototype-flutter-pub-cache` 的绝对路径。

未重新运行全仓业务质量门禁、真实外部中间件、GUI 手工操作或生产部署。本轮没有改变业务实现、schema 或生成选择语义；目录迁移和当前模板测试不代表新的需求规划链路已经交付。

## 回退边界

若需回退源码位置，两个工具目录与 JAR 定位、Windows 打包根路径、预览夹具、文档链接必须成组恢复。本次基于已有未提交工作区修改，不能以整仓 `reset` 回退，否则会丢失此前的向导和运行时工作。

历史快照可用于复查原产品定义；恢复旧文档不会使旧优先级自动生效。没有 API、协议或存储迁移步骤；生成输出仍按已有所有权规则处理。

<!-- zero-migration-verification-and-rollback=required -->
