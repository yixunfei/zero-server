import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;

/**
 * zeroServer 正式能力优先级路线图只读工具。
 *
 * <p>该工具把 readiness、组件栈 Advisor、性能基线和全局计划聚合为当前可执行的 milestone 视图。
 * 它只读取仓库文件系统，不创建模块，不修改公共 API，不代表用户已经确认高风险变更。</p>
 *
 * @author zn
 */
public final class ZeroCapabilityRoadmap {

    /**
     * 当前路线图 milestone。
     */
    private static final List<Milestone> MILESTONES = List.of(
            new Milestone(
                    "m0-onboarding-loop",
                    "开箱即用本地上手闭环",
                    "ready",
                    "先让新用户不依赖 Docker 跑通示例、选模板、生成项目、查看缺口和晋升路径。",
                    List.of("quickstart", "doctor", "architecture guard", "readiness", "stack advisor",
                            "local scaffolds"),
                    List.of("zero-server-starter", "zero-game", "zero-player", "zero-scene", "zero-codegen"),
                    List.of(),
                    List.of(
                            new RequiredPath("quickstart", Path.of("docs", "quickstart.zh-CN.md")),
                            new RequiredPath("local-doctor", Path.of("scripts", "ZeroLocalDoctor.java")),
                            new RequiredPath("game-stack-advisor", Path.of("scripts", "ZeroGameStackAdvisor.java")),
                            new RequiredPath("rpg-minimal", Path.of("examples", "rpg-minimal", "pom.xml")),
                            new RequiredPath("local-template", Path.of("templates", "local-game-scaffold"))),
                    List.of(
                            "java scripts/ZeroLocalDoctor.java",
                            "java scripts/ZeroArchitectureGuard.java",
                            "java scripts/ZeroFrameworkReadiness.java",
                            "java scripts/ZeroGameStackAdvisor.java --recommend \"scene room ranking\""),
                    List.of("doctor / readiness / advisor 摘要稳定", "七类脚手架可生成、测试和运行",
                            "README 与 quickstart 入口一致"),
                    List.of("该 milestone 不证明生产就绪，只证明本地第一体验闭环。")),
            new Milestone(
                    "m1-production-safety-foundation",
                    "生产安全基础优先补齐",
                    "in-progress",
                    "生产网络生命周期、可观测性和 PAF1 启动期 fail-fast 三个最小切片已经完成；下一步对旧 S4C-02 做 GM 安全重新基线。",
                    List.of("production-network-governance", "observability-production-standard",
                            "production-adapter", "gm-security-operations"),
                    List.of("zero-net", "zero-server-starter-production", "zero-gm", "zero-log", "zero-monitor",
                            "zero-rpc", "zero-data", "zero-benchmarks"),
                    List.of("production Adapter 周期健康、恢复与容量增强", "zero-gm S4C-02 rebaseline-review",
                            "生产 sink / endpoint 后续切片"),
                    List.of(
                            new RequiredPath("runtime-profile",
                                    Path.of("docs", "stage-4-runtime-profile-opt-in.zh-CN.md")),
                            new RequiredPath("architecture-guard", Path.of("scripts", "ZeroArchitectureGuard.java")),
                            new RequiredPath("gm-doc", Path.of("docs", "gm-admin.zh-CN.md")),
                            new RequiredPath("observability-doc",
                                    Path.of("docs", "logging-observability.zh-CN.md")),
                            new RequiredPath("production-safety-packet",
                                    Path.of("docs", "production-safety-confirmation.zh-CN.md")),
                            new RequiredPath("production-safety-script",
                                    Path.of("scripts", "ZeroProductionSafetyPacket.java")),
                            new RequiredPath("network-archive", Path.of("tasks", "archive",
                                    "20260727-production-network-lifecycle-minimum-slice", "VERIFY.md")),
                            new RequiredPath("network-runtime", Path.of("zero-net", "src", "main", "java",
                                    "group", "zn", "zero", "net", "lifecycle",
                                    "ProductionNetworkLifecycle.java")),
                            new RequiredPath("network-focused-tests", Path.of("zero-net", "src", "test", "java",
                                    "group", "zn", "zero", "net", "netty",
                                    "ProductionNetworkLifecycleFocusedTest.java")),
                            new RequiredPath("observability-archive", Path.of("tasks", "archive",
                                    "20260727-observability-minimum-field-runtime", "VERIFY.md")),
                            new RequiredPath("observability-runtime", Path.of("zero-log", "src", "main", "java",
                                    "group", "zn", "zero", "log", "LogAppender.java")),
                            new RequiredPath("observability-focused-example", Path.of("examples",
                                    "observability-local", "src", "test", "java", "group", "zn", "zero",
                                    "examples", "observability", "ObservabilityLocalApplicationTest.java")),
                            new RequiredPath("observability-benchmark", Path.of("zero-benchmarks", "pom.xml")),
                            new RequiredPath("production-starter",
                                    Path.of("zero-server-starter-production", "pom.xml"))),
                    List.of(
                            "java scripts/ZeroProductionNetworkFocusedTestPlan.java",
                            "java scripts/ZeroProductionSafetyPacket.java",
                            "java scripts/ZeroImplementationSliceSelector.java",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                                    + "gm-operation-context-contract",
                            "java scripts/ZeroImplementationSliceSelector.java --confirmSlice "
                                    + "gm-operation-context-contract"),
                    List.of("生产网络、可观测性与 PAF1 minimum slice 保持 verified / productionReady=false",
                            "PAF1 已闭环启动期 fail-fast；周期健康、恢复、故障转移、容量与长稳仍未完成",
                            "GM RBAC / IP 白名单 / 审批流仍待 S4C-02 重新基线"),
                    List.of("权限、GM、审计日志、生产日志字段和网络治理均属于高风险边界。")),
            new Milestone(
                    "m2-gameplay-components-wave",
                    "多类型游戏正式组件第一波",
                    "planned",
                    "把已有 local/prototype 模板逐步晋升为正式模块候选，但每次只推进一个窄能力。",
                    List.of("room-matchmaking", "aoi-state-sync", "frame-sync", "npc-tick-ai",
                            "ranking-season", "world-shard"),
                    List.of("zero-game", "zero-actor", "zero-scene", "zero-cache", "zero-rpc", "zero-data"),
                    List.of("zero-room", "zero-matchmaking", "zero-aoi", "zero-state-sync", "zero-frame-sync",
                            "zero-npc", "zero-tick", "zero-ranking", "zero-season", "zero-world", "zero-shard"),
                    List.of(
                            new RequiredPath("stack-advisor", Path.of("scripts", "ZeroGameStackAdvisor.java")),
                            new RequiredPath("scaffold-catalog", Path.of("docs", "scaffold-templates.zh-CN.md")),
                            new RequiredPath("promotion-playbook",
                                    Path.of("docs", "scaffold-production-promotion.zh-CN.md")),
                            new RequiredPath("room-component-contract",
                                    Path.of("docs", "room-component-minimum-contract.zh-CN.md")),
                            new RequiredPath("aoi-state-sync-contract",
                                    Path.of("docs", "aoi-state-sync-minimum-contract.zh-CN.md")),
                            new RequiredPath("frame-sync-contract",
                                    Path.of("docs", "frame-sync-minimum-contract.zh-CN.md")),
                            new RequiredPath("npc-tick-contract",
                                    Path.of("docs", "npc-tick-minimum-contract.zh-CN.md")),
                            new RequiredPath("ranking-season-contract",
                                    Path.of("docs", "ranking-season-minimum-contract.zh-CN.md")),
                            new RequiredPath("world-shard-contract",
                                    Path.of("docs", "world-shard-minimum-contract.zh-CN.md")),
                            new RequiredPath("framework-readiness",
                                    Path.of("scripts", "ZeroFrameworkReadiness.java"))),
                    List.of(
                            "java scripts/ZeroGameStackAdvisor.java --listStacks",
                            "java scripts/ZeroGameStackAdvisor.java --planStack room-matchmaking",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                                    + "room-component-minimum-contract",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                                    + "aoi-state-sync-minimum-contract",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                                    + "frame-sync-minimum-contract",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                                    + "npc-tick-minimum-contract",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                                    + "ranking-season-minimum-contract",
                            "java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                                    + "world-shard-minimum-contract",
                            "java scripts/ZeroFrameworkReadiness.java --planGap room-matchmaking",
                            "java scripts/ZeroFrameworkReadiness.java --confirmGap room-matchmaking"),
                    List.of("每个正式组件有 focused API 设计、focused test、文档和迁移说明",
                            "local/prototype 模板继续可用", "docs/module-map.md 同步依赖方向"),
                    List.of("正式玩法模块会影响公共 API、Actor 归属、协议、RPC、存储和缓存语义。")),
            new Milestone(
                    "m3-performance-evidence",
                    "关键路径性能证据第一波",
                    "planned",
                    "observability 已有 opt-in 方向性 micro benchmark；仍需补协议、Actor、网络、RPC、Repository、Cache 和场景链路的可复现证据，再讨论阈值。",
                    List.of("protocol-codec", "actor-scheduler", "net-frame", "rpc-pending", "repository-save",
                            "cache-get-or-load", "scene-move-loop"),
                    List.of("zero-protocol", "zero-actor", "zero-net", "zero-rpc", "zero-data", "zero-cache",
                            "zero-scene"),
                    List.of("JMH profile", "load scripts", "soak scripts"),
                    List.of(
                            new RequiredPath("performance-doc", Path.of("docs", "performance-baseline.zh-CN.md")),
                            new RequiredPath("observability-benchmark", Path.of("zero-benchmarks", "pom.xml")),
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
                            new RequiredPath("performance-script",
                                    Path.of("scripts", "ZeroPerformanceBaseline.java")),
                            new RequiredPath("stage-plan", Path.of("docs", "stage-4-task-packages.zh-CN.md")),
                            new RequiredPath("codec-report",
                                    Path.of("docs", "reports", "s1-04-codec-comparison.zh-CN.md"))),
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
                            "java scripts/ZeroPerformanceBaseline.java --confirmTrack performance-baseline"),
                    List.of("环境、JDK、JVM 参数、样本、预热和输出格式固定", "先信息性结果，后 CI 门禁",
                            "不把局部 micro benchmark 当生产容量承诺"),
                    List.of("性能阈值、热路径优化和 CI release gate 均属于高风险边界。")),
            new Milestone(
                    "m4-release-hardening",
                    "发布与长期运营硬化",
                    "planned",
                    "发布检查单、迁移模板和 readiness 已形成局部证据；在核心正式能力确认后继续补齐正式门禁与长期运营验收。",
                    List.of("release", "migration", "security", "external-tests", "quality gate", "docs"),
                    List.of("zero-parent", "zero-bom", "zero-server-starter", "zero-server-starter-production"),
                    List.of("release workflow", "migration guide", "security policy", "issue templates"),
                    List.of(
                            new RequiredPath("changelog", Path.of("CHANGELOG.md")),
                            new RequiredPath("contributing", Path.of("CONTRIBUTING.md")),
                            new RequiredPath("security", Path.of("SECURITY.md")),
                            new RequiredPath("issue-templates", Path.of(".github", "ISSUE_TEMPLATE")),
                            new RequiredPath("git-workflow", Path.of("docs", "git-workflow.zh-CN.md")),
                            new RequiredPath("module-map", Path.of("docs", "module-map.md")),
                            new RequiredPath("github-workflows", Path.of(".github", "workflows")),
                            new RequiredPath("release-readiness", Path.of("docs",
                                    "release-hardening-readiness.zh-CN.md")),
                            new RequiredPath("release-checklist", Path.of("docs", "release-checklist.zh-CN.md")),
                            new RequiredPath("migration-template", Path.of("docs", "migration-guide-template.zh-CN.md")),
                            new RequiredPath("release-readiness-script", Path.of("scripts",
                                    "ZeroReleaseHardeningReadiness.java"))),
                    List.of(
                            "java scripts/ZeroReleaseHardeningReadiness.java",
                            "mvn -q -DskipTests validate",
                            "mvn -q -Pquality verify",
                            "java scripts/ZeroArchitectureGuard.java",
                            "java scripts/VerifyLocalScaffolds.java"),
                    List.of("Changelog 和迁移说明覆盖破坏性变更", "Issue / security / contribution 入口齐备",
                            "quality、external-tests、examples 和脚手架矩阵有明确验收口径"),
                    List.of("发布门禁、质量阈值、安全策略和迁移承诺会影响贡献者和使用者预期。")));

    private ZeroCapabilityRoadmap() {
    }

    /**
     * 运行路线图工具。
     *
     * @param args 命令行参数。
     * @throws IOException 文件系统读取失败时抛出。
     */
    public static void main(final String[] args) throws IOException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        if (hasFlag(args, "--listMilestones")) {
            printMilestoneList();
            return;
        }
        String describeId = optionValue(args, "--describeMilestone", "--describe-milestone");
        if (describeId != null) {
            printMilestoneDescription(resolveMilestone(describeId));
            return;
        }
        String planId = optionValue(args, "--planMilestone", "--plan-milestone");
        if (planId != null) {
            String taskName = optionValue(args, "--taskName", "--task-name");
            Milestone milestone = resolveMilestone(planId);
            printMilestonePlan(milestone, taskName == null ? defaultTaskName(milestone) : taskName);
            return;
        }
        String confirmId = optionValue(args, "--confirmMilestone", "--confirm-milestone");
        if (confirmId != null) {
            printMilestoneConfirmation(resolveMilestone(confirmId));
            return;
        }
        RoadmapReport report = inspect();
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    private static RoadmapReport inspect() {
        RoadmapReport report = new RoadmapReport();
        if (Files.isRegularFile(Path.of("pom.xml")) && Files.isRegularFile(Path.of("AGENTS.md"))) {
            report.pass("repo-root", "Current directory looks like zeroServer repository root.");
        } else {
            report.fail("repo-root", "Run this command from the zeroServer repository root.");
        }
        for (Milestone milestone : MILESTONES) {
            report.milestone(milestone, missingRequiredPaths(milestone));
        }
        return report;
    }

    private static void printReport(final RoadmapReport report) {
        System.out.println("zeroServer capability roadmap");
        System.out.println();
        System.out.println("Repository:");
        for (CheckLine line : report.checks()) {
            System.out.println("[" + line.status().label() + "] " + line.name() + " - " + line.message());
        }
        System.out.println();
        System.out.println("Milestones:");
        for (MilestoneLine line : report.milestones()) {
            Milestone milestone = line.milestone();
            int requiredCount = milestone.requiredPaths().size();
            int presentCount = requiredCount - line.missingRequiredPaths().size();
            System.out.println("[MILESTONE] id=" + milestone.id()
                    + "|status=" + milestone.status()
                    + "|priority=" + (report.milestones().indexOf(line) + 1)
                    + "|required=" + presentCount + "/" + requiredCount
                    + "|topics=" + String.join(",", milestone.topics())
                    + "|requiresConfirmation=" + milestone.requiresConfirmation());
        }
        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-capability-roadmap=failed"
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        System.out.println("zero-capability-roadmap=ok"
                + "|milestones=" + MILESTONES.size()
                + "|ready=" + countStatus("ready")
                + "|inProgress=" + countStatus("in-progress")
                + "|planned=" + countStatus("planned")
                + "|requiresConfirmation=true"
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/ZeroCapabilityRoadmap.java --listMilestones");
        System.out.println("  java scripts/ZeroCapabilityRoadmap.java --describeMilestone m1-production-safety-foundation");
        System.out.println("  java scripts/ZeroFrameworkGapLedger.java");
        System.out.println("  java scripts/ZeroGoalCompletionAudit.java");
        System.out.println("  java scripts/ZeroProductionSafetyPacket.java");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --describeSlice gm-operation-context-contract");
        System.out.println();
        System.out.println("Note: roadmap is read-only and does not approve high-risk implementation.");
    }

    private static void printMilestoneList() {
        System.out.println("zeroServer capability roadmap milestones");
        for (Milestone milestone : MILESTONES) {
            System.out.println("[MILESTONE] id=" + milestone.id()
                    + "|title=" + milestone.title()
                    + "|status=" + milestone.status()
                    + "|requiresConfirmation=" + milestone.requiresConfirmation());
        }
        System.out.println();
        System.out.println("zero-capability-roadmap-list=ok|milestones=" + MILESTONES.size()
                + "|requiresConfirmation=true");
    }

    private static void printMilestoneDescription(final Milestone milestone) {
        System.out.println("zeroServer capability roadmap milestone");
        System.out.println("id: " + milestone.id());
        System.out.println("title: " + milestone.title());
        System.out.println("status: " + milestone.status());
        System.out.println("why: " + milestone.why());
        System.out.println();
        System.out.println("Topics:");
        printItems(milestone.topics());
        System.out.println();
        System.out.println("Impacted modules:");
        printItems(milestone.modules());
        System.out.println();
        System.out.println("Candidate artifacts:");
        printItems(milestone.candidateArtifacts().isEmpty()
                ? List.of("None for this milestone.")
                : milestone.candidateArtifacts());
        System.out.println();
        System.out.println("Required evidence paths:");
        for (RequiredPath requiredPath : milestone.requiredPaths()) {
            System.out.println("- [" + statusLabel(Files.exists(requiredPath.path())) + "] "
                    + requiredPath.name() + ": " + requiredPath.path());
        }
        System.out.println();
        System.out.println("Recommended commands:");
        printItems(milestone.commands());
        System.out.println();
        System.out.println("Verification focus:");
        printItems(milestone.verificationFocus());
        System.out.println();
        System.out.println("Risk notes:");
        printItems(milestone.riskNotes());
        System.out.println();
        System.out.println("zero-capability-roadmap-description=ok|milestone=" + milestone.id()
                + "|missingRequired=" + missingRequiredPaths(milestone).size()
                + "|requiresConfirmation=" + milestone.requiresConfirmation());
    }

    private static void printMilestonePlan(final Milestone milestone, final String taskName) {
        System.out.println("zeroServer capability roadmap task draft");
        System.out.println("task: " + taskName);
        System.out.println("milestone: " + milestone.id());
        System.out.println();
        System.out.println("## REQUIREMENTS.md Draft");
        System.out.println("- Goal: advance `" + milestone.id() + "` while preserving existing local/prototype behavior.");
        System.out.println("- Why: " + milestone.why());
        System.out.println("- Non-goals: do not modify public API, protocol, threading, storage, cache, permission or release gates without confirmation.");
        System.out.println();
        System.out.println("## PLAN.md Draft");
        int index = 1;
        for (String command : milestone.commands()) {
            System.out.println(index++ + ". Run `" + command + "`.");
        }
        System.out.println(index++ + ". Record evidence for: " + String.join("; ", milestone.verificationFocus()) + ".");
        System.out.println(index + ". Update related docs and CHANGELOG after focused implementation is approved.");
        System.out.println();
        System.out.println("## RISK.md Draft");
        printItems(milestone.riskNotes());
        if (milestone.requiresConfirmation()) {
            System.out.println("- This milestone requires explicit user confirmation before implementation.");
        }
        System.out.println();
        System.out.println("## VERIFY.md Draft");
        printItems(milestone.verificationFocus());
        System.out.println("- Verify no unrelated module dependency direction changes.");
        System.out.println();
        System.out.println("zero-capability-roadmap-plan=ok|milestone=" + milestone.id()
                + "|task=" + taskName
                + "|requiresConfirmation=" + milestone.requiresConfirmation());
    }

    private static void printMilestoneConfirmation(final Milestone milestone) {
        System.out.println("zeroServer capability roadmap high-risk confirmation packet");
        System.out.println("milestone: " + milestone.id());
        System.out.println();
        System.out.println("Why high risk:");
        if (milestone.requiresConfirmation()) {
            printItems(List.of(
                    "This milestone can affect public contracts, runtime semantics, production operations or release gates.",
                    "Changes may impact multiple modules and generated user projects.",
                    "Incorrect scope can create compatibility, capacity or security expectations that are hard to reverse."));
        } else {
            printItems(List.of("This milestone is currently read-only or local/prototype, but implementation changes still need normal review."));
        }
        System.out.println();
        System.out.println("Impacted modules:");
        printItems(milestone.modules());
        System.out.println();
        System.out.println("Candidate artifacts:");
        printItems(milestone.candidateArtifacts().isEmpty()
                ? List.of("No new artifact is proposed by this roadmap output.")
                : milestone.candidateArtifacts());
        System.out.println();
        System.out.println("Potential breakages:");
        printItems(List.of(
                "Existing local templates or examples may stop matching framework behavior.",
                "Public API or protocol changes may break generated clients or business code.",
                "Threading, RPC, storage or cache changes may introduce ordering, consistency or capacity regressions.",
                "Release or performance gates may block normal development if thresholds are wrong."));
        System.out.println();
        System.out.println("Recommended approach:");
        System.out.println("Promote one narrow capability at a time, write focused tests first, keep local/prototype paths stable, and update docs/module-map.md when dependencies change.");
        System.out.println();
        System.out.println("Questions requiring confirmation:");
        printItems(List.of(
                "Which exact capability in this milestone should be implemented first?",
                "May new public API, SPI, annotation, protocol DSL or codegen rules be added?",
                "May Actor, thread, RPC, storage, cache, GM, log, metric or release gate behavior change?",
                "Which compatibility guarantees and migration notes are required?",
                "Which focused tests, external-tests, performance evidence or docs must prove completion?"));
        System.out.println();
        System.out.println("zero-capability-roadmap-confirmation=ok|milestone=" + milestone.id()
                + "|requiresConfirmation=" + milestone.requiresConfirmation());
    }

    private static Milestone resolveMilestone(final String id) {
        for (Milestone milestone : MILESTONES) {
            if (milestone.id().equalsIgnoreCase(id)) {
                return milestone;
            }
        }
        System.err.println("Unknown milestone id: " + id);
        System.err.println("Run `java scripts/ZeroCapabilityRoadmap.java --listMilestones` to see supported ids.");
        System.exit(1);
        throw new IllegalArgumentException("Unknown milestone id: " + id);
    }

    private static List<RequiredPath> missingRequiredPaths(final Milestone milestone) {
        return milestone.requiredPaths().stream()
                .filter(requiredPath -> !Files.exists(requiredPath.path()))
                .toList();
    }

    private static long countStatus(final String status) {
        return MILESTONES.stream().filter(milestone -> status.equals(milestone.status())).count();
    }

    private static String defaultTaskName(final Milestone milestone) {
        return LocalDate.now().format(DateTimeFormatter.BASIC_ISO_DATE)
                + "-roadmap-" + milestone.id();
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
        System.err.println("Run `java scripts/ZeroCapabilityRoadmap.java --help` for usage.");
        System.exit(1);
    }

    private static void printHelp() {
        System.out.println("zeroServer capability roadmap");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroCapabilityRoadmap.java");
        System.out.println("  java scripts/ZeroCapabilityRoadmap.java --listMilestones");
        System.out.println("  java scripts/ZeroCapabilityRoadmap.java --describeMilestone m2-gameplay-components-wave");
        System.out.println("  java scripts/ZeroFrameworkGapLedger.java");
        System.out.println("  java scripts/ZeroGoalCompletionAudit.java");
        System.out.println("  java scripts/ZeroCapabilityRoadmap.java --planMilestone m1-production-safety-foundation");
        System.out.println("  java scripts/ZeroCapabilityRoadmap.java --confirmMilestone m3-performance-evidence");
        System.out.println("  java scripts/ZeroCapabilityRoadmap.java --help");
        System.out.println();
        System.out.println("This tool is read-only. It does not create modules or approve high-risk changes.");
    }

    /**
     * 路线图 milestone。
     *
     * @param id milestone 标识。
     * @param title milestone 名称。
     * @param status 当前状态。
     * @param why 推进理由。
     * @param topics 覆盖主题。
     * @param modules 影响模块。
     * @param candidateArtifacts 候选产物。
     * @param requiredPaths 必需证据路径。
     * @param commands 推荐命令。
     * @param verificationFocus 验证焦点。
     * @param riskNotes 风险提示。
     */
    private record Milestone(
            String id,
            String title,
            String status,
            String why,
            List<String> topics,
            List<String> modules,
            List<String> candidateArtifacts,
            List<RequiredPath> requiredPaths,
            List<String> commands,
            List<String> verificationFocus,
            List<String> riskNotes) {

        /**
         * 是否需要高风险确认。
         *
         * @return 非 ready milestone 返回 true。
         */
        private boolean requiresConfirmation() {
            return !"ready".equals(status);
        }
    }

    /**
     * 必需入口路径。
     *
     * @param name 名称。
     * @param path 路径。
     */
    private record RequiredPath(String name, Path path) {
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
     * 基础检查行。
     *
     * @param status 状态。
     * @param name 名称。
     * @param message 说明。
     */
    private record CheckLine(CheckStatus status, String name, String message) {
    }

    /**
     * milestone 检查行。
     *
     * @param milestone milestone。
     * @param missingRequiredPaths 缺失必需路径。
     */
    private record MilestoneLine(Milestone milestone, List<RequiredPath> missingRequiredPaths) {
    }

    /**
     * 路线图报告。
     */
    private static final class RoadmapReport {

        /**
         * 基础检查结果。
         */
        private final List<CheckLine> checks = new ArrayList<>();

        /**
         * milestone 检查结果。
         */
        private final List<MilestoneLine> milestones = new ArrayList<>();

        private void pass(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.PASS, name, message));
        }

        private void fail(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.FAIL, name, message));
        }

        private void milestone(final Milestone milestone, final List<RequiredPath> missingRequiredPaths) {
            milestones.add(new MilestoneLine(milestone, List.copyOf(missingRequiredPaths)));
        }

        private List<CheckLine> checks() {
            return List.copyOf(checks);
        }

        private List<MilestoneLine> milestones() {
            return List.copyOf(milestones);
        }

        private boolean hasErrors() {
            return checks.stream().anyMatch(line -> line.status() == CheckStatus.FAIL)
                    || milestones.stream().anyMatch(line -> !line.missingRequiredPaths().isEmpty());
        }

        private long errorCount() {
            return checks.stream().filter(line -> line.status() == CheckStatus.FAIL).count()
                    + milestones.stream().filter(line -> !line.missingRequiredPaths().isEmpty()).count();
        }

        private long warningCount() {
            return 0;
        }
    }
}
