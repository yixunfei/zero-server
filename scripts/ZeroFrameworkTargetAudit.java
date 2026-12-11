import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

/**
 * zeroServer 框架目标只读验收审计工具。
 *
 * <p>该工具围绕“开箱即用、需求驱动、模块化组件化、多类型通用游戏服务器开发框架”
 * 目标检查当前证据链。它只读取文件，不创建模块、不运行 Maven、不启动 Docker、不修改运行时契约。</p>
 *
 * @author zn
 */
public final class ZeroFrameworkTargetAudit {

    /**
     * 目标验收维度。
     */
    private static final List<TargetRequirement> REQUIREMENTS = List.of(
            new TargetRequirement(
                    "onboarding-loop",
                    "开箱即用本地上手闭环",
                    "ready",
                    "新用户可以从 quickstart、doctor、verifier 和示例进入项目。",
                    List.of(
                            new EvidencePath("quickstart", Path.of("docs", "quickstart.zh-CN.md")),
                            new EvidencePath("doctor", Path.of("scripts", "ZeroLocalDoctor.java")),
                            new EvidencePath("onboarding-verifier", Path.of("scripts", "ZeroOnboardingVerifier.java")),
                            new EvidencePath("rpg-minimal", Path.of("examples", "rpg-minimal", "pom.xml")),
                            new EvidencePath("tcp-generated", Path.of("examples", "rpg-tcp-generated", "pom.xml"))),
                    List.of(new EvidenceMarker(Path.of("docs", "quickstart.zh-CN.md"), "zero-local-doctor=ok")),
                    List.of("不证明 production ready。")),
            new TargetRequirement(
                    "demand-driven-development",
                    "需求驱动业务起步路径",
                    "prototype",
                    "用户可以从业务关键词选择组件栈、生成 local/prototype 项目并阅读首改指南。",
                    List.of(
                            new EvidencePath("demand-start-sheet", Path.of("scripts", "ZeroDemandStartSheet.java")),
                            new EvidencePath("game-stack-advisor", Path.of("scripts", "ZeroGameStackAdvisor.java")),
                            new EvidencePath("local-prototype-runner", Path.of("scripts", "RunLocalPrototype.java")),
                            new EvidencePath("scaffold-templates", Path.of("docs", "scaffold-templates.zh-CN.md"))),
                    List.of(new EvidenceMarker(Path.of("docs", "demand-start-sheet.zh-CN.md"),
                            "RunLocalPrototype")),
                    List.of("不冻结正式业务 API。")),
            new TargetRequirement(
                    "modular-architecture-index",
                    "模块化组件化导航",
                    "prototype",
                    "用户可以从模块目录、能力矩阵、架构守卫和 module-map 理解模块边界。",
                    List.of(
                            new EvidencePath("module-catalog", Path.of("docs", "module-catalog.zh-CN.md")),
                            new EvidencePath("capability-matrix", Path.of("docs", "capability-matrix.zh-CN.md")),
                            new EvidencePath("architecture-guard", Path.of("scripts", "ZeroArchitectureGuard.java")),
                            new EvidencePath("module-map", Path.of("docs", "module-map.md"))),
                    List.of(new EvidenceMarker(Path.of("docs", "module-catalog.zh-CN.md"),
                            "requiresConfirmation=true")),
                    List.of("不改变模块依赖方向。")),
            new TargetRequirement(
                    "multi-type-local-prototypes",
                    "多类型本地原型模板",
                    "prototype",
                    "七类 local/prototype 模板已经覆盖普通 RPG、房间、场景同步、帧同步、NPC、排行榜和开放世界。",
                    List.of(
                            new EvidencePath("local-template", Path.of("templates", "local-game-scaffold")),
                            new EvidencePath("room-template", Path.of("templates", "room-game-scaffold")),
                            new EvidencePath("scene-sync-template", Path.of("templates", "scene-sync-scaffold")),
                            new EvidencePath("frame-sync-template", Path.of("templates", "frame-sync-scaffold")),
                            new EvidencePath("npc-tick-template", Path.of("templates", "npc-tick-scaffold")),
                            new EvidencePath("ranking-season-template", Path.of("templates", "ranking-season-scaffold")),
                            new EvidencePath("world-shard-template", Path.of("templates", "world-shard-scaffold")),
                            new EvidencePath("scaffold-verifier", Path.of("scripts", "VerifyLocalScaffolds.java"))),
                    List.of(new EvidenceMarker(Path.of("docs", "scaffold-templates.zh-CN.md"),
                            "world-shard")),
                    List.of("不代表正式多类型组件已经实现。")),
            new TargetRequirement(
                    "production-safety-contracts",
                    "生产安全基础局部闭环",
                    "limited",
                    "生产网络生命周期、可观测性与 PAF1 启动期 fail-fast 三个最小切片已实现；完整 Adapter hardening 与 GM 安全运营仍需后续确认。",
                    List.of(
                            new EvidencePath("production-safety", Path.of("docs",
                                    "production-safety-confirmation.zh-CN.md")),
                            new EvidencePath("network-archive", Path.of("tasks", "archive",
                                    "20260727-production-network-lifecycle-minimum-slice", "VERIFY.md")),
                            new EvidencePath("network-runtime", Path.of("zero-net", "src", "main", "java",
                                    "group", "zn", "zero", "net", "lifecycle",
                                    "ProductionNetworkLifecycle.java")),
                            new EvidencePath("network-focused-tests", Path.of("zero-net", "src", "test", "java",
                                    "group", "zn", "zero", "net", "netty",
                                    "ProductionNetworkLifecycleFocusedTest.java")),
                            new EvidencePath("network-contract", Path.of("docs",
                                    "production-network-lifecycle-contract.zh-CN.md")),
                            new EvidencePath("observability-contract", Path.of("docs",
                                    "observability-minimum-field-contract.zh-CN.md")),
                            new EvidencePath("observability-archive", Path.of("tasks", "archive",
                                    "20260727-observability-minimum-field-runtime", "VERIFY.md")),
                            new EvidencePath("observability-runtime", Path.of("zero-log", "src", "main", "java",
                                    "group", "zn", "zero", "log", "LogAppender.java")),
                            new EvidencePath("observability-focused-example", Path.of("examples",
                                    "observability-local", "src", "test", "java", "group", "zn", "zero",
                                    "examples", "observability", "ObservabilityLocalApplicationTest.java")),
                            new EvidencePath("adapter-contract", Path.of("docs",
                                    "production-adapter-failfast-contract.zh-CN.md")),
                            new EvidencePath("gm-context-contract", Path.of("docs",
                                    "gm-operation-context-contract.zh-CN.md"))),
                    List.of(
                            new EvidenceMarker(Path.of("tasks", "archive",
                                    "20260727-production-network-lifecycle-minimum-slice", "VERIFY.md"),
                                    "minimum-slice-implemented"),
                            new EvidenceMarker(Path.of("zero-net", "src", "main", "java",
                                    "group", "zn", "zero", "net", "lifecycle",
                                    "ProductionNetworkLifecycle.java"),
                                    "public final class ProductionNetworkLifecycle"),
                            new EvidenceMarker(Path.of("zero-net", "src", "test", "java",
                                    "group", "zn", "zero", "net", "netty",
                                    "ProductionNetworkLifecycleFocusedTest.java"), "PNFT-10"),
                            new EvidenceMarker(Path.of("docs", "production-network-focused-tests.zh-CN.md"),
                                    "implementationAllowed=true|confirmed=true|productionReady=false"),
                            new EvidenceMarker(Path.of("tasks", "archive",
                                    "20260727-observability-minimum-field-runtime", "VERIFY.md"),
                                    "minimum-slice-implemented"),
                            new EvidenceMarker(Path.of("tasks", "archive",
                                    "20260727-observability-minimum-field-runtime", "VERIFY.md"),
                                    "productionReady=false"),
                            new EvidenceMarker(Path.of("zero-log", "src", "main", "java", "group", "zn",
                                    "zero", "log", "LogAppender.java"), "public interface LogAppender"),
                            new EvidenceMarker(Path.of("examples", "observability-local", "src", "test", "java",
                                    "group", "zn", "zero", "examples", "observability",
                                    "ObservabilityLocalApplicationTest.java"), "OFRT-12"),
                            new EvidenceMarker(Path.of("docs", "production-safety-confirmation.zh-CN.md"),
                                    "requiresConfirmation=true")),
                    List.of("网络最小切片不等于真实 token 鉴权、TLS、WAF / DDoS、完整网关、容量或 production ready。",
                            "可观测性最小切片不等于 production sink、HTTP endpoint、容量、长稳或 SLA。",
                            "PAF1 不等于完整 Adapter hardening；周期健康、恢复、容量以及 GM RBAC、IP 白名单、审批流仍未实现。")),
            new TargetRequirement(
                    "gameplay-component-contracts",
                    "玩法组件正式化前契约草案",
                    "draft",
                    "room、AOI、frame-sync、NPC、ranking-season、world-shard 已有正式化前契约草案。",
                    List.of(
                            new EvidencePath("room-contract", Path.of("docs",
                                    "room-component-minimum-contract.zh-CN.md")),
                            new EvidencePath("aoi-contract", Path.of("docs",
                                    "aoi-state-sync-minimum-contract.zh-CN.md")),
                            new EvidencePath("frame-contract", Path.of("docs",
                                    "frame-sync-minimum-contract.zh-CN.md")),
                            new EvidencePath("npc-contract", Path.of("docs",
                                    "npc-tick-minimum-contract.zh-CN.md")),
                            new EvidencePath("ranking-contract", Path.of("docs",
                                    "ranking-season-minimum-contract.zh-CN.md")),
                            new EvidencePath("world-contract", Path.of("docs",
                                    "world-shard-minimum-contract.zh-CN.md"))),
                    List.of(new EvidenceMarker(Path.of("docs", "implementation-slice-selector.zh-CN.md"),
                            "world-shard-minimum-contract")),
                    List.of("不创建正式 gameplay Maven 模块。")),
            new TargetRequirement(
                    "performance-evidence",
                    "核心性能证据规划",
                    "planned",
                    "七条关键性能 track 均已有 readiness，但 JMH、压测、阈值、容量和 CI 门禁尚未正式建立。",
                    List.of(
                            new EvidencePath("protocol-codec-evidence", Path.of("docs",
                                    "protocol-codec-performance-evidence.zh-CN.md")),
                            new EvidencePath("protocol-codec-readiness-doc", Path.of("docs",
                                    "protocol-codec-benchmark-readiness.zh-CN.md")),
                            new EvidencePath("actor-scheduler-evidence", Path.of("docs",
                                    "actor-scheduler-performance-evidence.zh-CN.md")),
                            new EvidencePath("net-frame-evidence", Path.of("docs",
                                    "net-frame-performance-evidence.zh-CN.md")),
                            new EvidencePath("rpc-pending-evidence", Path.of("docs",
                                    "rpc-pending-performance-evidence.zh-CN.md")),
                            new EvidencePath("repository-save-evidence", Path.of("docs",
                                    "repository-save-performance-evidence.zh-CN.md")),
                            new EvidencePath("cache-get-or-load-evidence", Path.of("docs",
                                    "cache-get-or-load-performance-evidence.zh-CN.md")),
                            new EvidencePath("scene-move-loop-evidence", Path.of("docs",
                                    "scene-move-loop-performance-evidence.zh-CN.md")),
                            new EvidencePath("performance-doc", Path.of("docs", "performance-baseline.zh-CN.md")),
                            new EvidencePath("protocol-codec-readiness-script", Path.of("scripts",
                                    "ZeroProtocolCodecBenchmarkReadiness.java")),
                            new EvidencePath("actor-scheduler-readiness-script", Path.of("scripts",
                                    "ZeroActorSchedulerBenchmarkReadiness.java")),
                            new EvidencePath("net-frame-readiness-script", Path.of("scripts",
                                    "ZeroNetFrameBenchmarkReadiness.java")),
                            new EvidencePath("rpc-pending-readiness-script", Path.of("scripts",
                                    "ZeroRpcPendingBenchmarkReadiness.java")),
                            new EvidencePath("repository-save-readiness-script", Path.of("scripts",
                                    "ZeroRepositorySaveBenchmarkReadiness.java")),
                            new EvidencePath("cache-get-or-load-readiness-script", Path.of("scripts",
                                    "ZeroCacheGetOrLoadBenchmarkReadiness.java")),
                            new EvidencePath("scene-move-loop-readiness-script", Path.of("scripts",
                                    "ZeroSceneMoveLoopBenchmarkReadiness.java")),
                            new EvidencePath("performance-script", Path.of("scripts",
                                    "ZeroPerformanceBaseline.java"))),
                    List.of(new EvidenceMarker(Path.of("docs", "performance-baseline.zh-CN.md"),
                            "不运行 JMH")),
                    List.of("不证明核心性能达标。")),
            new TargetRequirement(
                    "release-hardening-readiness",
                    "发布硬化材料闭环",
                    "prototype",
                    "治理文件、CI / Maven 分层、发布检查单、迁移模板和只读 readiness 已形成局部证据链。",
                    List.of(
                            new EvidencePath("release-readiness-doc", Path.of("docs",
                                    "release-hardening-readiness.zh-CN.md")),
                            new EvidencePath("release-checklist", Path.of("docs", "release-checklist.zh-CN.md")),
                            new EvidencePath("migration-template", Path.of("docs",
                                    "migration-guide-template.zh-CN.md")),
                            new EvidencePath("release-readiness-script", Path.of("scripts",
                                    "ZeroReleaseHardeningReadiness.java")),
                            new EvidencePath("ci", Path.of(".github", "workflows", "ci.yml"))),
                    List.of(
                            new EvidenceMarker(Path.of("docs", "release-hardening-readiness.zh-CN.md"),
                                    "partial-evidence"),
                            new EvidenceMarker(Path.of("scripts", "ZeroReleaseHardeningReadiness.java"),
                                    "zero-release-hardening-readiness=ok")),
                    List.of("不证明正式 release gate、签名、制品发布、外部依赖矩阵、兼容窗口或回滚演练已经完成。")),
            new TargetRequirement(
                    "formal-runtime-implementation",
                    "正式运行时有限实现",
                    "limited",
                    "生产网络与可观测性最小运行时已完成；其余生产安全、正式 gameplay、性能门禁和长期运营能力仍需用户确认后小步实现。",
                    List.of(
                            new EvidencePath("readiness", Path.of("docs", "framework-readiness.zh-CN.md")),
                            new EvidencePath("selector", Path.of("scripts", "ZeroImplementationSliceSelector.java")),
                            new EvidencePath("gap-ledger-doc", Path.of("docs", "framework-gap-ledger.zh-CN.md")),
                            new EvidencePath("gap-ledger-script", Path.of("scripts", "ZeroFrameworkGapLedger.java")),
                            new EvidencePath("goal-completion-doc", Path.of("docs",
                                    "goal-completion-audit.zh-CN.md")),
                            new EvidencePath("goal-completion-script", Path.of("scripts",
                                    "ZeroGoalCompletionAudit.java")),
                            new EvidencePath("network-focused-tests-doc", Path.of("docs",
                                    "production-network-focused-tests.zh-CN.md")),
                            new EvidencePath("network-focused-tests-script", Path.of("scripts",
                                    "ZeroProductionNetworkFocusedTestPlan.java")),
                            new EvidencePath("network-archive", Path.of("tasks", "archive",
                                    "20260727-production-network-lifecycle-minimum-slice", "VERIFY.md")),
                            new EvidencePath("network-runtime", Path.of("zero-net", "src", "main", "java",
                                    "group", "zn", "zero", "net", "lifecycle",
                                    "ProductionNetworkLifecycle.java")),
                            new EvidencePath("network-focused-tests", Path.of("zero-net", "src", "test", "java",
                                    "group", "zn", "zero", "net", "netty",
                                    "ProductionNetworkLifecycleFocusedTest.java")),
                            new EvidencePath("observability-archive", Path.of("tasks", "archive",
                                    "20260727-observability-minimum-field-runtime", "VERIFY.md")),
                            new EvidencePath("observability-runtime", Path.of("zero-log", "src", "main", "java",
                                    "group", "zn", "zero", "log", "LogAppender.java")),
                            new EvidencePath("observability-focused-example", Path.of("examples",
                                    "observability-local", "src", "test", "java", "group", "zn", "zero",
                                    "examples", "observability", "ObservabilityLocalApplicationTest.java")),
                            new EvidencePath("roadmap", Path.of("docs", "capability-roadmap.zh-CN.md"))),
                    List.of(
                            new EvidenceMarker(Path.of("docs", "framework-readiness.zh-CN.md"),
                                    "missingFormalCandidates=11"),
                            new EvidenceMarker(Path.of("docs", "implementation-slice-selector.zh-CN.md"),
                                    "requiresConfirmation=true"),
                            new EvidenceMarker(Path.of("docs", "framework-gap-ledger.zh-CN.md"),
                                    "goalComplete=false"),
                            new EvidenceMarker(Path.of("docs", "goal-completion-audit.zh-CN.md"),
                                    "goalAchieved=false"),
                            new EvidenceMarker(Path.of("tasks", "archive",
                                    "20260727-production-network-lifecycle-minimum-slice", "VERIFY.md"),
                                    "minimum-slice-implemented"),
                            new EvidenceMarker(Path.of("docs", "production-network-focused-tests.zh-CN.md"),
                                    "implementationAllowed=true|confirmed=true|productionReady=false"),
                            new EvidenceMarker(Path.of("tasks", "archive",
                                    "20260727-observability-minimum-field-runtime", "VERIFY.md"),
                                    "minimum-slice-implemented"),
                            new EvidenceMarker(Path.of("tasks", "archive",
                                    "20260727-observability-minimum-field-runtime", "VERIFY.md"),
                                    "productionReady=false"),
                            new EvidenceMarker(Path.of("zero-log", "src", "main", "java", "group", "zn",
                                    "zero", "log", "LogAppender.java"), "public interface LogAppender"),
                            new EvidenceMarker(Path.of("examples", "observability-local", "src", "test", "java",
                                    "group", "zn", "zero", "examples", "observability",
                                    "ObservabilityLocalApplicationTest.java"), "OFRT-12")),
                    List.of("后续高风险实现必须独立等待用户确认。",
                            "三个最小切片不证明完整生产网关、production sink、完整 Adapter hardening、容量、长稳或 production ready。",
                            "旧 S4C-02 只进入 rebaseline-review，不证明完整 GM 安全能力。")));

    private ZeroFrameworkTargetAudit() {
    }

    /**
     * 运行目标审计。
     *
     * @param args 命令行参数。
     * @throws IOException 文件读取失败时抛出。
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
        String requirementId = optionValue(args, "--describeRequirement", "--describe-requirement");
        if (requirementId != null) {
            printRequirementDescription(resolveRequirement(requirementId));
            return;
        }
        AuditReport report = inspect();
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    private static AuditReport inspect() throws IOException {
        AuditReport report = new AuditReport();
        boolean rootEvidence = Files.isRegularFile(Path.of("pom.xml"))
                && Files.isRegularFile(Path.of("CONTRIBUTING.md"))
                && Files.isRegularFile(Path.of("docs", "module-map.md"))
                && (Files.isRegularFile(Path.of("AGENTS.md"))
                || Files.isRegularFile(Path.of(".codex", "AGENTS.md")));
        if (rootEvidence) {
            report.pass("repo-root", "Current directory looks like zeroServer repository root and has repository guidance evidence.");
        } else {
            report.fail("repo-root", "Run this command from the zeroServer repository root.");
        }
        for (TargetRequirement requirement : REQUIREMENTS) {
            report.requirement(requirement, missingPaths(requirement), missingMarkers(requirement));
        }
        return report;
    }

    private static void printReport(final AuditReport report) {
        System.out.println("zeroServer framework target audit");
        System.out.println();
        System.out.println("Repository:");
        for (CheckLine line : report.checks()) {
            System.out.println("[" + line.status().label() + "] " + line.name() + " - " + line.message());
        }
        System.out.println();
        System.out.println("Target requirements:");
        for (RequirementLine line : report.requirements()) {
            TargetRequirement requirement = line.requirement();
            int expected = requirement.paths().size() + requirement.markers().size();
            int missing = line.missingPaths().size() + line.missingMarkers().size();
            System.out.println("[TARGET] id=" + requirement.id()
                    + "|status=" + requirement.status()
                    + "|evidence=" + (expected - missing) + "/" + expected
                    + "|requiresConfirmation=" + requiresConfirmation(requirement));
        }
        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-framework-target-audit=failed"
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        System.out.println("zero-framework-target-audit=ok"
                + "|requirements=" + REQUIREMENTS.size()
                + "|ready=" + countStatus("ready")
                + "|prototype=" + countStatus("prototype")
                + "|limited=" + countStatus("limited")
                + "|draft=" + countStatus("draft")
                + "|planned=" + countStatus("planned")
                + "|confirmationGated=" + countStatus("confirmation-gated")
                + "|requiresConfirmation=true"
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/ZeroFrameworkTargetAudit.java --describeRequirement formal-runtime-implementation");
        System.out.println("  java scripts/ZeroGoalCompletionAudit.java");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --confirmSlice gm-operation-context-contract");
        System.out.println();
        System.out.println("Note: target audit is read-only and does not prove production readiness.");
    }

    private static void printRequirementList() {
        System.out.println("zeroServer framework target requirements");
        for (TargetRequirement requirement : REQUIREMENTS) {
            System.out.println("[TARGET] id=" + requirement.id()
                    + "|status=" + requirement.status()
                    + "|title=" + requirement.title()
                    + "|requiresConfirmation=" + requiresConfirmation(requirement));
        }
        System.out.println();
        System.out.println("zero-framework-target-list=ok|requirements=" + REQUIREMENTS.size()
                + "|requiresConfirmation=true");
    }

    private static void printRequirementDescription(final TargetRequirement requirement) throws IOException {
        System.out.println("zeroServer framework target requirement");
        System.out.println("id: " + requirement.id());
        System.out.println("title: " + requirement.title());
        System.out.println("status: " + requirement.status());
        System.out.println("goal: " + requirement.goal());
        System.out.println();
        System.out.println("Evidence paths:");
        for (EvidencePath path : requirement.paths()) {
            System.out.println("- [" + statusLabel(Files.exists(path.path())) + "] "
                    + path.name() + ": " + path.path());
        }
        System.out.println();
        System.out.println("Evidence markers:");
        for (EvidenceMarker marker : requirement.markers()) {
            System.out.println("- [" + statusLabel(markerPresent(marker)) + "] "
                    + marker.path() + " contains `" + marker.token() + "`");
        }
        System.out.println();
        System.out.println("Remaining gaps:");
        printItems(requirement.gaps());
        System.out.println();
        System.out.println("zero-framework-target-description=ok|requirement=" + requirement.id()
                + "|status=" + requirement.status()
                + "|requiresConfirmation=" + requiresConfirmation(requirement));
    }

    private static List<EvidencePath> missingPaths(final TargetRequirement requirement) {
        return requirement.paths().stream()
                .filter(path -> !Files.exists(path.path()))
                .toList();
    }

    private static List<EvidenceMarker> missingMarkers(final TargetRequirement requirement) throws IOException {
        List<EvidenceMarker> missing = new ArrayList<>();
        for (EvidenceMarker marker : requirement.markers()) {
            if (!markerPresent(marker)) {
                missing.add(marker);
            }
        }
        return missing;
    }

    private static boolean markerPresent(final EvidenceMarker marker) throws IOException {
        return Files.isRegularFile(marker.path())
                && Files.readString(marker.path(), StandardCharsets.UTF_8).contains(marker.token());
    }

    private static TargetRequirement resolveRequirement(final String id) {
        for (TargetRequirement requirement : REQUIREMENTS) {
            if (requirement.id().equalsIgnoreCase(id)) {
                return requirement;
            }
        }
        System.err.println("Unknown target requirement id: " + id);
        System.err.println("Run `java scripts/ZeroFrameworkTargetAudit.java --listRequirements` for supported ids.");
        System.exit(1);
        throw new IllegalArgumentException("Unknown target requirement id: " + id);
    }

    private static long countStatus(final String status) {
        return REQUIREMENTS.stream().filter(requirement -> status.equals(requirement.status())).count();
    }

    private static boolean requiresConfirmation(final TargetRequirement requirement) {
        return !"ready".equals(requirement.status());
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
        System.err.println("Run `java scripts/ZeroFrameworkTargetAudit.java --help` for usage.");
        System.exit(1);
    }

    private static void printHelp() {
        System.out.println("zeroServer framework target audit");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroFrameworkTargetAudit.java");
        System.out.println("  java scripts/ZeroFrameworkTargetAudit.java --listRequirements");
        System.out.println("  java scripts/ZeroFrameworkTargetAudit.java --describeRequirement gameplay-component-contracts");
        System.out.println("  java scripts/ZeroFrameworkTargetAudit.java --help");
        System.out.println();
        System.out.println("This tool is read-only. It audits target evidence and remaining confirmation gates.");
    }

    /**
     * 目标维度。
     *
     * @param id 维度标识。
     * @param title 标题。
     * @param status 当前状态。
     * @param goal 目标说明。
     * @param paths 证据路径。
     * @param markers 证据标记。
     * @param gaps 剩余缺口。
     */
    private record TargetRequirement(
            String id,
            String title,
            String status,
            String goal,
            List<EvidencePath> paths,
            List<EvidenceMarker> markers,
            List<String> gaps) {
    }

    /**
     * 证据路径。
     *
     * @param name 名称。
     * @param path 路径。
     */
    private record EvidencePath(String name, Path path) {
    }

    /**
     * 证据文本标记。
     *
     * @param path 文件路径。
     * @param token 需要包含的文本。
     */
    private record EvidenceMarker(Path path, String token) {
    }

    /**
     * 检查状态。
     */
    private enum CheckStatus {

        /**
         * 通过。
         */
        PASS("PASS"),

        /**
         * 失败。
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
     * @param message 信息。
     */
    private record CheckLine(CheckStatus status, String name, String message) {
    }

    /**
     * 目标维度检查行。
     *
     * @param requirement 目标维度。
     * @param missingPaths 缺失路径。
     * @param missingMarkers 缺失标记。
     */
    private record RequirementLine(
            TargetRequirement requirement,
            List<EvidencePath> missingPaths,
            List<EvidenceMarker> missingMarkers) {
    }

    /**
     * 审计报告。
     */
    private static final class AuditReport {

        /**
         * 基础检查。
         */
        private final List<CheckLine> checks = new ArrayList<>();

        /**
         * 目标维度检查。
         */
        private final List<RequirementLine> requirements = new ArrayList<>();

        private void pass(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.PASS, name, message));
        }

        private void fail(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.FAIL, name, message));
        }

        private void requirement(
                final TargetRequirement requirement,
                final List<EvidencePath> missingPaths,
                final List<EvidenceMarker> missingMarkers) {
            requirements.add(new RequirementLine(requirement,
                    List.copyOf(missingPaths),
                    List.copyOf(missingMarkers)));
        }

        private List<CheckLine> checks() {
            return List.copyOf(checks);
        }

        private List<RequirementLine> requirements() {
            return List.copyOf(requirements);
        }

        private boolean hasErrors() {
            return checks.stream().anyMatch(line -> line.status() == CheckStatus.FAIL)
                    || requirements.stream().anyMatch(line -> !line.missingPaths().isEmpty()
                    || !line.missingMarkers().isEmpty());
        }

        private long errorCount() {
            return checks.stream().filter(line -> line.status() == CheckStatus.FAIL).count()
                    + requirements.stream().filter(line -> !line.missingPaths().isEmpty()
                    || !line.missingMarkers().isEmpty()).count();
        }

        private long warningCount() {
            return 0;
        }
    }
}
