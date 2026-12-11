import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

/**
 * scene-move-loop benchmark 前置材料只读验证器。
 *
 * <p>本工具只检查源码、测试、模板、文档和风险 marker，不创建 SceneService 或
 * ActorScheduler，不投递消息，也不运行示例、模板或外部服务。
 *
 * @author zn
 */
public final class ZeroSceneMoveLoopBenchmarkReadiness {

    /** 性能证据文档。 */
    private static final Path EVIDENCE_DOC = Path.of(
            "docs", "scene-move-loop-performance-evidence.zh-CN.md");

    /** 必需源码与材料。 */
    private static final List<RequiredPath> REQUIRED_PATHS = List.of(
            new RequiredPath("scene-module", Path.of("zero-scene", "pom.xml")),
            new RequiredPath("actor-module", Path.of("zero-actor", "pom.xml")),
            new RequiredPath("game-module", Path.of("zero-game", "pom.xml")),
            new RequiredPath("player-module", Path.of("zero-player", "pom.xml")),
            new RequiredPath("cache-module", Path.of("zero-cache", "pom.xml")),
            new RequiredPath("scene-service", sceneMain("SceneService.java")),
            new RequiredPath("local-scene-service", sceneMain("LocalSceneService.java")),
            new RequiredPath("scene-enter-request", sceneMain("SceneEnterRequest.java")),
            new RequiredPath("scene-move-request", sceneMain("SceneMoveRequest.java")),
            new RequiredPath("scene-leave-request", sceneMain("SceneLeaveRequest.java")),
            new RequiredPath("scene-move-result", sceneMain("SceneMoveResult.java")),
            new RequiredPath("scene-leave-result", sceneMain("SceneLeaveResult.java")),
            new RequiredPath("scene-entity-state", sceneMain("SceneEntityState.java")),
            new RequiredPath("scene-position", sceneMain("ScenePosition.java")),
            new RequiredPath("lane-key", actorMain("LaneKey.java")),
            new RequiredPath("actor-scheduler", actorScheduler("ActorScheduler.java")),
            new RequiredPath("local-actor-scheduler", actorScheduler("LocalActorScheduler.java")),
            new RequiredPath("executor-actor-scheduler", actorScheduler("ExecutorActorScheduler.java")),
            new RequiredPath("game-actor-gateway", gameMain("GameActorGateway.java")),
            new RequiredPath("game-request-context", gameMain("GameRequestContext.java")),
            new RequiredPath("local-player-service", playerMain("LocalPlayerService.java")),
            new RequiredPath("foundation-runtime-test", starterTest("Stage3FoundationRuntimeTest.java")),
            new RequiredPath("generated-full-loop-test", starterTest("Stage3GeneratedBoFullLoopTest.java")),
            new RequiredPath("rpg-minimal-app", Path.of("examples", "rpg-minimal", "src", "main", "java",
                    "group", "zn", "zero", "examples", "rpg", "RpgMinimalApplication.java")),
            new RequiredPath("rpg-minimal-test", Path.of("examples", "rpg-minimal", "src", "test", "java",
                    "group", "zn", "zero", "examples", "rpg", "RpgMinimalApplicationTest.java")),
            new RequiredPath("scene-sync-template", Path.of("templates", "scene-sync-scaffold",
                    "Application.java.tpl")),
            new RequiredPath("scene-sync-template-test", Path.of("templates", "scene-sync-scaffold",
                    "ApplicationTest.java.tpl")),
            new RequiredPath("threading-doc", Path.of("docs", "threading-model.zh-CN.md")),
            new RequiredPath("aoi-contract", Path.of("docs", "reference", "aoi-state-sync-minimum-contract.zh-CN.md")),
            new RequiredPath("stage-task-packages", Path.of("docs", "stage-4-task-packages.zh-CN.md")),
            new RequiredPath("api-contract-review", Path.of("docs", "stage-4-api-contract-review.zh-CN.md")),
            new RequiredPath("performance-baseline-doc", Path.of("docs", "operations", "performance.zh-CN.md")),
            new RequiredPath("performance-baseline-script", Path.of("scripts", "ZeroPerformanceBaseline.java")),
            new RequiredPath("scene-move-loop-evidence", EVIDENCE_DOC));

    /** 必需章节。 */
    private static final List<RequiredMarker> SECTION_MARKERS = List.of(
            marker("positioning", "## 1. 定位"),
            marker("source-evidence", "## 2. 源码证据"),
            marker("workload-matrix", "## 3. workload 矩阵"),
            marker("environment-metadata", "## 4. 环境元数据"),
            marker("measurements", "## 5. 测量指标"),
            marker("result-format", "## 6. 结果格式"),
            marker("risk-boundary", "## 7. 风险边界"),
            marker("next-steps", "## 8. 后续推进"));

    /** 必需 workload。 */
    private static final List<RequiredMarker> WORKLOAD_MARKERS = List.of(
            marker("enter", "`scene-enter-single-entity`"),
            marker("move-existing", "`scene-move-existing-entity`"),
            marker("move-missing", "`scene-move-missing-entity`"),
            marker("same-lane-order", "`scene-same-lane-ordered-moves`"),
            marker("multi-lane", "`scene-multi-lane-parallel-moves`"),
            marker("query-entity", "`scene-query-entity`"),
            marker("list-snapshot", "`scene-list-entities-snapshot`"),
            marker("lifecycle-loop", "`scene-enter-move-leave-loop`"),
            marker("generated-dispatcher", "`scene-generated-dispatcher-move`"),
            marker("observability", "`scene-observability-wrapper-cost`"),
            marker("linear-visibility", "`scene-sync-linear-visibility-query`"),
            marker("future-aoi", "`future-aoi-broadcast-budget`"));

    /** 必需环境元数据。 */
    private static final List<RequiredMarker> METADATA_MARKERS = List.of(
            marker("java-version", "`javaVersion`"),
            marker("jvm-flags", "`jvmFlags`"),
            marker("scene-mode", "`sceneMode`"),
            marker("scheduler-mode", "`schedulerMode`"),
            marker("execution-domain", "`executionDomain`"),
            marker("scene-count", "`sceneCount`"),
            marker("lane-count", "`laneCount`"),
            marker("entities-per-scene", "`entitiesPerScene`"),
            marker("move-count", "`moveCount`"),
            marker("concurrent-callers", "`concurrentCallers`"),
            marker("existing-entity-ratio", "`existingEntityRatio`"),
            marker("coordinate-pattern", "`coordinatePattern`"),
            marker("position-range", "`positionRange`"),
            marker("snapshot-frequency", "`snapshotEveryMoves`"),
            marker("snapshot-entity-count", "`snapshotEntityCount`"),
            marker("generated-dispatcher", "`generatedDispatcherEnabled`"),
            marker("visibility-query-mode", "`visibilityQueryMode`"),
            marker("view-range", "`viewRange`"),
            marker("observability-mode", "`observabilityMode`"),
            marker("trace-id-mode", "`traceIdMode`"),
            marker("warmup", "`warmupRounds`"),
            marker("measure-rounds", "`measureRounds`"),
            marker("threshold-mode", "`thresholdMode`"));

    /** 必需测量指标。 */
    private static final List<RequiredMarker> MEASUREMENT_MARKERS = List.of(
            marker("throughput", "`operationThroughputPerSecond`"),
            marker("enter-average", "`enterCompletionAvgNs`"),
            marker("move-average", "`moveCompletionAvgNs`"),
            marker("move-p50", "`moveCompletionP50Ns`"),
            marker("move-p95", "`moveCompletionP95Ns`"),
            marker("move-p99", "`moveCompletionP99Ns`"),
            marker("dispatch-latency", "`dispatchLatencyNs`"),
            marker("handler-latency", "`handlerLatencyNs`"),
            marker("query-latency", "`queryEntityAvgNs`"),
            marker("snapshot-latency", "`listSnapshotAvgNs`"),
            marker("snapshot-count", "`snapshotEntityCount`"),
            marker("snapshot-allocation", "`snapshotAllocatedBytes`"),
            marker("order-violation", "`sameLaneOrderViolationCount`"),
            marker("previous-state-mismatch", "`previousStateMismatchCount`"),
            marker("created-on-move", "`createdOnMoveCount`"),
            marker("lane-backlog", "`laneBacklogPeak`"),
            marker("visibility-latency", "`visibilityQueryAvgNs`"),
            marker("visibility-scan", "`visibleCandidateScanCount`"),
            marker("observability-overhead", "`logMetricOverheadNs`"),
            marker("allocation-per-move", "`allocationBytesPerMove`"),
            marker("completion-failure", "`completionFailureCount`"),
            marker("cross-actor-mutation", "`crossActorDirectMutationCount`"),
            marker("result-mismatch", "`resultMismatchCount`"));

    /** 必需风险边界。 */
    private static final List<RequiredMarker> RISK_MARKERS = List.of(
            marker("requires-confirmation", "必须单独建档并等待用户确认"),
            marker("no-jmh", "不新增 JMH"),
            marker("no-threshold", "不定义性能阈值"),
            marker("no-scene-api", "不修改 SceneService"),
            marker("no-actor-model", "不修改 lane、线程模型和移动/快照语义"),
            marker("no-aoi-broadcast", "不实现 AOI 或广播"),
            marker("no-protocol", "不修改协议"),
            marker("no-cache-observability", "不修改协议、缓存、日志或指标"),
            marker("no-runtime", "不运行场景服务"),
            marker("no-capacity-claim", "不作为生产容量承诺"));

    private ZeroSceneMoveLoopBenchmarkReadiness() {
    }

    /**
     * 运行只读 readiness 检查。
     *
     * @param args 命令行参数；支持 `--help`。
     * @throws IOException 文件读取失败时向上抛出；不修改任何文件。
     */
    public static void main(final String[] args) throws IOException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        ReadinessReport report = audit();
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    private static ReadinessReport audit() throws IOException {
        ReadinessReport report = new ReadinessReport();
        checkRepository(report);
        checkJavaVersion(report);
        checkRequiredPaths(report);
        String evidenceText = readIfExists(EVIDENCE_DOC);
        checkMarkers(report, "section", SECTION_MARKERS, evidenceText);
        checkMarkers(report, "workload", WORKLOAD_MARKERS, evidenceText);
        checkMarkers(report, "metadata", METADATA_MARKERS, evidenceText);
        checkMarkers(report, "measurement", MEASUREMENT_MARKERS, evidenceText);
        checkMarkers(report, "risk", RISK_MARKERS, evidenceText);
        checkJmhProfileState(report);
        return report;
    }

    private static void checkRepository(final ReadinessReport report) {
        if (Files.isRegularFile(Path.of("pom.xml")) && Files.isRegularFile(Path.of("AGENTS.md"))) {
            report.pass("repo-root", "Current directory looks like zeroServer repository root.");
        } else {
            report.fail("repo-root", "Run this command from the zeroServer repository root.");
        }
    }

    private static void checkJavaVersion(final ReadinessReport report) {
        String version = System.getProperty("java.version", "unknown");
        if (version.startsWith("21")) {
            report.pass("java-version", "Current Java version is " + version + ".");
        } else {
            report.warn("java-version", "Current Java version is " + version
                    + "; formal evidence should be reproduced on Java 21.");
        }
    }

    private static void checkRequiredPaths(final ReadinessReport report) {
        int found = 0;
        for (RequiredPath requiredPath : REQUIRED_PATHS) {
            if (Files.isRegularFile(requiredPath.path())) {
                found++;
                report.pass("source=" + requiredPath.label(), "path=" + requiredPath.path());
            } else {
                report.fail("source=" + requiredPath.label(), "missing path=" + requiredPath.path());
            }
        }
        report.count("sources", found, REQUIRED_PATHS.size());
    }

    private static void checkMarkers(
            final ReadinessReport report,
            final String group,
            final List<RequiredMarker> markers,
            final String content) {
        int found = 0;
        for (RequiredMarker current : markers) {
            if (content.contains(current.marker())) {
                found++;
                report.pass(group + "=" + current.label(), "marker found");
            } else {
                report.fail(group + "=" + current.label(), "missing marker `" + current.marker() + "`");
            }
        }
        report.count(countName(group), found, markers.size());
    }

    private static void checkJmhProfileState(final ReadinessReport report) throws IOException {
        Path parentPom = Path.of("zero-parent", "pom.xml");
        if (!Files.isRegularFile(parentPom)) {
            report.fail("jmh-profile", "Missing zero-parent/pom.xml.");
            return;
        }
        String content = Files.readString(parentPom, StandardCharsets.UTF_8);
        if (content.toLowerCase().contains("jmh")) {
            report.pass("jmh-profile", "JMH marker exists; verify it remains opt-in and separately confirmed.");
        } else {
            report.pass("jmh-profile", "No JMH Maven marker exists yet; this readiness stays pre-implementation.");
        }
    }

    private static Path sceneMain(final String name) {
        return Path.of("zero-scene", "src", "main", "java", "group", "zn", "zero", "scene", name);
    }

    private static Path actorMain(final String name) {
        return Path.of("zero-actor", "src", "main", "java", "group", "zn", "zero", "actor", name);
    }

    private static Path actorScheduler(final String name) {
        return Path.of("zero-actor", "src", "main", "java", "group", "zn", "zero", "actor",
                "scheduler", name);
    }

    private static Path gameMain(final String name) {
        return Path.of("zero-game", "src", "main", "java", "group", "zn", "zero", "game", name);
    }

    private static Path playerMain(final String name) {
        return Path.of("zero-player", "src", "main", "java", "group", "zn", "zero", "player", name);
    }

    private static Path starterTest(final String name) {
        return Path.of("zero-server-starter", "src", "test", "java", "group", "zn", "zero", "starter", name);
    }

    private static RequiredMarker marker(final String label, final String value) {
        return new RequiredMarker(label, value);
    }

    private static String readIfExists(final Path path) throws IOException {
        if (!Files.isRegularFile(path)) {
            return "";
        }
        return Files.readString(path, StandardCharsets.UTF_8);
    }

    private static String countName(final String group) {
        if ("metadata".equals(group)) {
            return "metadata";
        }
        return group + "s";
    }

    private static void printReport(final ReadinessReport report) {
        System.out.println("zeroServer scene-move-loop benchmark readiness");
        for (CheckLine line : report.checks()) {
            System.out.println("[" + line.status().label() + "] " + line.name() + " - " + line.message());
        }
        System.out.println();
        System.out.println("Readiness counts:");
        for (CountLine count : report.counts()) {
            System.out.println("[COUNT] " + count.name() + "=" + count.found() + "/" + count.total());
        }
        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-scene-move-loop-benchmark-readiness=failed"
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        CountLine sources = report.count("sources");
        CountLine sections = report.count("sections");
        CountLine workloads = report.count("workloads");
        CountLine metadata = report.count("metadata");
        CountLine measurements = report.count("measurements");
        CountLine risks = report.count("risks");
        System.out.println("zero-scene-move-loop-benchmark-readiness=ok"
                + "|sources=" + sources.found() + "/" + sources.total()
                + "|sections=" + sections.found() + "/" + sections.total()
                + "|workloads=" + workloads.found() + "/" + workloads.total()
                + "|metadata=" + metadata.found() + "/" + metadata.total()
                + "|measurements=" + measurements.found() + "/" + measurements.total()
                + "|risks=" + risks.found() + "/" + risks.total()
                + "|requiresConfirmation=true"
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack scene-move-loop");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --confirmTrack scene-move-loop");
        System.out.println();
        System.out.println("Note: this verifier does not create scene services, schedulers or runtime traffic.");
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

    private static void printHelp() {
        System.out.println("zeroServer scene-move-loop benchmark readiness");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroSceneMoveLoopBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroSceneMoveLoopBenchmarkReadiness.java --help");
        System.out.println();
        System.out.println("This read-only tool checks scene benchmark material without running scene traffic.");
    }

    /**
     * 必需路径。
     *
     * @param label 路径标签。
     * @param path 文件路径。
     */
    private record RequiredPath(String label, Path path) {
    }

    /**
     * 必需文本标记。
     *
     * @param label 标记标签。
     * @param marker 文本标记。
     */
    private record RequiredMarker(String label, String marker) {
    }

    /** 检查状态。 */
    private enum CheckStatus {

        /** 检查通过。 */
        PASS("PASS"),

        /** 检查警告。 */
        WARN("WARN"),

        /** 检查失败。 */
        FAIL("FAIL");

        /** 输出标签。 */
        private final String label;

        CheckStatus(final String label) {
            this.label = label;
        }

        private String label() {
            return label;
        }
    }

    /**
     * 单项检查结果。
     *
     * @param status 状态。
     * @param name 名称。
     * @param message 说明。
     */
    private record CheckLine(CheckStatus status, String name, String message) {
    }

    /**
     * 分组计数。
     *
     * @param name 分组名。
     * @param found 已发现数量。
     * @param total 总数量。
     */
    private record CountLine(String name, int found, int total) {
    }

    /** readiness 报告。 */
    private static final class ReadinessReport {

        /** 检查行。 */
        private final List<CheckLine> checks = new ArrayList<>();

        /** 分组计数。 */
        private final List<CountLine> counts = new ArrayList<>();

        private void pass(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.PASS, name, message));
        }

        private void warn(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.WARN, name, message));
        }

        private void fail(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.FAIL, name, message));
        }

        private void count(final String name, final int found, final int total) {
            counts.add(new CountLine(name, found, total));
        }

        private CountLine count(final String name) {
            for (CountLine current : counts) {
                if (current.name().equals(name)) {
                    return current;
                }
            }
            return new CountLine(name, 0, 0);
        }

        private List<CheckLine> checks() {
            return List.copyOf(checks);
        }

        private List<CountLine> counts() {
            return List.copyOf(counts);
        }

        private boolean hasErrors() {
            return checks.stream().anyMatch(line -> line.status() == CheckStatus.FAIL);
        }

        private long errorCount() {
            return checks.stream().filter(line -> line.status() == CheckStatus.FAIL).count();
        }

        private long warningCount() {
            return checks.stream().filter(line -> line.status() == CheckStatus.WARN).count();
        }
    }
}
