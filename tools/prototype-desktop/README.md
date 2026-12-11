# zeroServer Wizard Flutter Client

> 后续方向已确认：先完成[架构选项与接口](../../docs/prototype/options/README.md)，再完整使用 Flutter/Dart 重写引导工具。规划、校验、模板渲染和工程写入全部 Dart 实现，JDK/Maven 只用于输出工程构建、测试和运行。以下内容描述当前待替代实现，本轮没有重写或删除源码。

Source location: `tools/prototype-desktop/` (moved on 2026-10-18). This client currently presents template and technical choices. The product is moving toward game requirements and independent server prototypes; see the [product direction](../../docs/product-design.zh-CN.md) and [roadmap](../../docs/planning/prototype-roadmap.zh-CN.md). The new requirements workflow is not implemented by this directory move.

Desktop client for the standalone Java wizard service. On startup it checks the configured API and starts the bundled local service when needed:

```powershell
cd tools/prototype-desktop
./scripts/run_local.ps1 -Mode Debug
```

The client probes `http://127.0.0.1:8765/api/v1/schema` during startup. If the loopback service is unavailable, it starts the bundled Java service and waits for the schema endpoint before showing the wizard. When running from a checkout, it falls back to `tools/prototype-wizard/target/zero-wizard-0.1.0-SNAPSHOT.jar` and the repository root. The service address remains configurable and persistent in the settings button. Automatic startup requires Java 21+; the client reports an actionable error when the selected runtime is missing or too old. A running external service is reused and is not stopped when the client exits.

The schema is server-driven. Communication governance, configuration, observability, GM/admin and hot-update are separate modules; each module and option can be expanded to inspect implementation, configuration keys, dependencies, external services and boundaries. The plan page exposes the same details through `moduleDetails`.

The flat layout uses a step sidebar on desktop and scrollable details in narrow
windows. Opening an option selects it and closes other details, including the
module overview; closing it preserves the selection. Schema v3 details show
implementation ranges, structured configuration drafts with development/production
values, and related dependencies. These values require explicit application
binding. The plan page lists missing capabilities and generator assembly gaps
in a table and disables generation for blocked plans. See the
[gap inventory](../prototype-wizard/docs/FRAMEWORK-GAPS.zh-CN.md).

Run `flutter analyze`, `flutter test` and `flutter build windows --debug` to
verify the client. For optional local visual captures, first run the Java wizard
tests, then `flutter test tool/capture_wizard_preview.dart` on Windows with
Microsoft YaHei and Consolas installed. Desktop/narrow screenshots are written
under `tools/prototype-wizard/target/ui-preview/` using the real Java schema and plan fixtures.

## Windows release package

From `tools/prototype-desktop`, run:

```powershell
./scripts/build_windows.ps1
```

The script builds the Windows x64 Release bundle and the Java service JAR, then writes a timestamped portable ZIP, an extracted bundle directory, `BUILD-MANIFEST.json`, and a SHA-256 sidecar under `dist/`. The ZIP includes the executable, Flutter runtime, ICU data, assets, plugin DLLs, `service/zero-wizard.jar`, and the minimal generation resource checkout under `service/zero-server/`. It is a portable package, not an installer; the target machine still needs Java 21+ available through `JAVA_HOME` or `PATH`.

To launch an existing build without rebuilding, use `./scripts/run_local.ps1 -Mode Release -NoBuild`. Add `-Wait` to keep PowerShell attached to the client process and return its exit code. Use `-NoServiceAutoStart` only when an external service is already managed separately. Debug mode is the default and also builds automatically unless `-NoBuild` is specified.
