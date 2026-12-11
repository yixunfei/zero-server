# 原型工程的正式验收入口

PowerShell 示例中的 `$env:ZERO_WORK` 指向你选择的工作目录，`$env:ZERO_DOCKER_ROOT` 指向外部服务数据目录。请按本机环境设置所需变量。JSON 设置文件中的目录占位符请替换为实际绝对路径。

本页说明如何为独立生成工程产生可复查的验收证据。支持范围以[当前 36 个运行 profile 契约表](../prototype/generation-contract.zh-CN.md#当前运行输出范围2026-11-01-工作树核对)为准；HTTP、传输选择和验收样本不增加 profile 数量。本页不是 F26 或整个工作树的通过报告，当前修复与最终验收状态见[持续交付主 plan](../../plans/plan026-prototype-builder交付候选收敛.md)。`productionReady=false`。

## 通用顺序与证据边界

1. 从桌面或对应正式生成 CLI 生成新目录工程，核对蓝图、来源绑定和 ownership。已有绑定发生来源漂移时，先审阅差异和迁移，再显式重新绑定；不清空摘要绕过检查。
2. 需要用户 QA 样本的入口先执行其 `prepare_*`，再构建。准备命令新增普通用户文件，不覆盖同名文件；失败保留已写现场，不承诺跨进程文件事务。
3. 在生成工程目录执行其 README 的构建及依赖复制命令，保留命令、工作目录、退出码和日志。
4. 将秘密放在工程、源码和证据目录之外的受保护文件中。settings JSON 只放路径、角色和非敏感选项；只向子进程提供当前所选角色的配置。
5. 从工具包运行匹配的正式 runner，传入一个尚不存在、无链接且与工程不重叠的新证据目录。每次独立验收使用新目录，保留失败记录。
6. 分开检查构建日志、`report.json`、真实子进程结果、用户扩展以及再生成保护。只有文件生成、`test-compile` 或端口可连，均不等于功能验收通过。

本页所有路径均为绝对路径示意，请替换为自己的新工程、隔离环境与材料位置。工具命令的工作目录为：

```powershell
Set-Location ./tools/prototype-builder/packages/prototype-infrastructure
```

先按[工具 README](../../tools/prototype-builder/README.md)恢复锁定的 Dart/Flutter 依赖；Java 入口需要完整 JDK 21 和 Maven。生成工程应在仓库外独立构建，不复制父 checkout 的 `target`、`.dart_tool` 或旧编译类。

| 生成工程 | 构建前置 |
| --- | --- |
| 不提供 `quality` 的工程 | `mvn -B -ntp clean verify dependency:copy-dependencies -DincludeScope=runtime` |
| 明确提供 `quality` 的工程 | `mvn -B -ntp -Pquality clean verify dependency:copy-dependencies -DincludeScope=runtime` |

需要验证已有缓存时可显式加 `-o`，并把离线/已有缓存与在线/全新缓存分别记证。不要使用跳过测试选项，或把缺失 `quality` 的 Maven 警告当成质量门禁。部分生成测试有外部材料条件；如出现 skip，保留数量及原因，正式 provider 运行另行验收。

## 现有入口索引

以下命令均以 `dart run tool/` 开头。完整配置优先查对应指南、生成 README 和链接的严格配置定义；不要在不同 runner 之间混用字段。

| 范围 | 入口与参数 | 使用资料及前置 |
| --- | --- | --- |
| 仓库来源 guest 及其房间流程 | `run_repository_acceptance.dart <source-root> [explicit-controlled-maven-cache-seed]` | 该驱动生成、构建并验收 guest 样本；纯房间 profile 另按其生成 README 和客户端验收，不能借用 guest 结果。见[仓库来源迁移](../migrations/20261023-repository-backed-generation.zh-CN.md)。`run_first_batch_acceptance`、`run_identity_batch_acceptance` 是首批模板入口，不能替代仓库来源证据。 |
| TCP/WS 业务接入及受支持的配置、监控、数据组合 | `run_network_acceptance.dart <settings.json> <new-evidence-directory>` | [业务接入指南](network-memory-data-generation.zh-CN.md)、[Mongo](network-mongo-data-generation.zh-CN.md)、[PG](network-postgresql-data-generation.zh-CN.md)；[配置定义](../../tools/prototype-builder/packages/prototype-infrastructure/tool/network_acceptance_config.dart)。先按相应 README 构建。UDP/KCP 诊断使用下一节入口。 |
| 认证 RPC 与 RPC/监控 | `run_rpc_acceptance.dart <settings.json> <new-evidence-directory>` | [RPC 专项用法](../../tools/prototype-builder/README.md#认证rpc专项验收s6)、[专项迁移](../migrations/20261031-rpc-acceptance-entry.zh-CN.md)。`prepare_rpc_acceptance.dart <repository> <new-provider> <new-caller> [template-project]` 准备双角色用户样本，然后分别 quality 构建。 |
| TCP/WS 到 RPC 的四个精确组合 | `run_network_rpc_acceptance.dart <settings.json> <new-evidence-directory>` | [查询](network-rpc-query-generation.zh-CN.md)、[监控](network-rpc-monitor-generation.zh-CN.md)、[CSV](network-rpc-config-generation.zh-CN.md)、[CSV/监控](network-rpc-config-monitor-generation.zh-CN.md)。`prepare_network_rpc_acceptance.dart <repository> <template-project> <new-provider> <new-caller>` 后分别 quality 构建；[双角色配置定义](../../tools/prototype-builder/packages/prototype-infrastructure/tool/network_rpc_acceptance_config.dart)。 |
| 两个 owner 原型 | `run_owner_acceptance.dart <settings.json> <new-evidence-directory>` | [owner 指南](owner-state-generation.zh-CN.md)与[配置定义](../../tools/prototype-builder/packages/prototype-infrastructure/tool/owner_acceptance_config.dart)。`prepare_owner_acceptance.dart <repository> <template-project> <new-provider> <new-caller>` 后分别 quality 构建；需要真实认证 Kafka/PG，Nacos 变体还需要发现服务。 |
| 四个通用数据 profile 的进程内/HTTP 变体 | `run_data_domain_acceptance.dart <settings.json> <new-evidence-directory>` | [JSON](../migrations/20261024-generic-json-data-domain.zh-CN.md)、[PG](../migrations/20261024-generic-postgresql-data-domain.zh-CN.md)、[Mongo](../migrations/20261024-generic-mongo-data-domain.zh-CN.md)、[Redis](../migrations/20261024-generic-redis-data-domain.zh-CN.md)及[HTTP 身份](../migrations/20261024-data-domain-http-auth.zh-CN.md)；[严格字段](../../tools/prototype-builder/packages/prototype-infrastructure/tool/data_domain_acceptance_config.dart)。可先执行 `prepare_data_domain_extension.dart <generated-directory>`；Mongo 变体提供 quality，其余按生成 README plain verify。 |
| CSV、JVM monitor、无 GM 的 CSV/monitor | `run_foundation_acceptance.dart <generated-directory> <new-evidence-directory> [timeout-seconds]` | [基础能力专项指南](foundation-acceptance.zh-CN.md)。独立 CSV/monitor 为 plain，组合提供 quality。 |
| 两个运维组合 | `run_operations_acceptance.dart <generated-directory> <new-evidence-directory> [timeout-seconds]` | [本机运维](local-operations-generation.zh-CN.md)、[配置运维](config-operations-generation.zh-CN.md)。先 quality 构建。独立 GM 的 JUnit/手工入口依其生成 README，不借用运维组合的运行结论。 |

数据 runner 的 settings 是 `generatedDirectory`、可选 `environmentFile`、`negativeEnvironmentFile`、`userMainClass`、`timeoutSeconds`；默认超时 40 秒，允许 1–300 秒。纯内存进程内工程不索取外部材料；HTTP 另需受保护的服务身份。它验证 CRUD/CAS/最后操作回放/墓碑、错误与进程重启边界；`JsonDocumentExample` 的演示输出不能替代完整断言。业务通过 Service/API 扩展，HTTP 使用受支持的借用工厂，不自行持有 driver、连接池或线程池。

## TCP/WS/UDP/KCP 诊断：三个关键形状

能力入口 `network.local-probe` 对应运行 profile `network.loopback-probe-v1`。正式诊断 runner 使用生成的 `NetworkProbeMain` 自检及服务/客户端，协议为 900001/900002。含 TCP/WS 时另有业务 handler 910001；两者分属不同入口，诊断通过不能代替业务验收。KCP 诊断不需要 Redis，不据此开放 Redis KCP 会话能力。

有限复核使用四传输、纯 UDP、纯 KCP 三个工程；这不是逐一运行全部十五种非空选择。

```powershell
dart run tool/generate_network_probe.dart ../../../.. $env:ZERO_WORK/acceptance/probe-all all
dart run tool/generate_network_probe.dart ../../../.. $env:ZERO_WORK/acceptance/probe-udp udp
dart run tool/generate_network_probe.dart ../../../.. $env:ZERO_WORK/acceptance/probe-kcp kcp
dart run tool/prepare_network_probe_acceptance.dart $env:ZERO_WORK/acceptance/probe-all
dart run tool/prepare_network_probe_acceptance.dart $env:ZERO_WORK/acceptance/probe-udp
dart run tool/prepare_network_probe_acceptance.dart $env:ZERO_WORK/acceptance/probe-kcp
```

准备命令只新增普通用户断言客户端 `example.ProbeBoundaryAcceptance` 和 `probe-acceptance-user.json`。随后分别在三个工程内 plain verify 并复制运行依赖。含 UDP/KCP 的形状不提供 quality；仅 TCP/WS 的形状才提供该门禁。纯 UDP/KCP 可能没有 JUnit，仍须执行真实诊断 runner。

选 KCP 时，用生成工程原有脚本在两个全新外部目录生成正向身份和无关的负向材料：

```powershell
pwsh -NoProfile -File $env:ZERO_WORK/acceptance/probe-all/tools/init-probe-security.ps1 -ExternalDirectory $env:ZERO_DOCKER_ROOT/containers/prototype-acceptance/secrets/run-01/probe-good
pwsh -NoProfile -File $env:ZERO_WORK/acceptance/probe-all/tools/init-probe-security.ps1 -ExternalDirectory $env:ZERO_DOCKER_ROOT/containers/prototype-acceptance/secrets/run-01/probe-untrusted
```

脚本在写秘密前设置当前用户专用 ACL，生成强随机 token/口令、PKCS12、公开证书及身份文件；身份有效期 24 小时、证书 2 天。保留旧材料，过期后在新目录生成。维持 TLS 和 HTTPS 主机名校验，不使用 trust-all。脚本生成 `environment.ps1`；runner 另外需要一个只含下列五条文件路径的外部 `environment.properties`：

```properties
ZERO_PROBE_KEYSTORE=$env:ZERO_DOCKER_ROOT/containers/prototype-acceptance/secrets/run-01/probe-good/server.p12
ZERO_PROBE_KEYSTORE_PASSWORD_FILE=$env:ZERO_DOCKER_ROOT/containers/prototype-acceptance/secrets/run-01/probe-good/password
ZERO_PROBE_AUTH_FILE=$env:ZERO_DOCKER_ROOT/containers/prototype-acceptance/secrets/run-01/probe-good/identity.json
ZERO_PROBE_TRUST_CERT=$env:ZERO_DOCKER_ROOT/containers/prototype-acceptance/secrets/run-01/probe-good/server.cer
ZERO_PROBE_TOKEN_FILE=$env:ZERO_DOCKER_ROOT/containers/prototype-acceptance/secrets/run-01/probe-good/token
```

`probe-all.json` 示意：

```json
{
  "generatedDirectory": "<工作目录>/acceptance/probe-all",
  "environmentFile": "<服务数据目录>/containers/prototype-acceptance/secrets/run-01/probe-good/environment.properties",
  "badTokenFile": "<服务数据目录>/containers/prototype-acceptance/secrets/run-01/probe-untrusted/token",
  "untrustedCertificateFile": "<服务数据目录>/containers/prototype-acceptance/secrets/run-01/probe-untrusted/server.cer",
  "timeoutSeconds": 40
}
```

纯 KCP 使用同样五个 settings 字段，更换工程目录即可。纯 UDP 的 settings 只放以下字段；它会拒绝未选择的安全材料引用，并不读取它们：

```json
{
  "generatedDirectory": "<工作目录>/acceptance/probe-udp",
  "timeoutSeconds": 40
}
```

```powershell
dart run tool/run_network_probe_acceptance.dart $env:ZERO_DOCKER_ROOT/containers/prototype-acceptance/settings/probe-all.json $env:ZERO_WORK/acceptance-evidence/probe-all-run-01
dart run tool/run_network_probe_acceptance.dart $env:ZERO_DOCKER_ROOT/containers/prototype-acceptance/settings/probe-udp.json $env:ZERO_WORK/acceptance-evidence/probe-udp-run-01
dart run tool/run_network_probe_acceptance.dart $env:ZERO_DOCKER_ROOT/containers/prototype-acceptance/settings/probe-kcp.json $env:ZERO_WORK/acceptance-evidence/probe-kcp-run-01
```

settings 拒绝未知键，单次等待预算默认 40 秒、允许 1–300 秒，并非整轮总期限。选 KCP 时三个安全引用均必填，负向 token 必须与正向 token 不同且语法有效。runner 检查真实 ping/UTF-8 echo、UDP 1200 字节边界/非法报文、KCP 非法控制/错认证/错信任、恢复、启动回滚，以及 EOF 自然退出后的端口重绑定。原生客户端 3 秒期限保持；静默端点检查单次发送/单次控制连接，不自动重发。runner 退出后再查看报告，强制清理不能算自然关闭通过。

## 账号七族与钱包两族

账号入口使用实际默认 `LoginServer`/`PrototypeServer` 及相关协议；不以测试专用入口替代默认 Main。账号七族为基础账号、四个账号/房间组合、两个钱包 profile；钱包入口只接受两个钱包 profile，结果不代表 Kafka 投递。

| 输出 | 正式生成参数 | 构建 |
| --- | --- | --- |
| `account-postgresql-redis-room-v1` | `generate_account_example.dart <repository> <new-output> 10000` | plain |
| `account-room-core-v1` | `generate_account_room_composition.dart <repository> <new-output> core 10000` | quality |
| `account-room-config-v1` | 同上，变体 `config-only` | quality |
| `account-room-monitor-v1` | 同上，变体 `monitor` | quality |
| `account-room-config-monitor-v1` | 同上，变体 `config`，即 CSV 与监控均选 | quality |
| `account-wallet-mongo-replica-set-v1` | `generate_wallet_example.dart <repository> <new-output> 10000` | plain |
| `account-wallet-outbox-kafka-v1` | `generate_wallet_delivery_example.dart <repository> <new-output>`，该 CLI 不接受 TTL 参数 | plain |

账号验收要求蓝图明确配置 session TTL 为 8–30 秒，用于有限时间内观察到期；上表示例为 10000ms，不证明默认 TTL。outbox CLI 的默认 TTL 不能直接满足该专项，应在桌面设计中设置后生成，或使用正式 `generate_acceptance_portfolio.dart <repository> <new-portfolio-root>` 中已显式设为 10000ms 的账号七个样本。portfolio 只准备有限契约样本，不构建、不运行，样本数也不是功能完成度。

```powershell
dart run tool/generate_account_example.dart ../../../.. $env:ZERO_WORK/acceptance/account 10000
```

在工程内完成相应 plain/quality 构建和依赖复制后，创建外部 settings。账号示意：

```json
{
  "generatedDirectory": "<工作目录>/acceptance/account",
  "environmentFile": "<服务数据目录>/containers/prototype-acceptance/secrets/run-01/account.properties",
  "redisFaultFile": "<服务数据目录>/containers/prototype-acceptance/settings/redis-exact.json"
}
```

钱包示意：

```json
{
  "generatedDirectory": "<工作目录>/acceptance/wallet",
  "environmentFile": "<服务数据目录>/containers/prototype-acceptance/secrets/run-01/wallet.properties"
}
```

两种 settings 均允许可选 `runtimeClasspathFile`，必须是工程内的显式预构建依赖清单；不填时读取 `target/dependency`。不要填写 `timeoutSeconds`、`controlled` 或任意命令/JVM 参数，它们不是此 settings 的字段。账号 runner 当前必需 `redisFaultFile`，没有无故障 default 模式；钱包 runner 拒绝该字段。

`environmentFile` 是外部 UTF-8 简单 `key=value` 文件，只允许所选字段，重复/未知键拒绝：

| 角色/能力 | 字段及作用 |
| --- | --- |
| LoginServer | 必填 `ZERO_POSTGRESQL_URL`、`ZERO_POSTGRES_USER`、`ZERO_POSTGRES_PASSWORD`、`ZERO_LOGIN_REDIS_URI`；可选 `ZERO_POSTGRESQL_TABLE`。只向登录进程传这些键。 |
| PrototypeServer | 必填 `ZERO_GAME_REDIS_URI`、`ZERO_MONGO_URI`、`ZERO_MONGO_DATABASE`，使用游戏角色的配置。登录与游戏 Redis URI 分开，不混用账户权限。 |
| CSV 组合 | 可选 `ZERO_GAME_CONFIG_ROOT`，默认工程 `config`；需存在 `roomrules.csv`，runner 记录摘要。未选 CSV 时不提供此键。 |
| 监控组合 | 必填 `ZERO_GAME_MONITOR_BEARER_TOKEN`；未选监控时不提供此键，不因此创建监听/采样资源。 |
| outbox profile 的账号/钱包验收 | 另需 `ZERO_OUTBOX_SOURCE_ID`；该入口仍不读取 Kafka 配置或运行投递。 |

所有七族的这个入口都会启动真实账号/游戏链路，因此均需对应 PG、登录/游戏 Redis 和 Mongo。钱包需真实 Mongo 副本集。为本轮使用隔离库/表/账号及唯一业务名，事先配置必要权限，不重置已有账户或清空数据。口令、含认证信息的 URI 和 bearer 真值只存在受保护文件中；不要把它们写进本页、JSON settings 或命令参数。

```powershell
dart run tool/run_account_acceptance.dart --settings $env:ZERO_DOCKER_ROOT/containers/prototype-acceptance/settings/account.json $env:ZERO_WORK/acceptance-evidence/account-run-01
dart run tool/run_wallet_acceptance.dart --settings $env:ZERO_DOCKER_ROOT/containers/prototype-acceptance/settings/wallet.json $env:ZERO_WORK/acceptance-evidence/wallet-run-01
```

账号场景检查注册/登录、会话权限、房间操作及真实异步推送、持久化、进程重启、配置 TTL、Redis 故障拒绝与恢复、共享限流及自然关闭。所选 CSV/监控组合增加对应真实检查，失选阶段记录 `not-selected`。钱包场景检查客户端越权拒绝、受信 Service 的入账/扣款、回放/冲突/拒绝收据、玩家隔离与重启后查询；工具的受信 QA 只借用 Mongo persistence facade，不从客户端开放 `wallet.grant`。两者均不证明历史房间恢复、切主/HA，账号报告中的提交阶段未知专项保持单独边界。

账号/钱包无需另造 `prepare_account` 命令；工具自带 QA 源码单独记摘要，runner 不覆盖用户工程。业务扩展放在非受管新包/Service 中，按生成 README 的工厂接入；真实扩展、再生成保留和受管修改拒绝仍需分别留证。

## 精确 Docker 暂停目标与恢复

以下同一对象用于账号 `redisFaultFile` 的文件正文，以及投递 settings 内的 `kafkaFault`。示意中的 ID 必须替换为实际完整 64 位小写十六进制 ID，项目/服务标签也必须精确匹配：

```json
{
  "context": "desktop-linux",
  "containerId": "<实际完整64位小写hex容器ID>",
  "composeProject": "prototype-acceptance",
  "composeService": "redis"
}
```

目标必须属于本次明确控制的隔离环境。工具验证显式 context 的本机 npipe/unix endpoint、当前完整 ID、Compose project/service 标签，且初始为 running/unpaused；拒绝短 ID、未知键、远程 endpoint 或预先暂停的容器。只对该 ID 执行 pause/unpause，不启动、停止、删除服务，也不切换全局 context。

动作失败、超时、取消，以及 pause 控制结果未知时，`finally` 仍会复核并恢复本次精确容器；恢复不确认即非成功。Ctrl+C 后等待 runner 返回及恢复报告，不在恢复外层直接离开。手工强杀宿主不能作为自然退出或容器已恢复的证据。报告只保留必要状态、命令/工作目录/退出码/超时和恢复结果，不保存原始 inspect 正文。

## 钱包到 Kafka 的投递专项

使用 `account-wallet-outbox-kafka-v1`，但投递 runner 不启动 LoginServer/PrototypeServer，也不索取 PG、登录 Redis 或游戏 Redis。它需要真实 Mongo 副本集测试库、认证且启用 TLS/主机名校验的本机 Kafka；容器 healthy 或端口可连不替代 provider 通信。

```powershell
dart run tool/generate_wallet_delivery_example.dart ../../../.. $env:ZERO_WORK/acceptance/wallet-delivery
dart run tool/prepare_wallet_delivery_acceptance.dart $env:ZERO_WORK/acceptance/wallet-delivery
```

准备命令新增普通用户 `src/main/java/example/acceptance/WalletRewardService.java`、对应 JUnit 和 `wallet-delivery-user.json`，已有文件拒绝覆盖。随后在该工程内 plain verify 并复制依赖，不加不存在的 quality。runner 还会在新证据目录编译工具自带、独立摘要的 QA 夹具；这不能替代生成工程的 verify。用户 Service 默认奖励 77，正式场景按这个约定验证六个真实测试账户的 ledger/outbox/投影；扩展业务规则时同时维护自己的测试，不把受管 runtime/vendor 当用户源码改写。

settings 六个必填字段如下。topic 示例必须替换为本轮新随机 32 位小写 hex，例如用 `[guid]::NewGuid().ToString('N')` 生成后拼接 `zero.acceptance.wallet.`；已存在 topic 会拒绝。

```json
{
  "generatedDirectory": "<工作目录>/acceptance/wallet-delivery",
  "environmentFile": "<服务数据目录>/containers/prototype-acceptance/secrets/run-01/mongo-delivery.properties",
  "kafkaPropertiesFile": "<服务数据目录>/containers/prototype-acceptance/secrets/run-01/kafka-application.properties",
  "kafkaAdminPropertiesFile": "<服务数据目录>/containers/prototype-acceptance/secrets/run-01/kafka-qa-admin.properties",
  "bootstrapServers": "127.0.0.1:39095",
  "topic": "zero.acceptance.wallet.0123456789abcdef0123456789abcdef",
  "controlled": false
}
```

| 设置 | 限制 |
| --- | --- |
| `generatedDirectory` | 已预构建的精确 outbox 工程。 |
| `environmentFile` | 只允许 `ZERO_MONGO_URI`、`ZERO_MONGO_DATABASE`、`ZERO_OUTBOX_SOURCE_ID` 三键，均必填。 |
| `kafkaPropertiesFile` | 仅应用生产者/消费者身份；不放 QA admin 凭据。 |
| `kafkaAdminPropertiesFile` | 单独 QA admin，只用于本轮新 topic 准备、只读核验和明确的受控管理场景，不交给默认 worker。 |
| `bootstrapServers` | `127.0.0.1` 或 `localhost` 加 1–65535 的实际端口。 |
| `topic` | `zero.acceptance.wallet.<32hex>`，本轮创建必须成功；固定三分区及 `cleanup.policy=delete`，group 为 topic 加 `.projection`。 |
| `controlled` | 可选布尔，默认 false；true 追加下述受控场景。 |
| `runtimeClasspathFile` | 可选工程内预构建依赖清单；通常直接使用 `target/dependency`。 |
| `negativeKafkaPropertiesFile` | 可选外部坏口令身份，保留 TLS/主机名校验；提供后运行认证拒绝检查。 |
| `negativeMongoEnvironmentFile` | 可选外部坏口令引用，必须保留相同数据库及 source ID；提供后运行真实拒绝检查。 |
| `kafkaFault` | 可选精确目标对象；只有 `controlled=true` 才允许，`composeService` 应为实际 Kafka 服务。 |

Mongo 钱包相关集合必须在本轮开始时为空；不要对旧钱包库使用此专项。`ZERO_OUTBOX_SOURCE_ID` 在同库生命周期内保持稳定。失败后保留原库、topic、group 和证据，下一完整轮使用新的隔离材料；没有自动清空、自动接续或覆盖证据模式。

三个 Kafka properties 引用（包含可选负向文件）只允许以下六键，文件为简单 UTF-8 `key=value`；拒绝未知键、重复、续行、反斜线转义或可靠性覆盖，Windows 路径用正斜线：

| 键 | 要求 |
| --- | --- |
| `security.protocol` | `SASL_SSL` |
| `sasl.mechanism` | `PLAIN` |
| `sasl.jaas.config` | 实际身份仅写入受保护外部文件，不在文档/参数中提供值。 |
| `ssl.truststore.type` | `PEM` |
| `ssl.truststore.location` | 工程/证据之外的实际 CA 文件绝对路径。 |
| `ssl.endpoint.identification.algorithm` | `https`，不关闭主机名校验。 |

应用身份只配置本轮精确 topic/group 的必要读写、描述及 broker 要求的幂等 producer 权限。QA admin 的创建 topic、审计重放、retention/offset 权限独立配置，不能用全局放权替代最小权限。

```powershell
dart run tool/run_wallet_delivery_acceptance.dart --settings $env:ZERO_DOCKER_ROOT/containers/prototype-acceptance/settings/delivery-default.json $env:ZERO_WORK/acceptance-evidence/delivery-default-run-01
```

`controlled=false` 执行默认十阶段：来源/材料、日志绑定、QA 编译、非法/缺失配置、创建新 topic/空钱包、两个默认消费者、用户 Service、默认 dispatcher、真实发布/应用、有限运行后自然关闭。负向认证引用若提供，会在配置阶段执行，不依赖 controlled。

`controlled=true` 追加丢应用回执后的原事件 UNKNOWN 收敛、lease/replay、乱序/冲突、任务 v1 迁移、重复/消费者重启、真实坏记录隔离、Admin 审计重放、受控 commit 失败模型与 retention 越界。Kafka pause 仅在选 `kafkaFault` 时执行：先认证热身 READY，再用 stdin 屏障发起发布，等待 finally 恢复完成后显式恢复同一原事件；不把构造时不可用冒充发布 UNKNOWN。commit 失败场景使用 MockConsumer 与真实 Mongo，真实 broker offset 提交故障仍是 `not-executed`。

retention 场景最后只裁剪本轮新 topic 的 partition 0，并故意保留越界 group offset；不自动 reset。worker 通过有限 `ZERO_OUTBOX_RUN_SECONDS` 自然输出 `OUTBOX_STOPPED`，不是 stdin EOF。取消不撤销已确认或未知的钱包/broker 写入；不能换新交易 ID 或重新发奖励来“修复”未知结果。

## 旧用法迁移与结果复核

| 旧用法或推断 | 当前用法 |
| --- | --- |
| 账号用任意 Compose 参数停启整组服务 | `ZERO_ACCEPTANCE_COMPOSE` 已拒绝；改为 settings 的外部 `redisFaultFile`，只对完整 ID 暂停/恢复。 |
| 仅给 `run_account_acceptance <generated-directory>` 或 `run_wallet_acceptance <generated-directory>` | 位置参数仍有受限兼容：只读所选父环境，缺少外部文件来源摘要；账号可加第二个精确 Redis fault JSON，或使用既有 `ZERO_ACCEPTANCE_FAULT_FILE`。新验收优先使用 `--settings` 和显式新证据目录。 |
| 账号/钱包依赖 CompositionProcessProbe 或旧 `target/test-classes` 证明默认 Main | 当前 runner 启动受管默认 Main；仍先完整 verify。默认依赖目录为 `target/dependency`，旧显式 classpath 文件通过 `runtimeClasspathFile` 提供。 |
| 把 `run_wallet_acceptance` 当成投递验收 | 钱包余额/收据/权限与 Kafka 投递分开；投递使用本页独立入口和独立 Mongo/Kafka 材料。 |
| 用临时 Python、已有日志或容器健康替代正式运行 | 使用对应 Dart runner，并保留当前源码/产物摘要、真实命令结果及匹配的外部 provider 证据。 |
| 同一轮调用所有 runner 的同名 `controlled` 参数 | 每个 settings 严格解析。投递是顶层布尔；RPC 的默认/用户/受控场景按其自身配置定义，账号/钱包/诊断没有通用 controlled 开关。 |

报告中 `not-selected` 表示本设计没有选择该能力/场景，`not-executed` 表示没有实际执行到；两者都不是通过。取消通常以 130 结束，参数/前置/超时/安全或清理失败为非零；秘密输出或容器恢复失败优先按失败处理。以对应 runner 的 `status`/`passed`、阶段、`timedOut`、清理/恢复字段和实际退出码共同判断，不把单个 READY 或退出 0 扩展为未执行场景的结论。

每批保留生成与构建命令、工作目录、前置/缓存模式、源码和产物摘要、真实进程及 provider 结果。再生成保护另行验证：保留普通用户实现，同源重生成应保持受管字节；故意修改受管文件后应拒绝且不改写其他文件，恢复本次探针后再核对摘要。显式切换按 ownership 移除旧受管贡献，数据库迁移另行审查，不由文件生成自动改库。来源或 0.x 行为变化参照[迁移索引](../migrations/README.md)，最终验收报告必须对应最终源码和交付产物。
