package group.zn.zero.wizard;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;

import static group.zn.zero.wizard.WizardModels.TaskSnapshot;
import static group.zn.zero.wizard.WizardModels.WizardPlan;

/** Runs generation in isolated tasks and keeps bounded in-memory status. */
public final class WizardTasks implements AutoCloseable {
    private final Map<String, MutableTask> tasks = new ConcurrentHashMap<>();
    private final Path repositoryRoot;
    private final ExecutorService executor = Executors.newVirtualThreadPerTaskExecutor();

    /** Creates task execution backed by a checkout. */
    public WizardTasks(final Path repositoryRoot) {
        this.repositoryRoot = repositoryRoot.toAbsolutePath().normalize();
    }

    /** Starts a generation task after the plan has been approved. */
    public synchronized TaskSnapshot start(final WizardPlan plan) {
        if (executor.isShutdown()) {
            throw new IllegalStateException("task runner is closed");
        }
        if (!plan.generationAllowed()) throw new IllegalArgumentException("WIZARD-PLAN-BLOCKED|" + String.join(";", plan.gaps()));
        String id = UUID.randomUUID().toString();
        MutableTask task = new MutableTask(id, plan.request().outputDir());
        tasks.put(id, task);
        executor.submit(() -> run(task, plan));
        return task.snapshot();
    }

    /** Stops task submission and terminates child processes owned by this task runner. */
    @Override
    public synchronized void close() {
        tasks.values().forEach(MutableTask::terminateProcess);
        executor.shutdownNow();
        try {
            if (!executor.awaitTermination(2, TimeUnit.SECONDS)) {
                tasks.values().forEach(MutableTask::terminateProcess);
            }
        } catch (InterruptedException exception) {
            tasks.values().forEach(MutableTask::terminateProcess);
            Thread.currentThread().interrupt();
        }
    }

    /** Reads a task snapshot, or null when the ID is unknown. */
    public TaskSnapshot get(final String id) {
        MutableTask task = tasks.get(id);
        return task == null ? null : task.snapshot();
    }

    /** Waits for a CLI task to finish while retaining bounded task logs. */
    public TaskSnapshot await(final String id) throws InterruptedException {
        while (true) {
            TaskSnapshot snapshot = get(id);
            if (snapshot == null || "SUCCEEDED".equals(snapshot.state()) || "FAILED".equals(snapshot.state())) {
                return snapshot;
            }
            Thread.sleep(200L);
        }
    }

    private void run(final MutableTask task, final WizardPlan plan) {
        try {
            task.update("RUNNING", 10, "starting existing scaffold runner");
            Path requestedOutput = Path.of(plan.request().outputDir());
            Path output = (requestedOutput.isAbsolute() ? requestedOutput : repositoryRoot.resolve(requestedOutput)).normalize();
            Path parent = output.getParent();
            if (parent == null) {
                throw new IllegalArgumentException("outputDir must identify a child project directory");
            }
            Files.createDirectories(parent);
            ArrayList<String> command = new ArrayList<>();
            command.add(javaCommand()); command.add(repositoryRoot.resolve("scripts/RunLocalPrototype.java").toString());
            command.add("--template"); command.add(plan.template());
            command.add("--projectName"); command.add(plan.request().projectName());
            command.add("--packageName"); command.add(plan.request().packageName());
            command.add("--outputDir"); command.add(plan.request().outputDir());
            if (!WizardEngine.resolvedComponents(plan.request()).isEmpty()) { command.add("--components"); command.add(String.join(",", WizardEngine.resolvedComponents(plan.request()))); }
            addChoice(command, "--transport", plan.request().transport());
            addChoice(command, "--protocol", plan.request().applicationProtocol());
            addChoice(command, "--login", plan.request().loginFlow());
            addChoice(command, "--governance", plan.request().communicationGovernance());
            addChoice(command, "--gm", plan.request().gm());
            addChoice(command, "--hotupdate", plan.request().hotUpdate());
            addChoice(command, "--configuration", plan.request().configuration());
            addChoice(command, "--observability", plan.request().observability());
            addChoice(command, "--architecture", plan.request().architecture());
            if (!plan.request().runVerification()) {
                command.add("--skipVerification");
            }
            Process process = new ProcessBuilder(command).directory(repositoryRoot.toFile()).redirectErrorStream(true).start();
            task.process(process);
            try (BufferedReader reader = new BufferedReader(new InputStreamReader(process.getInputStream(), StandardCharsets.UTF_8))) {
                String line; while ((line = reader.readLine()) != null) task.log(line);
            }
            int exit = process.waitFor();
            if (exit == 0) {
                task.result(output.toString());
            }
            task.update(exit == 0 ? "SUCCEEDED" : "FAILED", 100,
                    exit == 0 ? "scaffold generated" : "scaffold runner exit code " + exit);
        } catch (Exception exception) {
            if (exception instanceof InterruptedException) {
                Thread.currentThread().interrupt();
            }
            task.update("FAILED", 100, "generation task failed (" + exception.getClass().getSimpleName() + ")");
        } finally {
            task.process(null);
        }
    }

    private String javaCommand() {
        String binary = System.getProperty("os.name").toLowerCase().contains("win") ? "java.exe" : "java";
        return Path.of(System.getProperty("java.home"), "bin", binary).toString();
    }

    private static void addChoice(final ArrayList<String> command, final String name, final String value) {
        if (value != null && !value.isBlank()) {
            command.add(name);
            command.add(value);
        }
    }

    private static final class MutableTask {
        private final String id;
        private final String outputDir;
        private final ArrayList<String> logs = new ArrayList<>();
        private volatile String state = "QUEUED";
        private volatile int progress;
        private volatile String message = "queued";
        private volatile String result = "";
        private volatile Process process;

        private MutableTask(final String id, final String outputDir) { this.id = id; this.outputDir = outputDir; }
        private synchronized void log(final String line) {
            if (logs.size() < 500) {
                logs.add(line.length() <= 4096 ? line : line.substring(0, 4096) + "...[truncated]");
            }
        }
        private synchronized void update(final String state, final int progress, final String message) {
            this.state = state;
            this.progress = progress;
            this.message = message;
            log(message);
        }
        private synchronized void result(final String value) { result = value; }
        private synchronized TaskSnapshot snapshot() { return new TaskSnapshot(id, state, progress, message, outputDir, result, logs); }
        private void process(final Process value) { process = value; }
        private void terminateProcess() {
            Process current = process;
            if (current != null && current.isAlive()) {
                current.destroy();
                if (current.isAlive()) current.destroyForcibly();
            }
        }
    }
}
