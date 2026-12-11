import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * zeroServer 正式实现切片只读选择工具。
 *
 * <p>该工具读取路线图、模块目录和生产安全确认包等本地材料，把后续正式实现前最适合作为
 * “第一刀”的高风险切片整理成可确认输出。它只读取仓库文件，不创建任务、不创建模块、
 * 不修改 POM、公共 API、协议、线程模型、RPC、存储、缓存、GM、日志字段或 ErrorCode。</p>
 *
 * @author zn
 */
public final class ZeroImplementationSliceSelector {

    /** 严格归档 profile 的唯一 canonical 状态块必须精确满足的状态。 */
    private static final Map<String, String> CANONICAL_ARCHIVE_STATE = Map.of(
            "status", "minimum-slice-implemented",
            "archiveAllowed", "true",
            "productionReady", "false",
            "longTermGoalComplete", "false");

    /** Production starter 主代码路径。 */
    private static final String PRODUCTION_MAIN = "zero-server-starter-production/src/main/java/group/zn/zero/starter/production/";

    /** Production starter 测试代码路径。 */
    private static final String PRODUCTION_TEST = "zero-server-starter-production/src/test/java/group/zn/zero/starter/production/";

    /**
     * 选择依据来源。
     */
    private static final List<SourcePath> SOURCES = List.of(
            new SourcePath("capability-roadmap-doc", Path.of("docs", "capability-roadmap.zh-CN.md"),
                    "m1-production-safety-foundation"),
            new SourcePath("capability-roadmap-script", Path.of("scripts", "ZeroCapabilityRoadmap.java"),
                    "m1-production-safety-foundation"),
            new SourcePath("production-safety-doc", Path.of("docs", "production-safety-confirmation.zh-CN.md"),
                    "production-network-governance"),
            new SourcePath("production-safety-script", Path.of("scripts", "ZeroProductionSafetyPacket.java"),
                    "production-network-governance"),
            new SourcePath("network-lifecycle-contract-doc", Path.of("docs",
                    "production-network-lifecycle-contract.zh-CN.md"),
                    "production-network-lifecycle-contract"),
            new SourcePath("observability-field-contract-doc", Path.of("docs",
                    "observability-minimum-field-contract.zh-CN.md"),
                    "observability-minimum-field-runtime"),
            new SourcePath("adapter-failfast-contract-doc", Path.of("docs",
                    "production-adapter-failfast-contract.zh-CN.md"),
                    "production-adapter-failfast-contract"),
            new SourcePath("gm-operation-context-contract-doc", Path.of("docs",
                    "gm-operation-context-contract.zh-CN.md"),
                    "gm-operation-context-contract"),
            new SourcePath("room-component-contract-doc", Path.of("docs", "reference", "room-component-minimum-contract.zh-CN.md"),
                    "room-component-minimum-contract"),
            new SourcePath("room-runtime-module", Path.of("zero-room", "pom.xml"),
                    "<artifactId>zero-room</artifactId>"),
            new SourcePath("room-focused-tests", Path.of("zero-room", "src", "test", "java", "group", "zn", "zero", "room",
                    "LocalRoomServiceTest.java"), "capacityAndDuplicateJoinAreSafe"),
            new SourcePath("room-game-example", Path.of("target", "scaffold-demand-regression", "verify-room-game", "README.md"),
                    "room-game=ok|mode=local|name=verify-room-game"),
            new SourcePath("room-capacity-marker", Path.of("zero-room", "src", "main", "java", "group", "zn", "zero", "room",
                    "LocalRoomService.java"), "capacity"),
            new SourcePath("aoi-state-sync-contract-doc", Path.of("docs",
                    "aoi-state-sync-minimum-contract.zh-CN.md"),
                    "aoi-state-sync-minimum-contract"),
            new SourcePath("aoi-runtime-module", Path.of("zero-aoi", "pom.xml"),
                    "<artifactId>zero-aoi</artifactId>"),
            new SourcePath("aoi-runtime", Path.of("zero-aoi", "src", "main", "java", "group", "zn", "zero", "aoi",
                    "InMemoryAoiIndex.java"), "Deterministic, single-owner in-memory AOI implementation"),
            new SourcePath("aoi-focused-tests", Path.of("zero-aoi", "src", "test", "java", "group", "zn", "zero", "aoi",
                    "InMemoryAoiIndexTest.java"), "visibilityEventsAreOrdered"),
            new SourcePath("state-sync-runtime-module", Path.of("zero-state-sync", "pom.xml"),
                    "<artifactId>zero-state-sync</artifactId>"),
            new SourcePath("state-sync-runtime", Path.of("zero-state-sync", "src", "main", "java", "group", "zn", "zero", "statesync",
                    "InMemoryStateSync.java"), "explicit resync result"),
            new SourcePath("state-sync-focused-tests", Path.of("examples", "aoi-state-sync", "src", "test", "java", "group", "zn", "zero", "examples",
                    "aoisync", "AoiStateSyncDemoTest.java"), "snapshotAndBaselineMismatchAreExplicit"),
            new SourcePath("aoi-state-sync-example", Path.of("examples", "aoi-state-sync", "src", "main", "java", "group", "zn", "zero", "examples",
                    "aoisync", "AoiStateSyncDemo.java"), "aoi-state-sync=ok|mode=local"),
            new SourcePath("aoi-capacity-marker", Path.of("examples", "aoi-state-sync", "src", "main", "java", "group", "zn", "zero", "examples",
                    "aoisync", "AoiStateSyncDemo.java"), "maxEntities"),
            new SourcePath("frame-sync-contract-doc", Path.of("docs",
                    "frame-sync-minimum-contract.zh-CN.md"),
                    "frame-sync-minimum-contract"),
            new SourcePath("frame-runtime-module", Path.of("zero-frame-sync", "pom.xml"),
                    "<artifactId>zero-frame-sync</artifactId>"),
            new SourcePath("frame-runtime", Path.of("zero-frame-sync", "src", "main", "java", "group", "zn", "zero", "framesync", "FrameMatchRuntime.java"),
                    "Bounded, single-lane frame runtime"),
            new SourcePath("frame-focused-tests", Path.of("zero-frame-sync", "src", "test", "java", "group", "zn", "zero", "framesync", "FrameMatchRuntimeTest.java"),
                    "frameClockAndOrderingAreAuthoritative"),
            new SourcePath("frame-example", Path.of("examples", "frame-sync", "src", "main", "java", "group", "zn", "zero", "examples", "framesync", "FrameSyncDemo.java"),
                    "frame-sync=ok|mode=local"),
            new SourcePath("frame-example-tests", Path.of("examples", "frame-sync", "src", "test", "java", "group", "zn", "zero", "examples", "framesync", "FrameSyncDemoTest.java"),
                    "broadcastOrderFollowsFrameNo"),
            new SourcePath("frame-capacity", Path.of("examples", "frame-sync", "src", "main", "java", "group", "zn", "zero", "examples", "framesync", "FrameSyncDemo.java"),
                    "maxPlayers"),
            new SourcePath("npc-tick-contract-doc", Path.of("docs",
                    "npc-tick-minimum-contract.zh-CN.md"),
                    "npc-tick-minimum-contract"),
            new SourcePath("npc-runtime-module", Path.of("zero-npc", "pom.xml"),
                    "<artifactId>zero-npc</artifactId>"),
            new SourcePath("npc-runtime", Path.of("zero-npc", "src", "main", "java", "group", "zn", "zero", "npc", "LocalNpcZone.java"),
                    "public TickResult tick"),
            new SourcePath("npc-focused-tests", Path.of("zero-npc", "src", "test", "java", "group", "zn", "zero", "npc", "NpcRuntimeTest.java"),
                    "tickBudgetLimitsProcessedNpcCount"),
            new SourcePath("npc-example", Path.of("examples", "npc-tick", "src", "main", "java", "group", "zn", "zero", "examples", "npctick", "NpcTickDemo.java"),
                    "npc-tick=ok|mode=local|ticks=2|steps=2|behavior=patrol|position=12,20|productionReady=false"),
            new SourcePath("npc-capacity", Path.of("docs", "reference", "npc-tick-minimum-contract.zh-CN.md"),
                    "maxNpcsPerZone"),
            new SourcePath("ranking-season-contract-doc", Path.of("docs",
                    "ranking-season-minimum-contract.zh-CN.md"),
                    "ranking-season-minimum-contract"),
            new SourcePath("ranking-runtime-module", Path.of("zero-ranking", "pom.xml"),
                    "<artifactId>zero-ranking</artifactId>"),
            new SourcePath("ranking-runtime", Path.of("zero-ranking", "src", "main", "java", "group", "zn", "zero", "ranking", "RankingService.java"),
                    "public interface RankingService"),
            new SourcePath("ranking-focused-tests", Path.of("zero-ranking", "src", "test", "java", "group", "zn", "zero", "ranking", "RankingServiceTest.java"),
                    "scoreMergeAndTieBreakAreDeterministic"),
            new SourcePath("ranking-example", Path.of("examples", "ranking-season", "src", "main", "java", "group", "zn", "zero", "examples", "rankingseason", "RankingSeasonApplication.java"),
                    "ranking-season=ok|mode=local"),
            new SourcePath("ranking-example-tests", Path.of("examples", "ranking-season", "src", "test", "java", "group", "zn", "zero", "examples", "rankingseason", "RankingSeasonApplicationTest.java"),
                    "rankingExampleCoversSettlementIdempotency"),
            new SourcePath("ranking-capacity", Path.of("docs", "reference", "ranking-season-minimum-contract.zh-CN.md"),
                    "productionReady=false"),
            new SourcePath("world-shard-contract-doc", Path.of("docs",
                    "world-shard-minimum-contract.zh-CN.md"),
                    "world-shard-minimum-contract"),
            new SourcePath("module-catalog-doc", Path.of("docs", "module-catalog.zh-CN.md"),
                    "zero-module-catalog=ok"),
            new SourcePath("module-catalog-script", Path.of("scripts", "ZeroModuleCatalog.java"),
                    "zero-module-catalog=ok"),
            new SourcePath("framework-readiness-script", Path.of("scripts", "ZeroFrameworkReadiness.java"),
                    "production-network-governance"),
            new SourcePath("module-map", Path.of("docs", "module-map.md"),
                    "zero-net"));

    /**
     * 候选首个实现切片。
     */
    private static final List<SliceProfile> SLICES = List.of(
            new SliceProfile(
                    "production-network-lifecycle-contract",
                    1,
                    "m1-production-safety-foundation",
                    "production-network-governance",
                    "生产网络生命周期最小契约",
                    "先为连接生命周期、握手、鉴权失败、心跳、限流和连接指标冻结最小契约与测试口径。",
                    "它位于正式玩法模块之前，能够为后续房间、场景、跨服和 GM 操作提供入口安全与容量兜底。",
                    List.of("zero-net", "zero-protocol", "zero-log", "zero-monitor",
                            "zero-server-starter-production", "examples/rpg-tcp-generated"),
                    List.of(
                            "只定义连接状态机、配置键、ErrorCode / 日志 / 指标最小字段和 focused test 场景。",
                            "保持 TCP generated 示例的 local/prototype 定位，不改变默认 local starter 行为。",
                            "优先输出设计文档和测试用例，再经确认进入最小实现。"),
                    List.of(
                            "不改变协议 frame 格式或协议 ID。",
                            "不引入真实账号鉴权实现。",
                            "不改变 Netty 线程模型和业务 Actor 归属。",
                            "不默认启用 production starter 或真实 Adapter。"),
                    List.of(
                            "`docs/production-network-lifecycle-contract.zh-CN.md` 契约草案。",
                            "连接生命周期 focused tests。",
                            "最小 ErrorCode、日志和指标字段清单。",
                            "README / quickstart / module-map / CHANGELOG 同步。"),
                    List.of(
                            "握手失败、鉴权失败、心跳超时、限流拒绝和连接关闭路径。",
                            "IO 线程不执行业务阻塞逻辑。",
                            "指标标签不引入高基数。",
                            "local 示例行为保持兼容。"),
                    List.of(
                            "握手、鉴权、心跳和限流属于协议与安全边界。",
                            "连接生命周期会影响客户端兼容、资源占用和故障恢复。",
                            "日志、ErrorCode 和指标字段一旦发布需要兼容维护。"),
                    List.of(
                            "已有 TCP generated 示例连接流程可能需要适配新状态机。",
                            "错误的限流或心跳默认值可能导致误踢或重连风暴。",
                            "指标标签设计不当可能导致高基数和性能问题。"),
                    List.of(
                            "方案 A：只补确认包和设计文档，不实现任何运行时代码。",
                            "方案 B：先冻结最小契约和 focused tests，再进入最小实现。",
                            "方案 C：直接实现完整生产连接治理。该方案不推荐，风险面过大。"),
                    List.of(
                            "是否允许新增连接生命周期、握手、心跳、限流相关公共 API 或配置键？",
                            "是否必须兼容当前 TCP generated 示例 frame 和 dispatcher 行为？",
                            "连接拒绝、鉴权失败、心跳超时和限流应绑定哪些 ErrorCode？",
                            "生产连接指标允许哪些标签，哪些标签必须禁止？",
                            "本轮是否只允许设计文档和 focused tests，不进入运行时实现？")),
            new SliceProfile(
                    "observability-minimum-field-runtime",
                    2,
                    "m1-production-safety-foundation",
                    "observability-production-standard",
                    "生产可观测性最小字段运行时",
                    "把已经建档的日志、审计、ErrorCode 和指标标签最小契约收敛为可运行时校验的统一基础。",
                    "生产网络最小切片已经完成；可观测性底座是继续 GM 安全、Adapter 硬化和玩法组件前的下一依赖。",
                    List.of("zero-log", "zero-monitor", "zero-server-starter",
                            "zero-server-starter-production", "zero-hot-update", "zero-logic", "zero-gm",
                            "zero-benchmarks"),
                    List.of(
                            "实现 OFRT-01～OFRT-12 focused tests 和统一运行时校验。",
                            "原位收敛 `zero-log`、`zero-monitor` 与 GM 审计公共模型，并适配全部现有调用方。",
                            "迁移 7 个现有 scaffold 模板，实际生成和编译模板产物。",
                            "提供无 Docker 的本地示例、可复制脚手架片段，以及 opt-in `zero-benchmarks` 的 Java 21 分配 / 延迟基线。"),
                    List.of(
                            "不引入 ThreadLocal 或 ScopedValue 隐式 Trace 上下文。",
                            "不实现生产文件或 Kafka 日志 sink。",
                            "不实现 Prometheus HTTP endpoint 或 Grafana 部署。",
                            "不实现 GM RBAC、IP 白名单或审批流。",
                            "不把 JMH 加入默认 reactor / quality，不设置 CI 阈值。",
                            "不宣称 production ready。"),
                    List.of(
                            "统一结构化日志、敏感字段策略与可观测性 ErrorCode。",
                            "声明式指标标签 schema、禁止标签 policy 与运行时拒绝。",
                            "构造前生成安全 attribution、不含原 context、raw 值、原身份 / target 和原异常 message 的 GM 审计事件。",
                            "四态 `GmBusinessCommitState` 与精确日志 / 指标 / GM ErrorCode。",
                            "`examples/observability-local` 和 `templates/observability-snippet`。",
                            "OFRT-01～OFRT-12、模板生成编译、opt-in JMH 性能基线与根级质量验证记录。"),
                    List.of(
                            "固定字段、集合不可变性和稳定单行格式化。",
                            "错误、失败审计和安全拒绝的 ErrorCode 绑定。",
                            "processor 前后双敏感门、确定性脱敏和原始对象不变。",
                            "指标标签 schema、同名冲突、高基数禁止项和 Prometheus 转义。",
                            "GM `ErrorCode + phase + GmBusinessCommitState` 语义和系统探针失败报告。",
                            "现有 observer、starter、示例和 7 个模板统一接入。"),
                    List.of(
                            "日志字段、审计字段和 ErrorCode 结构属于公共契约。",
                            "指标标签不当会造成性能和监控成本风险。",
                            "GM 审计明文、原 context 留存与错误提交状态会形成安全和重复执行风险。",
                            "JMH profile 污染默认构建或前后 harness 不可比会形成虚假性能证据。",
                            "TraceId 断链会削弱生产排障价值。"),
                    List.of(
                            "日志消费、告警、审计和数据中台可能依赖字段名称。",
                            "过早冻结字段可能增加后续迁移成本。",
                            "指标标签过多可能影响性能和存储。"),
                    List.of(
                            "方案 O1：原位收敛统一公共模型，推荐。",
                            "方案 O2：新增平行模型，会形成双轨维护，不推荐。",
                            "方案 O3：只做文档和静态检查，无法阻止运行时误用，不推荐。"),
                    List.of(
                            "是否确认方案 O1 与 active 任务 REQUIREMENTS 第 11 节 1～10 默认边界？",
                            "是否允许另建 `codex/observability-minimum-field-runtime` 分支实施？",
                            "是否确认 GM 事件构造前生成 operator / source / approval / target 安全引用，移除原 context 与 raw 值，并用四态 GmBusinessCommitState 替代裸 businessCommitted boolean？",
                            "是否允许新增仅由 `-Pbenchmarks` 启用的通用 `zero-benchmarks` 叶子模块、JMH 1.37 和四个 observability benchmark，且不设置 CI 阈值？",
                            "是否同意旧 S4C-02 等本切片完成后重新基线，期间不并行实施？")),
            new SliceProfile(
                    "production-adapter-failfast-contract",
                    3,
                    "m1-production-safety-foundation",
                    "production-adapter-hardening",
                    "Production Adapter 缺配置 fail-fast 契约",
                    "先冻结真实 Kafka、MongoDB、Redis、PostgreSQL、Nacos 显式 opt-in、缺配置和诊断脱敏口径。",
                    "它能保护 local 默认体验，同时让 production starter 的失败面可预测。",
                    List.of("zero-server-starter-production", "zero-rpc-kafka", "zero-data-mongo",
                            "zero-data-redis", "zero-data-postgresql", "zero-discovery-nacos"),
                    List.of(
                            "只定义配置键、缺配置 fail-fast、健康检查和脱敏诊断规则。",
                            "保留 local 默认无外部依赖。",
                            "external-tests 和 Docker 仅作为后续显式验证入口。"),
                    List.of(
                            "不默认启动真实 Adapter。",
                            "不写入任何用户名、密码、token 或连接串。",
                            "不修改 Docker Desktop 内部存储位置。",
                            "不改变业务 Repository / Cache 公共语义。"),
                    List.of(
                            "`docs/production-adapter-failfast-contract.zh-CN.md` fail-fast 契约草案。",
                            "缺配置 / 连接失败 / 健康失败 focused tests。",
                            "脱敏诊断样例。",
                            "本地 Docker 使用说明引用 AGENTS.md 路径约束。"),
                    List.of(
                            "缺配置必须 fail-fast。",
                            "诊断输出不得泄露敏感信息。",
                            "local starter 不依赖外部组件。",
                            "外部组件验证路径记录清理方式。"),
                    List.of(
                            "真实 Adapter 装配会改变启动失败面。",
                            "配置键一旦发布会成为兼容面。",
                            "诊断脱敏错误会造成安全风险。"),
                    List.of(
                            "production starter 可能因新校验提前失败。",
                            "配置键变更可能破坏已有本地脚本。",
                            "external-tests 如果进入默认流程会增加开发成本。"),
                    List.of(
                            "方案 A：继续保持 adapter limited，只补确认包。",
                            "方案 B：先冻结配置和 fail-fast 契约，再补 focused tests。",
                            "方案 C：直接扩大 production starter 默认行为。该方案不推荐。"),
                    List.of(
                            "m1 首批必须覆盖哪些 Adapter？",
                            "缺配置、连接失败、健康失败分别如何 fail-fast？",
                            "哪些诊断字段必须脱敏或禁止输出？",
                            "Docker 验证是否进入 CI，还是仅保留本地 external-tests？",
                            "是否继续保持 local starter 默认无外部依赖？")),
            new SliceProfile(
                    "gm-operation-context-contract",
                    4,
                    "m1-production-safety-foundation",
                    "gm-security-operations",
                    "GM 操作上下文与审计契约",
                    "先冻结 GM 操作上下文、dry-run / execute 语义、审计事件和安全日志最小字段。",
                    "它能减少后续 REST/RPC GM API、RBAC、IP 白名单和审批流实现时的权限歧义。",
                    List.of("zero-gm", "zero-log", "zero-monitor", "zero-rpc",
                            "zero-server-starter-production"),
                    List.of(
                            "只定义操作上下文、审计事件、dry-run / execute 语义和失败策略。",
                            "先不暴露完整 Web 后台。",
                            "RBAC、IP 白名单和审批流只做确认问题，不直接实现。"),
                    List.of(
                            "不实现完整 REST 后台。",
                            "不引入真实账号和组织权限模型。",
                            "不绕过审计日志。",
                            "不改变 GM DSL 现有 prototype 边界。"),
                    List.of(
                            "`docs/gm-operation-context-contract.zh-CN.md` 操作上下文契约草案。",
                            "dry-run / execute 语义文档。",
                            "审计事件和安全日志字段清单。",
                            "权限拒绝和审计失败 focused tests。"),
                    List.of(
                            "dry-run 不产生数据变更。",
                            "高危操作审计失败时的阻断策略。",
                            "权限拒绝必须有 ErrorCode 和安全日志。",
                            "审计字段脱敏。"),
                    List.of(
                            "GM、RBAC、IP 白名单和审批流属于权限系统高风险边界。",
                            "审计失败处理会影响安全与可用性。",
                            "dry-run 语义不清会导致误操作。"),
                    List.of(
                            "错误的默认权限可能导致越权。",
                            "审计字段变化可能破坏后台和合规链路。",
                            "dry-run 和 execute 混淆可能造成真实数据变更。"),
                    List.of(
                            "方案 A：保持当前 GM DSL prototype。",
                            "方案 B：先冻结操作上下文和审计契约，再设计入口协议。",
                            "方案 C：直接实现完整 GM REST/RPC。该方案需要安全策略确认。"),
                    List.of(
                            "GM 首批入口是 REST、Kafka RPC，还是二者都需要？",
                            "RBAC 的角色、资源、动作和数据范围如何建模？",
                            "审计失败是否必须阻断正式执行？",
                            "dry-run 失败是否必须 fail-fast？",
                            "哪些字段必须脱敏？")),
            new SliceProfile(
                    "room-component-minimum-contract",
                    5,
                    "m2-gameplay-components-wave",
                    "room-matchmaking",
                    "房间组件最小正式契约",
                    "在生产安全基础之后，先冻结房间生命周期、成员状态、广播顺序和结算幂等的最小契约；当前 zero-room 本地切片已实现并保留有限边界。",
                    "zero-room、focused tests、room-game 示例和容量 marker 已形成可审计的本地证据链，但不证明生产就绪。",
                    List.of("zero-room", "zero-matchmaking", "zero-game", "zero-actor", "zero-net", "zero-rpc",
                            "zero-log", "zero-monitor"),
                    List.of(
                            "先做设计文档、候选模块边界和 focused test 计划。",
                            "只定义最小 RoomService / MatchmakingService 契约。",
                            "保持现有 room scaffold 仍可作为 local/prototype 使用。"),
                    List.of(
                            "不一次性实现跨服房间。",
                            "不引入复杂匹配算法。",
                            "不改变现有 Actor 线程模型。",
                            "不承诺生产容量。"),
                    List.of(
                            "`docs/room-component-minimum-contract.zh-CN.md` 房间组件最小契约草案。",
                            "房间生命周期设计。",
                            "候选模块边界和依赖方向说明。",
                            "广播顺序、断线恢复和结算幂等 focused tests。",
                            "`docs/module-map.md` 更新草案。"),
                    List.of(
                            "创建 / 加入 / 准备 / 开始 / 结算状态流转。",
                            "断线和房主迁移边界。",
                            "广播顺序与重复结算保护。",
                            "跨 Actor 调用必须走消息。"),
                    List.of(
                            "房间公共 API 会成为业务依赖面。",
                            "广播和结算语义会影响协议、RPC 和 Actor 路由。",
                            "新增模块和依赖方向必须更新 module-map。"),
                    List.of(
                            "房间模板可能需要适配正式 API。",
                            "错误的结算幂等策略可能重复发奖。",
                            "跨服路由语义不清可能导致状态不一致。"),
                    List.of(
                            "方案 A：继续只提供 room scaffold。",
                            "方案 B：先设计正式契约和 focused tests，再创建候选模块。",
                            "方案 C：直接实现完整房间和匹配系统。该方案范围过大。"),
                    List.of(
                            "是否允许创建 `zero-room` 和 `zero-matchmaking` 候选模块？",
                            "房间生命周期和成员状态是否需要先冻结？",
                            "广播顺序、断线恢复和结算幂等如何定义？",
                            "跨服房间是否进入第一批范围？",
                            "是否需要同步更新 `docs/module-map.md`？")),
            new SliceProfile(
                    "aoi-state-sync-minimum-contract",
                    6,
                    "m2-gameplay-components-wave",
                    "aoi-state-sync",
                    "AOI / 状态同步最小正式契约",
                    "zero-room 与 AOI / 状态同步已形成可审计的本地正式最小切片；生产就绪仍为 false。",
                    "AOI、状态同步 runtime、focused tests、example 和 capacity marker 已形成局部证据链，但 formal gameplay 仍 partial。",
                    List.of("zero-aoi", "zero-state-sync", "zero-scene", "zero-game", "zero-actor", "zero-net",
                            "zero-rpc", "zero-log", "zero-monitor"),
                    List.of(
                            "先做设计文档、候选模块边界和 focused test 计划。",
                            "只定义 AOI、Interest、Snapshot、Delta 和广播背压的最小契约。",
                            "保持现有 scene-sync scaffold 仍可作为 local/prototype 使用。"),
                    List.of(
                            "不一次性实现跨服迁移。",
                            "不冻结具体空间索引实现。",
                            "不改变现有 Actor 线程模型。",
                            "不承诺生产容量、同步频率或带宽 SLA。"),
                    List.of(
                            "`docs/aoi-state-sync-minimum-contract.zh-CN.md` AOI / 状态同步最小契约草案。",
                            "AOI、兴趣管理、snapshot / delta 和可见性事件设计。",
                            "候选模块边界和依赖方向说明。",
                            "可见性、广播背压、状态版本和跨服迁移 focused tests。",
                            "`docs/module-map.md` 更新草案。"),
                    List.of(
                            "进入 / 移动 / 离开后的可见性变化。",
                            "同一观察者 syncSeq 单调递增。",
                            "delta 缺基线时拒绝或触发 snapshot。",
                            "跨 Actor 调用必须走消息。",
                            "指标标签不引入高基数实体标识。"),
                    List.of(
                            "AOI / state-sync 公共 API 会成为场景类业务依赖面。",
                            "snapshot / delta 语义会影响协议、客户端兼容和带宽预算。",
                            "跨服迁移会影响 RPC、发现、Actor 路由和状态一致性。",
                            "新增模块和依赖方向必须更新 module-map。"),
                    List.of(
                            "scene-sync 模板可能需要适配正式 API。",
                            "错误的 delta 基线策略可能导致客户端状态漂移。",
                            "广播背压语义不清可能导致队列积压或关键状态丢失。",
                            "跨服迁移 fencing 不清可能导致双 owner 或状态丢失。"),
                    List.of(
                            "方案 A：继续只提供 scene-sync scaffold。",
                            "方案 B：先设计正式契约和 focused tests，再创建候选模块。",
                            "方案 C：直接实现完整 AOI、状态同步和跨服迁移系统。该方案范围过大。"),
                    List.of(
                            "是否允许创建 `zero-aoi` 和 `zero-state-sync` 候选模块？",
                            "首批 AOI 是只冻结抽象，还是选择固定网格实现？",
                            "snapshot / delta、广播顺序和背压如何定义？",
                            "跨服迁移是否进入第一批范围？",
                            "是否需要同步更新 `docs/module-map.md`？")),
            new SliceProfile(
                    "frame-sync-minimum-contract",
                    7,
                    "m2-gameplay-components-wave",
                    "frame-sync",
                    "帧同步最小正式契约",
                    "在 room 和 AOI 草案之后，先冻结固定帧时钟、输入收集、补帧、回滚边界和广播顺序的最小契约。",
                    "帧同步是对战、动作和 lockstep 类型游戏的关键底座，适合作为第三个 gameplay 组件草案。",
                    List.of("zero-frame-sync", "zero-room", "zero-game", "zero-actor", "zero-protocol",
                            "zero-net", "zero-rpc", "zero-log", "zero-monitor"),
                    List.of(
                            "先做设计文档、候选模块边界和 focused test 计划。",
                            "只定义固定帧时钟、输入模型、帧推进、snapshot 和广播背压的最小契约。",
                            "保持现有 frame-sync scaffold 仍可作为 local/prototype 使用。"),
                    List.of(
                            "不实现 rollback 系统。",
                            "不冻结具体传输协议或可靠广播实现。",
                            "不改变现有 Actor 线程模型。",
                            "不承诺生产 tick rate、延迟、带宽、容量或 SLA。"),
                    List.of(
                            "`docs/frame-sync-minimum-contract.zh-CN.md` 帧同步最小契约草案。",
                            "固定帧时钟、输入收集、补帧、回滚边界和广播顺序设计。",
                            "候选模块边界和依赖方向说明。",
                            "输入幂等、迟到输入、广播顺序、snapshot 和指标标签 focused tests。",
                            "`docs/module-map.md` 更新草案。"),
                    List.of(
                            "服务端 frameNo 单调推进。",
                            "同一玩家 inputSeq 幂等。",
                            "迟到输入按策略拒绝或标记。",
                            "同一 match 内广播按 frameNo 有序。",
                            "指标标签不引入高基数 matchId 或 uid。"),
                    List.of(
                            "frame-sync 公共 API 会成为对战类业务和客户端依赖面。",
                            "帧协议、输入排序、补帧和回滚语义会影响客户端兼容、反作弊和带宽预算。",
                            "tick 调度和广播背压会影响 Actor 队列、线程归属和核心性能。",
                            "新增模块和依赖方向必须更新 module-map。"),
                    List.of(
                            "frame-sync 模板可能需要适配正式 API。",
                            "错误的 tick rate 或 missing-input 默认策略可能导致比赛不同步。",
                            "补帧、回滚或观战模型不清可能导致状态重放不一致。",
                            "广播背压不足可能拖垮 match actor 或产生队列积压。"),
                    List.of(
                            "方案 A：继续只提供 frame-sync scaffold。",
                            "方案 B：先设计正式契约和 focused tests，再创建候选模块。",
                            "方案 C：直接实现完整帧同步、回滚、观战和反作弊系统。该方案范围过大。"),
                    List.of(
                            "是否允许创建 `zero-frame-sync` 候选模块？",
                            "首批是否只冻结抽象契约，还是包含最小固定帧时钟实现？",
                            "输入延迟窗口、补帧窗口和回滚窗口如何定义？",
                            "广播可靠性、观战和反作弊是否进入第一批范围？",
                            "是否需要同步更新 `docs/module-map.md`？")),
            new SliceProfile(
                    "npc-tick-minimum-contract",
                    8,
                    "m2-gameplay-components-wave",
                    "npc-tick-ai",
                    "NPC tick 最小正式契约",
                    "在帧同步草案之后，先冻结 NPC 生命周期、zone tick、行为状态、tick 预算、背压和降级的最小契约。",
                    "NPC tick 是 RPG、开放世界、怪物 AI、活动怪和动态世界运转的通用底座，适合作为第四个 gameplay 组件草案。",
                    List.of("zero-npc", "zero-tick", "zero-scene", "zero-game", "zero-actor", "zero-event",
                            "zero-hot-update", "zero-log", "zero-monitor"),
                    List.of(
                            "先做设计文档、候选模块边界和 focused test 计划。",
                            "只定义 NPC 生命周期、zone tick、行为状态、tick 预算、背压和降级的最小契约。",
                            "保持现有 npc-tick scaffold 仍可作为 local/prototype 使用。"),
                    List.of(
                            "不实现行为树引擎。",
                            "不实现寻路、战斗 AI 或感知系统。",
                            "不改变现有 Actor 线程模型或线程池管理。",
                            "不承诺生产 NPC 数量、tick rate、CPU 预算、延迟或 SLA。"),
                    List.of(
                            "`docs/npc-tick-minimum-contract.zh-CN.md` NPC tick 最小契约草案。",
                            "NPC 生命周期、zone tick、行为状态、tick 预算、背压和降级设计。",
                            "候选模块边界和依赖方向说明。",
                            "生命周期、tick 预算、adapter 超时、降级和指标标签 focused tests。",
                            "`docs/module-map.md` 更新草案。"),
                    List.of(
                            "NPC 生命周期状态流转合法。",
                            "已移除 NPC 不再参与 tick。",
                            "zone tick 在归属 Actor 串行执行。",
                            "超预算 tick 记录降级或跳帧。",
                            "指标标签不引入高基数 npcId。"),
                    List.of(
                            "NPC / tick 公共 API 会成为 RPG、开放世界和 AI 业务依赖面。",
                            "tick 调度、预算、背压和降级语义会影响 Actor 队列、线程归属和核心性能。",
                            "行为 adapter、寻路、战斗 AI 和热更边界会影响插件化、安全和业务隔离。",
                            "新增模块和依赖方向必须更新 module-map。"),
                    List.of(
                            "npc-tick 模板可能需要适配正式 API。",
                            "错误的 tick rate 或预算默认值可能导致 CPU 抖动、队列积压或状态延迟。",
                            "adapter 超时或异常隔离不清可能阻断整个 zone tick。",
                            "行为热更边界不清可能造成不可控脚本执行风险。"),
                    List.of(
                            "方案 A：继续只提供 npc-tick scaffold。",
                            "方案 B：先设计正式契约和 focused tests，再创建候选模块。",
                            "方案 C：直接实现完整 NPC、tick、行为树、寻路和战斗 AI 系统。该方案范围过大。"),
                    List.of(
                            "是否允许创建 `zero-npc` 和 `zero-tick` 候选模块？",
                            "首批是否只冻结抽象契约，还是包含最小 tick scheduler 实现？",
                            "NPC 生命周期、zone 归属和 tick 预算如何定义？",
                            "行为树、状态机、寻路、战斗 AI 和热更 adapter 哪些进入第一批范围？",
                            "是否需要同步更新 `docs/module-map.md`？")),
            new SliceProfile(
                    "ranking-season-minimum-contract",
                    9,
                    "m2-gameplay-components-wave",
                    "ranking-season",
                    "排行榜 / 赛季最小正式契约",
                    "在 NPC tick 草案之后，先冻结榜单模型、赛季生命周期、积分提交、查询、结算奖励和幂等的最小契约。",
                    "排行榜 / 赛季是活动、竞技、运营和长期留存系统的通用底座，适合作为第五个 gameplay 组件草案。",
                    List.of("zero-ranking", "zero-season", "zero-cache", "zero-data", "zero-data-redis",
                            "zero-game", "zero-actor", "zero-gm", "zero-log", "zero-monitor"),
                    List.of(
                            "先做设计文档、候选模块边界和 focused test 计划。",
                            "只定义榜单模型、赛季状态、积分提交、查询、结算奖励和幂等的最小契约。",
                            "保持现有 ranking-season scaffold 仍可作为 local/prototype 使用。"),
                    List.of(
                            "不实现 Redis sorted set adapter 运行时逻辑。",
                            "不实现跨服榜、奖励发放、赛季归档或补偿任务。",
                            "不改变 Repository / Cache 公共语义或数据格式。",
                            "不承诺生产榜单容量、热 key 处理能力、查询延迟或 SLA。"),
                    List.of(
                            "`docs/ranking-season-minimum-contract.zh-CN.md` 排行榜 / 赛季最小契约草案。",
                            "排行榜模型、赛季生命周期、积分提交、查询、结算奖励和幂等设计。",
                            "候选模块边界和依赖方向说明。",
                            "分数合并、同分排序、赛季切换、结算幂等和指标标签 focused tests。",
                            "`docs/module-map.md` 更新草案。"),
                    List.of(
                            "关闭或结算中的赛季拒绝提交。",
                            "分数合并模式必须显式。",
                            "Top 查询有序且限制 limit。",
                            "赛季切换和结算奖励幂等。",
                            "指标标签不引入高基数 rankingId 或 uid。"),
                    List.of(
                            "排行榜 / 赛季公共 API 会成为活动、竞技和运营业务依赖面。",
                            "Redis key、缓存策略、存储格式和赛季状态机会影响数据兼容和降级策略。",
                            "奖励结算、GM 调分和补偿会影响玩家资产安全、审计和幂等。",
                            "新增模块和依赖方向必须更新 module-map。"),
                    List.of(
                            "ranking-season 模板可能需要适配正式 API。",
                            "错误的 score 合并或 tie-break 语义可能破坏客户端排名预期。",
                            "Redis key 或缓存失效策略不清可能导致热 key、脏读或数据漂移。",
                            "结算幂等不清可能导致重复发奖、漏发或补偿困难。"),
                    List.of(
                            "方案 A：继续只提供 ranking-season scaffold。",
                            "方案 B：先设计正式契约和 focused tests，再创建候选模块。",
                            "方案 C：直接实现完整排行榜、赛季、跨服榜和奖励结算系统。该方案范围过大。"),
                    List.of(
                            "是否允许创建 `zero-ranking` 和 `zero-season` 候选模块？",
                            "首批是否只冻结抽象契约，还是包含最小内存 / Redis sorted set 实现？",
                            "score 合并模式、tie-break、查询 limit 和玩家缺榜语义如何定义？",
                            "赛季切换、榜单快照、奖励结算和幂等补偿如何定义？",
                            "是否需要同步更新 `docs/module-map.md`？")),
            new SliceProfile(
                    "world-shard-minimum-contract",
                    10,
                    "m2-gameplay-components-wave",
                    "world-shard",
                    "开放世界 / 分片迁移最小正式契约",
                    "在排行榜 / 赛季草案之后，先冻结世界模型、分片模型、实体归属、迁移状态机和状态交接的最小契约。",
                    "开放世界 / 分片迁移是 MMO、开放世界、跨服场景和动态世界运转的高复杂度底座，适合作为第六个 gameplay 组件草案。",
                    List.of("zero-world", "zero-shard", "zero-scene", "zero-game", "zero-actor", "zero-rpc",
                            "zero-discovery-nacos", "zero-data", "zero-cache", "zero-log", "zero-monitor"),
                    List.of(
                            "先做设计文档、候选模块边界和 focused test 计划。",
                            "只定义 world、shard、entity ownership、migration handoff、route epoch 和 focused tests。",
                            "保持现有 world-shard scaffold 仍可作为 local/prototype 使用。"),
                    List.of(
                            "不实现跨进程迁移运行时逻辑。",
                            "不实现可靠状态交接、跨服广播、AOI 拼接或一致性协议。",
                            "不改变 Actor、RPC、Repository、Cache 或服务发现公共语义。",
                            "不承诺开放世界容量、迁移延迟、广播一致性或长稳 SLA。"),
                    List.of(
                            "`docs/world-shard-minimum-contract.zh-CN.md` 开放世界 / 分片迁移最小契约草案。",
                            "世界模型、分片模型、实体归属和迁移状态机设计。",
                            "候选模块边界和依赖方向说明。",
                            "source lock、target commit、route epoch、migrationId 幂等和高基数指标 focused tests。",
                            "`docs/module-map.md` 更新草案。"),
                    List.of(
                            "实体同一时刻只有一个 owner shard。",
                            "源 shard lock 后拒绝旧移动。",
                            "目标 shard 拒绝过期 route epoch。",
                            "迁移按 migrationId 幂等。",
                            "指标标签不引入 entityId、migrationId 或 traceId。"),
                    List.of(
                            "开放世界 / 分片公共 API 会成为场景、NPC、AOI、跨服和运营业务依赖面。",
                            "迁移状态机、route epoch、状态快照和路由缓存会影响一致性、恢复和数据兼容。",
                            "跨服广播、AOI 拼接和 GM 强制迁移会影响协议、安全、审计和容量。",
                            "新增模块和依赖方向必须更新 module-map。"),
                    List.of(
                            "world-shard 模板可能需要适配正式 API。",
                            "错误的 owner shard 或 route epoch 语义可能导致实体丢失、重复归属或状态回退。",
                            "迁移超时和恢复语义不清可能导致源 shard 与目标 shard 状态分裂。",
                            "跨 shard 广播顺序不清可能导致客户端可见性错乱。"),
                    List.of(
                            "方案 A：继续只提供 world-shard scaffold。",
                            "方案 B：先设计正式契约和 focused tests，再创建候选模块。",
                            "方案 C：直接实现完整开放世界分片、迁移、AOI 拼接和一致性系统。该方案范围过大。"),
                    List.of(
                            "是否允许创建 `zero-world` 和 `zero-shard` 候选模块？",
                            "首批是否只冻结抽象契约，还是包含最小单实体迁移实现？",
                            "World / Shard / Entity 归属模型、route epoch 和 migrationId 如何定义？",
                            "源 shard lock、target commit、source release 和失败恢复如何定义？",
                            "是否需要同步更新 `docs/module-map.md`？")),
            new SliceProfile(
                    "performance-evidence-first-track",
                    11,
                    "m3-performance-evidence",
                    "performance-baseline",
                    "关键路径性能证据首批 track",
                    "先选择协议编解码或 Actor 调度作为首个性能证据 track，冻结 JMH / smoke / 压测口径。",
                    "性能证据能防止后续网络、RPC、缓存和场景同步能力在没有基线的情况下膨胀。",
                    List.of("zero-core", "zero-protocol", "zero-actor", "zero-net", "zero-rpc", "zero-data",
                            "zero-cache"),
                    List.of(
                            "只定义第一个性能 track 的指标、命令、样本和验收口径。",
                            "优先选择稳定且局部的协议编解码或 Actor 调度。",
                            "暂不把阈值加入默认 CI 门禁。"),
                    List.of(
                            "不承诺生产容量。",
                            "不调整线程池、队列或背压策略。",
                            "不把 JMH 阈值直接设为发布阻断。",
                            "不启动外部组件压测。"),
                    List.of(
                            "首个性能 track 设计。",
                            "JMH 或 smoke 命令草案。",
                            "对象分配、延迟、吞吐和队列积压指标说明。",
                            "CI 是否纳入的确认记录。"),
                    List.of(
                            "协议编解码分配和吞吐。",
                            "Actor lane 投递延迟和队列积压。",
                            "阈值不稳定时不能误阻断开发。",
                            "测试输入和机器环境记录清晰。"),
                    List.of(
                            "性能阈值会影响开发和发布门禁。",
                            "线程与队列策略属于高风险核心路径。",
                            "错误压测口径会误导容量规划。"),
                    List.of(
                            "不稳定阈值可能造成误报。",
                            "错误 workload 可能掩盖真实瓶颈。",
                            "把压测接入默认 CI 会拉长反馈时间。"),
                    List.of(
                            "方案 A：继续只审计性能证据缺口。",
                            "方案 B：先冻结一个局部 track 的命令和样本，再补实现。",
                            "方案 C：一次性补齐所有性能基线。该方案不推荐。"),
                    List.of(
                            "首个性能 track 选择 protocol-codec 还是 actor-scheduler？",
                            "是否允许新增 JMH 模块或脚本？",
                            "哪些指标进入首批验收？",
                            "阈值是否进入 CI，还是先只作为报告？",
                             "测试机器、样本和运行时参数如何记录？")));

    /**
     * 已进入实现或归档收口阶段的切片完成证据。
     *
     * <p>该列表只登记已经实现且必须由归档收口证明的切片。只有严格归档状态、运行时代码和
     * focused test 三项证据全部匹配时，选择器才允许跳过；严格归档 profile 还要求 active 目录消失，
     * 任一证据缺失或状态冲突都阻断推荐，避免归档不完整时提前推荐后续高风险切片。</p>
     */
    private static final List<SliceCompletionProfile> COMPLETION_PROFILES = List.of(
            new SliceCompletionProfile(
                    "production-network-lifecycle-contract",
                    List.of(
                            evidence("network-archive",
                                    "tasks/archive/20260727-production-network-lifecycle-minimum-slice/VERIFY.md", "minimum-slice-implemented"),
                            evidence("network-runtime",
                                    "zero-net/src/main/java/group/zn/zero/net/lifecycle/ProductionNetworkLifecycle.java",
                                    "public final class ProductionNetworkLifecycle"),
                            evidence("network-focused-test",
                                    "zero-net/src/test/java/group/zn/zero/net/netty/ProductionNetworkLifecycleFocusedTest.java", "PNFT-10"))),
            strictArchivedCompletion(
                    "observability-minimum-field-runtime", "20260727-observability-minimum-field-runtime", false,
                    evidence("observability-runtime", "zero-log/src/main/java/group/zn/zero/log/LogAppender.java", "public interface LogAppender"),
                    evidence("observability-focused-test",
                            "examples/observability-local/src/test/java/group/zn/zero/examples/observability/ObservabilityLocalApplicationTest.java",
                            "OFRT-12")),
            new SliceCompletionProfile(
                    "room-component-minimum-contract",
                    List.of(
                            evidence("room-runtime-module", "zero-room/pom.xml", "<artifactId>zero-room</artifactId>"),
                            evidence("room-runtime", "zero-room/src/main/java/group/zn/zero/room/LocalRoomService.java",
                                    "All mutations are dispatched on the room lane"),
                            evidence("room-focused-tests", "zero-room/src/test/java/group/zn/zero/room/LocalRoomServiceTest.java",
                                    "capacityAndDuplicateJoinAreSafe"),
                            evidence("room-game-example", "target/scaffold-demand-regression/verify-room-game/README.md",
                                    "room-game=ok|mode=local|name=verify-room-game"),
                            evidence("room-capacity-marker", "zero-room/src/main/java/group/zn/zero/room/LocalRoomService.java",
                                    "capacity"))),
            new SliceCompletionProfile(
                    "aoi-state-sync-minimum-contract",
                    List.of(
                            evidence("aoi-runtime-module", "zero-aoi/pom.xml", "<artifactId>zero-aoi</artifactId>"),
                            evidence("aoi-runtime", "zero-aoi/src/main/java/group/zn/zero/aoi/InMemoryAoiIndex.java",
                                    "Deterministic, single-owner in-memory AOI implementation"),
                            evidence("aoi-focused-tests", "zero-aoi/src/test/java/group/zn/zero/aoi/InMemoryAoiIndexTest.java",
                                    "visibilityUsesChebyshevAndSequences"),
                            evidence("state-sync-runtime-module", "zero-state-sync/pom.xml", "<artifactId>zero-state-sync</artifactId>"),
                            evidence("state-sync-runtime", "zero-state-sync/src/main/java/group/zn/zero/statesync/InMemoryStateSync.java",
                                    "explicit resync result"),
                            evidence("state-sync-focused-tests", "examples/aoi-state-sync/src/test/java/group/zn/zero/examples/aoisync/AoiStateSyncDemoTest.java",
                                    "snapshotAndBaselineMismatchAreExplicit"),
                            evidence("aoi-state-sync-example", "examples/aoi-state-sync/src/main/java/group/zn/zero/examples/aoisync/AoiStateSyncDemo.java",
                                    "aoi-state-sync=ok|mode=local"),
                            evidence("aoi-capacity-marker", "examples/aoi-state-sync/src/main/java/group/zn/zero/examples/aoisync/AoiStateSyncDemo.java",
                                    "maxEntities"))),
            new SliceCompletionProfile(
                    "frame-sync-minimum-contract",
                    List.of(
                            evidence("frame-runtime-module", "zero-frame-sync/pom.xml", "<artifactId>zero-frame-sync</artifactId>"),
                            evidence("frame-runtime", "zero-frame-sync/src/main/java/group/zn/zero/framesync/FrameMatchRuntime.java", "Bounded, single-lane frame runtime"),
                            evidence("frame-focused-tests", "zero-frame-sync/src/test/java/group/zn/zero/framesync/FrameMatchRuntimeTest.java", "frameClockAndOrderingAreAuthoritative"),
                            evidence("frame-example", "examples/frame-sync/src/main/java/group/zn/zero/examples/framesync/FrameSyncDemo.java", "frame-sync=ok|mode=local"),
                            evidence("frame-example-tests", "examples/frame-sync/src/test/java/group/zn/zero/examples/framesync/FrameSyncDemoTest.java", "broadcastOrderFollowsFrameNo"),
                            evidence("frame-capacity", "examples/frame-sync/src/main/java/group/zn/zero/examples/framesync/FrameSyncDemo.java", "maxPlayers"))),
            new SliceCompletionProfile(
                    "npc-tick-minimum-contract",
                    List.of(
                            evidence("npc-runtime-module", "zero-npc/pom.xml", "<artifactId>zero-npc</artifactId>"),
                            evidence("npc-runtime", "zero-npc/src/main/java/group/zn/zero/npc/LocalNpcZone.java", "public TickResult tick"),
                            evidence("npc-focused-tests", "zero-npc/src/test/java/group/zn/zero/npc/NpcRuntimeTest.java", "tickBudgetLimitsProcessedNpcCount"),
                            evidence("npc-example", "examples/npc-tick/src/main/java/group/zn/zero/examples/npctick/NpcTickDemo.java", "npc-tick=ok|mode=local|ticks=2|steps=2|behavior=patrol|position=12,20|productionReady=false"),
                            evidence("npc-capacity", "docs/npc-tick-capacity.zh-CN.md", "maxNpcsPerZone"))),
            new SliceCompletionProfile(
                    "ranking-season-minimum-contract",
                    List.of(
                            evidence("ranking-runtime-module", "zero-ranking/pom.xml", "<artifactId>zero-ranking</artifactId>"),
                            evidence("ranking-runtime", "zero-ranking/src/main/java/group/zn/zero/ranking/RankingService.java", "public interface RankingService"),
                            evidence("ranking-focused-tests", "examples/ranking-season/src/test/java/group/zn/zero/examples/rankingseason/RankingSeasonApplicationTest.java", "demoCompletesAndUsesFormalApi"),
                            evidence("ranking-example", "examples/ranking-season/src/main/java/group/zn/zero/examples/rankingseason/RankingSeasonApplication.java", "ranking-season=ok|mode=local"),
                            evidence("ranking-example-tests", "examples/ranking-season/src/test/java/group/zn/zero/examples/rankingseason/RankingSeasonApplicationTest.java", "demoCompletesAndUsesFormalApi"),
                            evidence("ranking-capacity", "docs/ranking-season-capacity.zh-CN.md", "productionReady=false"))),
            new SliceCompletionProfile(
                    "world-shard-minimum-contract",
                    List.of(
                            evidence("world-runtime-module", "zero-world/pom.xml", "<artifactId>zero-world</artifactId>"),
                            evidence("world-runtime", "zero-world/src/main/java/group/zn/zero/world/LocalWorldService.java",
                                    "Deterministic in-memory world slice"),
                            evidence("world-focused-tests", "zero-world/src/test/java/group/zn/zero/world/LocalWorldServiceTest.java",
                                    "migrationIsIdempotentByMigrationId"),
                            evidence("world-shard-example", "examples/world-shard/src/main/java/group/zn/zero/examples/worldshard/WorldShardApplication.java",
                                    "world-shard=ok|mode=local"),
                            evidence("world-shard-example-tests", "examples/world-shard/src/test/java/group/zn/zero/examples/worldshard/WorldShardApplicationTest.java",
                                    "migrationMarkerIsStable"),
                            evidence("world-capacity", "docs/world-shard-capacity.zh-CN.md", "productionReady=false"))),
            strictArchivedCompletion("production-adapter-failfast-contract", "20260805-production-adapter-failfast-runtime", true,
                    evidence("paf1-runtime", PRODUCTION_MAIN + "ZeroProductionRuntimeBuilder.java", "kafkaClientProperties"),
                    evidence("paf1-config-test", PRODUCTION_TEST + "ProductionConfigResolverTest.java", "strictEnabledShouldAcceptOnlyExactLowercaseBooleans"),
                    evidence("paf1-rollback-test", PRODUCTION_TEST + "ZeroProductionRuntimeRollbackTest.java", "RUNTIME_REUSE_REJECTED"),
                    evidence("paf1-security-test", PRODUCTION_TEST + "ProductionAdapterExceptionSecurityTest.java", "PAF1-EXCEPTION-SECRET-SENTINEL")));

    /** 构造 active 消失、canonical VERIFY 与稳定代码证据共同约束的只读完成 profile。 */
    private static SliceCompletionProfile strictArchivedCompletion(
            final String sliceId, final String taskName, final boolean exactState,
            final SourcePath... stableEvidence) {
        Path archiveVerify = Path.of("tasks", "archive", taskName, "VERIFY.md");
        List<SourcePath> allEvidence = new ArrayList<>(List.of(stableEvidence));
        String archiveMarker = exactState ? "exact-canonical-archive-state" : "canonical-archive-state";
        allEvidence.add(0, new SourcePath(sliceId + "-task-archive", archiveVerify, archiveMarker));
        return new SliceCompletionProfile(sliceId, List.copyOf(allEvidence), Path.of("tasks", "active", taskName));
    }

    /** 创建路径字符串形式的稳定证据；只读、线程安全。 */
    private static SourcePath evidence(final String name, final String path, final String token) {
        return new SourcePath(name, Path.of(path), token);
    }

    private ZeroImplementationSliceSelector() {
    }

    /**
     * 运行首个实现切片选择工具。
     *
     * @param args 命令行参数。
     * @throws IOException 文件系统读取失败时抛出。
     */
    public static void main(final String[] args) throws IOException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        if (hasFlag(args, "--selfTest", "--self-test")) {
            runSelfTest();
            return;
        }
        if (hasFlag(args, "--listSlices", "--list-slices")) {
            SelectorReport report = inspect();
            printSliceList(report);
            if (report.hasErrors()) {
                System.exit(1);
            }
            return;
        }
        String describeId = optionValue(args, "--describeSlice", "--describe-slice");
        if (describeId != null) {
            SliceProfile slice = resolveSlice(describeId);
            SelectorReport report = inspect();
            printSliceDescription(slice, report.completionState(slice.id()));
            if (report.hasErrors()) {
                System.exit(1);
            }
            return;
        }
        String confirmId = optionValue(args, "--confirmSlice", "--confirm-slice");
        if (confirmId != null) {
            SliceProfile slice = resolveSlice(confirmId);
            SelectorReport report = inspect();
            if (report.hasErrors()) {
                printReport(report);
                System.exit(1);
                return;
            }
            if (report.completionState(slice.id()) == SliceCompletionState.COMPLETED) {
                printCompletedSliceNotice(slice, recommendedSlice(report));
                System.exit(1);
                return;
            }
            printSliceConfirmation(slice);
            return;
        }
        SelectorReport report = inspect();
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    private static SelectorReport inspect() throws IOException {
        SelectorReport report = new SelectorReport();
        if (Files.isRegularFile(Path.of("pom.xml")) && Files.isRegularFile(Path.of("AGENTS.md"))) {
            report.pass("repo-root", "Current directory looks like zeroServer repository root.");
        } else {
            report.fail("repo-root", "Run this command from the zeroServer repository root.");
        }
        for (SourcePath source : SOURCES) {
            checkSource(report, source);
        }
        for (SliceCompletionProfile profile : COMPLETION_PROFILES) {
            inspectCompletion(report, profile);
        }
        return report;
    }

    private static void checkSource(final SelectorReport report, final SourcePath source) throws IOException {
        if (!Files.isRegularFile(source.path())) {
            report.source(source, false, false);
            return;
        }
        String text = Files.readString(source.path(), StandardCharsets.UTF_8);
        report.source(source, true, text.contains(source.requiredToken()));
    }

    /** 只读检查 profile 并向 report 追加结果；文件读取失败抛出 IOException。 */
    private static void inspectCompletion(
            final SelectorReport report,
            final SliceCompletionProfile profile) throws IOException {
        List<SourceLine> evidence = new ArrayList<>();
        for (SourcePath source : profile.evidence()) {
            boolean present = Files.isRegularFile(source.path());
            boolean markerFound = false;
            if (present) {
                String text = Files.readString(source.path(), StandardCharsets.UTF_8);
                markerFound = completionMarkerFound(profile, source, text);
            }
            evidence.add(new SourceLine(source, present, markerFound));
        }
        report.completion(profile, classifyCompletion(evidence), evidence);
    }

    /** 检查只读 profile/source/text 证据；严格归档走 canonical 校验，通过时返回 true，线程安全。 */
    private static boolean completionMarkerFound(
            final SliceCompletionProfile profile,
            final SourcePath source,
            final String text) {
        if (source.requiredToken().endsWith("canonical-archive-state")) {
            return !Files.exists(profile.activeTask())
                    && canonicalArchiveStateMatches(
                            text, source.requiredToken().startsWith("exact-"));
        }
        return text.contains(source.requiredToken());
    }

    /** 校验只读 text 的唯一 canonical 状态块；exactState 决定是否拒绝额外键，匹配时返回 true。 */
    private static boolean canonicalArchiveStateMatches(final String text, final boolean exactState) {
        String statusBlock = uniqueCanonicalStatusBlock(text);
        if (statusBlock == null) {
            return false;
        }
        Map<String, String> states = new HashMap<>();
        for (String line : statusBlock.lines().toList()) {
            if (line.isBlank()) {
                continue;
            }
            int separator = line.indexOf('=');
            if (separator <= 0
                    || separator != line.lastIndexOf('=')
                    || separator == line.length() - 1
                    || !isCanonicalStateKey(line, separator)) {
                return false;
            }
            String previous = states.putIfAbsent(
                    line.substring(0, separator), line.substring(separator + 1));
            if (previous != null) {
                return false;
            }
        }
        if ((exactState && states.size() != CANONICAL_ARCHIVE_STATE.size())
                || !CANONICAL_ARCHIVE_STATE.entrySet().stream()
                .allMatch(entry -> entry.getValue().equals(states.get(entry.getKey())))) {
            return false;
        }
        for (Map.Entry<String, String> entry : states.entrySet()) {
            String prefix = entry.getKey() + '=';
            String expected = prefix + entry.getValue();
            long assignments = text.lines().filter(line -> line.startsWith(prefix)).count();
            long exactAssignments = text.lines().filter(expected::equals).count();
            if (assignments != 1 || exactAssignments != 1) {
                return false;
            }
        }
        return true;
    }

    /** 从只读 text 定位唯一 status fenced block；缺失、重复或未闭合时返回 null。 */
    private static String uniqueCanonicalStatusBlock(final String text) {
        String matched = null;
        StringBuilder current = null;
        for (String line : text.lines().toList()) {
            if (current == null) {
                if ("```text".equals(line)) {
                    current = new StringBuilder();
                }
                continue;
            }
            if (!"```".equals(line)) {
                current.append(line).append('\n');
                continue;
            }
            String block = current.toString();
            current = null;
            if (!containsStatusAssignment(block)) {
                continue;
            }
            if (matched != null) {
                return null;
            }
            matched = block;
        }
        if (current != null && containsStatusAssignment(current.toString())) {
            return null;
        }
        return matched;
    }

    /** 判断只读 block 是否含 status 整行前缀；存在时返回 true。 */
    private static boolean containsStatusAssignment(final String block) {
        return block.lines().anyMatch(line -> line.startsWith("status="));
    }

    /** 校验只读 line 在 separator 前的键名；以字母开头且仅含 ASCII 字母数字时返回 true。 */
    private static boolean isCanonicalStateKey(final String line, final int separator) {
        for (int index = 0; index < separator; index++) {
            char current = line.charAt(index);
            boolean letter = current >= 'a' && current <= 'z' || current >= 'A' && current <= 'Z';
            if (!letter && (index == 0 || current < '0' || current > '9')) {
                return false;
            }
        }
        return true;
    }

    /**
     * 根据已声明完成切片的证据结果判定状态。
     *
     * @param evidence 完成证据结果；集合不可变、有序、非空、线程安全。
     * @return 全部证据通过时返回 completed，否则返回 invalid；线程安全，不修改数据。
     */
    private static SliceCompletionState classifyCompletion(final List<SourceLine> evidence) {
        return !evidence.isEmpty() && evidence.stream().allMatch(ZeroImplementationSliceSelector::sourcePassed)
                ? SliceCompletionState.COMPLETED
                : SliceCompletionState.INVALID;
    }

    private static boolean sourcePassed(final SourceLine line) {
        return line.present() && line.markerFound();
    }

    private static void printReport(final SelectorReport report) {
        System.out.println("zeroServer first implementation slice selector");
        System.out.println();
        System.out.println("Repository:");
        for (CheckLine line : report.checks()) {
            System.out.println("[" + line.status().label() + "] " + line.name() + " - " + line.message());
        }
        System.out.println();
        System.out.println("Sources:");
        for (SourceLine line : report.sources()) {
            System.out.println("[" + sourceStatus(line) + "] source=" + line.source().name()
                    + "|path=" + line.source().path()
                    + "|marker=" + line.source().requiredToken()
                    + "|markerFound=" + line.markerFound());
        }
        printCompletionEvidence(report);
        System.out.println();
        System.out.println("Candidate slices:");
        for (SliceProfile slice : SLICES) {
            SliceCompletionState state = report.completionState(slice.id());
            System.out.println("[SLICE] priority=" + slice.priority()
                    + "|id=" + slice.id()
                    + "|milestone=" + slice.milestone()
                    + "|track=" + slice.track()
                    + "|status=" + state.code()
                    + "|requiresConfirmation=" + (state != SliceCompletionState.COMPLETED));
        }
        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-implementation-slice-selector=failed"
                    + "|slices=" + SLICES.size()
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        SliceProfile recommended = recommendedSlice(report);
        System.out.println("zero-implementation-slice-selector=ok"
                + "|slices=" + SLICES.size()
                + "|sources=" + SOURCES.size()
                + "|completed=" + report.countCompletion(SliceCompletionState.COMPLETED)
                + "|pending=" + report.countCompletion(SliceCompletionState.PENDING)
                + "|recommended=" + recommended.id()
                + "|requiresConfirmation=true"
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Recommended first slice:");
        System.out.println("  " + recommended.id() + " - " + recommended.title());
        System.out.println("  " + recommended.whyNow());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                + recommended.id());
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --confirmSlice "
                + recommended.id());
        System.out.println("  java scripts/ZeroProductionSafetyPacket.java --confirmTrack " + recommended.track());
        System.out.println("  java scripts/ZeroCapabilityRoadmap.java --confirmMilestone "
                + recommended.milestone());
        System.out.println();
        System.out.println("Note: selector is read-only and does not approve high-risk implementation.");
    }

    private static void printCompletionEvidence(final SelectorReport report) {
        System.out.println();
        System.out.println("Completion evidence:");
        for (CompletionLine completion : report.completions()) {
            System.out.println("[COMPLETION] slice=" + completion.profile().sliceId()
                    + "|status=" + completion.state().code()
                    + "|evidence=" + completion.passedEvidenceCount() + "/" + completion.evidence().size());
            for (SourceLine evidence : completion.evidence()) {
                System.out.println("  [" + sourceStatus(evidence) + "] source=" + evidence.source().name()
                        + "|path=" + evidence.source().path()
                        + "|marker=" + evidence.source().requiredToken()
                        + "|markerFound=" + evidence.markerFound());
            }
        }
    }

    private static void printSliceList(final SelectorReport report) {
        System.out.println("zeroServer first implementation slices");
        for (SliceProfile slice : SLICES) {
            SliceCompletionState state = report.completionState(slice.id());
            System.out.println("[SLICE] priority=" + slice.priority()
                    + "|id=" + slice.id()
                    + "|title=" + slice.title()
                    + "|milestone=" + slice.milestone()
                    + "|track=" + slice.track()
                    + "|status=" + state.code()
                    + "|requiresConfirmation=" + (state != SliceCompletionState.COMPLETED));
        }
        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-implementation-slice-list=failed|slices=" + SLICES.size()
                    + "|errors=" + report.errorCount());
            return;
        }
        System.out.println("zero-implementation-slice-list=ok|slices=" + SLICES.size()
                + "|completed=" + report.countCompletion(SliceCompletionState.COMPLETED)
                + "|pending=" + report.countCompletion(SliceCompletionState.PENDING)
                + "|recommended=" + recommendedSlice(report).id()
                + "|requiresConfirmation=true");
    }

    private static void printSliceDescription(
            final SliceProfile slice,
            final SliceCompletionState completionState) {
        System.out.println("zeroServer implementation slice");
        System.out.println("id: " + slice.id());
        System.out.println("priority: " + slice.priority());
        System.out.println("title: " + slice.title());
        System.out.println("milestone: " + slice.milestone());
        System.out.println("track: " + slice.track());
        System.out.println("status: " + completionState.code());
        System.out.println();
        System.out.println("Purpose:");
        System.out.println(slice.purpose());
        System.out.println();
        System.out.println("Why now:");
        System.out.println(slice.whyNow());
        System.out.println();
        System.out.println("Impacted modules:");
        printItems(slice.impactedModules());
        System.out.println();
        System.out.println("Minimum scope:");
        printItems(slice.minimumScope());
        System.out.println();
        System.out.println("Non-goals:");
        printItems(slice.nonGoals());
        System.out.println();
        System.out.println("Expected artifacts:");
        printItems(slice.expectedArtifacts());
        System.out.println();
        System.out.println("Verification focus:");
        printItems(slice.verificationFocus());
        System.out.println();
        System.out.println("zero-implementation-slice-description=ok|slice=" + slice.id()
                + "|priority=" + slice.priority()
                + "|status=" + completionState.code()
                + "|requiresConfirmation=" + (completionState != SliceCompletionState.COMPLETED));
    }

    private static void printSliceConfirmation(final SliceProfile slice) {
        System.out.println("zeroServer implementation slice high-risk confirmation packet");
        System.out.println("slice: " + slice.id());
        System.out.println();
        System.out.println("Why high risk:");
        printItems(slice.riskReasons());
        System.out.println();
        System.out.println("Impacted modules:");
        printItems(slice.impactedModules());
        System.out.println();
        System.out.println("Potential breakages:");
        printItems(slice.potentialBreakages());
        System.out.println();
        System.out.println("Alternatives:");
        printItems(slice.alternatives());
        System.out.println();
        System.out.println("Recommended approach:");
        System.out.println(recommendedApproach(slice));
        System.out.println();
        System.out.println("Questions requiring user confirmation:");
        printItems(slice.confirmationQuestions());
        System.out.println();
        System.out.println("zero-implementation-slice-confirmation=ok|slice=" + slice.id()
                + "|requiresConfirmation=true");
    }

    private static void printCompletedSliceNotice(
            final SliceProfile completed,
            final SliceProfile recommended) {
        System.out.println("Slice is already completed and will not be confirmed again:");
        System.out.println("  completed=" + completed.id());
        System.out.println("  recommended=" + recommended.id());
        System.out.println();
        System.out.println("zero-implementation-slice-confirmation=skipped"
                + "|slice=" + completed.id()
                + "|status=completed"
                + "|recommended=" + recommended.id()
                + "|requiresConfirmation=false");
    }

    private static SliceProfile recommendedSlice(final SelectorReport report) {
        SliceProfile recommended = null;
        for (SliceProfile slice : SLICES) {
            if (report.completionState(slice.id()) == SliceCompletionState.COMPLETED) {
                continue;
            }
            if (recommended == null || slice.priority() < recommended.priority()) {
                recommended = slice;
            }
        }
        if (recommended == null) {
            throw new IllegalStateException("No pending implementation slice remains.");
        }
        return recommended;
    }

    private static SliceProfile resolveSlice(final String id) {
        for (SliceProfile slice : SLICES) {
            if (slice.id().equalsIgnoreCase(id)) {
                return slice;
            }
        }
        System.err.println("Unknown implementation slice id: " + id);
        System.err.println("Run `java scripts/ZeroImplementationSliceSelector.java --listSlices` for supported ids.");
        System.exit(1);
        throw new IllegalArgumentException("Unknown slice id: " + id);
    }

    private static String sourceStatus(final SourceLine line) {
        return line.present() && line.markerFound() ? "PASS" : "FAIL";
    }

    private static String recommendedApproach(final SliceProfile slice) {
        return "推荐采用该切片列出的第一方案：围绕 `" + slice.id()
                + "` 使用现有或独立任务档案，经用户确认公共 API、协议、线程、存储、权限、"
                + "日志字段或模块依赖边界后，按 focused tests 小步实现并保留非生产边界。";
    }

    /**
     * 运行完成状态分类的无文件写入自测试。
     */
    private static void runSelfTest() {
        SourcePath source = new SourcePath("self-test", Path.of("self-test"), "marker");
        int passed = 0;
        passed += classifyCompletion(List.of(new SourceLine(source, true, true))) == SliceCompletionState.COMPLETED
                ? 1 : 0;
        passed += classifyCompletion(List.of(new SourceLine(source, false, false))) == SliceCompletionState.INVALID
                ? 1 : 0;
        passed += classifyCompletion(List.of(
                new SourceLine(source, true, true),
                new SourceLine(source, true, false))) == SliceCompletionState.INVALID ? 1 : 0;
        passed += new SelectorReport().completionState("unregistered") == SliceCompletionState.PENDING ? 1 : 0;
        SliceCompletionProfile observability = COMPLETION_PROFILES.get(1);
        passed += observability.sliceId().equals("observability-minimum-field-runtime")
                && observability.evidence().size() == 3
                && Path.of("tasks", "active", "20260727-observability-minimum-field-runtime").equals(
                        observability.activeTask())
                && "canonical-archive-state".equals(observability.evidence().get(0).requiredToken())
                && hasEvidence(observability, "OFRT-12") ? 1 : 0;
        SliceCompletionProfile room = COMPLETION_PROFILES.get(2);
        passed += room.sliceId().equals("room-component-minimum-contract")
                && room.evidence().size() == 5
                && hasEvidence(room, "capacityAndDuplicateJoinAreSafe")
                && hasEvidence(room, "room-game=ok|mode=local|name=verify-room-game") ? 1 : 0;
        SliceCompletionProfile aoiStateSync = COMPLETION_PROFILES.get(3);
        passed += aoiStateSync.sliceId().equals("aoi-state-sync-minimum-contract")
                && aoiStateSync.evidence().size() == 8
                && hasEvidence(aoiStateSync, "visibilityUsesChebyshevAndSequences")
                && hasEvidence(aoiStateSync, "snapshotAndBaselineMismatchAreExplicit")
                && hasEvidence(aoiStateSync, "aoi-state-sync=ok|mode=local") ? 1 : 0;
        SliceCompletionProfile frameSync = COMPLETION_PROFILES.get(4);
        passed += frameSync.sliceId().equals("frame-sync-minimum-contract")
                && frameSync.evidence().size() == 6
                && hasEvidence(frameSync, "frame-sync=ok|mode=local")
                && hasEvidence(frameSync, "broadcastOrderFollowsFrameNo") ? 1 : 0;
        SliceCompletionProfile npcTick = COMPLETION_PROFILES.get(5);
        passed += npcTick.sliceId().equals("npc-tick-minimum-contract")
                && npcTick.evidence().size() == 5
                && hasEvidence(npcTick, "tickBudgetLimitsProcessedNpcCount")
                && hasEvidence(npcTick, "npc-tick=ok|mode=local|ticks=2|steps=2|behavior=patrol|position=12,20|productionReady=false") ? 1 : 0;
        SliceCompletionProfile ranking = COMPLETION_PROFILES.get(6);
        passed += ranking.sliceId().equals("ranking-season-minimum-contract")
                && ranking.evidence().size() == 6
                && hasEvidence(ranking, "ranking-season=ok|mode=local")
                && hasEvidence(ranking, "demoCompletesAndUsesFormalApi")
                && hasEvidence(ranking, "productionReady=false") ? 1 : 0;
        SliceCompletionProfile worldShard = COMPLETION_PROFILES.get(7);
        passed += worldShard.sliceId().equals("world-shard-minimum-contract")
                && worldShard.evidence().size() == 6
                && hasEvidence(worldShard, "Deterministic in-memory world slice")
                && hasEvidence(worldShard, "migrationIsIdempotentByMigrationId")
                && hasEvidence(worldShard, "world-shard=ok|mode=local")
                && hasEvidence(worldShard, "migrationMarkerIsStable")
                && hasEvidence(worldShard, "productionReady=false") ? 1 : 0;
        SliceCompletionProfile productionAdapter = COMPLETION_PROFILES.get(8);
        passed += productionAdapter.sliceId().equals("production-adapter-failfast-contract")
                && productionAdapter.evidence().size() == 5
                && Path.of("tasks", "active", "20260805-production-adapter-failfast-runtime").equals(
                        productionAdapter.activeTask())
                && Path.of("tasks", "archive", "20260805-production-adapter-failfast-runtime", "VERIFY.md").equals(
                        productionAdapter.evidence().get(0).path())
                && "exact-canonical-archive-state".equals(productionAdapter.evidence().get(0).requiredToken())
                && hasEvidence(productionAdapter, "RUNTIME_REUSE_REJECTED")
                && hasEvidence(productionAdapter, "PAF1-EXCEPTION-SECRET-SENTINEL") ? 1 : 0;
        SelectorReport completedMinimumSlices = new SelectorReport();
        List<SourceLine> completedEvidence = List.of(new SourceLine(source, true, true));
        completedMinimumSlices.completion(COMPLETION_PROFILES.get(0), SliceCompletionState.COMPLETED,
                completedEvidence);
        completedMinimumSlices.completion(observability, SliceCompletionState.COMPLETED, completedEvidence);
        completedMinimumSlices.completion(aoiStateSync, SliceCompletionState.COMPLETED, completedEvidence);
        completedMinimumSlices.completion(frameSync, SliceCompletionState.COMPLETED, completedEvidence);
        completedMinimumSlices.completion(npcTick, SliceCompletionState.COMPLETED, completedEvidence);
        passed += recommendedSlice(completedMinimumSlices).id().equals("production-adapter-failfast-contract")
                ? 1 : 0;
        completedMinimumSlices.completion(productionAdapter, SliceCompletionState.COMPLETED, completedEvidence);
        passed += recommendedSlice(completedMinimumSlices).id().equals("gm-operation-context-contract") ? 1 : 0;
        String canonicalState = """
                ```text
                status=minimum-slice-implemented
                archiveAllowed=true
                productionReady=false
                longTermGoalComplete=false
                ```
                """;
        passed += canonicalArchiveStateMatches(canonicalState, true) ? 1 : 0;
        passed += !canonicalArchiveStateMatches(canonicalState.replace(
                "archiveAllowed=true", "archiveAllowed=true\narchiveAllowed=false"), true) ? 1 : 0;
        passed += !canonicalArchiveStateMatches(canonicalState.replace("longTermGoalComplete=false\n", ""), true)
                ? 1 : 0;
        passed += !canonicalArchiveStateMatches(canonicalState + canonicalState, true) ? 1 : 0;
        passed += !canonicalArchiveStateMatches(canonicalState.replace(
                "archiveAllowed=true\n", "archiveAllowed=true\nreviewed=true\n"), true) ? 1 : 0;
        String status = passed == 19 ? "ok" : "failed";
        System.out.println("zero-implementation-slice-selector-self-test=" + status + "|cases=19|passed=" + passed);
        if (passed != 19) {
            System.exit(1);
        }
    }

    /** 判断 profile 是否包含指定稳定 marker；只读、线程安全。 */
    private static boolean hasEvidence(final SliceCompletionProfile profile, final String marker) {
        return profile.evidence().stream().anyMatch(line -> marker.equals(line.requiredToken()));
    }

    private static void printItems(final List<String> items) {
        for (String item : items) {
            System.out.println("- " + item);
        }
    }

    private static boolean hasFlag(final String[] args, final String... flags) {
        for (String arg : args) {
            for (String flag : flags) {
                if (flag.equalsIgnoreCase(arg)) {
                    return true;
                }
            }
        }
        return false;
    }

    private static String optionValue(final String[] args, final String... names) {
        for (int index = 0; index < args.length; index++) {
            for (String name : names) {
                if (name.equalsIgnoreCase(args[index])) {
                    if (index + 1 >= args.length || args[index + 1].startsWith("--")) {
                        failOption("Missing value for " + args[index] + ".");
                    }
                    return args[index + 1];
                }
            }
        }
        return null;
    }

    private static void failOption(final String message) {
        System.err.println(message);
        System.err.println("Run `java scripts/ZeroImplementationSliceSelector.java --help` for usage.");
        System.exit(1);
    }

    private static void printHelp() {
        System.out.println("zeroServer first implementation slice selector");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --listSlices");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --describeSlice <slice-id>");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --confirmSlice <slice-id>");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --selfTest");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --help");
        System.out.println();
        System.out.println("This tool is read-only. It prepares the next high-risk confirmation slice only.");
    }

    /**
     * 选择依据来源。
     *
     * @param name 来源名称。
     * @param path 文件路径。
     * @param requiredToken 必须包含的标记。
     */
    private record SourcePath(String name, Path path, String requiredToken) {
    }

    /**
     * 切片完成证据配置。
     *
     * @param sliceId 候选切片标识。
     * @param evidence 完成证据；集合不可变、有序、非空、线程安全。
     * @param activeTask 严格归档时必须消失的 active 目录；普通 marker profile 为 null。
     */
    private record SliceCompletionProfile(
            String sliceId,
            List<SourcePath> evidence,
            Path activeTask) {

        /**
         * 构造仅校验普通 marker 的完成 profile。
         *
         * @param sliceId 候选切片标识。
         * @param evidence 完成证据；集合应不可变、有序、非空、线程安全。
         */
        private SliceCompletionProfile(final String sliceId, final List<SourcePath> evidence) {
            this(sliceId, evidence, null);
        }
    }

    /**
     * 切片完成状态。
     */
    private enum SliceCompletionState {

        /**
         * 尚无完成证据。
         */
        PENDING("pending"),

        /**
         * 全部完成证据均已验证。
         */
        COMPLETED("completed"),

        /**
         * 只存在部分完成证据，状态不可信。
         */
        INVALID("invalid");

        /**
         * 输出编码。
         */
        private final String code;

        SliceCompletionState(final String code) {
            this.code = code;
        }

        private String code() {
            return code;
        }
    }

    /**
     * 切片完成证据检查结果。
     *
     * @param profile 完成证据配置。
     * @param state 完成状态。
     * @param evidence 逐项结果；集合不可变、有序、非空、线程安全。
     */
    private record CompletionLine(
            SliceCompletionProfile profile,
            SliceCompletionState state,
            List<SourceLine> evidence) {

        private long passedEvidenceCount() {
            return evidence.stream().filter(ZeroImplementationSliceSelector::sourcePassed).count();
        }
    }

    /**
     * 候选切片。
     *
     * @param id 切片标识。
     * @param priority 优先级，数字越小越靠前。
     * @param milestone 关联路线图 milestone。
     * @param track 关联生产安全或能力缺口 track。
     * @param title 标题。
     * @param purpose 目的。
     * @param whyNow 当前优先原因。
     * @param impactedModules 影响模块；返回集合不可变、有序、非空、线程安全。
     * @param minimumScope 最小范围；返回集合不可变、有序、非空、线程安全。
     * @param nonGoals 非目标；返回集合不可变、有序、非空、线程安全。
     * @param expectedArtifacts 预计产物；返回集合不可变、有序、非空、线程安全。
     * @param verificationFocus 验证重点；返回集合不可变、有序、非空、线程安全。
     * @param riskReasons 高风险原因；返回集合不可变、有序、非空、线程安全。
     * @param potentialBreakages 可能破坏的行为；返回集合不可变、有序、非空、线程安全。
     * @param alternatives 备选方案；返回集合不可变、有序、非空、线程安全。
     * @param confirmationQuestions 需要用户确认的问题；返回集合不可变、有序、非空、线程安全。
     */
    private record SliceProfile(
            String id,
            int priority,
            String milestone,
            String track,
            String title,
            String purpose,
            String whyNow,
            List<String> impactedModules,
            List<String> minimumScope,
            List<String> nonGoals,
            List<String> expectedArtifacts,
            List<String> verificationFocus,
            List<String> riskReasons,
            List<String> potentialBreakages,
            List<String> alternatives,
            List<String> confirmationQuestions) {
    }

    /**
     * 检查状态。
     */
    private enum CheckStatus {

        /**
         * 检查通过。
         */
        PASS("PASS"),

        /**
         * 检查失败。
         */
        FAIL("FAIL");

        /**
         * 输出标签。
         */
        private final String label;

        CheckStatus(final String label) {
            this.label = label;
        }

        private String label() {
            return label;
        }
    }

    /**
     * 基础检查行。
     *
     * @param status 状态。
     * @param name 名称。
     * @param message 说明。
     */
    private record CheckLine(CheckStatus status, String name, String message) {
    }

    /**
     * 来源检查行。
     *
     * @param source 来源。
     * @param present 文件是否存在。
     * @param markerFound 标记是否存在。
     */
    private record SourceLine(SourcePath source, boolean present, boolean markerFound) {
    }

    /**
     * 切片选择报告。
     */
    private static final class SelectorReport {

        /**
         * 基础检查结果。
         */
        private final List<CheckLine> checks = new ArrayList<>();

        /**
         * 来源检查结果。
         */
        private final List<SourceLine> sources = new ArrayList<>();

        /**
         * 完成证据检查结果。
         */
        private final List<CompletionLine> completions = new ArrayList<>();

        private void pass(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.PASS, name, message));
        }

        private void fail(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.FAIL, name, message));
        }

        private void source(final SourcePath source, final boolean present, final boolean markerFound) {
            sources.add(new SourceLine(source, present, markerFound));
        }

        private void completion(
                final SliceCompletionProfile profile,
                final SliceCompletionState state,
                final List<SourceLine> evidence) {
            completions.add(new CompletionLine(profile, state, List.copyOf(evidence)));
        }

        private List<CheckLine> checks() {
            return List.copyOf(checks);
        }

        private List<SourceLine> sources() {
            return List.copyOf(sources);
        }

        private List<CompletionLine> completions() {
            return List.copyOf(completions);
        }

        private SliceCompletionState completionState(final String sliceId) {
            for (CompletionLine completion : completions) {
                if (completion.profile().sliceId().equals(sliceId)) {
                    return completion.state();
                }
            }
            return SliceCompletionState.PENDING;
        }

        private long countCompletion(final SliceCompletionState state) {
            return SLICES.stream().filter(slice -> completionState(slice.id()) == state).count();
        }

        private boolean hasErrors() {
            return checks.stream().anyMatch(line -> line.status() == CheckStatus.FAIL)
                    || sources.stream().anyMatch(line -> !sourcePassed(line))
                    || completions.stream().anyMatch(line -> line.state() == SliceCompletionState.INVALID);
        }

        private long errorCount() {
            return checks.stream().filter(line -> line.status() == CheckStatus.FAIL).count()
                    + sources.stream().filter(line -> !sourcePassed(line)).count()
                    + completions.stream().filter(line -> line.state() == SliceCompletionState.INVALID).count();
        }

        private long warningCount() {
            return 0;
        }
    }
}
