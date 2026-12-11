import java.io.BufferedReader;
import java.io.IOException;
import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * zeroServer 简单架构完整验收入口。
 *
 * <p>该工具串行执行轻量上手验证、根 Reactor 质量安装、五个独立示例测试和七类本地脚手架
 * 端到端验证。它只验证 Java 21 本地单进程开发闭环，不启动 Docker、不连接外部中间件，
 * 也不证明生产或分布式能力已经就绪。</p>
 *
 * @author zn
 */
public final class ZeroSimpleArchitectureAcceptance {

    /**
     * 独立示例数量。
     */
    private static final int EXAMPLE_COUNT = 5;

    /**
     * 本地脚手架模板数量。
     */
    private static final int TEMPLATE_COUNT = 7;

    /**
     * 脚手架验收输出目录。
     */
    private static final Path SCAFFOLD_OUTPUT = Path.of(
            "target", "simple-architecture-acceptance", "scaffolds");

    /**
     * 简单架构完整验收项。
     */
    private static final List<CheckSpec> CHECKS = List.of(
            new CheckSpec(
                    "onboarding",
                    List.of(javaCommand(), "scripts/ZeroOnboardingVerifier.java"),
                    "zero-onboarding-verifier=ok",
                    "轻量上手入口与架构边界"),
            new CheckSpec(
                    "quality-reactor-install",
                    List.of(mavenCommand(), "-B", "-ntp", "-Pquality", "install"),
                    "BUILD SUCCESS",
                    "根 Reactor 测试、质量门禁与本地 SNAPSHOT 安装"),
            exampleCheck("config-hot-reload-local", "CSV 配置热加载示例"),
            exampleCheck("managed-scheduler-local", "受管调度器示例"),
            exampleCheck("observability-local", "可观测性最小字段运行时示例"),
            exampleCheck("rpg-minimal", "最小 RPG 业务闭环示例"),
            exampleCheck("rpg-tcp-generated", "TCP generated 协议闭环示例"),
            new CheckSpec(
                    "local-scaffolds",
                    List.of(
                            javaCommand(),
                            "scripts/VerifyLocalScaffolds.java",
                            "--outputDir",
                            SCAFFOLD_OUTPUT.toString()),
                    "All local scaffolds verified: " + TEMPLATE_COUNT,
                    "七类模板生成、协议生成、测试、运行与退出"));

    private ZeroSimpleArchitectureAcceptance() {
    }

    /**
     * 运行简单架构完整验收。
     *
     * @param args 命令行参数；支持计划、清单、输出展示与帮助选项。
     * @throws IOException 子进程启动或输出读取失败时抛出。
     * @throws InterruptedException 当前线程等待子进程时被中断。
     */
    public static void main(final String[] args) throws IOException, InterruptedException {
        validateArguments(args);
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        if (hasFlag(args, "--listChecks", "--list-checks")) {
            printCheckList();
            return;
        }
        if (hasFlag(args, "--plan")) {
            printPlan();
            return;
        }
        ensureRepositoryRoot();
        boolean showOutput = hasFlag(args, "--showOutput", "--show-output");
        AcceptanceReport report = runChecks(showOutput);
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    private static CheckSpec exampleCheck(final String exampleName, final String description) {
        return new CheckSpec(
                "example-" + exampleName,
                List.of(
                        mavenCommand(),
                        "-B",
                        "-ntp",
                        "-f",
                        Path.of("examples", exampleName, "pom.xml").toString(),
                        "test"),
                "BUILD SUCCESS",
                description);
    }

    private static AcceptanceReport runChecks(final boolean showOutput)
            throws IOException, InterruptedException {
        AcceptanceReport report = new AcceptanceReport(showOutput);
        for (CheckSpec check : CHECKS) {
            System.out.println("[RUN ] check=" + check.name() + "|purpose=" + check.description());
            CheckResult result = runCheck(check);
            report.add(result);
            System.out.println("[" + (result.passed() ? "PASS" : "FAIL") + "] check=" + check.name()
                    + "|exit=" + result.exitCode()
                    + "|markerFound=" + result.markerFound());
            if (!result.passed()) {
                break;
            }
        }
        return report;
    }

    private static CheckResult runCheck(final CheckSpec check) throws IOException, InterruptedException {
        ProcessBuilder builder = new ProcessBuilder(check.command());
        builder.redirectErrorStream(true);
        Process process;
        try {
            process = builder.start();
        } catch (IOException ex) {
            return new CheckResult(check, 127, false, ex.getMessage());
        }
        StringBuilder output = new StringBuilder();
        try (BufferedReader reader = process.inputReader(processOutputCharset())) {
            String line;
            while ((line = reader.readLine()) != null) {
                output.append(line).append(System.lineSeparator());
            }
        }
        int exitCode = process.waitFor();
        boolean markerFound = check.expectedMarker().isBlank()
                || output.toString().contains(check.expectedMarker());
        return new CheckResult(check, exitCode, markerFound, output.toString());
    }

    private static void printReport(final AcceptanceReport report) {
        if (report.showOutput()) {
            printOutputs(report.results());
        } else {
            printFailedOutput(report.results());
        }
        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-simple-architecture-acceptance=failed"
                    + "|checks=" + CHECKS.size()
                    + "|executed=" + report.results().size()
                    + "|passed=" + report.passedCount()
                    + "|productionReady=false");
            return;
        }
        System.out.println("zero-simple-architecture-acceptance=ok"
                + "|checks=" + CHECKS.size()
                + "|passed=" + report.passedCount()
                + "|examples=" + EXAMPLE_COUNT
                + "|templates=" + TEMPLATE_COUNT
                + "|quality=true"
                + "|externalMiddleware=false"
                + "|productionReady=false");
    }

    private static void printOutputs(final List<CheckResult> results) {
        for (CheckResult result : results) {
            System.out.println();
            System.out.println("----- output begin: " + result.check().name() + " -----");
            System.out.print(result.output());
            if (!result.output().endsWith(System.lineSeparator())) {
                System.out.println();
            }
            System.out.println("----- output end: " + result.check().name() + " -----");
        }
    }

    private static void printFailedOutput(final List<CheckResult> results) {
        for (CheckResult result : results) {
            if (!result.passed()) {
                System.out.println();
                System.out.println("Failure output tail for " + result.check().name() + ":");
                System.out.print(tail(result.output()));
            }
        }
    }

    private static void printPlan() {
        System.out.println("zeroServer simple architecture acceptance plan");
        printChecks();
        System.out.println();
        System.out.println("Boundary:");
        System.out.println("  Java 21 local single process, no Docker, no external middleware");
        System.out.println("  generated verification files stay under " + SCAFFOLD_OUTPUT);
        System.out.println("  this plan and its successful execution do not prove production readiness");
        System.out.println();
        System.out.println("zero-simple-architecture-acceptance-plan=ok"
                + "|checks=" + CHECKS.size()
                + "|examples=" + EXAMPLE_COUNT
                + "|templates=" + TEMPLATE_COUNT
                + "|quality=true"
                + "|productionReady=false");
    }

    private static void printCheckList() {
        System.out.println("zeroServer simple architecture acceptance checks");
        printChecks();
        System.out.println();
        System.out.println("zero-simple-architecture-acceptance-list=ok"
                + "|checks=" + CHECKS.size()
                + "|examples=" + EXAMPLE_COUNT
                + "|templates=" + TEMPLATE_COUNT);
    }

    private static void printChecks() {
        for (CheckSpec check : CHECKS) {
            System.out.println("[CHECK] name=" + check.name()
                    + "|command=" + String.join(" ", check.command())
                    + "|marker=" + check.expectedMarker()
                    + "|purpose=" + check.description());
        }
    }

    private static void ensureRepositoryRoot() {
        Path root = Path.of("").toAbsolutePath().normalize();
        if (!Files.isRegularFile(root.resolve("pom.xml"))
                || !Files.isRegularFile(root.resolve("AGENTS.md"))
                || !Files.isRegularFile(root.resolve("zero-parent").resolve("pom.xml"))) {
            throw new IllegalStateException("Run this command from the zeroServer repository root.");
        }
    }

    private static void validateArguments(final String[] args) {
        List<String> supported = List.of(
                "--help", "-h", "--plan", "--listchecks", "--list-checks",
                "--showoutput", "--show-output");
        for (String arg : args) {
            if (!supported.contains(arg.toLowerCase(Locale.ROOT))) {
                throw new IllegalArgumentException("unsupported argument: " + arg);
            }
        }
    }

    private static String javaCommand() {
        String binary = isWindows() ? "java.exe" : "java";
        Path java = Path.of(System.getProperty("java.home"), "bin", binary);
        return Files.isRegularFile(java) ? java.toString() : "java";
    }

    private static String mavenCommand() {
        return isWindows() ? "mvn.cmd" : "mvn";
    }

    private static Charset processOutputCharset() {
        String name = System.getProperty("stdout.encoding", System.getProperty("native.encoding", ""));
        if (name.isBlank()) {
            return StandardCharsets.UTF_8;
        }
        try {
            return Charset.forName(name);
        } catch (IllegalArgumentException ex) {
            return StandardCharsets.UTF_8;
        }
    }

    private static boolean isWindows() {
        return System.getProperty("os.name").toLowerCase(Locale.ROOT).contains("win");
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

    private static String tail(final String value) {
        int maximumLength = 4_000;
        if (value.length() <= maximumLength) {
            return value;
        }
        return value.substring(value.length() - maximumLength);
    }

    private static void printHelp() {
        System.out.println("zeroServer simple architecture acceptance");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroSimpleArchitectureAcceptance.java");
        System.out.println("  java scripts/ZeroSimpleArchitectureAcceptance.java --plan");
        System.out.println("  java scripts/ZeroSimpleArchitectureAcceptance.java --listChecks");
        System.out.println("  java scripts/ZeroSimpleArchitectureAcceptance.java --showOutput");
        System.out.println("  java scripts/ZeroSimpleArchitectureAcceptance.java --help");
        System.out.println();
        System.out.println("The full run writes only build and scaffold verification outputs under target.");
        System.out.println("It does not start Docker or prove production/distributed readiness.");
    }

    /**
     * 验收项定义。
     *
     * @param name 验收项名称。
     * @param command 无 shell 拼接的命令参数；返回不可变、有序且非空列表。
     * @param expectedMarker 成功输出必须包含的标记。
     * @param description 验收目的说明。
     */
    private record CheckSpec(
            String name,
            List<String> command,
            String expectedMarker,
            String description) {
    }

    /**
     * 单项验收结果。
     *
     * @param check 验收项定义。
     * @param exitCode 子进程退出码。
     * @param markerFound 是否找到成功标记。
     * @param output 合并后的标准输出与错误输出。
     */
    private record CheckResult(CheckSpec check, int exitCode, boolean markerFound, String output) {

        private boolean passed() {
            return exitCode == 0 && markerFound;
        }
    }

    /**
     * 完整验收报告。
     */
    private static final class AcceptanceReport {

        /**
         * 是否展示所有子进程输出。
         */
        private final boolean showOutput;

        /**
         * 已执行验收结果。
         */
        private final List<CheckResult> results = new ArrayList<>();

        AcceptanceReport(final boolean showOutput) {
            this.showOutput = showOutput;
        }

        private void add(final CheckResult result) {
            results.add(result);
        }

        private boolean showOutput() {
            return showOutput;
        }

        private List<CheckResult> results() {
            return List.copyOf(results);
        }

        private boolean hasErrors() {
            return results.size() != CHECKS.size()
                    || results.stream().anyMatch(result -> !result.passed());
        }

        private long passedCount() {
            return results.stream().filter(CheckResult::passed).count();
        }
    }
}
