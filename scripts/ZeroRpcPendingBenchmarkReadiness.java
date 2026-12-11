import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

/**
 * rpc-pending benchmark 前置材料只读验证器。
 *
 * <p>该工具只检查 RPC pending 性能证据进入正式 benchmark 前所需的文档、源码证据、
 * workload、环境元数据、测量项和风险边界。它不实例化 pending 表，不启动时间轮线程，
 * 不连接 Kafka，也不运行 JMH、压测或 Docker。</p>
 *
 * @author zn
 */
public final class ZeroRpcPendingBenchmarkReadiness {

    /**
     * RPC pending 性能证据口径草案。
     */
    private static final Path EVIDENCE_DOC = Path.of("docs", "rpc-pending-performance-evidence.zh-CN.md");

    /**
     * 当前 readiness 需要发现的源码与文档证据。
     */
    private static final List<RequiredPath> REQUIRED_PATHS = List.of(
            new RequiredPath("rpc-common-module", Path.of("zero-rpc-common", "pom.xml")),
            new RequiredPath("rpc-module", Path.of("zero-rpc", "pom.xml")),
            new RequiredPath("rpc-kafka-module", Path.of("zero-rpc-kafka", "pom.xml")),
            new RequiredPath("pending-requests", Path.of("zero-rpc-kafka", "src", "main", "java", "group", "zn",
                    "zero", "rpc", "kafka", "KafkaRpcPendingRequests.java")),
            new RequiredPath("timeout-wheel", Path.of("zero-rpc-kafka", "src", "main", "java", "group", "zn",
                    "zero", "rpc", "kafka", "KafkaRpcTimeoutWheel.java")),
            new RequiredPath("kafka-adapter", Path.of("zero-rpc-kafka", "src", "main", "java", "group", "zn",
                    "zero", "rpc", "kafka", "KafkaRpcAdapter.java")),
            new RequiredPath("kafka-settings", Path.of("zero-rpc-kafka", "src", "main", "java", "group", "zn",
                    "zero", "rpc", "kafka", "KafkaRpcSettings.java")),
            new RequiredPath("rpc-request", Path.of("zero-rpc", "src", "main", "java", "group", "zn", "zero",
                    "rpc", "RpcRequest.java")),
            new RequiredPath("transport-event", Path.of("zero-rpc", "src", "main", "java", "group", "zn", "zero",
                    "rpc", "observer", "RpcTransportEvent.java")),
            new RequiredPath("transport-snapshot", Path.of("zero-rpc", "src", "main", "java", "group", "zn",
                    "zero", "rpc", "observer", "RpcTransportSnapshot.java")),
            new RequiredPath("pending-tests", Path.of("zero-rpc-kafka", "src", "test", "java", "group", "zn",
                    "zero", "rpc", "kafka", "KafkaRpcPendingRequestsTest.java")),
            new RequiredPath("adapter-tests", Path.of("zero-rpc-kafka", "src", "test", "java", "group", "zn",
                    "zero", "rpc", "kafka", "KafkaRpcAdapterTest.java")),
            new RequiredPath("rpc-doc", Path.of("docs", "rpc.zh-CN.md")),
            new RequiredPath("threading-model", Path.of("docs", "threading-model.zh-CN.md")),
            new RequiredPath("performance-baseline-doc", Path.of("docs", "operations", "performance.zh-CN.md")),
            new RequiredPath("performance-baseline-script", Path.of("scripts", "ZeroPerformanceBaseline.java")),
            new RequiredPath("rpc-pending-evidence", EVIDENCE_DOC));

    /**
     * 证据草案必须包含的章节。
     */
    private static final List<RequiredMarker> SECTION_MARKERS = List.of(
            new RequiredMarker("positioning", "## 1. 定位"),
            new RequiredMarker("source-evidence", "## 2. 源码证据"),
            new RequiredMarker("workload-matrix", "## 3. workload 矩阵"),
            new RequiredMarker("environment-metadata", "## 4. 环境元数据"),
            new RequiredMarker("measurements", "## 5. 测量指标"),
            new RequiredMarker("result-format", "## 6. 结果格式"),
            new RequiredMarker("risk-boundary", "## 7. 风险边界"),
            new RequiredMarker("next-steps", "## 8. 后续推进"));

    /**
     * workload 矩阵必须覆盖的样本。
     */
    private static final List<RequiredMarker> WORKLOAD_MARKERS = List.of(
            new RequiredMarker("single-register-complete", "`pending-register-complete-single-thread`"),
            new RequiredMarker("contended-register-complete", "`pending-register-complete-contended`"),
            new RequiredMarker("capacity-rejection", "`pending-capacity-rejection`"),
            new RequiredMarker("wheel-expire", "`timeout-wheel-schedule-expire`"),
            new RequiredMarker("correlation-reuse", "`correlation-id-reuse-stale-task`"),
            new RequiredMarker("fail-all", "`fail-all-unavailable`"),
            new RequiredMarker("observer-overhead", "`observer-event-overhead`"),
            new RequiredMarker("inmemory-gateway", "`request-response-inmemory-gateway`"),
            new RequiredMarker("send-failure", "`kafka-send-failure-cleanup`"));

    /**
     * 环境元数据必须包含的字段。
     */
    private static final List<RequiredMarker> METADATA_MARKERS = List.of(
            new RequiredMarker("java-version", "`javaVersion`"),
            new RequiredMarker("jvm-flags", "`jvmFlags`"),
            new RequiredMarker("kafka-version", "`kafkaClientVersion`"),
            new RequiredMarker("pending-capacity", "`pendingCapacity`"),
            new RequiredMarker("concurrent-callers", "`concurrentCallers`"),
            new RequiredMarker("tick-duration", "`tickDurationMillis`"),
            new RequiredMarker("wheel-size", "`wheelSize`"),
            new RequiredMarker("timeout", "`timeoutMillis`"),
            new RequiredMarker("completion-ratio", "`completionRatio`"),
            new RequiredMarker("observer-mode", "`observerMode`"),
            new RequiredMarker("payload-bytes", "`payloadBytes`"),
            new RequiredMarker("threshold-mode", "`thresholdMode`"));

    /**
     * 测量项必须包含的字段。
     */
    private static final List<RequiredMarker> MEASUREMENT_MARKERS = List.of(
            new RequiredMarker("register-latency", "`registerLatencyNs`"),
            new RequiredMarker("complete-latency", "`completeLatencyNs`"),
            new RequiredMarker("lookup-latency", "`correlationLookupLatencyNs`"),
            new RequiredMarker("timeout-overshoot", "`timeoutOvershootMillis`"),
            new RequiredMarker("throughput", "`operationsPerSecond`"),
            new RequiredMarker("pending-high-watermark", "`pendingSizeHighWatermark`"),
            new RequiredMarker("rejected-count", "`rejectedRequestCount`"),
            new RequiredMarker("timeout-count", "`timedOutRequestCount`"),
            new RequiredMarker("stale-timeout", "`staleTimeoutIgnoredCount`"),
            new RequiredMarker("fail-all-drain", "`failAllDrainTimeMillis`"),
            new RequiredMarker("observer-latency", "`observerCallbackLatencyNs`"),
            new RequiredMarker("allocation", "`allocationBytesPerOp`"),
            new RequiredMarker("leaked-pending", "`leakedPendingCount`"));

    /**
     * 高风险边界必须包含的说明。
     */
    private static final List<RequiredMarker> RISK_MARKERS = List.of(
            new RequiredMarker("requires-confirmation", "必须单独建档并等待用户确认"),
            new RequiredMarker("no-jmh", "不新增 JMH"),
            new RequiredMarker("no-threshold", "不定义性能阈值"),
            new RequiredMarker("no-rpc-semantics", "不修改 RPC 模式、默认超时或 `timeoutAt` 语义"),
            new RequiredMarker("no-pending-wheel", "不修改 pending 容量、时间轮或后台线程"),
            new RequiredMarker("no-kafka-failure", "不修改 Kafka 不可用和发送失败策略"),
            new RequiredMarker("no-retry-idempotency", "不修改重试或幂等语义"),
            new RequiredMarker("no-capacity-claim", "不作为生产容量承诺"));

    private ZeroRpcPendingBenchmarkReadiness() {
    }

    /**
     * 运行 readiness 验证。
     *
     * @param args 命令行参数。
     * @throws IOException 读取文件失败时抛出。
     */
    public static void main(final String[] args) throws IOException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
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
        for (RequiredMarker marker : markers) {
            if (content.contains(marker.marker())) {
                found++;
                report.pass(group + "=" + marker.label(), "marker found");
            } else {
                report.fail(group + "=" + marker.label(), "missing marker `" + marker.marker() + "`");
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
        System.out.println("zeroServer rpc-pending benchmark readiness");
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
            System.out.println("zero-rpc-pending-benchmark-readiness=failed"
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
        System.out.println("zero-rpc-pending-benchmark-readiness=ok"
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
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack rpc-pending");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --confirmTrack rpc-pending");
        System.out.println();
        System.out.println("Note: this verifier does not instantiate pending tables, start threads or connect Kafka.");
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
        System.out.println("zeroServer rpc-pending benchmark readiness");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroRpcPendingBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroRpcPendingBenchmarkReadiness.java --help");
        System.out.println();
        System.out.println("This read-only tool checks RPC pending benchmark material without starting threads or Kafka.");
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

    /**
     * 检查状态。
     */
    private enum CheckStatus {

        /** 检查通过。 */
        PASS("PASS"),

        /** 检查警告。 */
        WARN("WARN"),

        /** 检查失败。 */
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

    /**
     * readiness 报告。
     */
    private static final class ReadinessReport {

        /**
         * 检查行。
         */
        private final List<CheckLine> checks = new ArrayList<>();

        /**
         * 分组计数。
         */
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
            for (CountLine count : counts) {
                if (count.name().equals(name)) {
                    return count;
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
