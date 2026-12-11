import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;

/**
 * zeroServer 需求驱动组件栈只读建议工具。
 *
 * <p>该工具把业务关键词映射到当前可用的本地模板、模块、文档、验证命令、性能 track 和正式能力缺口。
 * 它只读取仓库文件系统，不生成项目，不创建模块，不修改公共 API，也不代表高风险变更已经被确认。</p>
 *
 * @author zn
 */
public final class ZeroGameStackAdvisor {

    /**
     * 当前第一批需求组件栈。
     */
    private static final List<StackProfile> STACKS = List.of(
            new StackProfile(
                    "local-rpg",
                    "RPG / 普通在线游戏本地闭环",
                    "prototype",
                    List.of("local", "rpg", "player", "scene", "starter", "最小", "玩家", "场景"),
                    "local",
                    "scripts/NewLocalGame.java --template local",
                    List.of("zero-server-starter", "zero-game", "zero-player", "zero-scene", "zero-data",
                            "zero-cache", "zero-log", "zero-monitor"),
                    List.of(),
                    List.of(
                            new RequiredPath("quickstart", Path.of("docs", "quickstart.zh-CN.md")),
                            new RequiredPath("minimal-example", Path.of("examples", "rpg-minimal", "pom.xml")),
                            new RequiredPath("local-template", Path.of("templates", "local-game-scaffold")),
                            new RequiredPath("starter", Path.of("zero-server-starter", "pom.xml"))),
                    List.of("protocol-codec", "actor-scheduler", "scene-move-loop"),
                    List.of("玩家登录 / 加载", "进入场景 / 移动", "Repository / Cache 本地闭环", "日志和指标 smoke"),
                    List.of("账号鉴权、断线重连、正式 AOI、生产连接治理和容量验证仍待推进。"),
                    List.of(
                            "java scripts/NewLocalGame.java --template local --projectName my-rpg --outputDir target/my-rpg",
                            "java scripts/RunLocalScaffold.java --projectDir target/my-rpg",
                            "java scripts/PlanScaffoldPromotion.java --projectDir target/my-rpg")),
            new StackProfile(
                    "room-matchmaking",
                    "房间 / 匹配 / 小局对战",
                    "prototype",
                    List.of("room", "match", "matchmaking", "battle", "lobby", "房间", "匹配", "对战", "小局"),
                    "room",
                    "scripts/NewLocalGame.java --template room",
                    List.of("zero-game", "zero-actor", "zero-event", "zero-log", "zero-monitor"),
                    List.of("zero-room", "zero-matchmaking"),
                    List.of(
                            new RequiredPath("room-template", Path.of("templates", "room-game-scaffold")),
                            new RequiredPath("scaffold-script", Path.of("scripts", "NewLocalGame.java")),
                            new RequiredPath("promotion-doc", Path.of("docs", "scaffold-production-promotion.zh-CN.md")),
                            new RequiredPath("room-component-contract",
                                    Path.of("docs", "room-component-minimum-contract.zh-CN.md"))),
                    List.of("actor-scheduler", "rpc-pending", "net-frame"),
                    List.of("房间创建 / 加入 / 准备 / 开始", "Actor lane 串行化房间状态", "房间日志和指标"),
                    List.of("正式房间生命周期、匹配、广播、断线恢复、观战、结算和跨服房间仍待设计。"),
                    List.of(
                            "java scripts/NewLocalGame.java --template room --projectName my-room-game --outputDir target/my-room-game",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                                    + "room-component-minimum-contract",
                            "java scripts/ZeroFrameworkReadiness.java --planGap room-matchmaking",
                            "java scripts/ZeroFrameworkReadiness.java --confirmGap room-matchmaking")),
            new StackProfile(
                    "scene-sync",
                    "RPG 场景同步 / 简单 AOI",
                    "prototype",
                    List.of("scene", "aoi", "sync", "state", "rpg", "场景", "同步", "可见", "状态"),
                    "scene-sync",
                    "scripts/NewLocalGame.java --template scene-sync",
                    List.of("zero-scene", "zero-player", "zero-game", "zero-actor", "zero-cache"),
                    List.of("zero-aoi", "zero-state-sync"),
                    List.of(
                            new RequiredPath("scene-template", Path.of("templates", "scene-sync-scaffold")),
                            new RequiredPath("scene-module", Path.of("zero-scene", "pom.xml")),
                            new RequiredPath("scaffold-script", Path.of("scripts", "NewLocalGame.java")),
                            new RequiredPath("aoi-state-sync-contract",
                                    Path.of("docs", "aoi-state-sync-minimum-contract.zh-CN.md"))),
                    List.of("scene-move-loop", "actor-scheduler", "net-frame"),
                    List.of("进入场景 / 移动 / 离开", "实体列表和可见性查询", "Actor lane 串行化场景状态"),
                    List.of("正式 AOI、delta 压缩、客户端快照协议、广播和跨服迁移仍待设计。"),
                    List.of(
                            "java scripts/NewLocalGame.java --template scene-sync --projectName my-scene-game --outputDir target/my-scene-game",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                                    + "aoi-state-sync-minimum-contract",
                            "java scripts/ZeroFrameworkReadiness.java --planGap aoi-state-sync",
                            "java scripts/ZeroPerformanceBaseline.java --describeTrack scene-move-loop")),
            new StackProfile(
                    "frame-sync",
                    "帧同步 / lockstep",
                    "prototype",
                    List.of("frame", "lockstep", "input", "rollback", "帧", "帧同步", "回滚", "输入"),
                    "frame-sync",
                    "scripts/NewLocalGame.java --template frame-sync",
                    List.of("zero-game", "zero-actor", "zero-protocol", "zero-net"),
                    List.of("zero-frame-sync"),
                    List.of(
                            new RequiredPath("frame-template", Path.of("templates", "frame-sync-scaffold")),
                            new RequiredPath("protocol-doc", Path.of("docs", "protocol-dsl.zh-CN.md")),
                            new RequiredPath("frame-sync-contract",
                                    Path.of("docs", "frame-sync-minimum-contract.zh-CN.md")),
                            new RequiredPath("scaffold-script", Path.of("scripts", "NewLocalGame.java"))),
                    List.of("protocol-codec", "actor-scheduler", "net-frame"),
                    List.of("固定帧输入收集", "帧推进和快照摘要", "本地 generated BO 接入"),
                    List.of("正式帧时钟、补帧、回滚、观战、可靠广播和反作弊仍待设计。"),
                    List.of(
                            "java scripts/NewLocalGame.java --template frame-sync --projectName my-frame-game --outputDir target/my-frame-game",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                                    + "frame-sync-minimum-contract",
                            "java scripts/ZeroFrameworkReadiness.java --planGap frame-sync",
                            "java scripts/ZeroPerformanceBaseline.java --describeTrack protocol-codec")),
            new StackProfile(
                    "npc-tick-ai",
                    "AI NPC / tick 调度",
                    "prototype",
                    List.of("npc", "ai", "tick", "behavior", "path", "npc", "人工智能", "行为", "定时"),
                    "npc-tick",
                    "scripts/NewLocalGame.java --template npc-tick",
                    List.of("zero-game", "zero-actor", "zero-event", "zero-monitor"),
                    List.of("zero-npc", "zero-tick"),
                    List.of(
                            new RequiredPath("npc-template", Path.of("templates", "npc-tick-scaffold")),
                            new RequiredPath("scaffold-script", Path.of("scripts", "NewLocalGame.java")),
                            new RequiredPath("npc-tick-contract",
                                    Path.of("docs", "npc-tick-minimum-contract.zh-CN.md")),
                            new RequiredPath("threading-doc", Path.of("docs", "threading-model.zh-CN.md"))),
                    List.of("actor-scheduler", "scene-move-loop", "performance-baseline"),
                    List.of("NPC 生成", "行为切换", "tick 推进", "调度指标 smoke"),
                    List.of("正式 NPC 生命周期、行为树 / 状态机 adapter、寻路、tick 预算和背压仍待设计。"),
                    List.of(
                            "java scripts/NewLocalGame.java --template npc-tick --projectName my-npc-game --outputDir target/my-npc-game",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                                    + "npc-tick-minimum-contract",
                            "java scripts/ZeroFrameworkReadiness.java --planGap npc-tick-ai",
                            "java scripts/ZeroPerformanceBaseline.java --describeTrack actor-scheduler")),
            new StackProfile(
                    "ranking-season",
                    "排行榜 / 赛季",
                    "prototype",
                    List.of("ranking", "rank", "season", "score", "leaderboard", "排行", "排行榜", "赛季", "积分"),
                    "ranking-season",
                    "scripts/NewLocalGame.java --template ranking-season",
                    List.of("zero-cache", "zero-data", "zero-data-redis", "zero-game", "zero-log"),
                    List.of("zero-ranking", "zero-season"),
                    List.of(
                            new RequiredPath("ranking-template", Path.of("templates", "ranking-season-scaffold")),
                            new RequiredPath("cache-module", Path.of("zero-cache", "pom.xml")),
                            new RequiredPath("ranking-season-contract",
                                    Path.of("docs", "ranking-season-minimum-contract.zh-CN.md")),
                            new RequiredPath("data-cache-doc", Path.of("docs", "data-cache.zh-CN.md"))),
                    List.of("cache-get-or-load", "repository-save", "rpc-pending"),
                    List.of("积分提交", "Top 查询", "玩家排名查询", "赛季切换"),
                    List.of("正式 Redis sorted set、跨服榜、结算奖励、幂等补偿和容量边界仍待设计。"),
                    List.of(
                            "java scripts/NewLocalGame.java --template ranking-season --projectName my-ranking-game --outputDir target/my-ranking-game",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                                    + "ranking-season-minimum-contract",
                            "java scripts/ZeroFrameworkReadiness.java --planGap ranking-season",
                            "java scripts/ZeroPerformanceBaseline.java --describeTrack cache-get-or-load")),
            new StackProfile(
                    "world-shard",
                    "开放世界 / 分片迁移",
                    "prototype",
                    List.of("world", "shard", "open", "transfer", "migration", "开放世界", "分片", "迁移", "跨服"),
                    "world-shard",
                    "scripts/NewLocalGame.java --template world-shard",
                    List.of("zero-scene", "zero-actor", "zero-rpc", "zero-discovery-nacos", "zero-data",
                            "zero-log", "zero-monitor"),
                    List.of("zero-world", "zero-shard"),
                    List.of(
                            new RequiredPath("world-template", Path.of("templates", "world-shard-scaffold")),
                            new RequiredPath("rpc-module", Path.of("zero-rpc", "pom.xml")),
                            new RequiredPath("discovery-module", Path.of("zero-discovery-nacos", "pom.xml")),
                            new RequiredPath("world-shard-contract",
                                    Path.of("docs", "world-shard-minimum-contract.zh-CN.md"))),
                    List.of("scene-move-loop", "rpc-pending", "repository-save", "net-frame"),
                    List.of("进入世界", "实体移动", "分片迁移", "状态查询"),
                    List.of("正式世界分片、状态交接、跨服广播、AOI 拼接和一致性协议仍待设计。"),
                    List.of(
                            "java scripts/NewLocalGame.java --template world-shard --projectName my-world-game --outputDir target/my-world-game",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                                    + "world-shard-minimum-contract",
                            "java scripts/ZeroFrameworkReadiness.java --planGap world-shard",
                            "java scripts/ZeroFrameworkReadiness.java --confirmGap world-shard")),
            new StackProfile(
                    "production-adapter",
                    "生产 Adapter opt-in 装配",
                    "limited",
                    List.of("production", "adapter", "kafka", "mongo", "redis", "postgres", "nacos", "生产", "适配器"),
                    "",
                    "zero-server-starter-production",
                    List.of("zero-server-starter-production", "zero-rpc-kafka", "zero-data-mongo", "zero-data-redis",
                            "zero-data-postgresql", "zero-discovery-nacos", "zero-log", "zero-monitor"),
                    List.of(),
                    List.of(
                            new RequiredPath("production-starter", Path.of("zero-server-starter-production", "pom.xml")),
                            new RequiredPath("runtime-profile-doc",
                                    Path.of("docs", "stage-4-runtime-profile-opt-in.zh-CN.md")),
                            new RequiredPath("architecture-guard", Path.of("scripts", "ZeroArchitectureGuard.java"))),
                    List.of("rpc-pending", "repository-save", "cache-get-or-load", "net-frame"),
                    List.of("真实 Adapter 显式启用", "缺配置 fail-fast", "脱敏装配诊断", "健康检查前置"),
                    List.of("全量生产运维模板、故障演练、GM 安全治理和真实容量验证仍待补齐。"),
                    List.of(
                            "java scripts/ZeroArchitectureGuard.java",
                            "java scripts/ZeroFrameworkReadiness.java --confirmGap production-network-governance",
                            "java scripts/ZeroPerformanceBaseline.java --confirmTrack performance-baseline")),
            new StackProfile(
                    "performance-baseline",
                    "关键路径性能基线",
                    "planned",
                    List.of("performance", "baseline", "jmh", "load", "benchmark", "性能", "基线", "压测"),
                    "",
                    "scripts/ZeroPerformanceBaseline.java",
                    List.of("zero-protocol", "zero-actor", "zero-net", "zero-rpc", "zero-data", "zero-cache",
                            "zero-scene"),
                    List.of(),
                    List.of(
                            new RequiredPath("performance-doc", Path.of("docs", "performance-baseline.zh-CN.md")),
                            new RequiredPath("protocol-codec-evidence",
                                    Path.of("docs", "protocol-codec-performance-evidence.zh-CN.md")),
                            new RequiredPath("protocol-codec-readiness-doc",
                                    Path.of("docs", "protocol-codec-benchmark-readiness.zh-CN.md")),
                            new RequiredPath("protocol-codec-readiness-script",
                                    Path.of("scripts", "ZeroProtocolCodecBenchmarkReadiness.java")),
                            new RequiredPath("actor-scheduler-evidence",
                                    Path.of("docs", "actor-scheduler-performance-evidence.zh-CN.md")),
                            new RequiredPath("actor-scheduler-readiness-script",
                                    Path.of("scripts", "ZeroActorSchedulerBenchmarkReadiness.java")),
                            new RequiredPath("net-frame-evidence",
                                    Path.of("docs", "net-frame-performance-evidence.zh-CN.md")),
                            new RequiredPath("net-frame-readiness-script",
                                    Path.of("scripts", "ZeroNetFrameBenchmarkReadiness.java")),
                            new RequiredPath("rpc-pending-evidence",
                                    Path.of("docs", "rpc-pending-performance-evidence.zh-CN.md")),
                            new RequiredPath("rpc-pending-readiness-script",
                                    Path.of("scripts", "ZeroRpcPendingBenchmarkReadiness.java")),
                            new RequiredPath("repository-save-evidence",
                                    Path.of("docs", "repository-save-performance-evidence.zh-CN.md")),
                            new RequiredPath("repository-save-readiness-script",
                                    Path.of("scripts", "ZeroRepositorySaveBenchmarkReadiness.java")),
                            new RequiredPath("cache-get-or-load-evidence",
                                    Path.of("docs", "cache-get-or-load-performance-evidence.zh-CN.md")),
                            new RequiredPath("cache-get-or-load-readiness-script",
                                    Path.of("scripts", "ZeroCacheGetOrLoadBenchmarkReadiness.java")),
                            new RequiredPath("scene-move-loop-evidence",
                                    Path.of("docs", "scene-move-loop-performance-evidence.zh-CN.md")),
                            new RequiredPath("scene-move-loop-readiness-script",
                                    Path.of("scripts", "ZeroSceneMoveLoopBenchmarkReadiness.java")),
                            new RequiredPath("performance-script", Path.of("scripts", "ZeroPerformanceBaseline.java")),
                            new RequiredPath("stage-plan", Path.of("docs", "stage-4-task-packages.zh-CN.md"))),
                    List.of("protocol-codec", "actor-scheduler", "net-frame", "rpc-pending", "repository-save",
                            "cache-get-or-load", "scene-move-loop"),
                    List.of("性能证据覆盖审计", "track 建档草稿", "高风险确认包", "后续 JMH / 压测入口规划"),
                    List.of("当前只读审计不证明生产容量；JMH、阈值和 CI 门禁必须单独确认。"),
                    List.of(
                            "java scripts/ZeroPerformanceBaseline.java",
                            "java scripts/ZeroPerformanceBaseline.java --recommendFirstTrack",
                            "java scripts/ZeroProtocolCodecBenchmarkReadiness.java",
                            "java scripts/ZeroActorSchedulerBenchmarkReadiness.java",
                            "java scripts/ZeroNetFrameBenchmarkReadiness.java",
                            "java scripts/ZeroRpcPendingBenchmarkReadiness.java",
                            "java scripts/ZeroRepositorySaveBenchmarkReadiness.java",
                            "java scripts/ZeroCacheGetOrLoadBenchmarkReadiness.java",
                            "java scripts/ZeroSceneMoveLoopBenchmarkReadiness.java",
                            "java scripts/ZeroPerformanceBaseline.java --planTrack actor-scheduler",
                            "java scripts/ZeroPerformanceBaseline.java --planTrack net-frame",
                            "java scripts/ZeroPerformanceBaseline.java --planTrack rpc-pending",
                            "java scripts/ZeroPerformanceBaseline.java --planTrack repository-save",
                            "java scripts/ZeroPerformanceBaseline.java --planTrack cache-get-or-load",
                            "java scripts/ZeroPerformanceBaseline.java --planTrack scene-move-loop",
                            "java scripts/ZeroPerformanceBaseline.java --confirmTrack performance-baseline")));

    private ZeroGameStackAdvisor() {
    }

    /**
     * 运行组件栈 Advisor。
     *
     * @param args 命令行参数。
     * @throws IOException 文件系统读取失败时抛出。
     */
    public static void main(final String[] args) throws IOException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        if (hasFlag(args, "--listStacks")) {
            printStackList();
            return;
        }
        String query = optionValue(args, "--recommend", "--recommendStack", "--recommend-stack");
        if (query != null) {
            printRecommendations(query);
            return;
        }
        String recipeQuery = optionValue(args, "--recipe", "--recipeKeywords", "--recipe-keywords");
        if (recipeQuery != null) {
            printStackRecipe(resolveRecommendedStack(recipeQuery), "keywords: " + recipeQuery);
            return;
        }
        String recipeId = optionValue(args, "--recipeStack", "--recipe-stack");
        if (recipeId != null) {
            printStackRecipe(resolveStack(recipeId), "stack: " + recipeId);
            return;
        }
        String describeId = optionValue(args, "--describeStack", "--describe-stack");
        if (describeId != null) {
            printStackDescription(resolveStack(describeId));
            return;
        }
        String planId = optionValue(args, "--planStack", "--plan-stack");
        if (planId != null) {
            String taskName = optionValue(args, "--taskName", "--task-name");
            StackProfile stack = resolveStack(planId);
            printStackPlan(stack, taskName == null ? defaultTaskName(stack) : taskName);
            return;
        }
        String confirmId = optionValue(args, "--confirmStack", "--confirm-stack");
        if (confirmId != null) {
            printStackConfirmation(resolveStack(confirmId));
            return;
        }
        StackReport report = inspect();
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    private static StackReport inspect() {
        StackReport report = new StackReport();
        if (Files.isRegularFile(Path.of("pom.xml")) && Files.isRegularFile(Path.of("AGENTS.md"))) {
            report.pass("repo-root", "Current directory looks like zeroServer repository root.");
        } else {
            report.fail("repo-root", "Run this command from the zeroServer repository root.");
        }
        for (StackProfile stack : STACKS) {
            report.stack(stack, missingRequiredPaths(stack), missingCandidateModules(stack));
        }
        return report;
    }

    private static void printReport(final StackReport report) {
        System.out.println("zeroServer game stack advisor");
        System.out.println();
        System.out.println("Repository:");
        for (CheckLine line : report.checks()) {
            System.out.println("[" + line.status().label() + "] " + line.name() + " - " + line.message());
        }
        System.out.println();
        System.out.println("Stacks:");
        for (StackLine line : report.stacks()) {
            StackProfile stack = line.stack();
            int requiredCount = stack.requiredPaths().size();
            int presentCount = requiredCount - line.missingRequiredPaths().size();
            System.out.println("[STACK] id=" + stack.id()
                    + "|status=" + stack.status()
                    + "|template=" + printable(stack.template())
                    + "|required=" + presentCount + "/" + requiredCount
                    + "|modules=" + String.join(",", stack.currentModules())
                    + "|candidateMissing=" + String.join(",", line.missingCandidateModules())
                    + "|requiresConfirmation=true");
        }
        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-game-stack-advisor=failed"
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        System.out.println("zero-game-stack-advisor=ok"
                + "|stacks=" + STACKS.size()
                + "|prototype=" + countStatus("prototype")
                + "|limited=" + countStatus("limited")
                + "|planned=" + countStatus("planned")
                + "|requiresConfirmation=true"
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --recommend \"room ranking world\"");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --recipe \"open world shard\"");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --describeStack room-matchmaking");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --planStack world-shard");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --confirmStack production-adapter");
        System.out.println();
        System.out.println("Note: advisor is read-only and does not generate projects or approve high-risk changes.");
    }

    private static void printStackList() {
        System.out.println("zeroServer game stack list");
        for (StackProfile stack : STACKS) {
            System.out.println("[STACK] id=" + stack.id()
                    + "|title=" + stack.title()
                    + "|status=" + stack.status()
                    + "|template=" + printable(stack.template())
                    + "|entry=" + stack.entry());
        }
        System.out.println();
        System.out.println("zero-game-stack-list=ok|stacks=" + STACKS.size() + "|requiresConfirmation=true");
    }

    private static void printRecommendations(final String query) {
        if (query.isBlank()) {
            failOption("recommend keywords must not be blank.");
            return;
        }
        List<Recommendation> output = recommendationsForQuery(query);
        System.out.println("zeroServer game stack recommendations");
        System.out.println("query: " + query);
        System.out.println();
        for (Recommendation recommendation : output) {
            StackProfile stack = recommendation.stack();
            System.out.println("[MATCH] id=" + stack.id()
                    + "|score=" + recommendation.score()
                    + "|status=" + stack.status()
                    + "|template=" + printable(stack.template())
                    + "|entry=" + stack.entry());
            System.out.println("  command: " + firstCommand(stack));
            System.out.println("  gaps: " + String.join("; ", stack.gaps()));
        }
        System.out.println();
        System.out.println("zero-game-stack-recommendation=ok"
                + "|matches=" + output.size()
                + "|top=" + output.get(0).stack().id()
                + "|requiresConfirmation=true");
    }

    private static void printStackRecipe(final StackProfile stack, final String source) {
        List<String> commands = recipeCommands(stack);
        String gap = formalGapId(stack);
        System.out.println("zeroServer game stack recipe");
        System.out.println("source: " + source);
        System.out.println("stack: " + stack.id());
        System.out.println("title: " + stack.title());
        System.out.println("status: " + stack.status());
        System.out.println("template: " + printable(stack.template()));
        System.out.println();
        System.out.println("Step 1 - understand the selected stack:");
        printItems(List.of(
                "Read docs/game-stack-advisor.zh-CN.md.",
                "Run `java scripts/ZeroGameStackAdvisor.java --describeStack " + stack.id() + "`."));
        System.out.println();
        System.out.println("Step 2 - copy/paste local commands:");
        printItems(commands);
        System.out.println();
        if (!stack.template().isBlank()) {
            String guide = "target/" + sampleProjectName(stack) + "/BUSINESS_GUIDE.md";
            System.out.println("Step 3 - start business editing:");
            printItems(List.of(
                    "Read `" + guide + "`.",
                    "Follow the `First Business Change` recipe before adding broader systems.",
                    "Keep the generated project local/prototype until promotion is explicitly confirmed."));
            System.out.println();
        }
        System.out.println("Step 4 - check current boundaries:");
        printItems(boundaryCommands(stack, gap));
        System.out.println();
        System.out.println("Step 5 - before formal implementation:");
        printItems(confirmationCommands(stack, gap));
        System.out.println();
        System.out.println("Non-goals:");
        printItems(List.of(
                "Recipe does not execute commands or generate files.",
                "Recipe does not prove production readiness.",
                "Recipe does not approve public API, protocol, threading, storage, cache, GM, log or ErrorCode changes."));
        System.out.println();
        System.out.println("zero-game-stack-recipe=ok|stack=" + stack.id()
                + "|template=" + printable(stack.template())
                + "|commands=" + commands.size()
                + "|requiresConfirmation=true");
    }

    private static void printStackDescription(final StackProfile stack) {
        System.out.println("zeroServer game stack");
        System.out.println("id: " + stack.id());
        System.out.println("title: " + stack.title());
        System.out.println("status: " + stack.status());
        System.out.println("template: " + printable(stack.template()));
        System.out.println("entry: " + stack.entry());
        System.out.println();
        System.out.println("Current modules:");
        printItems(stack.currentModules());
        System.out.println();
        System.out.println("Candidate formal modules:");
        printItems(stack.candidateModules().isEmpty() ? List.of("None for this stack.") : stack.candidateModules());
        System.out.println();
        System.out.println("Required paths:");
        for (RequiredPath requiredPath : stack.requiredPaths()) {
            System.out.println("- [" + statusLabel(Files.exists(requiredPath.path())) + "] "
                    + requiredPath.name() + ": " + requiredPath.path());
        }
        System.out.println();
        System.out.println("Performance tracks:");
        printItems(stack.performanceTracks());
        System.out.println();
        System.out.println("Capabilities:");
        printItems(stack.capabilities());
        System.out.println();
        System.out.println("Known gaps:");
        printItems(stack.gaps());
        System.out.println();
        System.out.println("Recommended commands:");
        printItems(stack.nextCommands());
        System.out.println();
        System.out.println("zero-game-stack-description=ok|stack=" + stack.id()
                + "|missingRequired=" + missingRequiredPaths(stack).size()
                + "|missingCandidates=" + missingCandidateModules(stack).size()
                + "|requiresConfirmation=true");
    }

    private static void printStackPlan(final StackProfile stack, final String taskName) {
        System.out.println("zeroServer game stack task draft");
        System.out.println("task: " + taskName);
        System.out.println("stack: " + stack.id());
        System.out.println();
        System.out.println("## REQUIREMENTS.md Draft");
        System.out.println("- Goal: use the `" + stack.id() + "` stack to create a local prototype path and define formal gaps.");
        System.out.println("- Scope: confirm current modules, template, docs, commands, performance tracks and formal candidate modules.");
        System.out.println("- Non-goals: do not freeze public API, protocol, thread model, storage, cache, RPC or permission semantics without confirmation.");
        System.out.println();
        System.out.println("## PLAN.md Draft");
        int index = 1;
        System.out.println(index++ + ". Run advisor description for " + stack.id() + ".");
        if (!stack.template().isBlank()) {
            System.out.println(index++ + ". Generate a local prototype with template `" + stack.template() + "` if needed.");
        }
        System.out.println(index++ + ". Run architecture guard, readiness and performance baseline commands.");
        System.out.println(index++ + ". Record formal gaps: " + String.join("; ", stack.gaps()));
        System.out.println(index + ". Decide whether to enter high-risk confirmation for candidate modules: "
                + candidateText(stack) + ".");
        System.out.println();
        System.out.println("## RISK.md Draft");
        printItems(stack.riskNotes());
        System.out.println("- Public API, protocol, Actor, storage, cache, RPC, permission and dependency-direction changes require confirmation.");
        System.out.println();
        System.out.println("## VERIFY.md Draft");
        printItems(stack.nextCommands());
        System.out.println("- Verify generated local prototype remains local/prototype and does not enable production adapters implicitly.");
        System.out.println();
        System.out.println("zero-game-stack-plan=ok|stack=" + stack.id()
                + "|task=" + taskName
                + "|requiresConfirmation=true");
    }

    private static void printStackConfirmation(final StackProfile stack) {
        System.out.println("zeroServer game stack high-risk confirmation packet");
        System.out.println("stack: " + stack.id());
        System.out.println();
        System.out.println("Why high risk:");
        printItems(List.of(
                "Promoting a prototype stack to a formal component can freeze public APIs and business assumptions.",
                "Game stack implementation can affect Actor ownership, protocol payloads, RPC routes, storage format, cache keys and observability fields.",
                "Production adapter, performance threshold or security changes can affect deployment safety and release gates."));
        System.out.println();
        System.out.println("Impacted modules:");
        printItems(stack.currentModules());
        System.out.println();
        System.out.println("Candidate formal modules:");
        printItems(stack.candidateModules().isEmpty() ? List.of("No new module is proposed by this advisor output.") : stack.candidateModules());
        System.out.println();
        System.out.println("Potential breakages:");
        printItems(List.of(
                "Changing local prototype semantics can break generated scaffold expectations.",
                "Freezing incomplete APIs can make future multi-type game support harder.",
                "Changing dependency direction without updating docs/module-map.md can break architecture boundaries.",
                "Performance or production claims without stable evidence can mislead deployment decisions."));
        System.out.println();
        System.out.println("Alternatives:");
        printItems(List.of(
                "Keep using the local/prototype template and only document gaps.",
                "Write a formal design document and focused tests before creating modules.",
                "Create the smallest candidate module after confirmation, preserving existing local templates.",
                "Defer implementation until API, protocol, threading and persistence boundaries are reviewed together."));
        System.out.println();
        System.out.println("Recommended approach:");
        System.out.println("Use the advisor to pick the local prototype first, then promote one narrow formal capability at a time with explicit confirmation, focused tests and documentation updates.");
        System.out.println();
        System.out.println("Questions requiring confirmation:");
        printItems(List.of(
                "Which exact stack capability should be promoted first?",
                "May new public API, SPI, annotations, protocol DSL or codegen rules be added?",
                "May Actor lane, queue, timeout, backpressure or thread ownership behavior change?",
                "May storage envelope, cache key, TTL, dirty tracking or persistence behavior change?",
                "Should production adapter, security, audit or performance threshold work be included in this task?",
                "Which docs and compatibility guarantees must be updated before implementation?"));
        System.out.println();
        System.out.println("zero-game-stack-confirmation=ok|stack=" + stack.id()
                + "|requiresConfirmation=true");
    }

    private static int recommendationScore(final StackProfile stack, final String query) {
        String normalized = query.toLowerCase(Locale.ROOT);
        int score = 0;
        for (String keyword : stack.keywords()) {
            if (normalized.contains(keyword.toLowerCase(Locale.ROOT))) {
                score += 2;
            }
        }
        if (normalized.contains(stack.id().toLowerCase(Locale.ROOT))) {
            score += 4;
        }
        if (!stack.template().isBlank() && normalized.contains(stack.template().toLowerCase(Locale.ROOT))) {
            score += 3;
        }
        return score;
    }

    private static List<Recommendation> recommendationsForQuery(final String query) {
        List<Recommendation> recommendations = STACKS.stream()
                .map(stack -> new Recommendation(stack, recommendationScore(stack, query)))
                .filter(recommendation -> recommendation.score() > 0)
                .sorted(Comparator.comparingInt(Recommendation::score).reversed()
                        .thenComparing(recommendation -> recommendation.stack().id()))
                .toList();
        return recommendations.isEmpty()
                ? List.of(new Recommendation(resolveStack("local-rpg"), 1))
                : recommendations;
    }

    private static StackProfile resolveRecommendedStack(final String query) {
        if (query.isBlank()) {
            failOption("recipe keywords must not be blank.");
        }
        return recommendationsForQuery(query).get(0).stack();
    }

    private static List<String> recipeCommands(final StackProfile stack) {
        if (stack.template().isBlank()) {
            List<String> commands = new ArrayList<>();
            commands.add("java scripts/ZeroGameStackAdvisor.java --describeStack " + stack.id());
            commands.addAll(stack.nextCommands());
            return List.copyOf(commands);
        }
        String projectName = sampleProjectName(stack);
        String projectDir = "target/" + projectName;
        String packageName = "group.zn.zero.generated." + packageSegment(stack);
        return List.of(
                "java scripts/NewLocalGame.java --template " + stack.template()
                        + " --projectName " + projectName
                        + " --packageName " + packageName
                        + " --outputDir " + projectDir,
                "java scripts/RunLocalScaffold.java --projectDir " + projectDir,
                "java scripts/PlanScaffoldPromotion.java --projectDir " + projectDir);
    }

    private static List<String> boundaryCommands(final StackProfile stack, final String gap) {
        List<String> commands = new ArrayList<>();
        commands.add("java scripts/ZeroGameStackAdvisor.java --describeStack " + stack.id());
        commands.add("java scripts/ZeroModuleCatalog.java --listModules");
        commands.add("java scripts/ZeroFrameworkReadiness.java");
        commands.add("java scripts/ZeroPerformanceBaseline.java");
        if (!gap.isBlank()) {
            commands.add("java scripts/ZeroFrameworkReadiness.java --describeGap " + gap);
        }
        return List.copyOf(commands);
    }

    private static List<String> confirmationCommands(final StackProfile stack, final String gap) {
        List<String> commands = new ArrayList<>();
        commands.add("java scripts/ZeroGameStackAdvisor.java --confirmStack " + stack.id());
        if (!gap.isBlank()) {
            commands.add("java scripts/ZeroFrameworkReadiness.java --confirmGap " + gap);
        }
        commands.add("java scripts/ZeroImplementationSliceSelector.java");
        commands.add("java scripts/ZeroBuildSmokeVerifier.java");
        return List.copyOf(commands);
    }

    private static String formalGapId(final StackProfile stack) {
        return switch (stack.id()) {
            case "room-matchmaking" -> "room-matchmaking";
            case "scene-sync" -> "aoi-state-sync";
            case "frame-sync" -> "frame-sync";
            case "npc-tick-ai" -> "npc-tick-ai";
            case "ranking-season" -> "ranking-season";
            case "world-shard" -> "world-shard";
            case "production-adapter" -> "production-network-governance";
            case "performance-baseline" -> "performance-baseline";
            default -> "";
        };
    }

    private static String sampleProjectName(final StackProfile stack) {
        return "my-" + (stack.template().equals("local") ? "local-game" : stack.template() + "-game");
    }

    private static String packageSegment(final StackProfile stack) {
        return stack.id().replace("-", "");
    }

    private static String firstCommand(final StackProfile stack) {
        return stack.nextCommands().isEmpty() ? stack.entry() : stack.nextCommands().get(0);
    }

    private static StackProfile resolveStack(final String id) {
        for (StackProfile stack : STACKS) {
            if (stack.id().equalsIgnoreCase(id) || stack.template().equalsIgnoreCase(id)) {
                return stack;
            }
        }
        System.err.println("Unknown stack id: " + id);
        System.err.println("Run `java scripts/ZeroGameStackAdvisor.java --listStacks` to see supported ids.");
        System.exit(1);
        throw new IllegalArgumentException("Unknown stack id: " + id);
    }

    private static List<RequiredPath> missingRequiredPaths(final StackProfile stack) {
        return stack.requiredPaths().stream()
                .filter(requiredPath -> !Files.exists(requiredPath.path()))
                .toList();
    }

    private static List<String> missingCandidateModules(final StackProfile stack) {
        return stack.candidateModules().stream()
                .filter(module -> !Files.isRegularFile(Path.of(module, "pom.xml")))
                .toList();
    }

    private static long countStatus(final String status) {
        return STACKS.stream().filter(stack -> status.equals(stack.status())).count();
    }

    private static String candidateText(final StackProfile stack) {
        return stack.candidateModules().isEmpty() ? "none" : String.join(", ", stack.candidateModules());
    }

    private static String defaultTaskName(final StackProfile stack) {
        return LocalDate.now().format(DateTimeFormatter.BASIC_ISO_DATE)
                + "-plan-stack-" + stack.id();
    }

    private static String printable(final String value) {
        return value == null || value.isBlank() ? "-" : value;
    }

    private static String statusLabel(final boolean present) {
        return present ? "PASS" : "MISS";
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
        System.err.println("Run `java scripts/ZeroGameStackAdvisor.java --help` for usage.");
        System.exit(1);
    }

    private static void printHelp() {
        System.out.println("zeroServer game stack advisor");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --listStacks");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --recommend \"room ranking world\"");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --recipe \"open world shard\"");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --recipeStack room-matchmaking");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --describeStack room-matchmaking");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --planStack world-shard");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --confirmStack production-adapter");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --help");
        System.out.println();
        System.out.println("This tool is read-only. It does not generate projects, create modules or approve high-risk changes.");
    }

    /**
     * 组件栈定义。
     *
     * @param id 栈标识。
     * @param title 栈名称。
     * @param status 当前状态。
     * @param keywords 推荐关键词。
     * @param template 推荐本地模板。
     * @param entry 当前入口。
     * @param currentModules 当前涉及模块。
     * @param candidateModules 候选正式模块。
     * @param requiredPaths 必需入口路径。
     * @param performanceTracks 相关性能 track。
     * @param capabilities 当前能力。
     * @param gaps 已知缺口。
     * @param nextCommands 推荐命令。
     */
    private record StackProfile(
            String id,
            String title,
            String status,
            List<String> keywords,
            String template,
            String entry,
            List<String> currentModules,
            List<String> candidateModules,
            List<RequiredPath> requiredPaths,
            List<String> performanceTracks,
            List<String> capabilities,
            List<String> gaps,
            List<String> nextCommands) {

        /**
         * 栈风险提示。
         *
         * @return 有序、不可变、非空、非线程安全要求的风险提示列表。
         */
        private List<String> riskNotes() {
            List<String> notes = new ArrayList<>(gaps);
            notes.add("Advisor 输出只是推荐路径，不代表生产可用或用户已经确认高风险变更。");
            return List.copyOf(notes);
        }
    }

    /**
     * 必需入口路径。
     *
     * @param name 检查名称。
     * @param path 文件或目录路径。
     */
    private record RequiredPath(String name, Path path) {
    }

    /**
     * 推荐结果。
     *
     * @param stack 组件栈。
     * @param score 推荐分。
     */
    private record Recommendation(StackProfile stack, int score) {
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
     * 组件栈检查行。
     *
     * @param stack 组件栈。
     * @param missingRequiredPaths 缺失必需路径。
     * @param missingCandidateModules 缺失候选模块。
     */
    private record StackLine(
            StackProfile stack,
            List<RequiredPath> missingRequiredPaths,
            List<String> missingCandidateModules) {
    }

    /**
     * Advisor 审计报告。
     */
    private static final class StackReport {

        /**
         * 基础检查。
         */
        private final List<CheckLine> checks = new ArrayList<>();

        /**
         * 组件栈检查。
         */
        private final List<StackLine> stacks = new ArrayList<>();

        private void pass(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.PASS, name, message));
        }

        private void fail(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.FAIL, name, message));
        }

        private void stack(
                final StackProfile stack,
                final List<RequiredPath> missingRequiredPaths,
                final List<String> missingCandidateModules) {
            stacks.add(new StackLine(stack, List.copyOf(missingRequiredPaths), List.copyOf(missingCandidateModules)));
        }

        private List<CheckLine> checks() {
            return List.copyOf(checks);
        }

        private List<StackLine> stacks() {
            return List.copyOf(stacks);
        }

        private boolean hasErrors() {
            return checks.stream().anyMatch(line -> line.status() == CheckStatus.FAIL)
                    || stacks.stream().anyMatch(line -> !line.missingRequiredPaths().isEmpty());
        }

        private long errorCount() {
            return checks.stream().filter(line -> line.status() == CheckStatus.FAIL).count()
                    + stacks.stream().filter(line -> !line.missingRequiredPaths().isEmpty()).count();
        }

        private long warningCount() {
            return 0;
        }
    }
}
