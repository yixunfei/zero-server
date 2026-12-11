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
 * zeroServer 一键上手只读验证器。
 *
 * <p>该工具顺序运行当前轻量只读入口，确认 doctor、架构守卫、readiness、性能基线、
 * 需求启动单、组件栈 Advisor、能力路线图和正式能力事实一致性门禁都可以在当前 shell 正常工作。
 * 它不运行 Maven test、quality、external-tests、JMH、压测或 Docker，也不修改任何仓库文件。</p>
 *
 * @author zn
 */
public final class ZeroOnboardingVerifier {

    /**
     * 当前一键上手验证链路。
     */
    private static final List<CheckSpec> CHECKS = List.of(
            new CheckSpec("local-doctor", "scripts/ZeroLocalDoctor.java", "zero-local-doctor=ok"),
            new CheckSpec("architecture-guard", "scripts/ZeroArchitectureGuard.java", "zero-architecture-guard=ok"),
            new CheckSpec("framework-readiness", "scripts/ZeroFrameworkReadiness.java",
                    "zero-framework-readiness=ok"),
            new CheckSpec("performance-baseline", "scripts/ZeroPerformanceBaseline.java",
                    "zero-performance-baseline=ok"),
            new CheckSpec("protocol-codec-readiness", "scripts/ZeroProtocolCodecBenchmarkReadiness.java",
                    "zero-protocol-codec-benchmark-readiness=ok"),
            new CheckSpec("actor-scheduler-readiness", "scripts/ZeroActorSchedulerBenchmarkReadiness.java",
                    "zero-actor-scheduler-benchmark-readiness=ok"),
            new CheckSpec("net-frame-readiness", "scripts/ZeroNetFrameBenchmarkReadiness.java",
                    "zero-net-frame-benchmark-readiness=ok"),
            new CheckSpec("rpc-pending-readiness", "scripts/ZeroRpcPendingBenchmarkReadiness.java",
                    "zero-rpc-pending-benchmark-readiness=ok"),
            new CheckSpec("repository-save-readiness", "scripts/ZeroRepositorySaveBenchmarkReadiness.java",
                    "zero-repository-save-benchmark-readiness=ok"),
            new CheckSpec("cache-get-or-load-readiness", "scripts/ZeroCacheGetOrLoadBenchmarkReadiness.java",
                    "zero-cache-get-or-load-benchmark-readiness=ok"),
            new CheckSpec("scene-move-loop-readiness", "scripts/ZeroSceneMoveLoopBenchmarkReadiness.java",
                    "zero-scene-move-loop-benchmark-readiness=ok"),
            new CheckSpec("release-hardening-readiness", "scripts/ZeroReleaseHardeningReadiness.java",
                    "zero-release-hardening-readiness=ok"),
            new CheckSpec("demand-start-sheet", "scripts/ZeroDemandStartSheet.java",
                    "zero-demand-start-sheet=ok"),
            new CheckSpec("game-stack-advisor", "scripts/ZeroGameStackAdvisor.java",
                    "zero-game-stack-advisor=ok"),
            new CheckSpec("capability-roadmap", "scripts/ZeroCapabilityRoadmap.java",
                    "zero-capability-roadmap=ok"),
            new CheckSpec("goal-completion-consistency", "scripts/ZeroGoalCompletionAudit.java",
                    "[GOAL] id=production-safety-contracts|state=partial"),
            new CheckSpec("framework-gap-consistency", "scripts/ZeroFrameworkGapLedger.java",
                    "[CAPABILITY] id=formal-runtime-implementation|status=limited"),
            new CheckSpec("framework-target-consistency", "scripts/ZeroFrameworkTargetAudit.java",
                    "[TARGET] id=formal-runtime-implementation|status=limited"),
            new CheckSpec("production-safety-consistency", "scripts/ZeroProductionSafetyPacket.java",
                    "[TRACK] id=observability-production-standard|status=limited"),
            new CheckSpec("gm-rebaseline-consistency", "scripts/ZeroFrameworkReadiness.java",
                    "[GAP] id=gm-security-operations|current=prototype-module/rebaseline-review"),
            new CheckSpec("observability-completion-consistency", "scripts/ZeroImplementationSliceSelector.java",
                    "[COMPLETION] slice=observability-minimum-field-runtime|status=completed|evidence=3/3"),
            new CheckSpec("implementation-slice-consistency", "scripts/ZeroImplementationSliceSelector.java",
                    "|recommended=gm-operation-context-contract|requiresConfirmation=true"),
            new CheckSpec(
                    "simple-architecture-acceptance-plan",
                    "scripts/ZeroSimpleArchitectureAcceptance.java",
                    List.of("--plan"),
                    "zero-simple-architecture-acceptance-plan=ok"));

    private ZeroOnboardingVerifier() {
    }

    /**
     * 运行上手验证器。
     *
     * @param args 命令行参数。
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
        VerificationReport report = runVerifier(showOutput);
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    private static VerificationReport runVerifier(final boolean showOutput) throws IOException, InterruptedException {
        VerificationReport report = new VerificationReport(showOutput);
        if (Files.isRegularFile(Path.of("pom.xml")) && Files.isRegularFile(Path.of("AGENTS.md"))) {
            report.passRepository("Current directory looks like zeroServer repository root.");
        } else {
            report.failRepository("Run this command from the zeroServer repository root.");
            return report;
        }
        for (CheckSpec check : CHECKS) {
            report.add(runCheck(check));
        }
        return report;
    }

    private static CheckResult runCheck(final CheckSpec check) throws IOException, InterruptedException {
        List<String> command = new ArrayList<>();
        command.add(javaCommand());
        command.add(check.script());
        command.addAll(check.arguments());
        ProcessBuilder builder = new ProcessBuilder(command);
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
        boolean markerFound = output.toString().contains(check.expectedMarker());
        return new CheckResult(check, exitCode, markerFound, output.toString());
    }

    private static void printReport(final VerificationReport report) {
        System.out.println("zeroServer onboarding verifier");
        System.out.println();
        System.out.println("Repository:");
        if (report.repositoryOk()) {
            System.out.println("[PASS] repo-root - " + report.repositoryMessage());
        } else {
            System.out.println("[FAIL] repo-root - " + report.repositoryMessage());
        }
        System.out.println();
        System.out.println("Checks:");
        for (CheckResult result : report.results()) {
            System.out.println("[" + (result.passed() ? "PASS" : "FAIL") + "] check="
                    + result.check().name()
                    + "|script=" + result.check().script()
                    + "|arguments=" + String.join(",", result.check().arguments())
                    + "|exit=" + result.exitCode()
                    + "|marker=" + result.check().expectedMarker()
                    + "|markerFound=" + result.markerFound());
            if (report.showOutput()) {
                System.out.println("----- output begin: " + result.check().name() + " -----");
                System.out.print(result.output());
                if (!result.output().endsWith(System.lineSeparator())) {
                    System.out.println();
                }
                System.out.println("----- output end: " + result.check().name() + " -----");
            }
        }
        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-onboarding-verifier=failed"
                    + "|checks=" + CHECKS.size()
                    + "|passed=" + report.passedCount()
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        System.out.println("zero-onboarding-verifier=ok"
                + "|checks=" + CHECKS.size()
                + "|passed=" + report.passedCount()
                + "|requiresConfirmation=true"
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/ZeroSimpleArchitectureAcceptance.java");
        System.out.println("  java scripts/RunLocalPrototype.java --fromKeywords \"open world shard\" --projectName my-world-game --packageName group.zn.zero.generated.myworld --force");
        System.out.println("  java scripts/ZeroBuildSmokeVerifier.java");
        System.out.println("  java scripts/ZeroProductionSafetyPacket.java");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --describeSlice "
                + "gm-operation-context-contract");
        System.out.println("  java scripts/ZeroProductionNetworkFocusedTestPlan.java");
        System.out.println("  java scripts/ZeroModuleCatalog.java");
        System.out.println("  mvn -q -DskipTests validate");
        System.out.println("  java scripts/NewLocalGame.java --recommend \"room ranking world\"");
        System.out.println("  java scripts/ZeroDemandStartSheet.java --keywords \"open world shard\"");
        System.out.println("  java scripts/ZeroGameStackAdvisor.java --recipe \"open world shard\"");
        System.out.println("  java scripts/ZeroDemandMatrixVerifier.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --recommendFirstTrack");
        System.out.println("  java scripts/ZeroProtocolCodecBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroActorSchedulerBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroNetFrameBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroRpcPendingBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroRepositorySaveBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroCacheGetOrLoadBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroSceneMoveLoopBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroReleaseHardeningReadiness.java");
        System.out.println("  java scripts/ZeroCapabilityRoadmap.java --describeMilestone m1-production-safety-foundation");
        System.out.println("  java scripts/ZeroFrameworkTargetAudit.java");
        System.out.println("  java scripts/ZeroFrameworkGapLedger.java");
        System.out.println("  java scripts/ZeroGoalCompletionAudit.java");
        System.out.println();
        System.out.println("Note: verifier checks lightweight onboarding commands only; it is not a full quality gate.");
    }

    private static void printCheckList() {
        System.out.println("zeroServer onboarding verifier checks");
        for (CheckSpec check : CHECKS) {
            System.out.println("[CHECK] name=" + check.name()
                    + "|script=" + check.script()
                    + "|arguments=" + String.join(",", check.arguments())
                    + "|marker=" + check.expectedMarker());
        }
        System.out.println();
        System.out.println("zero-onboarding-verifier-list=ok|checks=" + CHECKS.size()
                + "|requiresConfirmation=true");
    }

    private static String javaCommand() {
        Path javaHome = Path.of(System.getProperty("java.home"));
        Path java = javaHome.resolve("bin").resolve(isWindows() ? "java.exe" : "java");
        return Files.isRegularFile(java) ? java.toString() : "java";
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
        System.out.println("zeroServer onboarding verifier");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroOnboardingVerifier.java");
        System.out.println("  java scripts/ZeroOnboardingVerifier.java --listChecks");
        System.out.println("  java scripts/ZeroOnboardingVerifier.java --showOutput");
        System.out.println("  java scripts/ZeroOnboardingVerifier.java --help");
        System.out.println();
        System.out.println("This tool runs lightweight read-only onboarding checks only.");
    }

    /**
     * 验证项定义。
     *
     * @param name 名称。
     * @param script Java source-file 脚本。
     * @param arguments 传给脚本的参数；不可变、有序且不返回 {@code null}。
     * @param expectedMarker 期望摘要 marker。
     */
    private record CheckSpec(String name, String script, List<String> arguments, String expectedMarker) {

        private CheckSpec(final String name, final String script, final String expectedMarker) {
            this(name, script, List.of(), expectedMarker);
        }

        private CheckSpec {
            arguments = List.copyOf(arguments);
        }
    }

    /**
     * 单项验证结果。
     *
     * @param check 验证项。
     * @param exitCode 子进程退出码。
     * @param markerFound 是否找到摘要 marker。
     * @param output 子进程输出。
     */
    private record CheckResult(CheckSpec check, int exitCode, boolean markerFound, String output) {

        private boolean passed() {
            return exitCode == 0 && markerFound;
        }
    }

    /**
     * 验证报告。
     */
    private static final class VerificationReport {

        /**
         * 是否展示子脚本输出。
         */
        private final boolean showOutput;

        /**
         * 验证结果。
         */
        private final List<CheckResult> results = new ArrayList<>();

        /**
         * 仓库根是否正确。
         */
        private boolean repositoryOk;

        /**
         * 仓库检查说明。
         */
        private String repositoryMessage = "";

        VerificationReport(final boolean showOutput) {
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

        private void add(final CheckResult result) {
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

        private List<CheckResult> results() {
            return List.copyOf(results);
        }

        private boolean hasErrors() {
            return !repositoryOk || results.stream().anyMatch(result -> !result.passed());
        }

        private long passedCount() {
            return results.stream().filter(CheckResult::passed).count();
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
