import java.io.BufferedReader;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * zeroServer 需求矩阵显式验证工具。
 *
 * <p>该工具把七类 local/prototype 需求关键词逐个串联到 {@code ZeroDemandStartSheet}
 * 和 {@code RunLocalPrototype}，验证“需求关键词 -> 启动单 -> 本地原型结构检查”的闭环。
 * 默认模式会写入 {@code target/demand-matrix}，但跳过根仓库 install、生成项目 Maven test 和 Maven run。
 * 它不创建正式模块，不连接外部中间件，也不证明生产就绪。</p>
 *
 * @author zn
 */
public final class ZeroDemandMatrixVerifier {

    /**
     * 默认输出根目录。
     */
    private static final Path DEFAULT_OUTPUT_DIR = Path.of("target", "demand-matrix");

    /**
     * 默认 zeroServer 版本。
     */
    private static final String DEFAULT_ZERO_VERSION = "0.1.2-SNAPSHOT";

    /**
     * 需求矩阵。
     */
    private static final List<DemandProfile> PROFILES = List.of(
            new DemandProfile(
                    "local-rpg",
                    "local rpg player scene",
                    "local",
                    "matrix-local-rpg",
                    "group.zn.zero.generated.matrix.localrpg"),
            new DemandProfile(
                    "room-matchmaking",
                    "room matchmaking battle",
                    "room",
                    "matrix-room-matchmaking",
                    "group.zn.zero.generated.matrix.roommatchmaking"),
            new DemandProfile(
                    "scene-sync",
                    "scene aoi sync state",
                    "scene-sync",
                    "matrix-scene-sync",
                    "group.zn.zero.generated.matrix.scenesync"),
            new DemandProfile(
                    "frame-sync",
                    "frame lockstep rollback",
                    "frame-sync",
                    "matrix-frame-sync",
                    "group.zn.zero.generated.matrix.framesync"),
            new DemandProfile(
                    "npc-tick-ai",
                    "npc ai tick behavior",
                    "npc-tick",
                    "matrix-npc-tick",
                    "group.zn.zero.generated.matrix.npctick"),
            new DemandProfile(
                    "ranking-season",
                    "ranking season score",
                    "ranking-season",
                    "matrix-ranking-season",
                    "group.zn.zero.generated.matrix.rankingseason"),
            new DemandProfile(
                    "world-shard",
                    "open world shard migration",
                    "world-shard",
                    "matrix-world-shard",
                    "group.zn.zero.generated.matrix.worldshard"));

    private ZeroDemandMatrixVerifier() {
    }

    /**
     * 运行需求矩阵验证。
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
        if (hasFlag(args, "--listProfiles", "--list-profiles")) {
            printProfiles();
            return;
        }
        Options options = Options.parse(args);
        System.out.println("zeroServer demand matrix verifier");
        System.out.println("  outputDir: " + options.outputDir().toAbsolutePath().normalize());
        System.out.println("  zeroVersion: " + options.zeroVersion());
        System.out.println("  mode: structural");

        int generated = 0;
        for (DemandProfile profile : PROFILES) {
            verifyProfile(profile, options);
            generated++;
        }

        System.out.println();
        System.out.println("zero-demand-matrix-verifier=ok"
                + "|profiles=" + PROFILES.size()
                + "|generated=" + generated
                + "|mode=structural"
                + "|requiresConfirmation=true"
                + "|warnings=0");
    }

    private static void printProfiles() {
        System.out.println("zeroServer demand matrix profiles");
        for (DemandProfile profile : PROFILES) {
            System.out.println("- stack=" + profile.stack()
                    + "|template=" + profile.template()
                    + "|keywords=" + profile.keywords()
                    + "|project=" + profile.projectName());
        }
        System.out.println("zero-demand-matrix-profiles=ok|profiles=" + PROFILES.size());
    }

    private static void verifyProfile(final DemandProfile profile, final Options options)
            throws IOException, InterruptedException {
        Path projectDir = options.outputDir().toAbsolutePath().normalize().resolve(profile.projectName()).normalize();
        System.out.println();
        System.out.println("==> " + profile.stack() + " -> " + projectDir);

        CommandResult sheet = runCommand(List.of(
                javaCommand(),
                "-Dfile.encoding=UTF-8",
                "scripts/ZeroDemandStartSheet.java",
                "--keywords",
                profile.keywords(),
                "--projectName",
                profile.projectName(),
                "--packageName",
                profile.packageName(),
                "--outputDir",
                projectDir.toString(),
                "--zeroVersion",
                options.zeroVersion()));
        String expectedSheet = "zero-demand-start-sheet=ok|stack=" + profile.stack()
                + "|status=prototype|localCommand=true|requiresConfirmation=true|warnings=0";
        requireContains(sheet.output(), expectedSheet, "start sheet summary for " + profile.stack());
        requireContains(sheet.output(), "BUSINESS_GUIDE.md", "business guide handoff for " + profile.stack());
        requireContains(sheet.output(), "First Business Change", "first business change handoff for "
                + profile.stack());

        CommandResult runner = runCommand(List.of(
                javaCommand(),
                "-Dfile.encoding=UTF-8",
                "scripts/RunLocalPrototype.java",
                "--fromKeywords",
                profile.keywords(),
                "--projectName",
                profile.projectName(),
                "--packageName",
                profile.packageName(),
                "--outputDir",
                projectDir.toString(),
                "--zeroVersion",
                options.zeroVersion(),
                "--force",
                "--skipInstall",
                "--skipTests",
                "--skipRun"));
        String expectedRunner = "zero-local-prototype-runner=ok|template=" + profile.template()
                + "|project=" + profile.projectName()
                + "|installed=false|tested=false|ran=false|requiresConfirmation=true";
        String expectedInspector = "zero-scaffold-inspector=ok|template=" + profile.template()
                + "|project=" + profile.projectName()
                + "|prototype=true|warnings=0";
        requireContains(runner.output(), expectedRunner, "local prototype runner summary for " + profile.stack());
        requireContains(runner.output(), expectedInspector, "scaffold inspector summary for " + profile.stack());
        requireContains(runner.output(), "BUSINESS_GUIDE.md", "runner business guide handoff for "
                + profile.stack());
        requireContains(runner.output(), "First Business Change", "runner first business change handoff for "
                + profile.stack());
        System.out.println("Verified demand profile: " + profile.stack());
    }

    private static CommandResult runCommand(final List<String> command) throws IOException, InterruptedException {
        System.out.println("$ " + String.join(" ", command));
        ProcessBuilder builder = new ProcessBuilder(command);
        builder.redirectErrorStream(true);
        Process process = builder.start();
        StringBuilder output = new StringBuilder();
        try (BufferedReader reader = process.inputReader(StandardCharsets.UTF_8)) {
            String line;
            while ((line = reader.readLine()) != null) {
                output.append(line).append(System.lineSeparator());
            }
        }
        int exitCode = process.waitFor();
        if (exitCode != 0) {
            throw new IllegalStateException("Command failed with exit code " + exitCode
                    + System.lineSeparator() + String.join(" ", command)
                    + System.lineSeparator() + tail(output.toString()));
        }
        return new CommandResult(exitCode, output.toString());
    }

    private static void requireContains(final String output, final String expected, final String label) {
        if (!output.contains(expected)) {
            throw new IllegalStateException("Expected " + label + " not found"
                    + System.lineSeparator() + "expected: " + expected
                    + System.lineSeparator() + "actual tail: " + tail(output));
        }
    }

    private static String tail(final String output) {
        String[] lines = output.split("\\R");
        int start = Math.max(0, lines.length - 20);
        List<String> tail = new ArrayList<>();
        for (int index = start; index < lines.length; index++) {
            tail.add(lines[index]);
        }
        return String.join(System.lineSeparator(), tail);
    }

    private static String javaCommand() {
        return Path.of(System.getProperty("java.home"), "bin", isWindows() ? "java.exe" : "java").toString();
    }

    private static boolean isWindows() {
        return System.getProperty("os.name", "").toLowerCase(Locale.ROOT).contains("win");
    }

    private static boolean hasFlag(final String[] args, final String... names) {
        for (String arg : args) {
            for (String name : names) {
                if (name.equalsIgnoreCase(arg)) {
                    return true;
                }
            }
        }
        return false;
    }

    private static String optionValue(final String[] args, final String... names) {
        for (int index = 0; index < args.length - 1; index++) {
            for (String name : names) {
                if (name.equalsIgnoreCase(args[index])) {
                    return args[index + 1];
                }
            }
        }
        return "";
    }

    private static void printHelp() {
        System.out.println("zeroServer demand matrix verifier");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroDemandMatrixVerifier.java");
        System.out.println("  java scripts/ZeroDemandMatrixVerifier.java --outputDir target/demand-matrix");
        System.out.println("  java scripts/ZeroDemandMatrixVerifier.java --listProfiles");
        System.out.println();
        System.out.println("Options:");
        System.out.println("  --outputDir <path>       Output root. Default: " + DEFAULT_OUTPUT_DIR);
        System.out.println("  --zeroVersion <version>  zeroServer version. Default: " + DEFAULT_ZERO_VERSION);
        System.out.println("  --listProfiles           Print demand profiles.");
        System.out.println("  --help, -h               Print this help.");
        System.out.println();
        System.out.println("Default mode writes generated scaffolds under target and skips install, tests and run.");
    }

    /**
     * 命令行选项。
     *
     * @param outputDir 输出根目录。
     * @param zeroVersion zeroServer 版本。
     */
    private record Options(Path outputDir, String zeroVersion) {

        private static Options parse(final String[] args) {
            String output = optionValue(args, "--outputDir", "--output-dir");
            String zeroVersion = optionValue(args, "--zeroVersion", "--zero-version");
            return new Options(
                    output.isBlank() ? DEFAULT_OUTPUT_DIR : Path.of(output),
                    zeroVersion.isBlank() ? DEFAULT_ZERO_VERSION : zeroVersion);
        }
    }

    /**
     * 需求验证项。
     *
     * @param stack 需求组件栈。
     * @param keywords 需求关键词。
     * @param template 预期脚手架模板。
     * @param projectName 生成项目名。
     * @param packageName 生成包名。
     */
    private record DemandProfile(
            String stack,
            String keywords,
            String template,
            String projectName,
            String packageName) {
    }

    /**
     * 子进程执行结果。
     *
     * @param exitCode 退出码。
     * @param output 合并后的输出。
     */
    private record CommandResult(int exitCode, String output) {
    }
}
