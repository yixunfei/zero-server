# 0.x：账号/房间两个组合的生成工程质量门禁

## 适用范围

本变更只作用于新生成的 `account-room-monitor-v1` 与 `account-room-config-monitor-v1`。旧输出没有自动升级或在线迁移；需要新门禁时，用同一已确认 schema 重新生成。`account-postgresql-redis-room-v1`、`ops.local-v1`、`ops.config-local-v1`、`config.csv-startup-v1`、`gm.maintenance-local-v1`、`monitor.jvm-local-v1` 及其他 profile 的输出与构建行为不变。

## 输出变化

新工程增加 `config/checkstyle/zero-checkstyle.xml`、`config/pmd/zero-pmd-ruleset.xml`，POM 增加 `quality` profile，`reports/account-room-composition-manifest.json` 增加 `quality` 范围并移除「quality profile and coverage evidence」缺口条目。`verification/minimal-protocol-client-plan.json` 的 `startupFailures` 补入第四类 `GAME_SERVER_ERROR START_FAILED`（运行凭据缺失或不可读），使计划声明的启动失败类别与真实进程实测一致。生成的 `README.md` 监控章节补入 `/ready` 就绪语义与指标范围：就绪取决于「最近一次采样成功且未过期」，首个采样完成前与采样失败或过期后都返回 503，与 Redis/Mongo 是否可达无关；指标只有 `zero_jvm_*`、`zero_process_cpu_load_ratio` 与 `zero_monitor_*`，业务指标未实现。组合章节另补「协议边界」：入口只提供 `/ws`（其他路径不处理也不响应）、单帧上限 8192 字节（超限即断连）、同连接第二个在途请求被 `SERVER_BUSY` 拒绝且该拒绝可能先于前一个响应到达，客户端必须按 `requestId` 关联。规则文本仍由 `generated_project_quality.dart` 唯一持有，组合 renderer 只做装配（`withGeneratedQualityProfile` + `appendGeneratedQualityFiles`）；不新增公共 SPI、仓库父 POM、绝对路径或私有 SNAPSHOT。

- 普通 `mvn clean verify` 保持原有编译/JUnit 流程，不启用任何质量插件。
- `mvn -Pquality clean verify` 执行 Checkstyle（换行、文件/方法长度、星号 import、public 类型文件名）、PMD `EmptyCatchBlock`（均含测试源码）、SpotBugs（threshold 与 failThreshold 均为 High）与 JaCoCo，失败阻断交付。
- JaCoCo 报告覆盖 vendored 与生成源码；阈值只约束 `group.zn.zero.prototype.*` 的 BUNDLE 聚合：LINE ≥ 60%、BRANCH ≥ 50%，按 `group/zn/zero/prototype/**/*.class` 筛选生成类。
- 插件固定版本；同一受控缓存先在线解析，再用同缓存 `mvn -o -Pquality clean verify` 复验。

为满足同一门禁，生成模板做了三处真实修正：展开 `RoomService`/`ServerEndpoint`/`LoginServer`/`AccountRoomTest` 的星号 import；新增 `CompositionContractTest`，覆盖组合根未启动即关闭、出站错误码映射、无持久化适配器时的拒绝语义、命令结果查询、房间非法转移与满员/开局后拒绝加入；新增 `ServerEndpointContractTest`，在回环端口上用真实 WebSocket 客户端覆盖接入层契约（坏 JSON 与不完整信封被拒、同连接单在途准入、处理器异常映射为稳定码、非 `/ws` 路径不升级、未绑定即关闭）。另在监控契约测试中补重复关闭幂等用例。不改变协议、权限、存储、线程或业务状态机。

## 实测结果（2026-10-26，Java 21.0.4 / Maven 3.9.8）

| 组合 | 普通构建测试 | quality 测试 | Checkstyle/PMD/SpotBugs | 生成胶合 LINE | 生成胶合 BRANCH |
| --- | --- | --- | --- | --- | --- |
| `account-room-config-monitor-v1` | 38 | 38 | 0 / 0 / 0 | 434/614 = 70.68% | 207/353 = 58.64% |
| `account-room-monitor-v1` | 35 | 35 | 0 / 0 / 0 | 406/575 = 70.61% | 207/343 = 60.35% |

两个组合的全新受控缓存在线/离线、普通/quality 四次构建均 `BUILD SUCCESS`。真实负向样本分别被 Checkstyle（星号 import）、PMD（空 catch）、SpotBugs（`EC_UNRELATED_TYPES`，priority High）拒绝；首次质量执行还实测到覆盖门禁阻断（LINE 54%、BRANCH 43%）。线缆契约测试首轮执行暴露两处测试侧缺陷（每连接只收到一帧、非 `/ws` 握手无响应导致挂起），修正后 4 项用例在 2.3 秒内通过。精确命令、日志与报告哈希见[任务 VERIFY](../../tasks/active/20261026-account-room-generated-quality/VERIFY.md)。

## 运行验证（真实进程）

在无 Redis/Mongo/PostgreSQL、Docker 引擎未运行的环境里，用生成工程自己的 README 命令从零缓存构建成功，并启动真实进程验证了可验证的部分：`GAME_MONITOR_LISTEN` + `GAME_SERVER_READY` 正常输出、业务端口监听；监控三个端点各测无凭据 / 正确 Bearer / 错误 Bearer 九种组合，无凭据与错误凭据一律 401，正确凭据 200（`/health` 返回 `ok`）；`/ready` 在首个采样完成前为 503、之后 200，因为就绪取决于「最近一次采样成功且未过期」而非外部依赖可达；`/metrics` 稳态只含 `zero_jvm_*`、`zero_process_cpu_load_ratio` 与 `zero_monitor_*` 家族，无业务指标。WebSocket 侧坏 JSON 返回 `INVALID_COMMAND` 且连接可继续、Redis 不可达时 `session.status` 按 `SESSION_UNAVAILABLE` 失败关闭并回带 `requestId`、未知类型同样先过身份校验。七个启动失败场景（缺配置根、缺列、类型错、主键重复、容量越界、窗口越界、缺 Redis 凭据）均以退出码 1 结束并打印稳定标记，其中表级错误给出具体 `ZERO-CONFIG-*` 码，派生规则越界走 `ROOM_RULES_INVALID` 兜底。两个 profile 的运行时分离也已验证：`monitor` 变体不设 `ZERO_GAME_CONFIG_ROOT` 即可启动并通过同样的监控与协议探针，其源码中该变量与 `GameConfig` 的引用数为 0。

两点如实记录：运行期 classpath 只有 `slf4j-api` 而无 binding，第三方内部诊断日志被丢弃（生成与 vendored 业务代码不经 slf4j，业务日志不受影响）；无窗口控制台进程只能强制终止，shutdown hook 未执行，优雅关闭未验证。真实依赖下的成功链路（登录、token 校验成功、房间对局、持久结算）仍未跑通。

`reports/account-room-composition-manifest.json` 的 `gaps` 由 7 条增至 8 条，新增一条实测发现的包装层缺口：运行期 classpath 只有 `slf4j-api` 而无绑定实现，第三方 Netty/Mongo 诊断被丢弃、启动打印 3 条 `SLF4J:` 提示（生成与 vendored 业务代码不经 slf4j，业务日志与错误标记不受影响）。生成 README 同步增加「运行期依赖说明」，指明自行加入 `slf4j-simple` 或 `logback-classic` 即可恢复第三方诊断。其余 7 条逐条核对来源：3 条已运行时证实，5 条为代码/设计核对、未做端到端复现。

## 复核方式

生成工程自带 `.prototype-builder/ownership.json`（逐文件 SHA-256，config 628 条 / monitor 529 条）。工具仓新增只读复核入口：

    dart run tool/verify_generated_project.dart <工程目录>

受管文件缺失或哈希不符时输出 `OWNERSHIP_FAILED` 并以 1 退出，未登记文件只提示不失败（用户扩展本就允许），状态文件不可用退出 2。两个变体的受管文件哈希当前全部相符；在复制品上改文件、删文件、加文件后，三类问题分别被识别为「哈希不符」「缺失」「未登记」。

## 继续使用与限制

旧工程继续使用原构建命令；采用新门禁需要重新生成，不要求修改运行时凭据、蓝图结构或 Java 业务 API。生成文件的用户修改仍由 `SafeProjectWriter` 检测并拒绝覆盖（本轮实测为 `用户修改了生成文件，拒绝删除或重写`）；业务扩展放在未登记的源码/测试中，再生成保留这些文件。已验收的扩展示例为 `CapacityReport` 读取 `config/roomrules.csv` 并断言 `2x30000`。

再生成卫生已实测四项：两次独立生成 629 个文件逐字节一致（可用 diff 审阅差异）；误删受管文件后重新生成原样补回；同一目录从 `config` 切到 `monitor` 时 config 专属类与 `roomrules.csv` 被移除、共用 `RoomRules` 与质量资产保留、`ownership.json` 重写且随后构建 35 项测试通过；若待移除的受管文件被手改，则拒绝删除并保留用户内容（退出码 255）。三变体以上连续切换、并发生成、符号链接或大小写不敏感文件系统未验证。

生成胶合覆盖率仍受可测边界限制：持久结算路径（`RoomService.durableFinish`）、`MongoGamePersistence.open`、`LoginServer.dispatch`、`PrototypeServer` 的环境与启动失败辅助方法以及未使用的 `ConfigReferences` 仍未被单元测试覆盖，聚合阈值由其余真实行为测试满足。其中持久结算与档案路径的根因是 `RoomService` 依赖具体 `MongoGamePersistence`（final、私有构造、需要真实 client），补齐需修改生成运行时构造器，属高风险变更，已按仓库规约暂停待确认，本版本未实施。线缆测试绑定回环临时端口，对端口抢占做 5 次重试；禁用 loopback 的环境需要调整。该门禁不等于真实 PostgreSQL/Redis/Mongo 场景重跑，也不覆盖外部 Prometheus/Grafana、部署、多实例、容量或长稳验证。
