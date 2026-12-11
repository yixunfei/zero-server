# 功能优先工作台交互迁移说明

日期：2026-10-20

## 用户可见变化

- 工作台主入口明确以自定义功能、流程、规则、状态 owner 和验收为中心。
- 原“场景与约束”步骤更名为“场景参考”。能力目录成为该页默认视图；流程与场景配方放在独立参考视图中。
- 场景配方从顶部选择器调整为配方卡片上的“用作待审阅建议”操作。可以完全不选择配方，继续编辑需求、浏览技术目录和进入组合审查。
- 配方仍只写入带来源的待确认建议；已有功能需求不会被场景建议覆盖。

## 蓝图与迁移影响

蓝图 JSON、`scenarioSuggestions` 结构、组合器诊断、通用 plan-only 资料包和两个已验收运行 profile 均未改变。现有蓝图无需转换；已保存的场景建议仍会在场景参考页顶部展示。

## 验证证据

- `dart format lib/workflow.dart lib/main.dart lib/scenario_catalog_step.dart test/widget_test.dart`：通过。
- 在 `tools/prototype-builder/app` 执行 `flutter analyze`：通过，No issues found。
- 在 `tools/prototype-builder/app` 执行 `flutter test`：通过，17 项测试全部通过，覆盖不选择配方仍可进入组合审查和既有配方建议写入。
- 本次未重跑 Java profile 仓库外验收；生成链路与 profile 未修改。未进行 Windows 桌面人工截图回归。
