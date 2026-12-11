# zeroServer Interactive Wizard

> 后续方向已确认：先完成[架构选项与接口](../../docs/prototype/options/README.md)，再完整使用 Flutter/Dart 重写引导工具。规划、校验、模板渲染和工程写入全部 Dart 实现，JDK/Maven 只用于输出工程构建、测试和运行。以下内容描述当前待替代实现，本轮没有重写或删除源码。

The current implementation plans template and technical selections. The target product starts from game requirements and produces independent server prototypes. See the [product direction](../../docs/product-design.zh-CN.md), [requirements boundary](docs/REQUIREMENTS.md) and [roadmap](../../docs/planning/prototype-roadmap.zh-CN.md). This source relocation does not change schema or generation behavior.

`tools/prototype-wizard` is an independently buildable Java 21 tool that exposes one project decision model through:

- interactive CLI and JSON plan mode;
- a small local REST service for the Flutter desktop client;
- local checkout and public GitHub component sources;
- deterministic plans, capability status, production gaps and generation tasks.

Project architecture and maintenance boundaries are documented in [docs/PROJECT.md](docs/PROJECT.md). The product requirements, contracts and acceptance criteria are in [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md).

Schema v3 exposes structured configuration drafts (key, type, default, required,
scope, development/production values and sensitivity), dependency bindings and
implementation ranges. The plan returns these for the selected options in
`moduleDetails`, plus a `missingCapabilities` table. Both missing implementations
and existing APIs without generator assembly block generation; see the
[capability gap inventory](docs/FRAMEWORK-GAPS.zh-CN.md) and
[0.x migration notes](../../docs/migrations/20261015-wizard-configuration-ux.zh-CN.md).
Storage/cache selections infer scaffold components. Drafts and API parameters
are review data and require explicit application binding.

Build and run from the repository root:

```powershell
$env:JAVA_HOME = 'D:\env\jdk21'
mvn -q -f tools/prototype-wizard/pom.xml clean test package
java -jar tools/prototype-wizard/target/zero-wizard-0.1.0-SNAPSHOT.jar --root .
java -jar tools/prototype-wizard/target/zero-wizard-0.1.0-SNAPSHOT.jar --root . --server --port 8765
```

The build requires JDK 21. REST request errors use a stable JSON envelope:
`{ "code": "...", "message": "...", "details": {} }`. Malformed JSON returns
`400`, validation failures return `422`, oversized bodies return `413`, unknown
tasks/endpoints return `404`, and method mismatches return `405` with `Allow`.
Generation task logs retain at most 500 lines and truncate each line to 4096 characters.

The REST API is bound to loopback by default:

| Endpoint | Purpose |
| --- | --- |
| `GET /api/v1/schema` | Complete question, option and implementation detail catalog |
| `GET /api/v1/source/local` | Inspect local templates and components |
| `POST /api/v1/source/github` | Read a public `wizard.catalog.json` |
| `POST /api/v1/plan` | Resolve a `WizardRequest` without writing files |
| `POST /api/v1/generate` | Start an approved generation task |
| `GET /api/v1/tasks/{id}` | Read task state and bounded logs |

Remote catalogs are metadata-only JSON. The wizard validates schema version and size and does not execute remote code. Private GitHub, PATs, and remote multi-user operation are post-v1 work.

The Flutter client lives in `tools/prototype-desktop/`, probes the configured REST service on startup, and automatically launches its bundled Java service when the local service is unavailable. Release package prerequisites and generation resources are documented in [`tools/prototype-desktop/README.md`](../prototype-desktop/README.md).
