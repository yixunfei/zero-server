# zero-wizard Flutter 启动时服务自动启动迁移说明

日期：2026-10-15。版本基线：`0.1.x` 开发预览。

## 变更

- Flutter 客户端启动时先请求当前服务地址的 `/schema`；loopback 服务不可用时，自动查找并启动 `service/zero-wizard.jar`，等待 schema 就绪后再加载页面。启动前校验 Java 21+，版本不符时返回明确错误。
- Release 打包脚本默认先构建 Java JAR，并将 JAR 放到 `service/zero-wizard.jar`；同时携带 Maven Wrapper（`mvnw` 与 `mvnw.cmd`）、模板、脚本、zeroServer 模块 POM/源码的最小资源 checkout 到 `service/zero-server/`，使生成任务有本地资源边界。
- 从源码运行时默认回退到仓库根目录的 `wizard/target/zero-wizard-0.1.0-SNAPSHOT.jar`；可通过 `ZERO_WIZARD_JAR`、`ZERO_WIZARD_ROOT` 或本地脚本参数覆盖。
- 客户端退出时只停止本次由它启动的 Java 进程；已存在的外部服务不会被停止。

## 使用

```powershell
cd wizard-flutter
./scripts/build_windows.ps1
./scripts/run_local.ps1 -Mode Release -NoBuild -Wait
```

目标机需要 Java 21+，可通过 `JAVA_HOME` 或 `PATH` 提供。若必须使用外部服务，可设置 `-NoServiceAutoStart`；服务地址仍在客户端设置中配置并持久化。

## 验证边界

- `flutter analyze`：通过，无问题；`flutter test`：9 项全部通过。
- PowerShell parser：`build_windows.ps1`、`run_local.ps1` 语法解析通过。
- Release ZIP：`zero-wizard-windows-x64-v0.1.0-20261014-195044.zip`，16,169,289 bytes，SHA-256 为 `b1b420493991023cfd9840077f8660c879934beaa644d55d163db253404e2a84`；ZIP 含 2,365 个条目，bundle manifest 记录 1,675 个文件，包含 Java JAR、Maven Wrapper、模板、脚本和模块源码。
- 使用便携包资源启动 Java 21 服务后，`/api/v1/schema` 返回 9 项；local plan 为 `PROTOTYPE` 且允许生成；真实 REST generate task 为 `SUCCEEDED`，生成目录存在 `pom.xml`。Maven Wrapper 完成安装和 local smoke；验收机器的 Java 17 默认运行时被正确拒绝，切换 Java 21 后通过。
- 客户端拥有进程的生命周期由 `--parent-pid` 处理；服务复用和 UI 自动启动未加入 widget 层真实进程测试，进程边界按已有运行验收记录核实。
- 非 Windows 平台、JRE 分发、代码签名和自动更新仍未覆盖。
