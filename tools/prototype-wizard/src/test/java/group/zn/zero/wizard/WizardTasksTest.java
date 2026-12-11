package group.zn.zero.wizard;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.nio.file.Path;
import java.nio.file.Files;
import java.util.List;

import static group.zn.zero.wizard.WizardModels.WizardRequest;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Verifies task completion and failure reporting around the scaffold subprocess boundary. */
class WizardTasksTest {
    @TempDir
    Path temporaryDirectory;

    @Test
    void missingScaffoldRunnerEndsAsFailedWithoutAResult() throws Exception {
        WizardRequest request = new WizardRequest("demo", "group.example.demo", "local", "none", "binary-dsl",
                "local-demo", "none", "none", "single", "none", "file", "basic", "none", "none", List.of(), "local", "target/demo", false);
        var plan = new WizardEngine(Path.of(".")).plan(request);

        try (WizardTasks tasks = new WizardTasks(temporaryDirectory)) {
            var queued = tasks.start(plan);
            var completed = tasks.await(queued.id());

            assertEquals("FAILED", completed.state());
            assertEquals(100, completed.progress());
            assertEquals("", completed.result());
            assertTrue(completed.logs().stream().anyMatch(line -> line.contains("exit code")));
        }
    }

    @Test
    void generationReceivesComponentsInferredFromStorageAndCache() throws Exception {
        Path scripts = Files.createDirectories(temporaryDirectory.resolve("scripts"));
        Files.writeString(scripts.resolve("RunLocalPrototype.java"), """
                /** Records subprocess arguments for the task boundary test. */
                class RunLocalPrototype {
                    public static void main(String[] args) {
                        System.out.println(String.join("|", args));
                    }
                }
                """);
        var request = new WizardRequest("demo", "group.example.demo", "local", "none", "binary-dsl",
                "local-demo", "postgresql", "redis", "single", "none", "file", "basic", "none", "none",
                List.of(), "local", "target/demo", false);
        var plan = new WizardEngine(temporaryDirectory).plan(request);
        try (var tasks = new WizardTasks(temporaryDirectory)) {
            var completed = tasks.await(tasks.start(plan).id());
            assertEquals("SUCCEEDED", completed.state());
            assertTrue(completed.logs().stream().anyMatch(line ->
                    line.contains("--components|cache,postgresql,redis")));
        }
    }
}
