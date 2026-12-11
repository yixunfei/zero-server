import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

/**
 * zeroServer 历史首个正式切片实施前材料只读 readiness gate。
 *
 * <p>该工具保留对 `production-network-lifecycle-contract` 实施前材料的兼容校验，
 * 其通过结果不表示当前仓库仍未实现该切片，也不作为下一切片推荐。
 * 它不运行 Maven、Docker、external-tests、JMH 或压测，不修改网络、协议、ErrorCode、日志、指标或线程模型。</p>
 *
 * @author zn
 */
public final class ZeroFirstSliceReadinessGate {

    /**
     * 历史首个正式切片。
     */
    private static final String HISTORICAL_SLICE = "production-network-lifecycle-contract";

    /**
     * 生产网络生命周期历史契约与实现基线文档路径。
     */
    private static final Path CONTRACT_DOC = Path.of("docs", "production-network-lifecycle-contract.zh-CN.md");

    /**
     * 需要发现的证据文件。
     */
    private static final List<RequiredPath> REQUIRED_PATHS = List.of(
            new RequiredPath("contract-doc", CONTRACT_DOC),
            new RequiredPath("readiness-doc", Path.of("docs", "first-slice-readiness-gate.zh-CN.md")),
            new RequiredPath("production-safety-doc", Path.of("docs", "production-safety-confirmation.zh-CN.md")),
            new RequiredPath("production-safety-script", Path.of("scripts", "ZeroProductionSafetyPacket.java")),
            new RequiredPath("slice-selector-doc", Path.of("docs", "implementation-slice-selector.zh-CN.md")),
            new RequiredPath("slice-selector-script", Path.of("scripts", "ZeroImplementationSliceSelector.java")),
            new RequiredPath("gap-ledger-script", Path.of("scripts", "ZeroFrameworkGapLedger.java")));

    /**
     * 契约草案必须包含的章节。
     */
    private static final List<RequiredMarker> SECTION_MARKERS = List.of(
            marker("goal", "## 1. 目标"),
            marker("non-goals", "## 2. 非目标"),
            marker("state-machine", "## 3. 候选状态机"),
            marker("events", "## 4. 候选事件"),
            marker("defaults", "## 5. 候选默认参数"),
            marker("threads", "## 6. 线程与执行域边界"),
            marker("error-code", "## 7. ErrorCode 分类候选"),
            marker("log-fields", "## 8. 日志字段候选"),
            marker("metrics", "## 9. 指标标签候选"),
            marker("focused-tests", "## 10. Focused Tests 候选"),
            marker("risk-packet", "## 11. 高风险确认包"),
            marker("next-order", "## 12. 后续推进顺序"));

    /**
     * 连接状态机候选状态。
     */
    private static final List<RequiredMarker> STATE_MARKERS = List.of(
            marker("accepted", "`ACCEPTED`"),
            marker("handshaking", "`HANDSHAKING`"),
            marker("authenticating", "`AUTHENTICATING`"),
            marker("established", "`ESTABLISHED`"),
            marker("draining", "`DRAINING`"),
            marker("rejected", "`REJECTED`"),
            marker("closed", "`CLOSED`"));

    /**
     * 关键事件标记。
     */
    private static final List<RequiredMarker> EVENT_MARKERS = List.of(
            marker("channel-accepted", "`channelAccepted`"),
            marker("handshake-received", "`handshakeReceived`"),
            marker("auth-requested", "`authRequested`"),
            marker("heartbeat-received", "`heartbeatReceived`"),
            marker("rate-limit", "`rateLimitExceeded`"),
            marker("reconnect", "`reconnectRequested`"),
            marker("channel-error", "`channelError`"));

    /**
     * focused tests 必须覆盖的语义。
     */
    private static final List<RequiredMarker> TEST_MARKERS = List.of(
            marker("handshake-timeout", "握手超时后连接关闭"),
            marker("protocol-version", "协议版本不兼容时拒绝连接"),
            marker("auth-rejected", "鉴权失败时拒绝连接"),
            marker("io-thread", "鉴权耗时不阻塞 Netty IO 线程"),
            marker("heartbeat-timeout", "心跳丢失达到阈值后关闭连接"),
            marker("inbound-queue", "单连接入站队列超限"),
            marker("rate-limit", "限流拒绝不执行后续业务协议"),
            marker("reconnect-player-actor", "重连替换旧连接必须通过 player actor 消息"),
            marker("metric-labels", "指标标签不包含 playerId"),
            marker("local-compatible", "local/prototype TCP 示例"));

    /**
     * 高风险确认必须包含的标记。
     */
    private static final List<RequiredMarker> RISK_MARKERS = List.of(
            marker("requires-confirmation", "需要用户确认"),
            marker("public-api", "公共 API"),
            marker("config-key", "配置键"),
            marker("frame-compat", "frame 与 dispatcher"),
            marker("error-code", "ErrorCode"),
            marker("metric-label", "指标标签"),
            marker("player-actor", "player actor"),
            marker("no-runtime-before-confirm", "不进入运行时实现"));

    private ZeroFirstSliceReadinessGate() {
    }

    /**
     * 运行首个正式切片 readiness gate。
     *
     * @param args 命令行参数。
     * @throws IOException 读取文件失败时抛出。
     */
    public static void main(final String[] args) throws IOException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        GateReport report = inspect();
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    private static GateReport inspect() throws IOException {
        GateReport report = new GateReport();
        if (Files.isRegularFile(Path.of("pom.xml")) && Files.isRegularFile(Path.of("AGENTS.md"))) {
            report.pass("repo-root", "Current directory looks like zeroServer repository root.");
        } else {
            report.fail("repo-root", "Run this command from the zeroServer repository root.");
        }
        checkPaths(report);
        String contractText = readIfExists(CONTRACT_DOC);
        checkMarkers(report, "section", SECTION_MARKERS, contractText);
        checkMarkers(report, "state", STATE_MARKERS, contractText);
        checkMarkers(report, "event", EVENT_MARKERS, contractText);
        checkMarkers(report, "test", TEST_MARKERS, contractText);
        checkMarkers(report, "risk", RISK_MARKERS, contractText);
        return report;
    }

    private static void checkPaths(final GateReport report) {
        int found = 0;
        for (RequiredPath path : REQUIRED_PATHS) {
            if (Files.isRegularFile(path.path())) {
                found++;
                report.pass("source=" + path.label(), "path=" + path.path());
            } else {
                report.fail("source=" + path.label(), "missing path=" + path.path());
            }
        }
        report.count("sources", found, REQUIRED_PATHS.size());
    }

    private static void checkMarkers(
            final GateReport report,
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
        report.count(group + "s", found, markers.size());
    }

    private static String readIfExists(final Path path) throws IOException {
        if (!Files.isRegularFile(path)) {
            return "";
        }
        return Files.readString(path, StandardCharsets.UTF_8);
    }

    private static void printReport(final GateReport report) {
        System.out.println("zeroServer first implementation slice readiness gate");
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
            System.out.println("zero-first-slice-readiness-gate=failed"
                    + "|slice=" + HISTORICAL_SLICE
                    + "|errors=" + report.errorCount()
                    + "|warnings=0");
            return;
        }
        CountLine sources = report.count("sources");
        CountLine sections = report.count("sections");
        CountLine states = report.count("states");
        CountLine events = report.count("events");
        CountLine tests = report.count("tests");
        CountLine risks = report.count("risks");
        System.out.println("zero-first-slice-readiness-gate=ok"
                + "|slice=" + HISTORICAL_SLICE
                + "|sources=" + sources.found() + "/" + sources.total()
                + "|sections=" + sections.found() + "/" + sections.total()
                + "|states=" + states.found() + "/" + states.total()
                + "|events=" + events.found() + "/" + events.total()
                + "|tests=" + tests.found() + "/" + tests.total()
                + "|risks=" + risks.found() + "/" + risks.total()
                + "|implementationAllowed=false"
                + "|requiresConfirmation=true"
                + "|warnings=0");
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/ZeroProductionNetworkFocusedTestPlan.java");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                + "gm-operation-context-contract");
        System.out.println();
        System.out.println("Note: this historical gate is read-only. Passing it does not approve implementation,"
                + " and the current selector owns the next recommendation.");
    }

    private static RequiredMarker marker(final String label, final String marker) {
        return new RequiredMarker(label, marker);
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
        System.out.println("zeroServer first implementation slice readiness gate");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroFirstSliceReadinessGate.java");
        System.out.println("  java scripts/ZeroFirstSliceReadinessGate.java --help");
        System.out.println();
        System.out.println("This tool is read-only and does not approve production network implementation.");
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
     * 必需标记。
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
     * 检查行。
     *
     * @param status 检查状态。
     * @param name 检查名。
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
     * gate 报告。
     */
    private static final class GateReport {

        /**
         * 检查结果。
         */
        private final List<CheckLine> checks = new ArrayList<>();

        /**
         * 分组计数。
         */
        private final List<CountLine> counts = new ArrayList<>();

        private void pass(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.PASS, name, message));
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
    }
}
