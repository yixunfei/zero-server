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
 * zeroServer 可选 Maven validate 构建烟测验证器。
 *
 * <p>该工具面向已经跑通轻量 onboarding verifier 的用户，显式执行根 reactor 与关键示例工程的
 * Maven validate 阶段。它不运行测试、quality、JMH、压测或 Docker，也不修改仓库文件。</p>
 *
 * @author zn
 */
public final class ZeroBuildSmokeVerifier {

    /**
     * Maven 构建烟测阶段。
     */
    private static final String PHASE = "validate";

    /**
     * 当前构建烟测检查项。
     */
    private static final List<BuildCheck> CHECKS = List.of(
            new BuildCheck(
                    "root-reactor",
                    Path.of("pom.xml"),
                    List.of(mavenCommand(), "-q", "-DskipTests", PHASE),
                    "根 Maven reactor validate。"),
            new BuildCheck(
                    "rpg-minimal-example",
                    Path.of("examples", "rpg-minimal", "pom.xml"),
                    List.of(mavenCommand(), "-q", "-DskipTests", "-f",
                            "examples/rpg-minimal/pom.xml", PHASE),
                    "RPG minimal 示例 validate。"),
            new BuildCheck(
                    "rpg-tcp-generated-example",
                    Path.of("examples", "rpg-tcp-generated", "pom.xml"),
                    List.of(mavenCommand(), "-q", "-DskipTests", "-f",
                            "examples/rpg-tcp-generated/pom.xml", PHASE),
                    "RPG TCP generated 示例 validate。"));

    private ZeroBuildSmokeVerifier() {
    }

    /**
     * 运行 Maven 构建烟测验证器。
     *
     * @param args 命令行参数；支持 {@code --help}、{@code --listChecks}、{@code --showOutput}。
     * @throws IOException 子进程启动或输出读取失败时抛出。
     * @throws InterruptedException 当前线程等待子进程时被中断。
     */
    public static void main(final String[] args) throws IOException, InterruptedException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        if (hasFlag(args, "--listChecks")) {
            printCheckList();
            return;
        }
        boolean showOutput = hasFlag(args, "--showOutput", "--show-output");
        BuildReport report = runVerifier(showOutput);
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    private static BuildReport runVerifier(final boolean showOutput) throws IOException, InterruptedException {
        BuildReport report = new BuildReport(showOutput);
        boolean hasRepositoryGuidance = Files.isRegularFile(Path.of("AGENTS.md"))
                || Files.isRegularFile(Path.of(".codex", "AGENTS.md"));
        if (Files.isRegularFile(Path.of("pom.xml")) && hasRepositoryGuidance) {
            report.passRepository("Current directory looks like zeroServer repository root.");
        } else {
            report.failRepository("Run this command from the zeroServer repository root.");
            return report;
        }
        for (BuildCheck check : CHECKS) {
            report.add(runCheck(check));
        }
        return report;
    }

    private static BuildResult runCheck(final BuildCheck check) throws IOException, InterruptedException {
        if (!Files.isRegularFile(check.requiredPom())) {
            return new BuildResult(check, 127, 0, "Missing required pom: " + check.requiredPom());
        }
        long startedAt = System.nanoTime();
        ProcessBuilder builder = new ProcessBuilder(check.command());
        builder.redirectErrorStream(true);
        Process process;
        try {
            process = builder.start();
        } catch (IOException ex) {
            return new BuildResult(check, 127, elapsedMillis(startedAt), ex.getMessage());
        }
        StringBuilder output = new StringBuilder();
        try (BufferedReader reader = process.inputReader(processOutputCharset())) {
            String line;
            while ((line = reader.readLine()) != null) {
                output.append(line).append(System.lineSeparator());
            }
        }
        int exitCode = process.waitFor();
        return new BuildResult(check, exitCode, elapsedMillis(startedAt), output.toString());
    }

    private static long elapsedMillis(final long startedAt) {
        return (System.nanoTime() - startedAt) / 1_000_000L;
    }

    private static void printReport(final BuildReport report) {
        System.out.println("zeroServer build smoke verifier");
        System.out.println();
        System.out.println("Repository:");
        if (report.repositoryOk()) {
            System.out.println("[PASS] repo-root - " + report.repositoryMessage());
        } else {
            System.out.println("[FAIL] repo-root - " + report.repositoryMessage());
        }
        System.out.println();
        System.out.println("Checks:");
        for (BuildResult result : report.results()) {
            System.out.println("[" + (result.passed() ? "PASS" : "FAIL") + "] check="
                    + result.check().name()
                    + "|phase=" + PHASE
                    + "|tests=skipped"
                    + "|exit=" + result.exitCode()
                    + "|durationMs=" + result.durationMillis()
                    + "|pom=" + result.check().requiredPom());
            if (report.showOutput()) {
                System.out.println("----- output begin: " + result.check().name() + " -----");
                if (result.output().isBlank()) {
                    System.out.println("(no output)");
                } else {
                    System.out.print(result.output());
                    if (!result.output().endsWith(System.lineSeparator())) {
                        System.out.println();
                    }
                }
                System.out.println("----- output end: " + result.check().name() + " -----");
            }
        }
        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-build-smoke-verifier=failed"
                    + "|checks=" + CHECKS.size()
                    + "|passed=" + report.passedCount()
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        System.out.println("zero-build-smoke-verifier=ok"
                + "|checks=" + CHECKS.size()
                + "|passed=" + report.passedCount()
                + "|phase=" + PHASE
                + "|tests=skipped"
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  mvn -q test");
        System.out.println("  mvn -q -Pquality verify");
        System.out.println("  java scripts/ZeroOnboardingVerifier.java");
        System.out.println();
        System.out.println("Note: build smoke only runs Maven validate; it is not a full quality gate.");
    }

    private static void printCheckList() {
        System.out.println("zeroServer build smoke verifier checks");
        for (BuildCheck check : CHECKS) {
            System.out.println("[CHECK] name=" + check.name()
                    + "|phase=" + PHASE
                    + "|tests=skipped"
                    + "|pom=" + check.requiredPom()
                    + "|command=" + String.join(" ", check.command()));
        }
        System.out.println();
        System.out.println("zero-build-smoke-verifier-list=ok|checks=" + CHECKS.size()
                + "|phase=" + PHASE
                + "|tests=skipped"
                + "|warnings=0");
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

    private static void printHelp() {
        System.out.println("zeroServer build smoke verifier");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroBuildSmokeVerifier.java");
        System.out.println("  java scripts/ZeroBuildSmokeVerifier.java --listChecks");
        System.out.println("  java scripts/ZeroBuildSmokeVerifier.java --showOutput");
        System.out.println("  java scripts/ZeroBuildSmokeVerifier.java --help");
        System.out.println();
        System.out.println("This tool runs opt-in Maven validate smoke checks only.");
    }

    /**
     * 构建烟测检查项定义。
     *
     * @param name 检查名称。
     * @param requiredPom 执行前必须存在的 pom 文件。
     * @param command Maven 命令；返回集合不可变、有序、非空、线程安全。
     * @param description 检查说明。
     */
    private record BuildCheck(String name, Path requiredPom, List<String> command, String description) {
    }

    /**
     * 单项构建烟测结果。
     *
     * @param check 检查项。
     * @param exitCode 子进程退出码。
     * @param durationMillis 子进程耗时毫秒。
     * @param output 子进程标准输出与错误输出。
     */
    private record BuildResult(BuildCheck check, int exitCode, long durationMillis, String output) {

        private boolean passed() {
            return exitCode == 0;
        }
    }

    /**
     * 构建烟测报告。
     */
    private static final class BuildReport {

        /**
         * 是否展示 Maven 子进程输出。
         */
        private final boolean showOutput;

        /**
         * 检查结果。
         */
        private final List<BuildResult> results = new ArrayList<>();

        /**
         * 仓库根目录是否正确。
         */
        private boolean repositoryOk;

        /**
         * 仓库检查说明。
         */
        private String repositoryMessage = "";

        BuildReport(final boolean showOutput) {
            this.showOutput = showOutput;
        }

        private void passRepository(final String message) {
            repositoryOk = true;
            repositoryMessage = message;
        }

        private void failRepository(final String message) {
            repositoryOk = false;
            repositoryMessage = message;
        }

        private void add(final BuildResult result) {
            results.add(result);
        }

        private boolean showOutput() {
            return showOutput;
        }

        private boolean repositoryOk() {
            return repositoryOk;
        }

        private String repositoryMessage() {
            return repositoryMessage;
        }

        private List<BuildResult> results() {
            return List.copyOf(results);
        }

        private boolean hasErrors() {
            return !repositoryOk || results.stream().anyMatch(result -> !result.passed());
        }

        private long passedCount() {
            return results.stream().filter(BuildResult::passed).count();
        }

        private long errorCount() {
            long repositoryError = repositoryOk ? 0 : 1;
            return repositoryError + results.stream().filter(result -> !result.passed()).count();
        }

        private long warningCount() {
            return 0;
        }
    }
}
