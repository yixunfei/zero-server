# zeroServer

zeroServer 提供面向游戏服务端的 Java 21 框架和 Windows 架构生成工具。你可以在画板上定义服务、进程、入口和调用关系，审查所选模块与配置，再生成独立的 Maven 工程。业务规则在生成工程的扩展点中实现。工具会标出尚未接通的组合，支持范围见[生成交付契约](docs/prototype/generation-contract.zh-CN.md)。

## 在 Windows 上创建工程

1. 在 [v0.2.0 发行页](https://github.com/yixunfei/zero-server/releases/tag/v0.2.0) 下载 Windows x64 便携包、同名 SHA-256 校验文件，以及同一标签的源码包。源码用于审查和装配框架模块。
2. 用 PowerShell 的 `Get-FileHash .\prototype-builder-windows-1.0.0.zip -Algorithm SHA256` 核对摘要。将便携包和源码分别解压到两个目录，保留便携包内的 `data` 和 DLL，运行 `app.exe`。
3. 创建蓝图，添加服务和连接。在“审查与生成”中选择含根 `pom.xml` 的 zeroServer 源码目录，处理诊断，并将工程生成到独立目录。
4. 安装 JDK 21 和 Maven，进入生成目录，按其 README 准备所选服务需要的配置和凭据，再运行构建和启动命令。修改业务扩展后可再次生成，受管文件如有手工修改会提示冲突。

## 从源码开发

从仓库根目录执行以下 PowerShell 命令。桌面开发需要 Flutter Windows 工具链和 Visual Studio 的 C++ 桌面开发组件；框架构建使用 Maven Wrapper。

```powershell
./tools/prototype-builder/scripts/run-debug.ps1
./tools/prototype-builder/scripts/verify.ps1
./mvnw.cmd -pl zero-server-starter -am test
```

| 路径 | 用途 |
| --- | --- |
| [tools/prototype-builder](tools/prototype-builder/README.md) | Flutter 工作台、Dart 领域模型、目录、装配与工程写入 |
| [zero-* 模块](docs/module-map.md) | Java 框架、运行时、协议及可选适配器 |
| [examples/module-access](examples/module-access/README.md) | 按模块查找依赖、接入方式和示例 |
| [docs](docs/README.md) | 技术契约、运行指引与迁移说明 |
| [tools](tools/README.md) · [templates](templates) | 旧版向导与模板的维护入口 |

## 版本与迁移

工具与框架按源码标签配套使用。v0.2.0 是仓库发行版本，桌面应用版本为 1.0.0，Java 工程沿用源码 POM 的 `0.1.2-SNAPSHOT` 坐标。已有工程升级请先阅读[迁移说明](docs/migrations/20261211-builder-release.zh-CN.md)。旧主分支源码可从[存档版](https://github.com/yixunfei/zero-server/releases/tag/v0.1.2-archive)下载。

[变更记录](CHANGELOG.md) · [贡献指南](CONTRIBUTING.md) · [安全策略](SECURITY.md) · [MIT 许可证](LICENSE)
