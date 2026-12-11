import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * zeroServer 长期目标完成度只读审计工具。
 *
 * <p>该工具围绕“开箱即用、需求驱动、模块化组件化、多类型通用游戏服务器开发框架”目标，
 * 检查当前证据是否足以证明目标完成。它只读取本地文件，不创建模块，不运行 Maven，不连接外部组件，
 * 不修改公共 API、协议、线程模型、RPC、存储、缓存、GM、日志字段、指标或 ErrorCode。</p>
 *
 * @author zn
 */
public final class ZeroGoalCompletionAudit {

    /**
     * 目标完成要求清单。
     */
    private static final List<GoalRequirement> REQUIREMENTS = List.of(
            new GoalRequirement(
                    "onboarding-loop",
                    "开箱即用上手闭环",
                    CompletionState.PROVEN,
                    "新用户可以在无 Docker 条件下发现 quickstart、doctor、轻量 verifier、构建烟测和示例入口。",
                    "doctor、onboarding verifier、build smoke verifier 和示例工程均有可运行摘要。",
                    List.of(
                            evidence("quickstart", Path.of("docs", "quickstart.zh-CN.md"),
                                    "zero-local-doctor=ok"),
                            evidence("doctor-script", Path.of("scripts", "ZeroLocalDoctor.java"),
                                    "zero-local-doctor=ok"),
                            evidence("onboarding-verifier", Path.of("scripts", "ZeroOnboardingVerifier.java"),
                                    "zero-onboarding-verifier=ok"),
                            evidence("build-smoke-doc", Path.of("scripts", "ZeroBuildSmokeVerifier.java"),
                                    "zero-build-smoke-verifier=ok"),
                            evidence("minimal-example", Path.of("examples", "rpg-minimal", "pom.xml"), ""),
                            evidence("tcp-example", Path.of("examples", "rpg-tcp-generated", "pom.xml"), "")),
                    List.of("不等于 production ready；只证明本地上手入口可发现。"),
                    List.of("java scripts/ZeroOnboardingVerifier.java",
                            "java scripts/ZeroBuildSmokeVerifier.java"),
                    List.of()),
            new GoalRequirement(
                    "demand-driven-business-start",
                    "需求驱动业务起步",
                    CompletionState.PARTIAL,
                    "用户可以从需求关键词得到组件栈、本地原型命令、业务首改入口和晋升草稿。",
                    "需求启动单、组件栈 Advisor、local prototype runner、BUSINESS_GUIDE 首改交接和需求矩阵验证均覆盖。",
                    List.of(
                            evidence("demand-start-sheet", Path.of("scripts", "ZeroDemandStartSheet.java"),
                                    "zero-demand-start-sheet=ok"),
                            evidence("game-stack-advisor", Path.of("scripts", "ZeroGameStackAdvisor.java"),
                                    "zero-game-stack-advisor=ok"),
                            evidence("local-prototype-runner", Path.of("scripts", "RunLocalPrototype.java"),
                                    "zero-local-prototype-runner=ok"),
                            evidence("demand-matrix-doc", Path.of("scripts", "ZeroDemandMatrixVerifier.java"),
                                    "First Business Change"),
                            evidence("local-business-guide", Path.of("templates", "local-game-scaffold",
                                    "BUSINESS_GUIDE.md.tpl"), "First Business Change")),
                    List.of("仍是 local/prototype 交接，不冻结正式业务 API。",
                            "需求矩阵验证默认不运行完整 Maven test / run。"),
                    List.of("java scripts/ZeroDemandStartSheet.java --keywords \"open world shard\"",
                            "java scripts/ZeroDemandMatrixVerifier.java"),
                    List.of()),
            new GoalRequirement(
                    "modular-component-navigation",
                    "模块化组件化导航",
                    CompletionState.PROVEN,
                    "用户可以理解模块职责、依赖边界、能力入口、禁止依赖和常见修改位置。",
                    "模块目录、能力矩阵、架构守卫、module-map 和 readiness 入口均可发现。",
                    List.of(
                            evidence("module-catalog", Path.of("scripts", "ZeroModuleCatalog.java"),
                                    "zero-module-catalog=ok"),
                            evidence("capability-matrix", Path.of("docs", "capability-matrix.zh-CN.md"),
                                    "productionReady=false"),
                            evidence("architecture-guard", Path.of("scripts", "ZeroArchitectureGuard.java"),
                                    "zero-architecture-guard=ok"),
                            evidence("module-map", Path.of("docs", "module-map.md"), "zero-core"),
                            evidence("framework-readiness", Path.of("scripts", "ZeroFrameworkReadiness.java"),
                                    "zero-framework-readiness=ok")),
                    List.of("导航完成不代表正式玩法组件已经实现。"),
                    List.of("java scripts/ZeroModuleCatalog.java",
                            "java scripts/ZeroArchitectureGuard.java"),
                    List.of()),
            new GoalRequirement(
                    "multi-type-local-prototypes",
                    "多类型本地原型",
                    CompletionState.PARTIAL,
                    "项目能按需求生成 RPG、房间、场景同步、帧同步、NPC tick、排行榜赛季和开放世界分片本地原型。",
                    "七类模板、模板目录、结构检查、单项目 runner 和批量验证脚本均存在。",
                    List.of(
                            evidence("local-template", Path.of("templates", "local-game-scaffold",
                                    "zero-scaffold.json.tpl"), ""),
                            evidence("room-template", Path.of("templates", "room-game-scaffold",
                                    "zero-scaffold.json.tpl"), ""),
                            evidence("scene-template", Path.of("templates", "scene-sync-scaffold",
                                    "zero-scaffold.json.tpl"), ""),
                            evidence("frame-template", Path.of("templates", "frame-sync-scaffold",
                                    "zero-scaffold.json.tpl"), ""),
                            evidence("npc-template", Path.of("templates", "npc-tick-scaffold",
                                    "zero-scaffold.json.tpl"), ""),
                            evidence("ranking-template", Path.of("templates", "ranking-season-scaffold",
                                    "zero-scaffold.json.tpl"), ""),
                            evidence("world-template", Path.of("templates", "world-shard-scaffold",
                                    "zero-scaffold.json.tpl"), ""),
                            evidence("scaffold-verifier", Path.of("scripts", "VerifyLocalScaffolds.java"),
                                    "All local scaffolds verified")),
                    List.of("只覆盖 local/prototype；zero-room、zero-aoi、zero-frame-sync、zero-npc、zero-ranking、zero-world 仅为本地最小组件，不是生产玩法模块。",
                            "没有生产网络、真实中间件、跨服一致性或容量验证。"),
                    List.of("java scripts/NewLocalGame.java --listTemplates",
                            "java scripts/VerifyLocalScaffolds.java"),
                    List.of("java scripts/ZeroImplementationSliceSelector.java --confirmSlice room-component-minimum-contract")),
            new GoalRequirement(
                    "protocol-driven-business-flow",
                    "协议驱动业务开发闭环",
                    CompletionState.PARTIAL,
                    "业务开发优先通过协议 DSL 生成 DTO、codec、BO、dispatcher 和示例业务入口。",
                    "zero-codegen、zero-protocol、RPG 示例和 TCP generated 示例已经覆盖本地闭环。",
                    List.of(
                            evidence("protocol-doc", Path.of("docs", "protocol-dsl.zh-CN.md"), "XXXEventBO"),
                            evidence("codegen-module", Path.of("zero-codegen", "pom.xml"), ""),
                            evidence("protocol-module", Path.of("zero-protocol", "pom.xml"), ""),
                            evidence("rpg-protocol-example", Path.of("examples", "rpg-minimal", "pom.xml"),
                                    "zero-codegen"),
                            evidence("tcp-generated-example", Path.of("examples", "rpg-tcp-generated", "pom.xml"),
                                    "zero-codegen")),
                    List.of("正式 Maven plugin、发布模板、协议兼容策略和跨语言生成验收仍未完全冻结。"),
                    List.of("mvn -q -f examples/rpg-minimal/pom.xml test",
                            "mvn -q -f examples/rpg-tcp-generated/pom.xml test"),
                    List.of("协议 DSL 或 codegen 规则变化需要用户确认。")),
            new GoalRequirement(
                    "performance-evidence",
                    "高性能底层证据",
                    CompletionState.PLANNED,
                    "核心线程、协议编解码、RPC、数据、缓存、场景链路有可复现 benchmark、阈值和 CI 门禁。",
                    "已有 opt-in observability micro benchmark；七条关键性能 track 仍只有前置材料，阈值、容量报告和 CI 门禁尚未建立。",
                    List.of(
                            evidence("performance-baseline", Path.of("scripts", "ZeroPerformanceBaseline.java"),
                                    "zero-performance-baseline=ok"),
                            evidence("observability-benchmark-profile", Path.of("zero-benchmarks", "pom.xml"),
                                    "<jmh.version>1.37</jmh.version>"),
                            evidence("observability-observer-benchmark", Path.of("zero-benchmarks", "src", "main",
                                    "java", "group", "zn", "zero", "benchmark", "observability",
                                    "ProductionNetworkObserverBenchmark.java"),
                                    "ProductionNetworkObserverBenchmark"),
                            evidence("protocol-codec-evidence", Path.of("docs", "operations", "evidence", "protocol-codec-performance-evidence.zh-CN.md"), "protocol-codec"),
                            evidence("protocol-codec-readiness", Path.of("scripts",
                                    "ZeroProtocolCodecBenchmarkReadiness.java"),
                                    "zero-protocol-codec-benchmark-readiness=ok"),
                            evidence("benchmark-readiness-doc", Path.of("scripts", "ZeroProtocolCodecBenchmarkReadiness.java"),
                                    "zero-protocol-codec-benchmark-readiness=ok"),
                            evidence("actor-scheduler-evidence", Path.of("docs", "operations", "evidence", "actor-scheduler-performance-evidence.zh-CN.md"), "actor-scheduler"),
                            evidence("actor-scheduler-readiness", Path.of("scripts",
                                    "ZeroActorSchedulerBenchmarkReadiness.java"),
                                    "zero-actor-scheduler-benchmark-readiness=ok"),
                            evidence("net-frame-evidence", Path.of("docs", "operations", "evidence", "net-frame-performance-evidence.zh-CN.md"), "net-frame"),
                            evidence("net-frame-readiness", Path.of("scripts",
                                    "ZeroNetFrameBenchmarkReadiness.java"),
                                    "zero-net-frame-benchmark-readiness=ok"),
                            evidence("rpc-pending-evidence", Path.of("docs", "operations", "evidence", "rpc-pending-performance-evidence.zh-CN.md"), "rpc-pending"),
                            evidence("rpc-pending-readiness", Path.of("scripts",
                                    "ZeroRpcPendingBenchmarkReadiness.java"),
                                    "zero-rpc-pending-benchmark-readiness=ok"),
                            evidence("repository-save-evidence", Path.of("docs", "operations", "evidence", "repository-save-performance-evidence.zh-CN.md"), "repository-save"),
                            evidence("repository-save-readiness", Path.of("scripts",
                                    "ZeroRepositorySaveBenchmarkReadiness.java"),
                                    "zero-repository-save-benchmark-readiness=ok"),
                            evidence("cache-get-or-load-evidence", Path.of("docs", "operations", "evidence", "cache-get-or-load-performance-evidence.zh-CN.md"), "cache-get-or-load"),
                            evidence("cache-get-or-load-readiness", Path.of("scripts",
                                    "ZeroCacheGetOrLoadBenchmarkReadiness.java"),
                                    "zero-cache-get-or-load-benchmark-readiness=ok"),
                            evidence("scene-move-loop-evidence", Path.of("docs", "operations", "evidence", "scene-move-loop-performance-evidence.zh-CN.md"), "scene-move-loop"),
                            evidence("scene-move-loop-readiness", Path.of("scripts",
                                    "ZeroSceneMoveLoopBenchmarkReadiness.java"),
                                    "zero-scene-move-loop-benchmark-readiness=ok")),
                    List.of("已有 opt-in observability micro benchmark，但它不属于七条核心性能 track 的完成证据。",
                            "没有性能阈值、容量报告、压测脚本或 CI 性能门禁。",
                            "七条核心 track 都只有 readiness，没有可复现 benchmark 结果。"),
                    List.of("java scripts/ZeroPerformanceBaseline.java --recommendFirstTrack",
                            "java scripts/ZeroProtocolCodecBenchmarkReadiness.java",
                            "java scripts/ZeroActorSchedulerBenchmarkReadiness.java",
                            "java scripts/ZeroNetFrameBenchmarkReadiness.java",
                            "java scripts/ZeroRpcPendingBenchmarkReadiness.java",
                            "java scripts/ZeroRepositorySaveBenchmarkReadiness.java",
                            "java scripts/ZeroCacheGetOrLoadBenchmarkReadiness.java",
                            "java scripts/ZeroSceneMoveLoopBenchmarkReadiness.java"),
                    List.of("java scripts/ZeroPerformanceBaseline.java --confirmTrack performance-baseline")),
            new GoalRequirement(
                    "production-safety-contracts",
                    "生产安全基础",
                    CompletionState.PARTIAL,
                    "生产网络生命周期、可观测性与 PAF1 启动期 fail-fast 三个最小切片已确认、实现并验证；完整 Adapter hardening 与 GM 安全运营仍待后续确认。",
                    "三个最小切片的归档、运行时代码和 focused tests 已形成局部闭环，后续生产安全能力仍保持非生产边界。",
                    List.of(
                            evidence("production-safety", Path.of("docs", "guides", "local-prototype-runner.zh-CN.md"), "requiresConfirmation=true"),
                            evidence("network-archive", Path.of("tasks", "archive",
                                    "20260727-production-network-lifecycle-minimum-slice", "VERIFY.md"),
                                    "minimum-slice-implemented"),
                            evidence("network-runtime", Path.of("zero-net", "src", "main", "java",
                                    "group", "zn", "zero", "net", "lifecycle",
                                    "ProductionNetworkLifecycle.java"),
                                    "public final class ProductionNetworkLifecycle"),
                            evidence("network-focused-tests", Path.of("zero-net", "src", "test", "java",
                                    "group", "zn", "zero", "net", "netty",
                                    "ProductionNetworkLifecycleFocusedTest.java"), "PNFT-10"),
                            evidence("network-contract", Path.of("docs", "reference", "production-network-lifecycle-contract.zh-CN.md"),
                                    "production-network-lifecycle-contract"),
                            evidence("observability-contract", Path.of("docs", "reference", "observability-minimum-field-contract.zh-CN.md"),
                                    "observability-minimum-field-runtime"),
                            evidence("observability-archive", Path.of("tasks", "archive",
                                    "20260727-observability-minimum-field-runtime", "VERIFY.md"),
                                    "minimum-slice-implemented"),
                            evidence("observability-runtime", Path.of("zero-log", "src", "main", "java",
                                    "group", "zn", "zero", "log", "LogAppender.java"),
                                    "public interface LogAppender"),
                            evidence("observability-focused-example", Path.of("examples", "observability-local",
                                    "src", "test", "java", "group", "zn", "zero", "examples",
                                    "observability", "ObservabilityLocalApplicationTest.java"), "OFRT-12"),
                            evidence("adapter-contract", Path.of("docs", "reference", "production-adapter-failfast-contract.zh-CN.md"),
                                    "production-adapter-failfast-contract"),
                            evidence("gm-contract", Path.of("docs", "reference", "gm-operation-context-contract.zh-CN.md"),
                                    "minimum-slice-implemented"),
                            evidence("gm-authorizer", Path.of("zero-gm", "src", "main", "java", "group", "zn", "zero", "gm",
                                    "GmOperationAuthorizer.java"), "GmSourceIpPolicy"),
                            evidence("gm-standard-entry", Path.of("zero-gm", "src", "main", "java", "group", "zn", "zero", "gm",
                                    "GmOperationEndpoint.java"), "GmOperationResponse"),
                            evidence("gm-persistent-audit", Path.of("zero-gm", "src", "main", "java", "group", "zn", "zero", "gm",
                                    "PersistentGmAuditHook.java"), "GmAuditStore"),
                            evidence("gm-record-store", Path.of("zero-gm", "src", "main", "java", "group", "zn", "zero", "gm",
                                    "GmAuditRecordStore.java"), "append"),
                            evidence("gm-transport-boundary", Path.of("zero-gm", "src", "main", "java", "group", "zn", "zero", "gm",
                                    "GmTransportAdapter.java"), "requireAuthenticated"),
                            evidence("gm-focused-tests", Path.of("zero-gm", "src", "test", "java", "group", "zn", "zero", "gm",
                                    "GmOperationEndpointTest.java"), "rejectsBeforeHandlerAndKeepsTrace"),
                            evidence("gm-boundary-tests", Path.of("zero-gm", "src", "test", "java", "group", "zn", "zero", "gm",
                                    "GmProductionBoundaryTest.java"), "recordStoreIsIdempotentAndDoesNotExposeRawValues")),
                    List.of("网络最小切片不包含真实 token 鉴权、TLS、WAF / DDoS、完整网关、多传输和容量长稳证明。",
                            "可观测性最小切片不包含 production sink、HTTP endpoint、远程导出、容量、长稳或 SLA。",
                            "PAF1 已完成启动期最小边界，但周期健康、恢复、容量、RBAC、IP 白名单、审批流和完整安全审计闭环未完成。",
                            "任何正式实现都会触发高风险暂停规则。"),
                    List.of("java scripts/ZeroProductionSafetyPacket.java",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice gm-operation-context-contract"),
                    List.of("java scripts/ZeroImplementationSliceSelector.java --confirmSlice gm-operation-context-contract")),
            new GoalRequirement(
                    "formal-gameplay-components",
                    "正式玩法组件化",
                    CompletionState.PARTIAL,
                    "zero-room 与 AOI / 状态同步、帧同步已形成本地正式最小切片；NPC tick、排行榜赛季和开放世界分片仍未完成。",
                    "zero-room、zero-aoi、zero-state-sync、zero-frame-sync 的运行时、focused tests、示例和容量边界证据已绑定，但只证明本地有限能力，不能证明生产就绪。",
                    List.of(
                            evidence("room-contract", Path.of("docs", "reference", "room-component-minimum-contract.zh-CN.md"),
                                    "room-component-minimum-contract"),
                            evidence("zero-room-module", Path.of("zero-room", "pom.xml"),
                                    "<artifactId>zero-room</artifactId>"),
                            evidence("zero-room-runtime", Path.of("zero-room", "src", "main", "java", "group", "zn", "zero", "room",
                                    "LocalRoomService.java"), "All mutations are dispatched on the room lane"),
                            evidence("zero-room-focused-tests", Path.of("zero-room", "src", "test", "java", "group", "zn", "zero", "room",
                                    "LocalRoomServiceTest.java"), "capacityAndDuplicateJoinAreSafe"),
                            evidence("room-game-example", Path.of("target", "scaffold-demand-regression", "verify-room-game", "README.md"),
                                    "room-game=ok|mode=local|name=verify-room-game"),
                            evidence("room-capacity-marker", Path.of("zero-room", "src", "main", "java", "group", "zn", "zero", "room",
                                    "LocalRoomService.java"), "capacity"),
                            evidence("aoi-runtime-module", Path.of("zero-aoi", "pom.xml"),
                                    "<artifactId>zero-aoi</artifactId>"),
                            evidence("aoi-runtime", Path.of("zero-aoi", "src", "main", "java", "group", "zn", "zero", "aoi",
                                    "InMemoryAoiIndex.java"), "Deterministic, single-owner in-memory AOI implementation"),
                            evidence("aoi-focused-tests", Path.of("zero-aoi", "src", "test", "java", "group", "zn", "zero", "aoi",
                                    "InMemoryAoiIndexTest.java"), "visibilityUsesChebyshevAndSequences"),
                            evidence("aoi-capacity-marker", Path.of("examples", "aoi-state-sync", "src", "main", "java", "group", "zn", "zero", "examples",
                                    "aoisync", "AoiStateSyncDemo.java"), "maxEntities"),
                            evidence("state-sync-runtime-module", Path.of("zero-state-sync", "pom.xml"),
                                    "<artifactId>zero-state-sync</artifactId>"),
                            evidence("state-sync-runtime", Path.of("zero-state-sync", "src", "main", "java", "group", "zn", "zero", "statesync",
                                    "InMemoryStateSync.java"), "explicit resync result"),
                            evidence("state-sync-focused-tests", Path.of("examples", "aoi-state-sync", "src", "test", "java", "group", "zn", "zero", "examples",
                                    "aoisync", "AoiStateSyncDemoTest.java"), "snapshotAndBaselineMismatchAreExplicit"),
                            evidence("aoi-state-sync-example", Path.of("examples", "aoi-state-sync", "src", "main", "java", "group", "zn", "zero", "examples",
                                    "aoisync", "AoiStateSyncDemo.java"), "aoi-state-sync=ok|mode=local"),
                            evidence("aoi-contract", Path.of("docs", "reference", "aoi-state-sync-minimum-contract.zh-CN.md"),
                                    "aoi-state-sync-minimum-contract"),
                            evidence("frame-contract", Path.of("docs", "reference", "frame-sync-minimum-contract.zh-CN.md"),
                                    "frame-sync-minimum-contract"),
                            evidence("frame-runtime-module", Path.of("zero-frame-sync", "pom.xml"),
                                    "<artifactId>zero-frame-sync</artifactId>"),
                            evidence("frame-runtime", Path.of("zero-frame-sync", "src", "main", "java", "group", "zn", "zero", "framesync",
                                    "FrameMatchRuntime.java"), "Bounded, single-lane frame runtime"),
                            evidence("frame-focused-tests", Path.of("zero-frame-sync", "src", "test", "java", "group", "zn", "zero", "framesync",
                                    "FrameMatchRuntimeTest.java"), "frameClockAndOrderingAreAuthoritative"),
                            evidence("frame-example", Path.of("examples", "frame-sync", "src", "main", "java", "group", "zn", "zero", "examples", "framesync",
                                    "FrameSyncDemo.java"), "frame-sync=ok|mode=local"),
                            evidence("frame-example-tests", Path.of("examples", "frame-sync", "src", "test", "java", "group", "zn", "zero", "examples", "framesync",
                                    "FrameSyncDemoTest.java"), "broadcastOrderFollowsFrameNo"),
                            evidence("frame-capacity", Path.of("examples", "frame-sync", "src", "main", "java", "group", "zn", "zero", "examples", "framesync",
                                    "FrameSyncDemo.java"), "maxPlayers"),
                            evidence("npc-contract", Path.of("docs", "reference", "npc-tick-minimum-contract.zh-CN.md"),
                                    "npc-tick-minimum-contract"),
                            evidence("npc-runtime-module", Path.of("zero-npc", "pom.xml"),
                                    "<artifactId>zero-npc</artifactId>"),
                            evidence("npc-runtime", Path.of("zero-npc", "src", "main", "java", "group", "zn", "zero", "npc", "LocalNpcZone.java"),
                                    "public TickResult tick"),
                            evidence("npc-focused-tests", Path.of("zero-npc", "src", "test", "java", "group", "zn", "zero", "npc", "NpcRuntimeTest.java"),
                                    "tickBudgetLimitsProcessedNpcCount"),
                            evidence("npc-example", Path.of("examples", "npc-tick", "src", "main", "java", "group", "zn", "zero", "examples", "npctick", "NpcTickDemo.java"),
                                    "npc-tick=ok|mode=local|ticks="),
                            evidence("npc-capacity", Path.of("docs", "reference", "npc-tick-minimum-contract.zh-CN.md"),
                                    "maxNpcsPerZone=4|maxNpcStepsPerTick=2"),
                            evidence("ranking-contract", Path.of("docs", "reference", "ranking-season-minimum-contract.zh-CN.md"),
                                    "ranking-season-minimum-contract"),
                            evidence("ranking-runtime-module", Path.of("zero-ranking", "pom.xml"),
                                    "<artifactId>zero-ranking</artifactId>"),
                            evidence("ranking-runtime", Path.of("zero-ranking", "src", "main", "java", "group", "zn", "zero", "ranking", "RankingService.java"),
                                    "public interface RankingService"),
                            evidence("ranking-focused-tests", Path.of("examples", "ranking-season", "src", "test", "java", "group", "zn", "zero", "examples", "rankingseason", "RankingSeasonApplicationTest.java"),
                                    "demoCompletesAndUsesFormalApi"),
                            evidence("ranking-example", Path.of("examples", "ranking-season", "src", "main", "java", "group", "zn", "zero", "examples", "rankingseason", "RankingSeasonApplication.java"),
                                    "ranking-season=ok|mode=local"),
                            evidence("ranking-example-tests", Path.of("examples", "ranking-season", "src", "test", "java", "group", "zn", "zero", "examples", "rankingseason", "RankingSeasonApplicationTest.java"),
                                    "demoCompletesAndUsesFormalApi"),
                            evidence("ranking-capacity", Path.of("docs", "reference", "ranking-season-minimum-contract.zh-CN.md"),
                                    "productionReady=false"),
                            evidence("world-contract", Path.of("docs", "reference", "world-shard-minimum-contract.zh-CN.md"),
                                    "world-shard-minimum-contract"),
                            evidence("world-runtime-module", Path.of("zero-world", "pom.xml"),
                                    "<artifactId>zero-world</artifactId>"),
                            evidence("world-runtime", Path.of("zero-world", "src", "main", "java", "group", "zn", "zero", "world",
                                    "LocalWorldService.java"), "Deterministic in-memory world slice"),
                            evidence("world-focused-tests", Path.of("zero-world", "src", "test", "java", "group", "zn", "zero", "world",
                                    "LocalWorldServiceTest.java"), "migrationIsIdempotentByMigrationId"),
                            evidence("world-shard-example", Path.of("examples", "world-shard", "src", "main", "java", "group", "zn", "zero", "examples", "worldshard",
                                    "WorldShardApplication.java"), "world-shard=ok|mode=local"),
                            evidence("world-shard-example-tests", Path.of("examples", "world-shard", "src", "test", "java", "group", "zn", "zero", "examples", "worldshard",
                                    "WorldShardApplicationTest.java"), "migrationMarkerIsStable"),
                            evidence("world-capacity", Path.of("docs", "reference", "world-shard-minimum-contract.zh-CN.md"),
                                    "productionReady=false")),
                    List.of("zero-room、排行榜和 AOI 等正式组件仍是本地单进程、内存状态切片；生产持久化、匹配、跨服、容量和长稳未证明。",
                            "公共 API、协议、存储、跨服和生产容量语义仍未完成。",
                            "formal gameplay remains partial; productionReady=false。"),
                    List.of("java scripts/ZeroImplementationSliceSelector.java --describeSlice ranking-season-minimum-contract"),
                    List.of()) ,
            new GoalRequirement(
                    "production-runtime",
                    "正式生产运行时",
                    CompletionState.PARTIAL,
                    "生产网络生命周期、可观测性与 PAF1 启动期最小运行时已确认并通过验证；其余生产运行时仍由选择器和缺口台账按确认门控推进。",
                    "只有生产连接生命周期、真实 Adapter、GM 安全、可观测性和长期运营能力可运行且被验证后才可完成。",
                    List.of(
                            evidence("slice-selector", Path.of("scripts",
                                    "ZeroImplementationSliceSelector.java"),
                                    "zero-implementation-slice-selector=ok"),
                            evidence("network-archive", Path.of("tasks", "archive",
                                    "20260727-production-network-lifecycle-minimum-slice", "VERIFY.md"),
                                    "minimum-slice-implemented"),
                            evidence("network-runtime", Path.of("zero-net", "src", "main", "java",
                                    "group", "zn", "zero", "net", "lifecycle",
                                    "ProductionNetworkLifecycle.java"),
                                    "public final class ProductionNetworkLifecycle"),
                            evidence("network-focused-tests", Path.of("zero-net", "src", "test", "java",
                                    "group", "zn", "zero", "net", "netty",
                                    "ProductionNetworkLifecycleFocusedTest.java"), "PNFT-10"),
                            evidence("network-boundary", Path.of("docs", "reference", "production-network-focused-tests.zh-CN.md"),
                                    "productionReady=false"),
                            evidence("observability-archive", Path.of("tasks", "archive",
                                    "20260727-observability-minimum-field-runtime", "VERIFY.md"),
                                    "minimum-slice-implemented"),
                            evidence("observability-runtime", Path.of("zero-log", "src", "main", "java",
                                    "group", "zn", "zero", "log", "LogAppender.java"),
                                    "public interface LogAppender"),
                            evidence("observability-focused-example", Path.of("examples", "observability-local",
                                    "src", "test", "java", "group", "zn", "zero", "examples",
                                    "observability", "ObservabilityLocalApplicationTest.java"), "OFRT-12"),
                            evidence("gap-ledger", Path.of("scripts", "ZeroFrameworkGapLedger.java"),
                                    "goalComplete=false"),
                            evidence("target-audit", Path.of("scripts", "ZeroFrameworkTargetAudit.java"),
                                    "zero-framework-target-audit=ok")),
                    List.of("三个最小切片不等于完整生产网关、全部 EventLoop 管理、production sink、容量或长稳证明。",
                            "PAF1 只覆盖启动期最小边界，完整 Adapter hardening 和完整 GM 安全仍需 focused implementation。",
                            "旧 S4C-02 仅进入 rebaseline-review，不代表 RBAC、IP 白名单或审批流完成。",
                            "目标不能标记完成。"),
                    List.of("java scripts/ZeroGoalCompletionAudit.java --describeRequirement production-runtime",
                            "java scripts/ZeroFrameworkGapLedger.java --describeCapability formal-runtime-implementation",
                            "java scripts/ZeroImplementationSliceSelector.java"),
                    List.of("java scripts/ZeroImplementationSliceSelector.java --confirmSlice gm-operation-context-contract")),
            new GoalRequirement(
                    "release-hardening",
                    "发布与质量加固",
                    CompletionState.PARTIAL,
                    "当前已有发布说明、贡献流程、安全策略、行为准则、CI quality 命令、发布检查单和迁移模板；正式 release gate 仍未冻结。",
                    "治理文件、CI / Maven 分层、发布检查单、迁移模板和只读 readiness 已形成局部证据链。",
                    List.of(
                            evidence("changelog", Path.of("CHANGELOG.md"), "Unreleased"),
                            evidence("contributing", Path.of("CONTRIBUTING.md"), ""),
                            evidence("security", Path.of("SECURITY.md"), ""),
                            evidence("code-of-conduct", Path.of("CODE_OF_CONDUCT.md"), ""),
                            evidence("ci-quality", Path.of(".github", "workflows", "ci.yml"),
                                    "mvn -B -ntp -Pquality verify"),
                            evidence("build-smoke", Path.of("scripts", "ZeroBuildSmokeVerifier.java"),
                                    "zero-build-smoke-verifier=ok"),
                            evidence("release-readiness-doc", Path.of("docs",
                                    "operations", "release-hardening-readiness.zh-CN.md"), "partial-evidence"),
                            evidence("release-checklist", Path.of("docs", "operations", "release-checklist.zh-CN.md"),
                                    "zero-release-checklist=template|sections=10|scope=true|layeredVerification=true|rollbackRecovery=true|releaseAuthorization=false"),
                            evidence("migration-template", Path.of("docs", "migrations", "template.zh-CN.md"),
                                    "zero-migration-guide-template=template|sections=9|breakingChanges=true|rollback=true|migrationResult=false"),
                            evidence("release-readiness-script", Path.of("scripts",
                                    "ZeroReleaseHardeningReadiness.java"),
                                    "zero-release-hardening-readiness=ok")),
                    List.of("未证明 external-tests、JMH、覆盖率 / 性能阈值、制品签名、发布流水线和回滚演练长期稳定。",
                            "0.x 破坏性变更仍需为每个具体版本填写迁移说明。"),
                    List.of("java scripts/ZeroReleaseHardeningReadiness.java",
                            "java scripts/ZeroBuildSmokeVerifier.java",
                            "mvn -q -DskipTests validate"),
                    List.of("质量门禁阈值、JMH 阈值或 CI gate 变化需要用户确认。")));

    private ZeroGoalCompletionAudit() {
    }

    /**
     * 运行长期目标完成度审计。
     *
     * @param args 命令行参数；支持 {@code --listRequirements}、{@code --describeRequirement} 和 {@code --help}。
     * @throws IOException 读取本地证据文件失败时抛出；方法不修改数据，线程安全。
     */
    public static void main(final String[] args) throws IOException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        if (hasFlag(args, "--listRequirements", "--list-requirements")) {
            printRequirementList();
            return;
        }
        String id = optionValue(args, "--describeRequirement", "--describe-requirement");
        if (id != null) {
            printRequirementDescription(resolveRequirement(id));
            return;
        }
        CompletionReport report = inspect();
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    /**
     * 执行只读证据检查。
     *
     * @return 完成度报告；返回对象可变、保持插入顺序、非空、非线程安全，仅在当前线程内使用。
     * @throws IOException 读取本地证据文件失败时抛出。
     */
    private static CompletionReport inspect() throws IOException {
        CompletionReport report = new CompletionReport();
        if (Files.isRegularFile(Path.of("pom.xml"))
                && (Files.isRegularFile(Path.of("AGENTS.md"))
                || Files.isRegularFile(Path.of(".codex", "AGENTS.md")))) {
            report.pass("repo-root", "Current directory looks like zeroServer repository root.");
        } else {
            report.fail("repo-root", "Run this command from the zeroServer repository root.");
        }
        for (GoalRequirement requirement : REQUIREMENTS) {
            report.add(requirement, inspectEvidence(requirement.evidence()));
        }
        return report;
    }

    /**
     * 检查单个要求下的证据项。
     *
     * @param evidence 证据项；集合不可变、有序、非空、线程安全。
     * @return 证据检查结果；返回集合可变、有序、可能为空、非线程安全。
     * @throws IOException 读取证据文件失败时抛出。
     */
    private static List<EvidenceResult> inspectEvidence(final List<EvidenceItem> evidence) throws IOException {
        List<EvidenceResult> results = new ArrayList<>();
        for (EvidenceItem item : evidence) {
            boolean pathFound = Files.isRegularFile(item.path());
            boolean markerFound = true;
            if (pathFound && !item.marker().isBlank()) {
                markerFound = Files.readString(item.path(), StandardCharsets.UTF_8).contains(item.marker());
            } else if (!pathFound && !item.marker().isBlank()) {
                markerFound = false;
            }
            results.add(new EvidenceResult(item, pathFound, markerFound));
        }
        return results;
    }

    /**
     * 打印完成度报告。
     *
     * @param report 完成度报告；不会被修改。
     */
    private static void printReport(final CompletionReport report) {
        System.out.println("zeroServer goal completion audit");
        System.out.println();
        System.out.println("Repository:");
        for (CheckLine line : report.checks()) {
            System.out.println("[" + line.status().label() + "] " + line.name() + " - " + line.message());
        }
        System.out.println();
        System.out.println("Goal requirements:");
        for (RequirementResult result : report.requirements()) {
            GoalRequirement requirement = result.requirement();
            System.out.println("[GOAL] id=" + requirement.id()
                    + "|state=" + requirement.state().label()
                    + "|evidence=" + result.passedEvidenceCount() + "/" + result.evidence().size()
                    + "|completed=" + result.completed());
        }
        System.out.println();
        if (report.hasErrors()) {
            for (RequirementResult requirement : report.requirements()) {
                for (EvidenceResult evidence : requirement.evidence()) {
                    if (!evidence.passed()) {
                        System.out.println("[EVIDENCE-FAIL] requirement=" + requirement.requirement().id()
                                + "|name=" + evidence.item().name()
                                + "|path=" + evidence.item().path()
                                + "|pathFound=" + evidence.pathFound()
                                + "|markerFound=" + evidence.markerFound());
                    }
                }
            }
            System.out.println("zero-goal-completion-audit=failed"
                    + "|requirements=" + REQUIREMENTS.size()
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        System.out.println("zero-goal-completion-audit=ok"
                + "|requirements=" + REQUIREMENTS.size()
                + "|proven=" + countState(CompletionState.PROVEN)
                + "|partial=" + countState(CompletionState.PARTIAL)
                + "|draft=" + countState(CompletionState.DRAFT)
                + "|planned=" + countState(CompletionState.PLANNED)
                + "|confirmationGated=" + countState(CompletionState.CONFIRMATION_GATED)
                + "|missing=" + countState(CompletionState.MISSING)
                + "|goalAchieved=" + goalAchieved()
                + "|requiresConfirmation=true"
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/ZeroGoalCompletionAudit.java --describeRequirement production-runtime");
        System.out.println("  java scripts/ZeroFrameworkGapLedger.java --describeCapability formal-runtime-implementation");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --describeSlice gm-operation-context-contract");
        System.out.println();
        System.out.println("Note: goal completion audit is read-only. A false goalAchieved value is expected now.");
    }

    /**
     * 打印要求列表。
     */
    private static void printRequirementList() {
        System.out.println("zeroServer goal completion requirements");
        for (GoalRequirement requirement : REQUIREMENTS) {
            System.out.println("[GOAL] id=" + requirement.id()
                    + "|state=" + requirement.state().label()
                    + "|completed=" + requirement.state().completed()
                    + "|title=" + requirement.title());
        }
        System.out.println();
        System.out.println("zero-goal-completion-list=ok|requirements=" + REQUIREMENTS.size()
                + "|goalAchieved=" + goalAchieved()
                + "|requiresConfirmation=true");
    }

    /**
     * 打印单个要求详情。
     *
     * @param requirement 目标要求；不会被修改。
     * @throws IOException 读取证据文件失败时抛出。
     */
    private static void printRequirementDescription(final GoalRequirement requirement) throws IOException {
        List<EvidenceResult> evidenceResults = inspectEvidence(requirement.evidence());
        boolean completed = requirement.state().completed()
                && evidenceResults.stream().allMatch(EvidenceResult::passed);
        System.out.println("zeroServer goal completion requirement");
        System.out.println("id: " + requirement.id());
        System.out.println("title: " + requirement.title());
        System.out.println("state: " + requirement.state().label());
        System.out.println("completed: " + completed);
        System.out.println("current: " + requirement.currentReality());
        System.out.println("completion proof: " + requirement.completionProof());
        System.out.println();
        System.out.println("Evidence:");
        for (EvidenceResult result : evidenceResults) {
            System.out.println("- [" + (result.passed() ? "PASS" : "FAIL") + "] "
                    + result.item().name()
                    + ": " + result.item().path()
                    + (result.item().marker().isBlank() ? "" : "|marker=" + result.item().marker())
                    + "|markerFound=" + result.markerFound());
        }
        System.out.println();
        System.out.println("Remaining gaps:");
        printItems(requirement.remainingGaps());
        System.out.println();
        System.out.println("Low-risk next commands:");
        printItems(requirement.lowRiskNext());
        if (!requirement.confirmationNext().isEmpty()) {
            System.out.println();
            System.out.println("Confirmation-gated next commands:");
            printItems(requirement.confirmationNext());
        }
        System.out.println();
        System.out.println("zero-goal-completion-description=ok|requirement=" + requirement.id()
                + "|state=" + requirement.state().label()
                + "|completed=" + completed
                + "|goalAchieved=" + goalAchieved()
                + "|requiresConfirmation=true");
    }

    /**
     * 打印条目列表。
     *
     * @param items 条目集合；集合不可变、有序、可能为空、线程安全。
     */
    private static void printItems(final List<String> items) {
        if (items.isEmpty()) {
            System.out.println("- 无。");
            return;
        }
        for (String item : items) {
            System.out.println("- " + item);
        }
    }

    /**
     * 根据 id 解析目标要求。
     *
     * @param id 要求 id；不能为空。
     * @return 匹配的目标要求；非空、线程安全。
     */
    private static GoalRequirement resolveRequirement(final String id) {
        for (GoalRequirement requirement : REQUIREMENTS) {
            if (requirement.id().equals(id)) {
                return requirement;
            }
        }
        System.err.println("Unknown requirement: " + id);
        System.err.println("Run `java scripts/ZeroGoalCompletionAudit.java --listRequirements` for supported ids.");
        System.exit(2);
        throw new IllegalStateException("unreachable");
    }

    /**
     * 统计指定状态的要求数量。
     *
     * @param state 完成状态；不能为空。
     * @return 要求数量；非负。
     */
    private static long countState(final CompletionState state) {
        return REQUIREMENTS.stream()
                .filter(requirement -> requirement.state() == state)
                .count();
    }

    /**
     * 判断长期目标是否已经完成。
     *
     * @return 所有要求均完成时返回 true；当前预期返回 false。
     */
    private static boolean goalAchieved() {
        return REQUIREMENTS.stream().allMatch(requirement -> requirement.state().completed());
    }

    /**
     * 构造证据项。
     *
     * @param name 证据名称；不能为空。
     * @param path 本地路径；不能为空。
     * @param marker 必需文本 marker；为空表示只检查路径存在。
     * @return 证据项；非空、线程安全。
     */
    private static EvidenceItem evidence(final String name, final Path path, final String marker) {
        return new EvidenceItem(name, path, marker);
    }

    /**
     * 判断命令行是否包含指定 flag。
     *
     * @param args 命令行参数；数组可为空。
     * @param flags 候选 flag；数组非空。
     * @return 包含任一 flag 时返回 true。
     */
    private static boolean hasFlag(final String[] args, final String... flags) {
        for (String arg : args) {
            for (String flag : flags) {
                if (flag.equals(arg)) {
                    return true;
                }
            }
        }
        return false;
    }

    /**
     * 获取命令行选项值。
     *
     * @param args 命令行参数；数组可为空。
     * @param options 候选选项；数组非空。
     * @return 选项值；不存在时返回 null。
     */
    private static String optionValue(final String[] args, final String... options) {
        for (int i = 0; i < args.length - 1; i++) {
            for (String option : options) {
                if (option.equals(args[i])) {
                    return args[i + 1];
                }
            }
        }
        return null;
    }

    /**
     * 打印帮助信息。
     */
    private static void printHelp() {
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroGoalCompletionAudit.java");
        System.out.println("  java scripts/ZeroGoalCompletionAudit.java --listRequirements");
        System.out.println("  java scripts/ZeroGoalCompletionAudit.java --describeRequirement production-runtime");
        System.out.println("  java scripts/ZeroGoalCompletionAudit.java --help");
        System.out.println();
        System.out.println("This tool is read-only and does not prove the long-term goal is complete.");
    }

    /**
     * 目标完成状态。
     */
    private enum CompletionState {
        /**
         * 当前证据足以证明该子要求完成。
         */
        PROVEN("proven", true),

        /**
         * 当前证据证明可用原型或局部闭环，但不足以证明最终生产能力。
         */
        PARTIAL("partial", false),

        /**
         * 当前证据只是契约草案。
         */
        DRAFT("draft", false),

        /**
         * 当前证据只是计划或前置材料。
         */
        PLANNED("planned", false),

        /**
         * 当前证据已到高风险确认门口，必须等待用户确认后才能继续。
         */
        CONFIRMATION_GATED("confirmation-gated", false),

        /**
         * 当前证据缺失。
         */
        MISSING("missing", false);

        /**
         * 输出标签。
         */
        private final String label;

        /**
         * 是否可计入目标完成。
         */
        private final boolean completed;

        CompletionState(final String label, final boolean completed) {
            this.label = label;
            this.completed = completed;
        }

        /**
         * 获取输出标签。
         *
         * @return 标签；非空。
         */
        private String label() {
            return label;
        }

        /**
         * 判断是否完成。
         *
         * @return 完成时返回 true。
         */
        private boolean completed() {
            return completed;
        }
    }

    /**
     * 检查行状态。
     */
    private enum CheckStatus {
        /**
         * 检查通过。
         */
        PASS,

        /**
         * 检查失败。
         */
        FAIL;

        /**
         * 获取输出标签。
         *
         * @return 标签；非空。
         */
        private String label() {
            return name().toUpperCase(Locale.ROOT);
        }
    }

    /**
     * 目标要求。
     *
     * @param id 要求 id；非空。
     * @param title 要求标题；非空。
     * @param state 当前完成状态；非空。
     * @param currentReality 当前实际情况；非空。
     * @param completionProof 完成证明口径；非空。
     * @param evidence 证据集合；不可变、有序、非空、线程安全。
     * @param remainingGaps 剩余缺口；不可变、有序、可能为空、线程安全。
     * @param lowRiskNext 低风险下一步命令；不可变、有序、可能为空、线程安全。
     * @param confirmationNext 高风险确认命令；不可变、有序、可能为空、线程安全。
     */
    private record GoalRequirement(
            String id,
            String title,
            CompletionState state,
            String currentReality,
            String completionProof,
            List<EvidenceItem> evidence,
            List<String> remainingGaps,
            List<String> lowRiskNext,
            List<String> confirmationNext) {
    }

    /**
     * 证据项。
     *
     * @param name 证据名称；非空。
     * @param path 本地路径；非空。
     * @param marker 必需文本 marker；空字符串表示只检查路径。
     */
    private record EvidenceItem(String name, Path path, String marker) {
    }

    /**
     * 证据检查结果。
     *
     * @param item 证据项；非空。
     * @param pathFound 路径是否存在。
     * @param markerFound marker 是否存在。
     */
    private record EvidenceResult(EvidenceItem item, boolean pathFound, boolean markerFound) {

        /**
         * 判断证据是否通过。
         *
         * @return 路径存在且 marker 存在时返回 true。
         */
        private boolean passed() {
            return pathFound && markerFound;
        }
    }

    /**
     * 目标要求检查结果。
     *
     * @param requirement 目标要求；非空。
     * @param evidence 证据结果；可变、有序、可能为空、非线程安全。
     */
    private record RequirementResult(GoalRequirement requirement, List<EvidenceResult> evidence) {

        /**
         * 统计通过的证据数量。
         *
         * @return 通过数量；非负。
         */
        private long passedEvidenceCount() {
            return evidence.stream().filter(EvidenceResult::passed).count();
        }

        /**
         * 判断该要求是否在配置状态和实际证据上都已完成。
         *
         * @return 状态允许完成且全部证据通过时返回 true。
         */
        private boolean completed() {
            return requirement.state().completed() && !hasErrors();
        }

        /**
         * 判断该要求是否有证据错误。
         *
         * @return 存在未通过证据时返回 true。
         */
        private boolean hasErrors() {
            return evidence.stream().anyMatch(result -> !result.passed());
        }
    }

    /**
     * 基础检查行。
     *
     * @param status 状态；非空。
     * @param name 检查名称；非空。
     * @param message 检查消息；非空。
     */
    private record CheckLine(CheckStatus status, String name, String message) {
    }

    /**
     * 完成度报告。
     */
    private static final class CompletionReport {

        /**
         * 基础检查行。
         */
        private final List<CheckLine> checks = new ArrayList<>();

        /**
         * 目标要求结果。
         */
        private final List<RequirementResult> requirements = new ArrayList<>();

        /**
         * 记录通过检查。
         *
         * @param name 检查名称；非空。
         * @param message 检查消息；非空。
         */
        private void pass(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.PASS, name, message));
        }

        /**
         * 记录失败检查。
         *
         * @param name 检查名称；非空。
         * @param message 检查消息；非空。
         */
        private void fail(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.FAIL, name, message));
        }

        /**
         * 添加目标要求检查结果。
         *
         * @param requirement 目标要求；非空。
         * @param evidence 证据结果；可变、有序、可能为空、非线程安全。
         */
        private void add(final GoalRequirement requirement, final List<EvidenceResult> evidence) {
            requirements.add(new RequirementResult(requirement, evidence));
        }

        /**
         * 获取基础检查行。
         *
         * @return 检查集合；可变、有序、可能为空、非线程安全。
         */
        private List<CheckLine> checks() {
            return checks;
        }

        /**
         * 获取目标要求结果。
         *
         * @return 结果集合；可变、有序、可能为空、非线程安全。
         */
        private List<RequirementResult> requirements() {
            return requirements;
        }

        /**
         * 判断是否存在错误。
         *
         * @return 有失败检查或证据错误时返回 true。
         */
        private boolean hasErrors() {
            return checks.stream().anyMatch(line -> line.status() == CheckStatus.FAIL)
                    || requirements.stream().anyMatch(RequirementResult::hasErrors);
        }

        /**
         * 统计错误数量。
         *
         * @return 错误数量；非负。
         */
        private long errorCount() {
            long checkErrors = checks.stream().filter(line -> line.status() == CheckStatus.FAIL).count();
            long evidenceErrors = requirements.stream()
                    .flatMap(result -> result.evidence().stream())
                    .filter(result -> !result.passed())
                    .count();
            return checkErrors + evidenceErrors;
        }

        /**
         * 统计警告数量。
         *
         * @return 警告数量；当前固定为 0。
         */
        private int warningCount() {
            return 0;
        }
    }
}
