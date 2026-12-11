import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;

/**
 * zeroServer 框架能力就绪度只读审计工具。
 *
 * <p>该工具使用 Java 21 source-file 模式运行，面向新用户和框架贡献者输出当前仓库的模块、文档、脚手架、
 * 示例和多类型游戏正式能力缺口。它只读取文件系统，不创建模块，不修改公共 API，也不替代 AGENTS.md
 * 要求的高风险确认流程。</p>
 *
 * @author zn
 */
public final class ZeroFrameworkReadiness {

    /**
     * 当前已纳入根 Maven reactor 的模块检查清单。
     */
    private static final List<ModuleCheck> MODULES = List.of(
            new ModuleCheck("zero-parent", "stable", "统一 Maven 父工程配置。"),
            new ModuleCheck("zero-bom", "stable", "统一依赖版本导出。"),
            new ModuleCheck("zero-core", "stable", "生命周期、配置、ErrorCode、SPI 基础。"),
            new ModuleCheck("zero-event", "stable", "本地事件总线、拦截器和死信基础。"),
            new ModuleCheck("zero-protocol", "stable", "协议注册、编解码 SPI 和二进制缓冲。"),
            new ModuleCheck("zero-codegen", "limited", "协议 DSL 到 DTO、codec、BO、dispatcher 和客户端代码生成。"),
            new ModuleCheck("zero-actor", "limited", "Actor lane、本地调度和远程网关前置。"),
            new ModuleCheck("zero-game", "limited", "业务执行域和 Actor 投递网关。"),
            new ModuleCheck("zero-player", "prototype", "玩家登录、加载、查询和 Repository / Cache 接入原型。"),
            new ModuleCheck("zero-scene", "prototype", "场景进入、移动、离开和实体列表原型。"),
            new ModuleCheck("zero-logic", "reference", "本地业务链路夹具和示例承载。"),
            new ModuleCheck("zero-net", "limited",
                    "Netty TCP / UDP / HTTP 最小接入、协议帧桥接和显式 opt-in 的 TCP 生命周期最小治理。"),
            new ModuleCheck("zero-rpc-common", "limited", "RPC 注解、结果和服务契约公共模型。"),
            new ModuleCheck("zero-rpc", "limited", "RPC 调用、代理、路由和本地 transport。"),
            new ModuleCheck("zero-rpc-kafka", "limited", "Kafka RPC adapter 和观测前置。"),
            new ModuleCheck("zero-data", "limited", "Repository、对象映射、Envelope 和持久化管理抽象。"),
            new ModuleCheck("zero-data-mongo", "limited", "MongoDB 数据 adapter。"),
            new ModuleCheck("zero-data-redis", "limited", "Redis 数据与缓存 adapter。"),
            new ModuleCheck("zero-data-postgresql", "limited", "PostgreSQL 数据 adapter。"),
            new ModuleCheck("zero-cache", "limited", "L1/L2 缓存、负缓存、singleflight 和策略抽象。"),
            new ModuleCheck("zero-discovery-nacos", "limited", "Nacos 服务发现 adapter 和 RPC metadata 协作。"),
            new ModuleCheck("zero-log", "limited", "统一 LogAppender、安全管线、敏感字段策略、sink 和审计基础。"),
            new ModuleCheck("zero-monitor", "limited", "有序标签 schema、运行时拒绝、Prometheus 文本导出、Grafana 模板和告警规则。"),
            new ModuleCheck("zero-gm", "prototype", "GM DSL、dry-run、执行器，以及安全归因、真实 ErrorCode 和四态提交审计底座。"),
            new ModuleCheck("zero-hot-update", "planned", "热更请求、等级和策略边界。"),
            new ModuleCheck("zero-server-starter", "prototype", "本地无 Docker 默认装配入口。"),
            new ModuleCheck("zero-server-starter-production", "limited", "真实 Adapter 显式 opt-in 装配入口。"));

    /**
     * 新用户和贡献者的关键入口文件。
     */
    private static final List<EntryCheck> ONBOARDING_ENTRIES = List.of(
            new EntryCheck("quickstart", Path.of("docs", "quickstart.zh-CN.md")),
            new EntryCheck("simple-architecture-ready", Path.of("docs",
                    "simple-architecture-ready.zh-CN.md")),
            new EntryCheck("module-catalog", Path.of("docs", "module-catalog.zh-CN.md")),
            new EntryCheck("capability-matrix", Path.of("docs", "capability-matrix.zh-CN.md")),
            new EntryCheck("framework-readiness", Path.of("docs", "framework-readiness.zh-CN.md")),
            new EntryCheck("architecture-guard", Path.of("docs", "architecture-guard.zh-CN.md")),
            new EntryCheck("onboarding-verifier", Path.of("docs", "onboarding-verifier.zh-CN.md")),
            new EntryCheck("build-smoke-verifier", Path.of("docs", "build-smoke-verifier.zh-CN.md")),
            new EntryCheck("production-safety-packet", Path.of("docs", "production-safety-confirmation.zh-CN.md")),
            new EntryCheck("production-network-lifecycle-contract", Path.of("docs",
                    "production-network-lifecycle-contract.zh-CN.md")),
            new EntryCheck("production-network-focused-tests", Path.of("docs",
                    "production-network-focused-tests.zh-CN.md")),
            new EntryCheck("observability-minimum-field-contract", Path.of("docs",
                    "observability-minimum-field-contract.zh-CN.md")),
            new EntryCheck("production-adapter-failfast-contract", Path.of("docs",
                    "production-adapter-failfast-contract.zh-CN.md")),
            new EntryCheck("gm-operation-context-contract", Path.of("docs",
                    "gm-operation-context-contract.zh-CN.md")),
            new EntryCheck("room-component-minimum-contract", Path.of("docs",
                    "room-component-minimum-contract.zh-CN.md")),
            new EntryCheck("aoi-state-sync-minimum-contract", Path.of("docs",
                    "aoi-state-sync-minimum-contract.zh-CN.md")),
            new EntryCheck("frame-sync-minimum-contract", Path.of("docs",
                    "frame-sync-minimum-contract.zh-CN.md")),
            new EntryCheck("npc-tick-minimum-contract", Path.of("docs",
                    "npc-tick-minimum-contract.zh-CN.md")),
            new EntryCheck("ranking-season-minimum-contract", Path.of("docs",
                    "ranking-season-minimum-contract.zh-CN.md")),
            new EntryCheck("world-shard-minimum-contract", Path.of("docs",
                    "world-shard-minimum-contract.zh-CN.md")),
            new EntryCheck("implementation-slice-selector", Path.of("docs",
                    "implementation-slice-selector.zh-CN.md")),
            new EntryCheck("local-prototype-runner", Path.of("docs", "local-prototype-runner.zh-CN.md")),
            new EntryCheck("demand-start-sheet", Path.of("docs", "demand-start-sheet.zh-CN.md")),
            new EntryCheck("demand-matrix-verifier", Path.of("docs", "demand-matrix-verifier.zh-CN.md")),
            new EntryCheck("performance-baseline", Path.of("docs", "operations", "performance.zh-CN.md")),
            new EntryCheck("actor-scheduler-performance-evidence", Path.of("docs",
                    "actor-scheduler-performance-evidence.zh-CN.md")),
            new EntryCheck("net-frame-performance-evidence", Path.of("docs",
                    "net-frame-performance-evidence.zh-CN.md")),
            new EntryCheck("rpc-pending-performance-evidence", Path.of("docs",
                    "rpc-pending-performance-evidence.zh-CN.md")),
            new EntryCheck("repository-save-performance-evidence", Path.of("docs",
                    "repository-save-performance-evidence.zh-CN.md")),
            new EntryCheck("cache-get-or-load-performance-evidence", Path.of("docs",
                    "cache-get-or-load-performance-evidence.zh-CN.md")),
            new EntryCheck("scene-move-loop-performance-evidence", Path.of("docs",
                    "scene-move-loop-performance-evidence.zh-CN.md")),
            new EntryCheck("game-stack-advisor", Path.of("docs", "game-stack-advisor.zh-CN.md")),
            new EntryCheck("capability-roadmap", Path.of("docs", "capability-roadmap.zh-CN.md")),
            new EntryCheck("framework-target-audit", Path.of("docs", "framework-target-audit.zh-CN.md")),
            new EntryCheck("goal-completion-audit", Path.of("docs", "goal-completion-audit.zh-CN.md")),
            new EntryCheck("release-hardening-readiness", Path.of("docs",
                    "release-hardening-readiness.zh-CN.md")),
            new EntryCheck("release-checklist", Path.of("docs", "release-checklist.zh-CN.md")),
            new EntryCheck("migration-guide-template", Path.of("docs", "migration-guide-template.zh-CN.md")),
            new EntryCheck("scaffold-catalog", Path.of("docs", "scaffold-templates.zh-CN.md")),
            new EntryCheck("scaffold-promotion", Path.of("docs", "scaffold-production-promotion.zh-CN.md")),
            new EntryCheck("module-map", Path.of("docs", "module-map.md")),
            new EntryCheck("api-contract-review", Path.of("docs", "stage-4-api-contract-review.zh-CN.md")),
            new EntryCheck("runtime-profile-opt-in", Path.of("docs", "stage-4-runtime-profile-opt-in.zh-CN.md")),
            new EntryCheck("local-doctor", Path.of("scripts", "ZeroLocalDoctor.java")),
            new EntryCheck("architecture-guard-script", Path.of("scripts", "ZeroArchitectureGuard.java")),
            new EntryCheck("onboarding-verifier-script", Path.of("scripts", "ZeroOnboardingVerifier.java")),
            new EntryCheck("simple-architecture-acceptance-script", Path.of("scripts",
                    "ZeroSimpleArchitectureAcceptance.java")),
            new EntryCheck("build-smoke-verifier-script", Path.of("scripts", "ZeroBuildSmokeVerifier.java")),
            new EntryCheck("production-safety-packet-script", Path.of("scripts", "ZeroProductionSafetyPacket.java")),
            new EntryCheck("production-network-focused-test-plan-script", Path.of("scripts",
                    "ZeroProductionNetworkFocusedTestPlan.java")),
            new EntryCheck("implementation-slice-selector-script", Path.of("scripts",
                    "ZeroImplementationSliceSelector.java")),
            new EntryCheck("module-catalog-script", Path.of("scripts", "ZeroModuleCatalog.java")),
            new EntryCheck("performance-baseline-script", Path.of("scripts", "ZeroPerformanceBaseline.java")),
            new EntryCheck("actor-scheduler-readiness-script", Path.of("scripts",
                    "ZeroActorSchedulerBenchmarkReadiness.java")),
            new EntryCheck("net-frame-readiness-script", Path.of("scripts",
                    "ZeroNetFrameBenchmarkReadiness.java")),
            new EntryCheck("rpc-pending-readiness-script", Path.of("scripts",
                    "ZeroRpcPendingBenchmarkReadiness.java")),
            new EntryCheck("repository-save-readiness-script", Path.of("scripts",
                    "ZeroRepositorySaveBenchmarkReadiness.java")),
            new EntryCheck("cache-get-or-load-readiness-script", Path.of("scripts",
                    "ZeroCacheGetOrLoadBenchmarkReadiness.java")),
            new EntryCheck("scene-move-loop-readiness-script", Path.of("scripts",
                    "ZeroSceneMoveLoopBenchmarkReadiness.java")),
            new EntryCheck("demand-start-sheet-script", Path.of("scripts", "ZeroDemandStartSheet.java")),
            new EntryCheck("demand-matrix-verifier-script", Path.of("scripts", "ZeroDemandMatrixVerifier.java")),
            new EntryCheck("game-stack-advisor-script", Path.of("scripts", "ZeroGameStackAdvisor.java")),
            new EntryCheck("capability-roadmap-script", Path.of("scripts", "ZeroCapabilityRoadmap.java")),
            new EntryCheck("framework-target-audit-script", Path.of("scripts", "ZeroFrameworkTargetAudit.java")),
            new EntryCheck("goal-completion-audit-script", Path.of("scripts", "ZeroGoalCompletionAudit.java")),
            new EntryCheck("release-hardening-readiness-script", Path.of("scripts",
                    "ZeroReleaseHardeningReadiness.java")),
            new EntryCheck("local-scaffold", Path.of("scripts", "NewLocalGame.java")),
            new EntryCheck("scaffold-runner", Path.of("scripts", "RunLocalScaffold.java")),
            new EntryCheck("local-prototype-runner-script", Path.of("scripts", "RunLocalPrototype.java")),
            new EntryCheck("scaffold-promotion-planner", Path.of("scripts", "PlanScaffoldPromotion.java")),
            new EntryCheck("scaffold-verifier", Path.of("scripts", "VerifyLocalScaffolds.java")),
            new EntryCheck("config-hot-reload-example", Path.of("examples",
                    "config-hot-reload-local", "pom.xml")),
            new EntryCheck("managed-scheduler-example", Path.of("examples",
                    "managed-scheduler-local", "pom.xml")),
            new EntryCheck("observability-local-example", Path.of("examples",
                    "observability-local", "pom.xml")),
            new EntryCheck("rpg-minimal-example", Path.of("examples", "rpg-minimal", "pom.xml")),
            new EntryCheck("tcp-generated-example", Path.of("examples", "rpg-tcp-generated", "pom.xml")));

    /**
     * 当前本地脚手架模板目录。
     */
    private static final List<TemplateCheck> TEMPLATES = List.of(
            new TemplateCheck("local", Path.of("templates", "local-game-scaffold")),
            new TemplateCheck("room", Path.of("templates", "room-game-scaffold")),
            new TemplateCheck("scene-sync", Path.of("templates", "scene-sync-scaffold")),
            new TemplateCheck("frame-sync", Path.of("templates", "frame-sync-scaffold")),
            new TemplateCheck("npc-tick", Path.of("templates", "npc-tick-scaffold")),
            new TemplateCheck("ranking-season", Path.of("templates", "ranking-season-scaffold")),
            new TemplateCheck("world-shard", Path.of("templates", "world-shard-scaffold")));

    /**
     * 面向总目标的正式能力缺口清单。
     */
    private static final List<GapProfile> GAP_PROFILES = List.of(
            new GapProfile(
                    "room-matchmaking",
                    "prototype-template",
                    "scripts/NewLocalGame.java --template room",
                    List.of("zero-room", "zero-matchmaking"),
                    "房间生命周期、匹配、广播、断线恢复、观战、结算和跨服房间。",
                    List.of("定义正式房间生命周期和匹配边界。", "明确房间广播、结算和跨服路由语义。"),
                    List.of("房间创建 / 加入 / 准备 / 开始 / 结算模型", "房主迁移和断线恢复策略", "广播顺序和跨服房间路由"),
                    List.of("房间公共 API 和广播语义属于高风险。", "跨服房间会影响 RPC、发现和 Actor 路由。"),
                    List.of("多房间并发、断线恢复、广播顺序和结算幂等测试。")),
            new GapProfile(
                    "aoi-state-sync",
                    "prototype-template",
                    "scripts/NewLocalGame.java --template scene-sync",
                    List.of("zero-aoi", "zero-state-sync"),
                    "正式 AOI 索引、兴趣管理、delta 压缩、客户端快照协议和跨服迁移。",
                    List.of("定义 AOI、delta、快照和兴趣管理边界。", "明确场景跨服迁移和广播策略。"),
                    List.of("AOI 索引和可见性规则", "delta / snapshot 协议", "跨服迁移和广播一致性"),
                    List.of("AOI 和快照协议会影响协议兼容和带宽预算。", "跨服迁移会影响 Actor 路由和状态交接。"),
                    List.of("可见性正确性、广播压力、带宽预算和迁移一致性测试。")),
            new GapProfile(
                    "frame-sync",
                    "prototype-template",
                    "scripts/NewLocalGame.java --template frame-sync",
                    List.of("zero-frame-sync"),
                    "固定帧时钟、输入收集、补帧、回滚、观战、可靠广播和反作弊。",
                    List.of("定义正式帧同步时钟、输入收集和快照边界。", "明确补帧、回滚、观战和反作弊策略。"),
                    List.of("固定帧时钟模型", "输入收集 / 补帧 / 回滚语义", "观战和可靠广播策略"),
                    List.of("帧同步协议会影响客户端兼容、反作弊和带宽预算。", "回滚语义会影响状态快照和业务幂等。"),
                    List.of("固定帧推进、延迟 / 丢包模拟、断线补帧和回滚一致性测试。")),
            new GapProfile(
                    "npc-tick-ai",
                    "prototype-template",
                    "scripts/NewLocalGame.java --template npc-tick",
                    List.of("zero-npc", "zero-tick"),
                    "NPC 生命周期、行为树 / 状态机、寻路、战斗 AI、tick 预算和背压。",
                    List.of("定义 NPC 生命周期、行为 adapter 和 tick 调度边界。", "明确 tick 预算、背压、降级和跨服迁移策略。"),
                    List.of("NPC 生命周期和行为状态模型", "tick 调度预算和背压策略", "寻路 / 战斗 AI adapter 边界"),
                    List.of("tick 调度会影响线程模型、队列背压和性能基线。", "AI adapter 会影响插件化、热更和业务隔离。"),
                    List.of("大量 NPC tick、行为切换、超时降级和调度指标测试。")),
            new GapProfile(
                    "ranking-season",
                    "prototype-template",
                    "scripts/NewLocalGame.java --template ranking-season",
                    List.of("zero-ranking", "zero-season"),
                    "Redis sorted set、跨服榜、赛季切换、结算奖励、幂等和容量验证。",
                    List.of("定义排行榜、赛季和结算边界。", "明确 Redis sorted set、跨服榜和幂等补偿策略。"),
                    List.of("RankingService / SeasonService API", "榜单存储和缓存策略", "赛季切换、结算奖励和幂等策略"),
                    List.of("排行榜存储和 cache key 属于高风险数据格式。", "结算奖励会影响幂等、审计和运营安全。"),
                    List.of("热 key、容量、结算重试、榜单快照和降级测试。")),
            new GapProfile(
                    "world-shard",
                    "prototype-template",
                    "scripts/NewLocalGame.java --template world-shard",
                    List.of("zero-world", "zero-shard"),
                    "世界分片、实体迁移、状态交接、跨服广播、AOI 拼接和一致性协议。",
                    List.of("定义世界分片、实体迁移和状态交接边界。", "明确跨服广播、AOI 拼接和一致性策略。"),
                    List.of("世界 / 分片 / 实体归属模型", "迁移协议和状态交接策略", "跨服路由、广播和 AOI 拼接"),
                    List.of("分片迁移会影响 Actor 路由、状态一致性和存储边界。", "跨服可见性会影响网络广播和协议兼容。"),
                    List.of("迁移竞争、状态一致性、跨服路由和故障恢复测试。")),
            new GapProfile(
                    "production-network-governance",
                    "minimum-slice-implemented",
                    "zero-net ProductionNetworkLifecycle + PNFT-01～PNFT-10",
                    List.of("zero-net"),
                    "最小切片之外仍缺真实 token 鉴权、TLS、WAF / DDoS、完整网关、多传输、统一 EventLoop 管理、容量和长稳。",
                    List.of("保留已验证连接生命周期最小切片。", "后续按安全、传输、网关或容量证据拆分独立高风险扩展。"),
                    List.of("真实鉴权、TLS 与证书轮换边界", "WebSocket / QUIC 等多传输和 EventLoop 统一管理",
                            "WAF / DDoS 外部责任边界", "容量、尾延迟、长稳与故障演练阈值"),
                    List.of("网络扩展会影响协议兼容、连接安全和性能基线。", "最小切片不能被误报为完整生产网关。"),
                    List.of("PNFT-01～PNFT-10 保持通过。", "扩展前新增 TLS / 真实鉴权 / 容量等 focused tests。")),
            new GapProfile(
                    "gm-security-operations",
                    "prototype-module/rebaseline-review",
                    "zero-gm observability safety substrate; old S4C-02 rebaseline-review",
                    List.of("zero-gm"),
                    "已有构造前安全归因、真实 ErrorCode 和四态提交底座；仍缺 REST/RPC GM API、RBAC、IP 白名单、审批流和完整安全日志闭环。",
                    List.of("定义 GM API、安全治理和审计闭环边界。", "明确 RBAC、IP 白名单、审批流、dry-run 和安全日志策略。"),
                    List.of("GM REST / RPC API 边界", "RBAC、IP 白名单和审批流模型", "审计日志、安全日志和 dry-run 语义"),
                    List.of("GM、RBAC 和审批流属于权限系统高风险边界。", "审计字段和安全日志字段一旦发布需要兼容维护。"),
                    List.of("权限拒绝、审批阻断、dry-run、审计失败阻断和安全日志测试。")),
            new GapProfile(
                    "observability-production-standard",
                    "limited-minimum-slice",
                    "tasks/archive/20260727-observability-minimum-field-runtime + LogAppender + OFRT-12",
                    List.of("zero-log", "zero-monitor", "zero-gm", "zero-server-starter",
                            "zero-server-starter-production", "zero-hot-update", "zero-logic"),
                    "最小字段运行时已经实现；仍缺生产文件 / Kafka sink、Prometheus HTTP endpoint、远程 trace 导出、背压容量和长稳边界。",
                    List.of("保留统一 LogAppender、指标 schema、GM 安全审计和 OFRT 回归。",
                            "后续把 production sink、endpoint、远程导出和容量证据拆为独立高风险切片。"),
                    List.of("production sink 的批量、背压、重试与故障策略", "Prometheus HTTP endpoint 与部署认证",
                            "OpenTelemetry / Kafka 等远程导出边界", "信息性 benchmark 环境与未来阈值策略",
                            "旧 S4C-02 基于新审计模型的 rebaseline-review"),
                    List.of("日志字段、审计字段和 ErrorCode 结构属于高风险公共契约。",
                            "指标标签不当会带来高基数和性能风险。", "GM 原 context、审计明文和错误提交状态会造成安全与重试风险。",
                            "benchmark 污染默认构建或前后 harness 不可比会形成虚假性能证据。"),
                    List.of("OFRT-01～OFRT-12 focused tests。", "根级质量门禁与无 Docker 本地示例。",
                            "7 个模板生成编译与 opt-in zero-benchmarks Java 21 分配 / 延迟基线。")),
            new GapProfile(
                    "performance-baseline",
                    "planned",
                    "opt-in observability JMH + core-track readiness + future load scripts",
                    List.of("zero-core", "zero-actor", "zero-net", "zero-rpc", "zero-data", "zero-cache"),
                    "observability 已有局部方向性基准；仍缺关键路径对象分配、锁竞争、队列积压、序列化、背压、RPC、缓存和落库基线。",
                    List.of("定义核心关键路径性能基线和回归门槛。", "明确 JMH、压测脚本和指标采样口径。"),
                    List.of("对象分配、锁竞争和队列积压指标", "协议编解码、RPC、缓存和落库基线", "JMH / 压测 / 长稳命令和阈值"),
                    List.of("性能基线会影响线程模型、背压策略和容量承诺。", "压测口径不清晰会误导生产容量判断。"),
                    List.of("JMH、局部压测、队列背压、序列化成本和长稳 smoke 测试。")));

    private ZeroFrameworkReadiness() {
    }

    /**
     * 运行框架就绪度只读审计。
     *
     * @param args 命令行参数；支持 {@code --help}。
     * @throws IOException 文件系统读取失败时抛出。
     */
    public static void main(final String[] args) throws IOException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        if (hasFlag(args, "--listGaps")) {
            printGapList();
            return;
        }
        if (hasFlag(args, "--describeGap")) {
            String gapId = optionValue(args, "--describeGap");
            if (gapId.isBlank()) {
                failOption("Missing value for --describeGap.");
                return;
            }
            printGapDescription(resolveGap(gapId));
            return;
        }
        if (hasFlag(args, "--planGap")) {
            String gapId = optionValue(args, "--planGap");
            if (gapId.isBlank()) {
                failOption("Missing value for --planGap.");
                return;
            }
            GapProfile gap = resolveGap(gapId);
            String taskName = optionValue(args, "--taskName");
            printGapPlan(gap, taskName.isBlank() ? defaultTaskName(gap) : taskName);
            return;
        }
        if (hasFlag(args, "--confirmGap")) {
            String gapId = optionValue(args, "--confirmGap");
            if (gapId.isBlank()) {
                failOption("Missing value for --confirmGap.");
                return;
            }
            printGapConfirmation(resolveGap(gapId));
            return;
        }
        ReadinessReport report = inspect();
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    private static ReadinessReport inspect() throws IOException {
        ReadinessReport report = new ReadinessReport();
        checkRepositoryRoot(report);
        checkModules(report);
        checkEntries(report);
        checkTemplates(report);
        checkGaps(report);
        return report;
    }

    private static void checkRepositoryRoot(final ReadinessReport report) {
        if (Files.isRegularFile(Path.of("pom.xml")) && Files.isRegularFile(Path.of("AGENTS.md"))) {
            report.pass("repo-root", "Current directory looks like zeroServer repository root.");
        } else {
            report.fail("repo-root", "Run this command from the zeroServer repository root.");
        }
    }

    private static void checkModules(final ReadinessReport report) {
        for (ModuleCheck module : MODULES) {
            if (Files.isDirectory(Path.of(module.name()))) {
                report.presentModule(module);
            } else {
                report.missingModule(module);
            }
        }
    }

    private static void checkEntries(final ReadinessReport report) {
        for (EntryCheck entry : ONBOARDING_ENTRIES) {
            if (Files.exists(entry.path())) {
                report.presentEntry(entry);
            } else {
                report.missingEntry(entry);
            }
        }
    }

    private static void checkTemplates(final ReadinessReport report) throws IOException {
        for (TemplateCheck template : TEMPLATES) {
            Path manifest = template.path().resolve("zero-scaffold.json.tpl");
            Path nextSteps = template.path().resolve("NEXT_STEPS.md.tpl");
            if (Files.isDirectory(template.path())
                    && Files.isRegularFile(manifest)
                    && Files.isRegularFile(nextSteps)) {
                report.presentTemplate(template);
            } else {
                report.missingTemplate(template);
            }
        }
    }

    private static void checkGaps(final ReadinessReport report) {
        for (GapProfile gap : GAP_PROFILES) {
            report.gap(gap, missingCandidateModules(gap));
        }
    }

    private static List<String> missingCandidateModules(final GapProfile gap) {
        List<String> missing = new ArrayList<>();
        for (String module : gap.candidateModules()) {
            if (module.startsWith("zero-") && !Files.isDirectory(Path.of(module))) {
                missing.add(module);
            }
        }
        return missing;
    }

    private static void printReport(final ReadinessReport report) {
        System.out.println("zeroServer framework readiness");
        System.out.println();
        System.out.println("Repository:");
        for (CheckLine line : report.repositoryChecks()) {
            printCheck(line);
        }

        System.out.println();
        System.out.println("Modules:");
        for (ModuleLine line : report.moduleLines()) {
            System.out.println("[" + statusLabel(line.present()) + "] module=" + line.module().name()
                    + "|status=" + line.module().status()
                    + "|role=" + line.module().role());
        }

        System.out.println();
        System.out.println("Onboarding entries:");
        for (EntryLine line : report.entryLines()) {
            System.out.println("[" + statusLabel(line.present()) + "] entry=" + line.entry().name()
                    + "|path=" + line.entry().path());
        }

        System.out.println();
        System.out.println("Local templates:");
        for (TemplateLine line : report.templateLines()) {
            System.out.println("[" + statusLabel(line.present()) + "] template=" + line.template().name()
                    + "|path=" + line.template().path());
        }

        System.out.println();
        System.out.println("Multi-type formal gaps:");
        for (GapLine line : report.gapLines()) {
            System.out.println("[GAP] id=" + line.gap().id()
                    + "|current=" + line.gap().currentState()
                    + "|entry=" + line.gap().entry()
                    + "|candidates=" + String.join(",", line.gap().candidateModules())
                    + "|missingCandidates=" + String.join(",", line.missingCandidateModules())
                    + "|requiresConfirmation=true"
                    + "|need=" + line.gap().need());
        }

        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-framework-readiness=failed"
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        System.out.println("zero-framework-readiness=ok"
                + "|modules=" + report.presentModuleCount()
                + "|entries=" + report.presentEntryCount()
                + "|templates=" + report.presentTemplateCount()
                + "|gapProfiles=" + report.gapLines().size()
                + "|missingFormalCandidates=" + report.missingFormalCandidateCount()
                + "|requiresConfirmation=true"
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/RunLocalPrototype.java --fromKeywords \"open world shard\" --projectName my-world-game --packageName group.zn.zero.generated.myworld --force");
        System.out.println("  java scripts/ZeroSimpleArchitectureAcceptance.java");
        System.out.println("  java scripts/ZeroOnboardingVerifier.java");
        System.out.println("  java scripts/ZeroBuildSmokeVerifier.java");
        System.out.println("  java scripts/ZeroProductionSafetyPacket.java");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --describeSlice gm-operation-context-contract");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --confirmSlice gm-operation-context-contract");
        System.out.println("  java scripts/ZeroFrameworkTargetAudit.java");
        System.out.println("  java scripts/ZeroGoalCompletionAudit.java");
        System.out.println("  java scripts/ZeroFrameworkGapLedger.java");
        System.out.println("  java scripts/ZeroModuleCatalog.java");
        System.out.println("  java scripts/NewLocalGame.java --recommend \"room aoi frame npc ranking world\"");
        System.out.println("  java scripts/ZeroFrameworkReadiness.java --listGaps");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --recommendFirstTrack");
        System.out.println("  java scripts/ZeroProtocolCodecBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroActorSchedulerBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroNetFrameBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroRpcPendingBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroRepositorySaveBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroCacheGetOrLoadBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroSceneMoveLoopBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroDemandStartSheet.java --keywords \"open world shard\"");
        System.out.println("  java scripts/ZeroDemandMatrixVerifier.java");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --recommend \"room ranking world\"");
        System.out.println("  java scripts/ZeroCapabilityRoadmap.java");
        System.out.println("  java scripts/ZeroFrameworkGapLedger.java");
        System.out.println("  java scripts/ZeroGoalCompletionAudit.java");
        System.out.println("  java scripts/ZeroReleaseHardeningReadiness.java");
        System.out.println("  java scripts/ZeroFrameworkReadiness.java --planGap room-matchmaking");
        System.out.println("  java scripts/ZeroFrameworkReadiness.java --confirmGap room-matchmaking");
        System.out.println("  java scripts/PlanScaffoldPromotion.java --projectDir target/my-game");
        System.out.println("  Read docs/framework-readiness.zh-CN.md and docs/capability-matrix.zh-CN.md");
        System.out.println();
        System.out.println("Note: readiness audit is not production acceptance, load testing or high-risk confirmation.");
    }

    private static void printCheck(final CheckLine line) {
        System.out.println("[" + line.status().label() + "] " + line.name() + " - " + line.message());
    }

    private static void printGapList() {
        System.out.println("zeroServer framework gap list");
        System.out.println();
        for (GapProfile gap : GAP_PROFILES) {
            List<String> missing = missingCandidateModules(gap);
            System.out.println("- id=" + gap.id()
                    + "|current=" + gap.currentState()
                    + "|entry=" + gap.entry()
                    + "|candidates=" + String.join(",", gap.candidateModules())
                    + "|missingCandidates=" + String.join(",", missing)
                    + "|requiresConfirmation=true");
        }
        System.out.println();
        System.out.println("zero-framework-gap-list=ok"
                + "|gapProfiles=" + GAP_PROFILES.size()
                + "|requiresConfirmation=true");
    }

    private static void printGapDescription(final GapProfile gap) {
        List<String> missing = missingCandidateModules(gap);
        System.out.println("# Framework Gap: " + gap.id());
        System.out.println();
        System.out.println("- Current state: `" + gap.currentState() + "`");
        System.out.println("- Current entry: `" + gap.entry() + "`");
        System.out.println("- Candidate modules: `" + String.join("`, `", gap.candidateModules()) + "`");
        System.out.println("- Missing candidate modules: `" + String.join("`, `", missing) + "`");
        System.out.println("- Requires confirmation: `true`");
        System.out.println("- Need: " + gap.need());
        System.out.println();
        System.out.println("Goals:");
        for (String goal : gap.goals()) {
            System.out.println("- " + goal);
        }
        System.out.println();
        System.out.println("Design questions:");
        for (String question : gap.designQuestions()) {
            System.out.println("- " + question);
        }
        System.out.println();
        System.out.println("Risk notes:");
        for (String risk : gap.riskNotes()) {
            System.out.println("- " + risk);
        }
        System.out.println();
        System.out.println("Verification focus:");
        for (String verification : gap.verificationFocus()) {
            System.out.println("- " + verification);
        }
        System.out.println();
        System.out.println("zero-framework-gap-description=ok"
                + "|gap=" + gap.id()
                + "|missingCandidates=" + missing.size()
                + "|requiresConfirmation=true");
    }

    private static void printGapPlan(final GapProfile gap, final String taskName) {
        List<String> missing = missingCandidateModules(gap);
        System.out.println("# Framework Gap Plan");
        System.out.println();
        System.out.println("- Gap: `" + gap.id() + "`");
        System.out.println("- Current state: `" + gap.currentState() + "`");
        System.out.println("- Current entry: `" + gap.entry() + "`");
        System.out.println("- Candidate modules: `" + String.join("`, `", gap.candidateModules()) + "`");
        System.out.println("- Missing candidate modules: `" + String.join("`, `", missing) + "`");
        System.out.println("- Suggested task directory: `tasks/active/" + taskName + "`");
        System.out.println();
        System.out.println("> This is a planning draft. Do not implement public API, thread model,");
        System.out.println("> protocol, storage, permission, logging standard or module dependency changes before user confirmation.");
        System.out.println();
        printRequirementsDraft(gap);
        printPlanDraft(gap);
        printRiskDraft(gap);
        printVerifyDraft(gap);
        System.out.println("zero-framework-gap-plan=ok"
                + "|gap=" + gap.id()
                + "|task=" + taskName
                + "|missingCandidates=" + missing.size()
                + "|requiresConfirmation=true");
    }

    private static void printGapConfirmation(final GapProfile gap) {
        List<String> missing = missingCandidateModules(gap);
        System.out.println("# Framework Gap Confirmation Packet");
        System.out.println();
        System.out.println("- Gap: `" + gap.id() + "`");
        System.out.println("- Current state: `" + gap.currentState() + "`");
        System.out.println("- Current entry: `" + gap.entry() + "`");
        System.out.println("- Candidate modules: `" + String.join("`, `", gap.candidateModules()) + "`");
        System.out.println("- Missing candidate modules: `" + String.join("`, `", missing) + "`");
        System.out.println("- Requires confirmation: `true`");
        System.out.println();
        System.out.println("## 为什么这是高风险");
        System.out.println();
        for (String risk : confirmationRiskReasons(gap)) {
            System.out.println("- " + risk);
        }
        System.out.println();
        System.out.println("## 影响哪些模块");
        System.out.println();
        for (String module : impactedModules(gap)) {
            System.out.println("- " + module);
        }
        System.out.println();
        System.out.println("## 可能破坏哪些行为");
        System.out.println();
        for (String behavior : potentialBreakages(gap)) {
            System.out.println("- " + behavior);
        }
        System.out.println();
        System.out.println("## 备选方案");
        System.out.println();
        for (String alternative : alternativePlans(gap)) {
            System.out.println("- " + alternative);
        }
        System.out.println();
        System.out.println("## 推荐方案");
        System.out.println();
        System.out.println("- " + recommendedApproach(gap));
        System.out.println();
        System.out.println("## 需要用户确认的问题");
        System.out.println();
        for (String question : confirmationQuestions(gap)) {
            System.out.println("- " + question);
        }
        System.out.println();
        System.out.println("zero-framework-gap-confirmation=ok"
                + "|gap=" + gap.id()
                + "|missingCandidates=" + missing.size()
                + "|requiresConfirmation=true");
    }

    private static void printRequirementsDraft(final GapProfile gap) {
        System.out.println("## REQUIREMENTS.md Draft");
        System.out.println();
        System.out.println("### 需求理解");
        System.out.println();
        System.out.println("将 `" + gap.id() + "` 从当前 `" + gap.currentState()
                + "` 状态推进到正式框架能力设计。当前入口为 `" + gap.entry() + "`。");
        System.out.println("该缺口仍未完成生产能力：" + gap.need());
        System.out.println();
        System.out.println("### 目标");
        for (String goal : gap.goals()) {
            System.out.println("- " + goal);
        }
        System.out.println();
        System.out.println("### 范围");
        System.out.println("- 候选模块或增强模块：" + String.join(", ", gap.candidateModules()) + "。");
        System.out.println("- 必须保留 local/prototype 与正式模块的边界。");
        System.out.println("- 必须先确认公共 API、线程模型、协议、存储、权限、日志字段和依赖方向。");
        System.out.println();
        System.out.println("### 非目标");
        System.out.println("- 不直接把本地模板或参考实现包装成生产承诺。");
        System.out.println("- 不在未确认前修改公共 API、协议格式、线程模型、存储格式或权限模型。");
        System.out.println("- 不默认连接外部中间件或 production profile。");
        System.out.println();
    }

    private static void printPlanDraft(final GapProfile gap) {
        System.out.println("## PLAN.md Draft");
        System.out.println();
        int step = 1;
        for (String question : gap.designQuestions()) {
            System.out.println(step++ + ". 设计确认：" + question + "。");
        }
        System.out.println(step++ + ". 定义 ErrorCode、日志字段、指标名称和 TraceId 传递要求。");
        System.out.println(step++ + ". 明确 Actor lane / 执行域 / 阻塞边界。");
        System.out.println(step++ + ". 明确 Repository / Cache / 降级策略。");
        System.out.println(step++ + ". 编写 focused test 覆盖正常路径、异常路径和线程归属。");
        System.out.println(step++ + ". 同步更新 `docs/module-map.md`、能力矩阵、专题文档和 CHANGELOG。");
        System.out.println();
        System.out.println("预计产物：");
        System.out.println("- 正式模块设计说明。");
        System.out.println("- focused test。");
        System.out.println("- 文档和迁移说明。");
        System.out.println("- 明确不兼容变更和高风险确认记录。");
        System.out.println();
    }

    private static void printRiskDraft(final GapProfile gap) {
        System.out.println("## RISK.md Draft");
        System.out.println();
        System.out.println("### 高风险项");
        System.out.println();
        for (String risk : gap.riskNotes()) {
            System.out.println("- " + risk);
        }
        System.out.println("- 公共 API、SPI、注解、协议 DSL 或 codegen 规则变化。");
        System.out.println("- 线程模型、Actor lane、执行域或队列背压变化。");
        System.out.println("- 存储格式、cache key、脏数据追踪或持久化流程变化。");
        System.out.println("- GM、RBAC、IP 白名单、审批流或审计字段变化。");
        System.out.println("- 日志字段标准、ErrorCode 结构、指标名称或告警阈值变化。");
        System.out.println();
        System.out.println("### 推荐处理");
        System.out.println();
        System.out.println("- 暂停实现，先确认 API / 线程 / 协议 / 存储 / 权限 / 日志字段边界。");
        System.out.println("- 如涉及模块依赖方向，先更新并评审 `docs/module-map.md`。");
        System.out.println("- 生产缺口必须逐项建立验证证据：" + gap.need());
        System.out.println();
    }

    private static void printVerifyDraft(final GapProfile gap) {
        System.out.println("## VERIFY.md Draft");
        System.out.println();
        System.out.println("### 自动验证");
        System.out.println();
        System.out.println("- [ ] `mvn -q -DskipTests install`");
        System.out.println("- [ ] `mvn -q test`");
        for (String verification : gap.verificationFocus()) {
            System.out.println("- [ ] " + verification);
        }
        System.out.println("- [ ] focused test 覆盖 ErrorCode、日志、指标和 TraceId。");
        System.out.println("- [ ] 如接入真实中间件，运行对应 external-tests。");
        System.out.println();
        System.out.println("### 未验证项");
        System.out.println();
        System.out.println("- 不把 readiness 或 local/prototype 脚手架摘要当作生产证明。");
        System.out.println("- 不把内存实现当作容量、长稳或分布式一致性证明。");
        System.out.println();
    }

    private static List<String> confirmationRiskReasons(final GapProfile gap) {
        List<String> reasons = new ArrayList<>(gap.riskNotes());
        addUnique(reasons, "该缺口会从 local/prototype 或 limited 入口推进为正式框架能力。");
        addUnique(reasons, "正式能力可能冻结公共 API、线程归属、协议语义、数据格式、日志字段或模块依赖方向。");
        addUnique(reasons, "一旦业务项目依赖这些语义，后续修改会带来兼容、迁移、性能和运维成本。");
        return reasons;
    }

    private static List<String> impactedModules(final GapProfile gap) {
        List<String> modules = new ArrayList<>(gap.candidateModules());
        switch (gap.id()) {
            case "room-matchmaking" -> addAllUnique(modules,
                    "zero-actor", "zero-game", "zero-net", "zero-rpc", "zero-log", "zero-monitor");
            case "aoi-state-sync" -> addAllUnique(modules,
                    "zero-scene", "zero-actor", "zero-protocol", "zero-net", "zero-rpc", "zero-log", "zero-monitor");
            case "frame-sync" -> addAllUnique(modules,
                    "zero-room", "zero-actor", "zero-protocol", "zero-net", "zero-log", "zero-monitor");
            case "npc-tick-ai" -> addAllUnique(modules,
                    "zero-scene", "zero-actor", "zero-hot-update", "zero-log", "zero-monitor");
            case "ranking-season" -> addAllUnique(modules,
                    "zero-data", "zero-cache", "zero-data-redis", "zero-gm", "zero-log", "zero-monitor");
            case "world-shard" -> addAllUnique(modules,
                    "zero-scene", "zero-actor", "zero-rpc", "zero-discovery-nacos", "zero-data", "zero-log",
                    "zero-monitor");
            case "production-network-governance" -> addAllUnique(modules,
                    "zero-protocol", "zero-game", "zero-log", "zero-monitor", "zero-server-starter-production");
            case "gm-security-operations" -> addAllUnique(modules,
                    "zero-log", "zero-monitor", "zero-rpc", "zero-server-starter-production");
            case "observability-production-standard" -> addAllUnique(modules,
                    "zero-server-starter", "zero-server-starter-production", "zero-hot-update", "zero-logic",
                    "zero-gm", "zero-benchmarks", "examples/observability-local");
            case "performance-baseline" -> addAllUnique(modules,
                    "zero-protocol", "zero-game", "zero-server-starter", "zero-server-starter-production");
            default -> addAllUnique(modules, "docs/module-map.md", "CHANGELOG.md");
        }
        addAllUnique(modules, "docs/module-map.md", "docs/capability-matrix.zh-CN.md", "CHANGELOG.md");
        return modules;
    }

    private static List<String> potentialBreakages(final GapProfile gap) {
        List<String> breakages = new ArrayList<>();
        switch (gap.id()) {
            case "room-matchmaking" -> addAllUnique(breakages,
                    "房间状态机变更可能破坏已有房间模板和后续业务房间生命周期假设。",
                    "广播顺序或跨服路由语义变化可能导致消息乱序、重复结算或玩家状态不一致。");
            case "aoi-state-sync" -> addAllUnique(breakages,
                    "AOI 规则变化可能导致玩家可见实体集合不一致。",
                    "delta / snapshot 协议变化可能破坏客户端兼容和带宽预算。");
            case "frame-sync" -> addAllUnique(breakages,
                    "帧时钟和输入收集语义变化可能破坏客户端同步。",
                    "补帧、回滚或观战模型变化可能导致状态重放不一致。");
            case "npc-tick-ai" -> addAllUnique(breakages,
                    "tick 调度策略变化可能导致队列积压、NPC 延迟或线程归属错误。",
                    "行为 adapter 变化可能影响热更、插件化和业务隔离。");
            case "ranking-season" -> addAllUnique(breakages,
                    "榜单 key、排序和赛季切换语义变化可能破坏数据兼容。",
                    "结算奖励幂等策略不清晰可能导致重复发奖或漏发。");
            case "world-shard" -> addAllUnique(breakages,
                    "分片迁移协议变化可能导致实体丢失、重复归属或状态交接失败。",
                    "跨服可见性和广播语义变化可能导致客户端状态不一致。");
            case "production-network-governance" -> addAllUnique(breakages,
                    "握手、鉴权或心跳语义变化可能破坏已有客户端连接流程。",
                    "限流和重连策略不当可能导致误踢、重连风暴或 IO 线程阻塞。");
            case "gm-security-operations" -> addAllUnique(breakages,
                    "RBAC、审批或审计字段变化可能破坏后台操作兼容。",
                    "审计失败处理不当可能导致高危操作未记录或误阻断。");
            case "observability-production-standard" -> addAllUnique(breakages,
                    "日志字段或 ErrorCode 结构变化可能破坏日志消费、告警和审计链路。",
                    "指标标签设计不当可能导致高基数、采样失真或监控成本失控。",
                    "GM 提交状态压缩或不可比 benchmark 可能诱导错误重试和错误性能结论。");
            case "performance-baseline" -> addAllUnique(breakages,
                    "错误的性能阈值可能阻塞正常开发或掩盖真实性能回退。",
                    "压测口径不稳定可能误导容量规划和生产部署。");
            default -> addUnique(breakages, "正式语义变化可能破坏现有 local/prototype 假设。");
        }
        addUnique(breakages, "模块依赖方向变化若未同步 `docs/module-map.md`，会破坏架构边界。");
        return breakages;
    }

    private static List<String> alternativePlans(final GapProfile gap) {
        List<String> alternatives = new ArrayList<>();
        addUnique(alternatives, "方案 A：继续保持 local/prototype，只增强文档、模板和 smoke，不冻结正式契约。");
        addUnique(alternatives, "方案 B：先做正式设计文档和 focused test 计划，暂不创建 Maven 模块。");
        addUnique(alternatives, "方案 C：在用户确认后小步创建候选模块，只暴露最小 API，并保持 local 模板不变。");
        addUnique(alternatives, "方案 D：直接大规模重构并落地完整生产能力。该方案不推荐，因为风险和验证面过大。");
        if (!missingCandidateModules(gap).isEmpty()) {
            addUnique(alternatives, "方案 E：先保留候选模块缺失状态，仅通过 `--planGap` 输出任务草稿等待确认。");
        }
        return alternatives;
    }

    private static String recommendedApproach(final GapProfile gap) {
        if ("production-network-governance".equals(gap.id())) {
            return "生产网络 minimum slice 已实现并验证；保留 `productionReady=false`，未来扩展按 TLS、"
                    + "真实鉴权、多传输、完整网关或容量证据另建高风险任务。";
        }
        if ("observability-production-standard".equals(gap.id())) {
            return "可观测性 minimum slice 已实现并保持 `productionReady=false`；保留 OFRT 回归，"
                    + "后续把 production sink、HTTP endpoint、远程导出、容量和长稳分别建档确认。"
                    + "旧 S4C-02 只进入 rebaseline-review，不直接沿用旧字段草案。";
        }
        if ("gm-security-operations".equals(gap.id())) {
            return "构造前安全归因、真实 ErrorCode 和四态提交底座已由可观测性切片提供；旧 S4C-02 "
                    + "只进入 rebaseline-review。先按新模型复核 RBAC、IP 白名单、审批流与入口鉴权，"
                    + "再建立独立高风险确认包。";
        }
        return "推荐采用方案 B -> 方案 C：先用 `--planGap " + gap.id()
                + "` 建立任务草稿和确认记录，经用户确认 API / 线程 / 协议 / 存储 / 权限 / 日志字段边界后，"
                + "再以 focused test 驱动最小正式模块或增强模块实现。";
    }

    private static List<String> confirmationQuestions(final GapProfile gap) {
        List<String> questions = new ArrayList<>();
        for (String question : gap.designQuestions()) {
            addUnique(questions, "是否确认：" + question + "？");
        }
        addUnique(questions, "是否允许创建或增强候选模块：" + String.join(", ", gap.candidateModules()) + "？");
        addUnique(questions, "是否允许新增公共 API / SPI？若允许，兼容策略是什么？");
        addUnique(questions, "是否允许新增或调整协议字段、协议 ID、编解码格式或 codegen 规则？");
        addUnique(questions, "是否允许调整 Actor lane、执行域、队列背压或线程归属？");
        addUnique(questions, "是否需要定义 Repository / Cache / 持久化 / 降级策略？");
        addUnique(questions, "是否需要同步定义 ErrorCode、日志字段、指标名称、TraceId 和告警规则？");
        addUnique(questions, "是否需要更新 `docs/module-map.md` 并声明模块依赖方向？");
        addUnique(questions, "本轮是否只允许设计文档和 focused test，不进入正式实现？");
        return questions;
    }

    private static void addAllUnique(final List<String> target, final String... values) {
        for (String value : values) {
            addUnique(target, value);
        }
    }

    private static void addUnique(final List<String> target, final String value) {
        if (!target.contains(value)) {
            target.add(value);
        }
    }

    private static String statusLabel(final boolean present) {
        return present ? "PASS" : "MISS";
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

    private static String optionValue(final String[] args, final String option) {
        for (int index = 0; index < args.length - 1; index++) {
            if (option.equalsIgnoreCase(args[index])) {
                return args[index + 1];
            }
        }
        return "";
    }

    private static GapProfile resolveGap(final String id) {
        for (GapProfile gap : GAP_PROFILES) {
            if (gap.id().equalsIgnoreCase(id)) {
                return gap;
            }
        }
        System.err.println("Unknown gap id: " + id);
        System.err.println("Run `java scripts/ZeroFrameworkReadiness.java --listGaps` to see supported gap ids.");
        System.exit(1);
        throw new IllegalArgumentException("Unknown gap id: " + id);
    }

    private static String defaultTaskName(final GapProfile gap) {
        return LocalDate.now().format(DateTimeFormatter.BASIC_ISO_DATE)
                + "-plan-" + gap.id();
    }

    private static void failOption(final String message) {
        System.err.println(message);
        System.err.println("Run `java scripts/ZeroFrameworkReadiness.java --help` for usage.");
        System.exit(1);
    }

    private static void printHelp() {
        System.out.println("zeroServer framework readiness audit");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroFrameworkReadiness.java");
        System.out.println("  java scripts/ZeroFrameworkReadiness.java --listGaps");
        System.out.println("  java scripts/ZeroFrameworkReadiness.java --describeGap room-matchmaking");
        System.out.println("  java scripts/ZeroFrameworkReadiness.java --planGap room-matchmaking");
        System.out.println("  java scripts/ZeroFrameworkReadiness.java --confirmGap room-matchmaking");
        System.out.println("  java scripts/ZeroFrameworkReadiness.java --planGap room-matchmaking --taskName 20260709-promote-room");
        System.out.println("  java scripts/ZeroFrameworkReadiness.java --help");
        System.out.println();
        System.out.println("Checks:");
        System.out.println("  repository root, framework modules, onboarding docs, scaffold scripts, local templates");
        System.out.println("  multi-type game formal capability gaps and high-risk confirmation boundaries");
        System.out.println();
        System.out.println("Gap options:");
        System.out.println("  --listGaps            Print supported formal gap ids.");
        System.out.println("  --describeGap <id>    Print one gap profile.");
        System.out.println("  --planGap <id>        Print REQUIREMENTS / PLAN / RISK / VERIFY drafts.");
        System.out.println("  --confirmGap <id>     Print an AGENTS.md high-risk confirmation packet.");
        System.out.println("  --taskName <name>     Suggested task directory name for --planGap.");
        System.out.println();
        System.out.println("This tool is read-only. It does not create modules, start Docker or prove production readiness.");
    }

    /**
     * 模块检查定义。
     *
     * @param name 模块目录名称。
     * @param status 当前能力状态。
     * @param role 模块职责摘要。
     */
    private record ModuleCheck(String name, String status, String role) {
    }

    /**
     * 入口文件检查定义。
     *
     * @param name 入口名称。
     * @param path 入口文件路径。
     */
    private record EntryCheck(String name, Path path) {
    }

    /**
     * 本地模板检查定义。
     *
     * @param name 模板名称。
     * @param path 模板目录路径。
     */
    private record TemplateCheck(String name, Path path) {
    }

    /**
     * 正式能力缺口定义。
     *
     * @param id 缺口标识。
     * @param currentState 当前入口状态。
     * @param entry 当前可用入口。
     * @param candidateModules 候选正式模块或增强模块。
     * @param need 仍需补齐的能力。
     * @param goals 推进目标。
     * @param designQuestions 需要先确认的设计问题。
     * @param riskNotes 缺口专属风险提示。
     * @param verificationFocus 验证重点。
     */
    private record GapProfile(
            String id,
            String currentState,
            String entry,
            List<String> candidateModules,
            String need,
            List<String> goals,
            List<String> designQuestions,
            List<String> riskNotes,
            List<String> verificationFocus) {
    }

    /**
     * 基础检查状态。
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
     * 基础检查输出行。
     *
     * @param status 检查状态。
     * @param name 检查名称。
     * @param message 检查说明。
     */
    private record CheckLine(CheckStatus status, String name, String message) {
    }

    /**
     * 模块输出行。
     *
     * @param module 模块定义。
     * @param present 是否存在。
     */
    private record ModuleLine(ModuleCheck module, boolean present) {
    }

    /**
     * 入口输出行。
     *
     * @param entry 入口定义。
     * @param present 是否存在。
     */
    private record EntryLine(EntryCheck entry, boolean present) {
    }

    /**
     * 模板输出行。
     *
     * @param template 模板定义。
     * @param present 是否存在。
     */
    private record TemplateLine(TemplateCheck template, boolean present) {
    }

    /**
     * 缺口输出行。
     *
     * @param gap 缺口定义。
     * @param missingCandidateModules 当前缺失的候选正式模块。
     */
    private record GapLine(GapProfile gap, List<String> missingCandidateModules) {
    }

    /**
     * readiness 审计报告。
     */
    private static final class ReadinessReport {

        /**
         * 仓库基础检查结果。
         */
        private final List<CheckLine> repositoryChecks = new ArrayList<>();

        /**
         * 模块检查结果。
         */
        private final List<ModuleLine> moduleLines = new ArrayList<>();

        /**
         * 入口检查结果。
         */
        private final List<EntryLine> entryLines = new ArrayList<>();

        /**
         * 模板检查结果。
         */
        private final List<TemplateLine> templateLines = new ArrayList<>();

        /**
         * 正式能力缺口结果。
         */
        private final List<GapLine> gapLines = new ArrayList<>();

        private void pass(final String name, final String message) {
            repositoryChecks.add(new CheckLine(CheckStatus.PASS, name, message));
        }

        private void fail(final String name, final String message) {
            repositoryChecks.add(new CheckLine(CheckStatus.FAIL, name, message));
        }

        private void presentModule(final ModuleCheck module) {
            moduleLines.add(new ModuleLine(module, true));
        }

        private void missingModule(final ModuleCheck module) {
            moduleLines.add(new ModuleLine(module, false));
        }

        private void presentEntry(final EntryCheck entry) {
            entryLines.add(new EntryLine(entry, true));
        }

        private void missingEntry(final EntryCheck entry) {
            entryLines.add(new EntryLine(entry, false));
        }

        private void presentTemplate(final TemplateCheck template) {
            templateLines.add(new TemplateLine(template, true));
        }

        private void missingTemplate(final TemplateCheck template) {
            templateLines.add(new TemplateLine(template, false));
        }

        private void gap(final GapProfile gap, final List<String> missingCandidateModules) {
            gapLines.add(new GapLine(gap, List.copyOf(missingCandidateModules)));
        }

        private List<CheckLine> repositoryChecks() {
            return List.copyOf(repositoryChecks);
        }

        private List<ModuleLine> moduleLines() {
            return List.copyOf(moduleLines);
        }

        private List<EntryLine> entryLines() {
            return List.copyOf(entryLines);
        }

        private List<TemplateLine> templateLines() {
            return List.copyOf(templateLines);
        }

        private List<GapLine> gapLines() {
            return List.copyOf(gapLines);
        }

        private boolean hasErrors() {
            return repositoryChecks.stream().anyMatch(line -> line.status() == CheckStatus.FAIL)
                    || moduleLines.stream().anyMatch(line -> !line.present())
                    || entryLines.stream().anyMatch(line -> !line.present())
                    || templateLines.stream().anyMatch(line -> !line.present());
        }

        private long errorCount() {
            return repositoryChecks.stream().filter(line -> line.status() == CheckStatus.FAIL).count()
                    + moduleLines.stream().filter(line -> !line.present()).count()
                    + entryLines.stream().filter(line -> !line.present()).count()
                    + templateLines.stream().filter(line -> !line.present()).count();
        }

        private long warningCount() {
            return 0;
        }

        private long presentModuleCount() {
            return moduleLines.stream().filter(ModuleLine::present).count();
        }

        private long presentEntryCount() {
            return entryLines.stream().filter(EntryLine::present).count();
        }

        private long presentTemplateCount() {
            return templateLines.stream().filter(TemplateLine::present).count();
        }

        private long missingFormalCandidateCount() {
            return gapLines.stream().mapToLong(line -> line.missingCandidateModules().size()).sum();
        }
    }
}
