import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

/**
 * cache-get-or-load benchmark 前置材料只读验证器。
 *
 * <p>本工具只检查源码、测试、文档和风险 marker，不创建缓存、不调用 loader、
 * 不启动线程，也不连接 Redis。
 *
 * @author zn
 */
public final class ZeroCacheGetOrLoadBenchmarkReadiness {

    /** 性能证据文档。 */
    private static final Path EVIDENCE_DOC = Path.of(
            "docs", "cache-get-or-load-performance-evidence.zh-CN.md");

    /** 必需源码与材料。 */
    private static final List<RequiredPath> REQUIRED_PATHS = List.of(
            new RequiredPath("cache-module", Path.of("zero-cache", "pom.xml")),
            new RequiredPath("redis-module", Path.of("zero-data-redis", "pom.xml")),
            new RequiredPath("cache-service", cacheMain("CacheService.java")),
            new RequiredPath("cache-loader", cacheMain("CacheLoader.java")),
            new RequiredPath("cache-policy", cacheMain("CachePolicy.java")),
            new RequiredPath("cache-entry", cacheMain("CacheEntry.java")),
            new RequiredPath("cache-store", cacheMain("CacheStore.java")),
            new RequiredPath("cache-store-entry", cacheMain("CacheStoreEntry.java")),
            new RequiredPath("inmemory-cache", cacheMain("InMemoryCacheService.java")),
            new RequiredPath("layered-cache", cacheMain("LayeredCacheService.java")),
            new RequiredPath("load-coordinator", cacheMain("CacheLoadCoordinator.java")),
            new RequiredPath("cache-statistics", cacheMain("CacheStatistics.java")),
            new RequiredPath("cache-health", cacheMain("CacheHealthSnapshot.java")),
            new RequiredPath("redis-distributed-cache", redisMain("RedisDistributedCacheService.java")),
            new RequiredPath("redis-cache-store", redisMain("RedisCacheStore.java")),
            new RequiredPath("redis-cache-envelope", redisMain("RedisCacheEnvelope.java")),
            new RequiredPath("redis-cache-envelope-codec", redisMain("RedisCacheEnvelopeCodec.java")),
            new RequiredPath("inmemory-cache-test", cacheTest("InMemoryCacheServiceTest.java")),
            new RequiredPath("layered-cache-test", cacheTest("LayeredCacheServiceTest.java")),
            new RequiredPath("cache-scenario-test", cacheTest("CacheScenarioExampleTest.java")),
            new RequiredPath("redis-distributed-cache-test",
                    redisTest("RedisDistributedCacheServiceTest.java")),
            new RequiredPath("redis-cache-external-test", redisTest("RedisCacheStoreExternalIT.java")),
            new RequiredPath("data-cache-doc", Path.of("docs", "data-cache.zh-CN.md")),
            new RequiredPath("api-contract-review",
                    Path.of("docs", "stage-4-api-contract-review.zh-CN.md")),
            new RequiredPath("performance-baseline-doc",
                    Path.of("docs", "operations", "performance.zh-CN.md")),
            new RequiredPath("performance-baseline-script",
                    Path.of("scripts", "ZeroPerformanceBaseline.java")),
            new RequiredPath("cache-get-or-load-evidence", EVIDENCE_DOC));

    /** 必需章节。 */
    private static final List<RequiredMarker> SECTION_MARKERS = List.of(
            new RequiredMarker("positioning", "## 1. 定位"),
            new RequiredMarker("source-evidence", "## 2. 源码证据"),
            new RequiredMarker("workload-matrix", "## 3. workload 矩阵"),
            new RequiredMarker("environment-metadata", "## 4. 环境元数据"),
            new RequiredMarker("measurements", "## 5. 测量指标"),
            new RequiredMarker("result-format", "## 6. 结果格式"),
            new RequiredMarker("risk-boundary", "## 7. 风险边界"),
            new RequiredMarker("next-steps", "## 8. 后续推进"));

    /** 必需 workload。 */
    private static final List<RequiredMarker> WORKLOAD_MARKERS = List.of(
            new RequiredMarker("l1-hit", "`inmemory-l1-hit`"),
            new RequiredMarker("loader-miss", "`inmemory-loader-miss`"),
            new RequiredMarker("hot-key-singleflight", "`inmemory-singleflight-hot-key`"),
            new RequiredMarker("negative-cache", "`inmemory-negative-cache-hit`"),
            new RequiredMarker("l2-backfill", "`layered-l2-hit-backfill`"),
            new RequiredMarker("l1-after-backfill", "`layered-l1-after-backfill`"),
            new RequiredMarker("loader-writeback", "`layered-loader-writeback`"),
            new RequiredMarker("backend-failure", "`layered-backend-failure-degrade`"),
            new RequiredMarker("distinct-key-backpressure", "`coordinator-distinct-key-backpressure`"),
            new RequiredMarker("redis-driver", "`redis-driver-get-or-load`"));

    /** 必需环境元数据。 */
    private static final List<RequiredMarker> METADATA_MARKERS = List.of(
            marker("java-version", "`javaVersion`"),
            marker("jvm-flags", "`jvmFlags`"),
            marker("cache-mode", "`cacheMode`"),
            marker("key-cardinality", "`keyCardinality`"),
            marker("operation-count", "`operationCount`"),
            marker("concurrency", "`concurrency`"),
            marker("hot-key-ratio", "`hotKeyRatio`"),
            marker("value-bytes", "`valueBytes`"),
            marker("target-hit-ratio", "`targetHitRatio`"),
            marker("negative-ratio", "`negativeRatio`"),
            marker("loader-latency", "`loaderLatencyMillis`"),
            marker("l2-latency", "`l2LatencyMillis`"),
            marker("l2-failure-ratio", "`l2FailureRatio`"),
            marker("max-concurrent-loads", "`maxConcurrentLoads`"),
            marker("ttl", "`ttlMillis`"),
            marker("negative-ttl", "`negativeTtlMillis`"),
            marker("ttl-jitter", "`ttlJitterMillis`"),
            marker("warmup", "`warmupRounds`"),
            marker("measure-rounds", "`measureRounds`"),
            marker("threshold-mode", "`thresholdMode`"));

    /** 必需测量指标。 */
    private static final List<RequiredMarker> MEASUREMENT_MARKERS = List.of(
            marker("throughput", "`operationThroughputPerSecond`"),
            marker("average-latency", "`operationAvgNs`"),
            marker("p50-latency", "`operationP50Ns`"),
            marker("p95-latency", "`operationP95Ns`"),
            marker("p99-latency", "`operationP99Ns`"),
            marker("l1-hit", "`l1HitCount`"),
            marker("l2-hit", "`l2HitCount`"),
            marker("loader-invocation", "`loaderInvocationCount`"),
            marker("coalesced-waiter", "`coalescedWaiterCount`"),
            marker("singleflight-collapse", "`singleflightCollapseRatio`"),
            marker("negative-hit", "`negativeHitCount`"),
            marker("l2-read", "`l2ReadCount`"),
            marker("l2-write", "`l2WriteCount`"),
            marker("loader-failure", "`loaderFailureCount`"),
            marker("backend-failure", "`backendFailureCount`"),
            marker("writeback-failure", "`writeBackFailureCount`"),
            marker("rejected-load", "`rejectedLoadCount`"),
            marker("pending-load-peak", "`pendingLoadPeak`"),
            marker("allocation", "`allocationBytesPerOp`"),
            marker("result-mismatch", "`resultMismatchCount`"));

    /** 必需风险边界。 */
    private static final List<RequiredMarker> RISK_MARKERS = List.of(
            marker("requires-confirmation", "必须单独建档并等待用户确认"),
            marker("no-jmh", "不新增 JMH"),
            marker("no-threshold", "不定义性能阈值"),
            marker("no-cache-contract", "不修改 CacheService"),
            marker("no-singleflight-backpressure", "不修改 singleflight、背压和降级语义"),
            marker("no-redis-format", "不修改 Redis cache envelope"),
            marker("no-external-redis", "不连接 Redis"),
            marker("no-stale-claim", "不把 allowStaleOnBackendFailure"),
            marker("no-capacity-claim", "不作为生产容量承诺"));

    private ZeroCacheGetOrLoadBenchmarkReadiness() {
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

    private static Path cacheMain(final String name) {
        return Path.of("zero-cache", "src", "main", "java", "group", "zn", "zero", "cache", name);
    }

    private static Path cacheTest(final String name) {
        return Path.of("zero-cache", "src", "test", "java", "group", "zn", "zero", "cache", name);
    }

    private static Path redisMain(final String name) {
        return Path.of("zero-data-redis", "src", "main", "java", "group", "zn", "zero", "data", "redis", name);
    }

    private static Path redisTest(final String name) {
        return Path.of("zero-data-redis", "src", "test", "java", "group", "zn", "zero", "data", "redis", name);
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
        System.out.println("zeroServer cache-get-or-load benchmark readiness");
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
            System.out.println("zero-cache-get-or-load-benchmark-readiness=failed"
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
        System.out.println("zero-cache-get-or-load-benchmark-readiness=ok"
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
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack cache-get-or-load");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --confirmTrack cache-get-or-load");
        System.out.println();
        System.out.println("Note: this verifier does not create caches, call loaders, start threads or connect Redis.");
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
        System.out.println("zeroServer cache-get-or-load benchmark readiness");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroCacheGetOrLoadBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroCacheGetOrLoadBenchmarkReadiness.java --help");
        System.out.println();
        System.out.println("This read-only tool checks cache benchmark material without caches or Redis.");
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
