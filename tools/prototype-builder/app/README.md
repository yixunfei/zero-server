# prototype-builder Windows workbench

这是 `tools/prototype-builder` 的 Flutter Desktop 工作台。页面以自定义功能和流程需求为主线，场景配方作为可选参考，再组织架构对象、通信与协议、配置与数据、构建来源及验证计划；规则和组合由纯 Dart application/domain 包提供。

```powershell
flutter pub get
flutter run -d windows
```

工作台可以浏览完整 01–21 目录和第 22 项未命名扩展槽，保存版本化蓝图、目录快照、组合诊断、来源报告、文件所有权和最小协议客户端计划。无需选择标准场景配方即可录入功能需求和继续组合审查。缺少 provider 时仍保留契约和 gap，并将通用组合计划的生成承诺标记为不可用；明确加入首批房间生命周期示例后，可以选择输出目录生成该受限切片。

需求编辑支持可选的能力契约字段；组合审查显示需求到契约、装配端口和实现缺口的对应关系。契约仍写入已有蓝图 `attributes.contract`，不改变输出 profile 的生成门禁。

当前版本不调用旧向导、旧 REST，也不在 Flutter UI 内直接调用 Java。首批生成通过纯 Dart `ProjectWriter`/renderer 完成，JDK/Maven 只由基础设施验收驱动器在仓库外输出工程验证时显式调用。通用多 profile Java provider、持久化和其它能力仍属于后续批次。
