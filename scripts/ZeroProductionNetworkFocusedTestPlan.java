import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * zeroServer 生产网络生命周期 focused tests 证据只读校验工具。
 *
 * <p>该工具检查 focused tests 文档、真实测试入口、生产网络生命周期契约和相关只读入口是否齐备。
 * 它不创建测试类，不运行 Maven，不修改运行时代码，也不批准后续高风险扩展。</p>
 *
 * @author zn
 */
public final class ZeroProductionNetworkFocusedTestPlan {

    /**
     * focused tests 计划文档路径。
     */
    private static final Path PLAN_DOC = Path.of("docs", "reference", "production-network-focused-tests.zh-CN.md");

    /**
     * 必需来源文件。
     */
    private static final List<RequiredPath> REQUIRED_PATHS = List.of(
            new RequiredPath("focused-test-plan-doc", PLAN_DOC),
            new RequiredPath("network-lifecycle-contract", Path.of("docs", "reference",
                    "production-network-lifecycle-contract.zh-CN.md")),
            new RequiredPath("first-slice-readiness-gate-doc", Path.of("docs", "operations",
                    "first-slice-readiness-gate.zh-CN.md")),
            new RequiredPath("implementation-slice-selector-doc", Path.of("docs", "operations",
                    "implementation-slice-selector.zh-CN.md")),
            new RequiredPath("first-slice-readiness-gate-script", Path.of("scripts",
                    "ZeroFirstSliceReadinessGate.java")),
            new RequiredPath("goal-completion-audit-script", Path.of("scripts",
                    "ZeroGoalCompletionAudit.java")),
            new RequiredPath("zero-net-module", Path.of("zero-net", "pom.xml")),
            new RequiredPath("tcp-generated-example", Path.of("examples", "rpg-tcp-generated", "pom.xml")),
            new RequiredPath("focused-lifecycle-tests", Path.of("zero-net", "src", "test", "java",
                    "group", "zn", "zero", "net", "netty", "ProductionNetworkLifecycleFocusedTest.java")),
            new RequiredPath("telemetry-label-tests", Path.of("zero-runtime-net", "src", "test",
                    "java", "group", "zn", "zero", "runtime", "net", "ProductionNetworkTelemetryObserverTest.java")),
            new RequiredPath("production-network-provider", Path.of("zero-runtime-net", "src", "main", "java",
                    "group", "zn", "zero", "runtime", "net", "ProductionNetworkProvider.java")),
            new RequiredPath("production-network-provider-tests", Path.of("zero-server-starter-production", "src",
                    "test", "java", "group", "zn", "zero", "starter", "production",
                    "ProductionNetworkProviderTest.java")));

    /**
     * 必需章节 marker。
     */
    private static final List<MarkerCheck> REQUIRED_SECTIONS = List.of(
            marker("positioning", "## 1. 定位"),
            marker("sources", "## 2. 来源"),
            marker("test-ids", "## 3. 测试编号"),
            marker("execution-order", "## 4. 建议执行顺序"),
            marker("assertion-scope", "## 5. 断言口径"),
            marker("fixtures", "## 6. 夹具建议"),
            marker("confirmed-boundaries", "## 7. 已确认实现边界"),
            marker("confirmation-record", "## 8. 确认记录与再次暂停条件"),
            marker("readonly-verify", "## 9. 只读证据校验"));

    /**
     * focused test 编号。
     */
    private static final List<TestPlan> TESTS = List.of(
            new TestPlan("PNFT-01", "握手超时关闭", "握手超时"),
            new TestPlan("PNFT-02", "协议版本不兼容拒绝", "协议版本不兼容"),
            new TestPlan("PNFT-03", "鉴权失败安全拒绝", "鉴权失败"),
            new TestPlan("PNFT-04", "鉴权不阻塞 IO 线程", "IO 线程"),
            new TestPlan("PNFT-05", "心跳超时关闭", "心跳超时"),
            new TestPlan("PNFT-06", "入站队列超限背压", "入站队列"),
            new TestPlan("PNFT-07", "限流拒绝不执行业务", "限流"),
            new TestPlan("PNFT-08", "重连替换经 player actor", "player actor"),
            new TestPlan("PNFT-09", "指标标签基数守卫", "指标标签"),
            new TestPlan("PNFT-10", "local TCP 示例兼容", "local/prototype"));

    /**
     * 必需实现证据 marker。
     */
    private static final List<MarkerCheck> REQUIRED_EVIDENCE = List.of(
            marker("implemented", "implemented"),
            marker("confirmed", "confirmed=true"),
            marker("focused-tests-complete", "tests=10/10"),
            marker("not-production-ready", "productionReady=false"),
            marker("lifecycle-test-entry", "ProductionNetworkLifecycleFocusedTest.java"),
            marker("telemetry-test-entry", "ProductionNetworkTelemetryObserverTest.java"),
            marker("protocol-compatible", "不改变公共协议格式"),
            marker("local-compatible", "local/prototype 默认行为保持兼容"),
            marker("no-docker", "不启动 Docker"));

    private ZeroProductionNetworkFocusedTestPlan() {
    }

    /**
     * 运行 focused tests 计划校验。
     *
     * @param args 命令行参数。
     * @throws IOException 读取本地文档失败时抛出；方法只读，线程安全。
     */
    public static void main(final String[] args) throws IOException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        if (hasFlag(args, "--listTests", "--list-tests")) {
            printTestList();
            return;
        }
        String testId = optionValue(args, "--describeTest", "--describe-test");
        if (testId != null) {
            printTestDescription(resolveTest(testId));
            return;
        }
        PlanReport report = inspect();
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    /**
     * 执行只读检查。
     *
     * @return 检查报告；可变、有序、非线程安全。
     * @throws IOException 读取本地文档失败时抛出。
     */
    private static PlanReport inspect() throws IOException {
        PlanReport report = new PlanReport();
        if (Files.isRegularFile(Path.of("pom.xml")) && Files.isRegularFile(Path.of("AGENTS.md"))) {
            report.pass("repo-root", "Current directory looks like zeroServer repository root.");
        } else {
            report.fail("repo-root", "Run this command from the zeroServer repository root.");
        }
        for (RequiredPath path : REQUIRED_PATHS) {
            if (Files.exists(path.path())) {
                report.pass("source=" + path.name(), "path=" + path.path());
            } else {
                report.fail("source=" + path.name(), "missing path=" + path.path());
            }
        }
        if (!Files.exists(PLAN_DOC)) {
            return report;
        }
        String planText = Files.readString(PLAN_DOC, StandardCharsets.UTF_8);
        inspectMarkers(report, "section", REQUIRED_SECTIONS, planText);
        for (TestPlan test : TESTS) {
            if (planText.contains(test.id()) && planText.contains(test.requiredMarker())) {
                report.pass("test=" + test.id(), test.title());
            } else {
                report.fail("test=" + test.id(), "missing id or marker=" + test.requiredMarker());
            }
        }
        inspectMarkers(report, "evidence", REQUIRED_EVIDENCE, planText);
        return report;
    }

    /**
     * 检查一组 marker。
     *
     * @param report 报告；会追加结果。
     * @param prefix 输出前缀；非空。
     * @param markers marker 集合；不可变、有序、非空。
     * @param text 文档文本；非空。
     */
    private static void inspectMarkers(
            final PlanReport report,
            final String prefix,
            final List<MarkerCheck> markers,
            final String text) {
        for (MarkerCheck marker : markers) {
            if (text.contains(marker.marker())) {
                report.pass(prefix + "=" + marker.name(), "marker found");
            } else {
                report.fail(prefix + "=" + marker.name(), "missing marker=" + marker.marker());
            }
        }
    }

    /**
     * 打印报告。
     *
     * @param report 检查报告；不会被修改。
     */
    private static void printReport(final PlanReport report) {
        System.out.println("zeroServer production network focused tests plan");
        for (CheckLine line : report.lines()) {
            System.out.println("[" + line.status().label() + "] " + line.name() + " - " + line.message());
        }
        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-production-network-focused-test-plan=failed"
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        System.out.println("zero-production-network-focused-test-plan=ok"
                + "|tests=" + TESTS.size()
                + "|sources=" + passedCount(report, "source=") + "/" + REQUIRED_PATHS.size()
                + "|sections=" + passedCount(report, "section=") + "/" + REQUIRED_SECTIONS.size()
                + "|evidence=" + passedCount(report, "evidence=") + "/" + REQUIRED_EVIDENCE.size()
                + "|implementationAllowed=true"
                + "|confirmed=true"
                + "|productionReady=false"
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/ZeroProductionNetworkFocusedTestPlan.java --describeTest PNFT-01");
        System.out.println("  mvn -pl zero-net,zero-server-starter-production -am "
                + "-Dtest=ProductionNetworkLifecycleFocusedTest,ProductionNetworkTelemetryObserverTest "
                + "-Dsurefire.failIfNoSpecifiedTests=false test");
        System.out.println("  mvn -f examples/rpg-tcp-generated/pom.xml test");
        System.out.println();
        System.out.println("Note: this tool validates implementation evidence only. It does not run tests, "
                + "prove production capacity or approve further high-risk changes.");
    }

    /**
     * 输出测试列表。
     */
    private static void printTestList() {
        System.out.println("zeroServer production network focused test ids");
        for (TestPlan test : TESTS) {
            System.out.println("[TEST] id=" + test.id()
                    + "|title=" + test.title()
                    + "|implemented=true");
        }
        System.out.println();
        System.out.println("zero-production-network-focused-test-list=ok|tests=" + TESTS.size()
                + "|implemented=true|confirmed=true|productionReady=false");
    }

    /**
     * 输出单个测试说明。
     *
     * @param test 测试计划；非空。
     */
    private static void printTestDescription(final TestPlan test) {
        System.out.println("zeroServer production network focused test");
        System.out.println("id: " + test.id());
        System.out.println("title: " + test.title());
        System.out.println("required marker: " + test.requiredMarker());
        System.out.println();
        System.out.println("This test contract has a real implementation entry; run the focused Maven command "
                + "to execute it.");
        System.out.println();
        System.out.println("zero-production-network-focused-test-description=ok|test=" + test.id()
                + "|implemented=true|confirmed=true|productionReady=false");
    }

    /**
     * 根据 id 获取测试计划。
     *
     * @param id 测试编号；非空。
     * @return 测试计划；非空。
     */
    private static TestPlan resolveTest(final String id) {
        for (TestPlan test : TESTS) {
            if (test.id().equals(id)) {
                return test;
            }
        }
        System.err.println("Unknown test id: " + id);
        System.err.println("Run `java scripts/ZeroProductionNetworkFocusedTestPlan.java --listTests` for supported ids.");
        System.exit(2);
        throw new IllegalStateException("unreachable");
    }

    /**
     * 统计通过数量。
     *
     * @param report 报告；不会被修改。
     * @param prefix 名称前缀；非空。
     * @return 通过数量；非负。
     */
    private static long passedCount(final PlanReport report, final String prefix) {
        return report.lines().stream()
                .filter(line -> line.status() == CheckStatus.PASS)
                .filter(line -> line.name().startsWith(prefix))
                .count();
    }

    /**
     * 构造 marker。
     *
     * @param name marker 名称；非空。
     * @param marker 文本 marker；非空。
     * @return marker 检查项；非空。
     */
    private static MarkerCheck marker(final String name, final String marker) {
        return new MarkerCheck(name, marker);
    }

    /**
     * 判断命令行是否包含 flag。
     *
     * @param args 命令行参数。
     * @param flags 候选 flag。
     * @return 包含时返回 true。
     */
    private static boolean hasFlag(final String[] args, final String... flags) {
        for (String arg : args) {
            for (String flag : flags) {
                if (flag.equals(arg)) {
                    return true;
                }
            }
        }
        return false;
    }

    /**
     * 获取选项值。
     *
     * @param args 命令行参数。
     * @param options 候选选项。
     * @return 选项值；不存在时返回 null。
     */
    private static String optionValue(final String[] args, final String... options) {
        for (int i = 0; i < args.length - 1; i++) {
            for (String option : options) {
                if (option.equals(args[i])) {
                    return args[i + 1];
                }
            }
        }
        return null;
    }

    /**
     * 打印帮助。
     */
    private static void printHelp() {
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroProductionNetworkFocusedTestPlan.java");
        System.out.println("  java scripts/ZeroProductionNetworkFocusedTestPlan.java --listTests");
        System.out.println("  java scripts/ZeroProductionNetworkFocusedTestPlan.java --describeTest PNFT-01");
        System.out.println("  java scripts/ZeroProductionNetworkFocusedTestPlan.java --help");
        System.out.println();
        System.out.println("This tool is read-only and validates focused test implementation evidence only.");
    }

    /**
     * 检查状态。
     */
    private enum CheckStatus {
        /**
         * 通过。
         */
        PASS,

        /**
         * 失败。
         */
        FAIL;

        /**
         * 输出标签。
         *
         * @return 标签；非空。
         */
        private String label() {
            return name().toUpperCase(Locale.ROOT);
        }
    }

    /**
     * 必需路径。
     *
     * @param name 名称；非空。
     * @param path 路径；非空。
     */
    private record RequiredPath(String name, Path path) {
    }

    /**
     * marker 检查项。
     *
     * @param name 名称；非空。
     * @param marker 文本 marker；非空。
     */
    private record MarkerCheck(String name, String marker) {
    }

    /**
     * focused test 计划项。
     *
     * @param id 编号；非空。
     * @param title 标题；非空。
     * @param requiredMarker 必需文本 marker；非空。
     */
    private record TestPlan(String id, String title, String requiredMarker) {
    }

    /**
     * 检查行。
     *
     * @param status 状态；非空。
     * @param name 名称；非空。
     * @param message 消息；非空。
     */
    private record CheckLine(CheckStatus status, String name, String message) {
    }

    /**
     * 校验报告。
     */
    private static final class PlanReport {

        /**
         * 检查行。
         */
        private final List<CheckLine> lines = new ArrayList<>();

        /**
         * 添加通过行。
         *
         * @param name 名称；非空。
         * @param message 消息；非空。
         */
        private void pass(final String name, final String message) {
            lines.add(new CheckLine(CheckStatus.PASS, name, message));
        }

        /**
         * 添加失败行。
         *
         * @param name 名称；非空。
         * @param message 消息；非空。
         */
        private void fail(final String name, final String message) {
            lines.add(new CheckLine(CheckStatus.FAIL, name, message));
        }

        /**
         * 获取检查行。
         *
         * @return 检查行集合；可变、有序、可能为空、非线程安全。
         */
        private List<CheckLine> lines() {
            return lines;
        }

        /**
         * 是否存在错误。
         *
         * @return 存在失败行时返回 true。
         */
        private boolean hasErrors() {
            return lines.stream().anyMatch(line -> line.status() == CheckStatus.FAIL);
        }

        /**
         * 错误数量。
         *
         * @return 错误数量；非负。
         */
        private long errorCount() {
            return lines.stream().filter(line -> line.status() == CheckStatus.FAIL).count();
        }

        /**
         * 警告数量。
         *
         * @return 当前固定为 0。
         */
        private int warningCount() {
            return 0;
        }
    }
}
