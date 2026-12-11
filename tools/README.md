# 项目创建工具

当前开发与使用入口是 [prototype-builder](prototype-builder/README.md)：Flutter/Dart 完成蓝图、装配计划、校验、渲染与安全写盘；生成 Java 21/Maven 独立工程。

| 目录 | 定位 | 入口 |
| --- | --- | --- |
| prototype-builder | 当前工具，持续推进模块接入与低耦合装配 | scripts/run-debug.ps1；scripts/verify.ps1 |
| prototype-wizard | 旧 Java CLI/REST 向导，维护与参考 | [旧工具说明](prototype-wizard/README.md) |
| prototype-desktop | 旧 REST 桌面客户端，维护与参考 | [旧桌面说明](prototype-desktop/README.md) |

工具独立构建，不进入运行时 Reactor。`zero-codegen/` 与 `templates/` 仍供已有协议生成/旧模板使用；不要因旧文件存在而把它们接回新工具后台。

开发顺序见[主路线](../docs/planning/prototype-roadmap.zh-CN.md)，目录边界见[仓库组织](../docs/planning/repository-organization.zh-CN.md)。

## 新工具的调用入口

四个 Dart 包分别在各自的 pubspec.yaml 中声明依赖。仓库内调用使用包的 lib 入口；运行测试前在包目录执行 `dart pub get --offline`（已有缓存）或 `dart pub get`。

| 入口 | 接入职责 | 在包目录验证 |
| --- | --- | --- |
| [prototype-domain](prototype-builder/packages/prototype-domain/lib/prototype_domain.dart) | 蓝图对象、身份、作用域与序列化。读写蓝图时共用公开领域类型，保留字段的版本和引用关系。 | `dart test test/component_validation_test.dart` |
| [prototype-catalog](prototype-builder/packages/prototype-catalog/lib/prototype_catalog.dart) | 能力目录、参数、约束和来源。通过公开目录查询可选能力，在规划阶段再决定具体装配。 | `dart test test/catalog_test.dart` |
| [prototype-application](prototype-builder/packages/prototype-application/lib/prototype_application.dart) | 蓝图编辑、校验与装配用例。CLI 与界面调用同一用例，使用结果中的诊断决定是否能继续生成。 | `dart test test/account_access_test.dart` |
| [prototype-infrastructure](prototype-builder/packages/prototype-infrastructure/lib/prototype_infrastructure.dart) | 蓝图存储、渲染、进程和工程写入。生成时通过项目写入器处理路径、文件冲突、备份和回滚。 | `dart test test/project_writer_conflict_test.dart` |
| [Flutter 应用](prototype-builder/app/lib/main.dart) | 组合上述四层，在工作台操作蓝图、查看诊断和生成文件。 | 在 app 目录执行 `flutter test test/account_example_ui_test.dart` |

[旧 Java 入口](prototype-wizard/src/main/java/group/zn/zero/wizard/WizardCli.java)支持命令行与本地 REST。用 `mvn -B -ntp -f tools/prototype-wizard/pom.xml test` 校验。旧 [Flutter 客户端](prototype-desktop/lib/main.dart)通过 REST 访问它。在 prototype-desktop 目录执行 `flutter test test/wizard_client_test.dart` 检查客户端契约。
