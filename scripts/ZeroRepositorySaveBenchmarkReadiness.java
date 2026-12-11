import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

/**
 * repository-save benchmark 前置材料只读验证器。
 *
 * <p>该工具只检查 Repository save 性能证据进入正式 benchmark 前所需的文档、源码证据、
 * workload、环境元数据、测量项和风险边界。它不创建 Store 或 PersistenceManager，
 * 不启动 scheduler，不连接数据库，也不运行 JMH、压测或 Docker。</p>
 *
 * @author zn
 */
public final class ZeroRepositorySaveBenchmarkReadiness {

    /**
     * Repository save 性能证据口径草案。
     */
    private static final Path EVIDENCE_DOC = Path.of("docs", "repository-save-performance-evidence.zh-CN.md");

    /**
     * 当前 readiness 需要发现的源码与文档证据。
     */
    private static final List<RequiredPath> REQUIRED_PATHS = List.of(
            new RequiredPath("data-module", Path.of("zero-data", "pom.xml")),
            new RequiredPath("mongo-module", Path.of("zero-data-mongo", "pom.xml")),
            new RequiredPath("redis-module", Path.of("zero-data-redis", "pom.xml")),
            new RequiredPath("postgresql-module", Path.of("zero-data-postgresql", "pom.xml")),
            path("envelope", "zero-data", "src", "main", "java", "group", "zn", "zero", "data", "envelope",
                    "ZeroDataEnvelope.java"),
            path("envelope-codec", "zero-data", "src", "main", "java", "group", "zn", "zero", "data",
                    "envelope", "ZeroDataEnvelopeCodec.java"),
            path("envelope-store", "zero-data", "src", "main", "java", "group", "zn", "zero", "data",
                    "envelope", "ZeroDataEnvelopeStore.java"),
            path("envelope-repository", "zero-data", "src", "main", "java", "group", "zn", "zero", "data",
                    "envelope", "ZeroDataEnvelopeCrudRepository.java"),
            path("persistence-manager", "zero-data", "src", "main", "java", "group", "zn", "zero", "data",
                    "persistence", "DefaultPersistenceManager.java"),
            path("mongo-store", "zero-data-mongo", "src", "main", "java", "group", "zn", "zero", "data",
                    "mongo", "MongoDataEnvelopeStore.java"),
            path("redis-store", "zero-data-redis", "src", "main", "java", "group", "zn", "zero", "data",
                    "redis", "RedisDataEnvelopeStore.java"),
            path("postgresql-store", "zero-data-postgresql", "src", "main", "java", "group", "zn", "zero",
                    "data", "postgresql", "PostgresqlDataEnvelopeStore.java"),
            path("envelope-codec-test", "zero-data", "src", "test", "java", "group", "zn", "zero", "data",
                    "envelope", "ZeroDataEnvelopeCodecTest.java"),
            path("envelope-repository-test", "zero-data", "src", "test", "java", "group", "zn", "zero",
                    "data", "envelope", "ZeroDataEnvelopeCrudRepositoryTest.java"),
            path("persistence-manager-test", "zero-data", "src", "test", "java", "group", "zn", "zero", "data",
                    "persistence", "DefaultPersistenceManagerTest.java"),
            path("mongo-store-test", "zero-data-mongo", "src", "test", "java", "group", "zn", "zero", "data",
                    "mongo", "MongoDataEnvelopeStoreTest.java"),
            path("redis-store-test", "zero-data-redis", "src", "test", "java", "group", "zn", "zero", "data",
                    "redis", "RedisDataEnvelopeStoreTest.java"),
            path("postgresql-store-test", "zero-data-postgresql", "src", "test", "java", "group", "zn", "zero",
                    "data", "postgresql", "PostgresqlDataEnvelopeStoreTest.java"),
            new RequiredPath("data-cache-doc", Path.of("docs", "data-cache.zh-CN.md")),
            new RequiredPath("api-contract-review", Path.of("docs", "stage-4-api-contract-review.zh-CN.md")),
            new RequiredPath("performance-baseline-doc", Path.of("docs", "operations", "performance.zh-CN.md")),
            new RequiredPath("performance-baseline-script", Path.of("scripts", "ZeroPerformanceBaseline.java")),
            new RequiredPath("repository-save-evidence", EVIDENCE_DOC));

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
            new RequiredMarker("envelope-codec", "`envelope-encode-decode`"),
            new RequiredMarker("repository-create", "`repository-save-create`"),
            new RequiredMarker("repository-update", "`repository-save-if-version-update`"),
            new RequiredMarker("version-conflict", "`repository-version-conflict`"),
            new RequiredMarker("save-all", "`repository-save-all-batch`"),
            new RequiredMarker("flush-dirty", "`persistence-flush-dirty-batch`"),
            new RequiredMarker("failure-retain", "`persistence-failure-retain-dirty`"),
            new RequiredMarker("adapter-comparison", "`adapter-inmemory-cas-comparison`"),
            new RequiredMarker("payload-scaling", "`payload-size-scaling`"));

    /**
     * 环境元数据必须包含的字段。
     */
    private static final List<RequiredMarker> METADATA_MARKERS = List.of(
            new RequiredMarker("java-version", "`javaVersion`"),
            new RequiredMarker("jvm-flags", "`jvmFlags`"),
            new RequiredMarker("adapter-mode", "`adapterMode`"),
            new RequiredMarker("entity-count", "`entityCount`"),
            new RequiredMarker("payload-bytes", "`payloadBytes`"),
            new RequiredMarker("batch-size", "`batchSize`"),
            new RequiredMarker("dirty-count", "`dirtyCount`"),
            new RequiredMarker("expected-version", "`expectedVersion`"),
            new RequiredMarker("conflict-ratio", "`conflictRatio`"),
            new RequiredMarker("flush-concurrency", "`flushConcurrency`"),
            new RequiredMarker("binding-mode", "`snapshotBindingMode`"),
            new RequiredMarker("threshold-mode", "`thresholdMode`"));

    /**
     * 测量项必须包含的字段。
     */
    private static final List<RequiredMarker> MEASUREMENT_MARKERS = List.of(
            new RequiredMarker("envelope-encode", "`envelopeEncodeLatencyNs`"),
            new RequiredMarker("envelope-decode", "`envelopeDecodeLatencyNs`"),
            new RequiredMarker("save-latency", "`saveLatencyNs`"),
            new RequiredMarker("save-throughput", "`saveThroughputPerSecond`"),
            new RequiredMarker("save-if-version", "`saveIfVersionLatencyNs`"),
            new RequiredMarker("version-conflict", "`versionConflictCount`"),
            new RequiredMarker("flush-latency", "`flushLatencyNs`"),
            new RequiredMarker("flush-backlog", "`flushBacklogDepth`"),
            new RequiredMarker("dirty-retained", "`dirtyRetainedCount`"),
            new RequiredMarker("failed-flush", "`failedFlushCount`"),
            new RequiredMarker("allocation", "`allocationBytesPerOp`"),
            new RequiredMarker("payload-encoded", "`payloadEncodedBytes`"),
            new RequiredMarker("leaked-dirty", "`leakedDirtyCount`"));

    /**
     * 高风险边界必须包含的说明。
     */
    private static final List<RequiredMarker> RISK_MARKERS = List.of(
            new RequiredMarker("requires-confirmation", "必须单独建档并等待用户确认"),
            new RequiredMarker("no-jmh", "不新增 JMH"),
            new RequiredMarker("no-threshold", "不定义性能阈值"),
            new RequiredMarker("no-storage-format", "不修改 envelope、mapping、key、journal 或存储格式"),
            new RequiredMarker("no-repository-cas", "不修改 Repository、CAS 或版本冲突语义"),
            new RequiredMarker("no-dirty-flush", "不修改 dirty、flush、成功清理或失败保留"),
            new RequiredMarker("no-external-database", "不连接 MongoDB、Redis 或 PostgreSQL"),
            new RequiredMarker("no-capacity-claim", "不作为生产容量承诺"));

    private ZeroRepositorySaveBenchmarkReadiness() {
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

    private static RequiredPath path(final String label, final String first, final String... more) {
        return new RequiredPath(label, Path.of(first, more));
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
        System.out.println("zeroServer repository-save benchmark readiness");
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
            System.out.println("zero-repository-save-benchmark-readiness=failed"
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
        System.out.println("zero-repository-save-benchmark-readiness=ok"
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
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack repository-save");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --confirmTrack repository-save");
        System.out.println();
        System.out.println("Note: this verifier does not create stores, start schedulers or connect databases.");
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
        System.out.println("zeroServer repository-save benchmark readiness");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroRepositorySaveBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroRepositorySaveBenchmarkReadiness.java --help");
        System.out.println();
        System.out.println("This read-only tool checks Repository save benchmark material without stores or databases.");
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

    /**
     * readiness 报告。
     */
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
