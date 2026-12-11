import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

/**
 * protocol-codec benchmark 前置材料只读验证器。
 *
 * <p>该工具只检查协议编解码性能证据进入正式 benchmark 前所需的文档、样本和确认边界，
 * 不运行 JMH、压测、Docker 或现有手写 benchmark，也不定义性能阈值。</p>
 *
 * @author zn
 */
public final class ZeroProtocolCodecBenchmarkReadiness {

    /**
     * 性能证据口径草案路径。
     */
    private static final Path EVIDENCE_DOC = Path.of("docs", "protocol-codec-performance-evidence.zh-CN.md");

    /**
     * readiness 说明文档路径。
     */
    private static final Path READINESS_DOC = Path.of("docs", "protocol-codec-benchmark-readiness.zh-CN.md");

    /**
     * 当前 readiness 需要发现的源码与文档证据。
     */
    private static final List<RequiredPath> REQUIRED_PATHS = List.of(
            new RequiredPath("evidence-doc", EVIDENCE_DOC),
            new RequiredPath("readiness-doc", READINESS_DOC),
            new RequiredPath("codec-report", Path.of("docs", "reports", "s1-04-codec-comparison.zh-CN.md")),
            new RequiredPath("manual-benchmark", Path.of("zero-protocol", "src", "benchmark", "java",
                    "group", "zn", "zero", "protocol", "benchmark", "CodecComparisonBenchmark.java")),
            new RequiredPath("protobuf-schema", Path.of("zero-protocol", "src", "benchmark", "proto",
                    "codec_comparison.proto")),
            new RequiredPath("flatbuffers-schema", Path.of("zero-protocol", "src", "benchmark", "fbs",
                    "codec_comparison.fbs")),
            new RequiredPath("buffer-reference", Path.of("zero-protocol", "src", "test", "java",
                    "group", "zn", "zero", "protocol", "buffer", "ZeroBufferBenchmark.java")));

    /**
     * 性能证据草案必须包含的章节标记。
     */
    private static final List<RequiredMarker> SECTION_MARKERS = List.of(
            new RequiredMarker("positioning", "## 1. 定位"),
            new RequiredMarker("current-evidence", "## 2. 当前证据"),
            new RequiredMarker("environment-metadata", "## 3. 环境元数据"),
            new RequiredMarker("payload-matrix", "## 4. Payload 矩阵"),
            new RequiredMarker("measurements", "## 5. 测量项"),
            new RequiredMarker("result-format", "## 6. 结果格式草案"),
            new RequiredMarker("risk-boundary", "## 8. 高风险确认边界"));

    /**
     * 首批 payload 矩阵必须覆盖的逻辑样本族。
     */
    private static final List<RequiredMarker> PAYLOAD_MARKERS = List.of(
            new RequiredMarker("login-minimal", "`login-minimal`"),
            new RequiredMarker("scene-move", "`scene-move`"),
            new RequiredMarker("room-command", "`room-command`"),
            new RequiredMarker("frame-input", "`frame-input`"),
            new RequiredMarker("npc-tick-event", "`npc-tick-event`"),
            new RequiredMarker("ranking-query", "`ranking-query`"),
            new RequiredMarker("world-shard-transfer", "`world-shard-transfer`"),
            new RequiredMarker("state-snapshot-large", "`state-snapshot-large`"));

    /**
     * 环境元数据必须包含的字段。
     */
    private static final List<RequiredMarker> METADATA_MARKERS = List.of(
            new RequiredMarker("java-version", "`javaVersion`"),
            new RequiredMarker("jvm-flags", "`jvmFlags`"),
            new RequiredMarker("warmup-rounds", "`warmupRounds`"),
            new RequiredMarker("measure-rounds", "`measureRounds`"),
            new RequiredMarker("sample-count", "`sampleCount`"),
            new RequiredMarker("threshold-mode", "`thresholdMode`"));

    /**
     * 测量项必须包含的字段。
     */
    private static final List<RequiredMarker> MEASUREMENT_MARKERS = List.of(
            new RequiredMarker("payload-bytes", "`avgPayloadBytes`"),
            new RequiredMarker("encode", "`encodeNsPerOp`"),
            new RequiredMarker("full-decode", "`fullDecodeNsPerOp`"),
            new RequiredMarker("hot-decode", "`hotDecodeNsPerOp`"),
            new RequiredMarker("roundtrip", "`roundtripNsPerOp`"),
            new RequiredMarker("allocation", "`allocationBytesPerOp`"),
            new RequiredMarker("checksum", "`checksum`"));

    /**
     * 高风险确认边界必须包含的标记。
     */
    private static final List<RequiredMarker> RISK_MARKERS = List.of(
            new RequiredMarker("requires-confirmation", "必须单独建档并等待用户确认"),
            new RequiredMarker("no-jmh-by-default", "新增 JMH"),
            new RequiredMarker("no-threshold", "性能阈值"),
            new RequiredMarker("no-protocol-change", "协议线格式"),
            new RequiredMarker("no-codegen-change", "codegen 规则"),
            new RequiredMarker("summary-marker", "protocol-codec-performance=ok"));

    private ZeroProtocolCodecBenchmarkReadiness() {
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
        checkMarkers(report, "payload", PAYLOAD_MARKERS, evidenceText);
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
            boolean exists = Files.isRegularFile(requiredPath.path());
            if (exists) {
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
            final String text) {
        int found = 0;
        for (RequiredMarker marker : markers) {
            if (text.contains(marker.marker())) {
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
        String text = Files.readString(parentPom, StandardCharsets.UTF_8);
        if (text.toLowerCase().contains("jmh")) {
            report.pass("jmh-profile", "JMH marker exists; verify it remains opt-in and separately confirmed.");
        } else {
            report.pass("jmh-profile", "No JMH Maven marker exists yet; this readiness check stays pre-implementation.");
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
        System.out.println("zeroServer protocol-codec benchmark readiness");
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
            System.out.println("zero-protocol-codec-benchmark-readiness=failed"
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        CountLine sources = report.count("sources");
        CountLine sections = report.count("sections");
        CountLine payloads = report.count("payloads");
        CountLine metadata = report.count("metadata");
        CountLine measurements = report.count("measurements");
        CountLine risks = report.count("risks");
        System.out.println("zero-protocol-codec-benchmark-readiness=ok"
                + "|sources=" + sources.found() + "/" + sources.total()
                + "|sections=" + sections.found() + "/" + sections.total()
                + "|payloads=" + payloads.found() + "/" + payloads.total()
                + "|metadata=" + metadata.found() + "/" + metadata.total()
                + "|measurements=" + measurements.found() + "/" + measurements.total()
                + "|risks=" + risks.found() + "/" + risks.total()
                + "|requiresConfirmation=true"
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack protocol-codec");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --confirmTrack protocol-codec");
        System.out.println();
        System.out.println("Note: this verifier does not run benchmark, JMH, load tests, Docker or production capacity validation.");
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
        System.out.println("zeroServer protocol-codec benchmark readiness");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroProtocolCodecBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroProtocolCodecBenchmarkReadiness.java --help");
        System.out.println();
        System.out.println("This tool is read-only. It checks benchmark readiness material but does not run benchmarks.");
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

        /**
         * 检查通过。
         */
        PASS("PASS"),

        /**
         * 检查警告。
         */
        WARN("WARN"),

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
