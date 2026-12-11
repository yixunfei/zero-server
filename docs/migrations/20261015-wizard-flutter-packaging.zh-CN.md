# zero-wizard Flutter Windows 打包迁移说明

日期：2026-10-15。版本基线：`0.1.x` 开发预览。

## 变更

- 新增 `wizard-flutter/scripts/build_windows.ps1`，构建 Windows x64 Release bundle 与 Java 服务 JAR，输出完整 bundle 目录、时间戳 ZIP、bundle 文件 SHA-256 JSON 清单和 ZIP `.sha256` 校验文件。构建优先使用系统 Maven，不可用时回退到仓库 `mvnw.cmd`。
- 新增 `wizard-flutter/scripts/run_local.ps1`，可构建并启动 Debug/Release 客户端，也可使用 `-NoBuild` 运行已有 bundle；`-Wait` 会等待退出并透传进程退出码。
- `wizard-flutter/dist/` 是本地产物目录，不纳入源码提交。
- ZIP 包含 Java 服务 JAR 和最小生成资源 checkout；ZIP 是便携包，不含安装向导、代码签名或自动更新能力。

## 使用

```powershell
cd wizard-flutter
./scripts/build_windows.ps1
./scripts/run_local.ps1 -Mode Debug
./scripts/run_local.ps1 -Mode Release -NoBuild
```

客户端默认探测 `http://127.0.0.1:8765/api/v1`，服务未运行时会按需启动包内 Java 服务；目标机器需要 Java 21+。服务地址可在客户端设置中修改并保存。

## 验证证据

- `flutter analyze`：通过，无问题；`flutter test`：9 项全部通过。
- PowerShell parser：两个脚本语法解析通过。
- `build_windows.ps1 -SkipPubGet`：Flutter Windows x64 Release 构建通过；生成 bundle `wizard-flutter/dist/zero-wizard-windows-x64-v0.1.0-20261014-195044` 和同名 ZIP。
- ZIP：2,365 个条目；`BUILD-MANIFEST.json` 记录 1,675 个 bundle 文件的大小与 SHA-256。包含 exe、Flutter DLL、ICU 数据、flutter assets、Java JAR、Maven Wrapper 和生成资源 checkout。
- ZIP 大小：16,169,289 bytes。SHA-256：`b1b420493991023cfd9840077f8660c879934beaa644d55d163db253404e2a84`，与 `.sha256` sidecar 一致。
- 使用打包资源启动 schema 服务并执行 local REST plan/generate：schema 9 项、plan `PROTOTYPE`、生成 task `SUCCEEDED`，产物存在 `pom.xml`。
- 服务和生成目标需要 Java 21+；完整 Java 运行时不随包分发。

## 影响与回滚

- 不修改 Java/REST 契约或脚手架输出；增加 Flutter 本地服务自动启动和 Java 版本检查行为。
- 0.x 阶段只新增脚本和开发文档入口。回滚时移除两个脚本、Flutter README 对应章节和本迁移说明/changelog 条目即可；已生成的 `dist/` 文件可由开发者自行清理。
- 暂未覆盖 MSI/安装器、代码签名、自动更新和非 Windows 桌面目标。
