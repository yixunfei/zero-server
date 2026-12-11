import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.FileTime;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;

/** zero-codegen demand-start-sheet 的仓库薄启动器。 zero-demand-start-sheet=ok */
public final class ZeroDemandStartSheet {

    private static final String MAIN_CLASS = "group.zn.zero.codegen.scaffold.DemandStartSheetCli";

    private ZeroDemandStartSheet() {
    }

    /**
     * 启动需求关键词工具。
     *
     * @param args 原样转发给 zero-codegen。
     * @throws IOException 进程启动或仓库检查失败。
     * @throws InterruptedException 等待工具时被中断。
     */
    public static void main(final String[] args) throws IOException, InterruptedException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        Path repositoryRoot = locateRepositoryRoot();
        Path toolJar = locateToolJar(repositoryRoot);
        if (toolJar == null) {
            buildTool(repositoryRoot);
            toolJar = locateToolJar(repositoryRoot);
        }
        if (toolJar == null) {
            throw new IllegalStateException("zero-codegen shaded jar was not produced");
        }
        List<String> command = new ArrayList<>();
        command.add(javaCommand());
        command.add("-cp");
        command.add(toolJar.toString());
        command.add(MAIN_CLASS);
        command.add("--repositoryRoot");
        command.add(repositoryRoot.toString());
        command.addAll(List.of(args));
        int exitCode = run(command, repositoryRoot);
        if (exitCode != 0) {
            System.exit(exitCode);
        }
    }

    private static Path locateRepositoryRoot() {
        Path current = Path.of("").toAbsolutePath().normalize();
        while (current != null) {
            if (Files.isRegularFile(current.resolve("zero-codegen/pom.xml"))
                    && Files.isDirectory(current.resolve("templates"))) {
                return current;
            }
            current = current.getParent();
        }
        throw new IllegalStateException("run this launcher from the zeroServer repository");
    }

    private static Path locateToolJar(final Path repositoryRoot) throws IOException {
        Path target = repositoryRoot.resolve("zero-codegen/target");
        if (!Files.isDirectory(target)) {
            return null;
        }
        try (var files = Files.list(target)) {
            return files.filter(Files::isRegularFile)
                    .filter(path -> path.getFileName().toString().matches("zero-codegen-.+-all\\.jar"))
                    .max(Comparator.comparing(ZeroDemandStartSheet::lastModified))
                    .orElse(null);
        }
    }

    private static FileTime lastModified(final Path path) {
        try {
            return Files.getLastModifiedTime(path);
        } catch (IOException ignored) {
            return FileTime.fromMillis(0L);
        }
    }

    private static void buildTool(final Path repositoryRoot) throws IOException, InterruptedException {
        System.out.println("zero-codegen demand tool is not built; packaging it now...");
        int exitCode = run(List.of(
                mavenCommand(repositoryRoot),
                "-q",
                "-pl",
                "zero-codegen",
                "-am",
                "-DskipTests",
                "package"), repositoryRoot);
        if (exitCode != 0) {
            throw new IllegalStateException("failed to package zero-codegen; Maven exit code=" + exitCode);
        }
    }

    private static int run(final List<String> command, final Path directory)
            throws IOException, InterruptedException {
        ProcessBuilder builder = new ProcessBuilder(command)
                .directory(directory.toFile())
                .inheritIO();
        builder.environment().put("JAVA_HOME", System.getProperty("java.home"));
        return builder.start().waitFor();
    }

    private static String javaCommand() {
        String binary = isWindows() ? "java.exe" : "java";
        return Path.of(System.getProperty("java.home"), "bin", binary).toString();
    }

    private static String mavenCommand(final Path repositoryRoot) {
        String configured = System.getenv("ZERO_MAVEN_CMD");
        if (configured != null && !configured.isBlank()) {
            return configured;
        }
        Path wrapper = repositoryRoot.resolve(isWindows() ? "mvnw.cmd" : "mvnw");
        if (Files.isRegularFile(wrapper) && (isWindows() || Files.isExecutable(wrapper))) {
            return wrapper.toString();
        }
        return isWindows() ? "mvn.cmd" : "mvn";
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
        System.out.println("zeroServer demand start sheet");
        System.out.println("Usage: java scripts/ZeroDemandStartSheet.java --keywords \"rpg scene\"");
        System.out.println("Java 21+ is required for generation; Maven uses the repository Wrapper when present.");
    }

    private static boolean isWindows() {
        return System.getProperty("os.name").toLowerCase(Locale.ROOT).contains("win");
    }
}
