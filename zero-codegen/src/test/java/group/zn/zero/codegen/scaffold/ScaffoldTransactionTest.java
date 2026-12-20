package group.zn.zero.codegen.scaffold;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/** 验证升级在提交中断后能恢复原文件，并且不误删后续编辑。 */
class ScaffoldTransactionTest {

    @TempDir
    private Path temporary;

    @Test
    void replacementFailureLeavesRecoveryStateAndRollbackRestoresSnapshot() throws Exception {
        Path project = generate("failure");
        Path application = project.resolve("src/main/java/group/zn/sample/game/SampleGameApplication.java");
        String before = Files.readString(application, StandardCharsets.UTF_8);
        AtomicInteger calls = new AtomicInteger();
        ScaffoldUpgradeService service = new ScaffoldUpgradeService((source, destination) -> {
            if (calls.incrementAndGet() == 2) {
                throw new IOException("injected replacement failure");
            }
            Files.createDirectories(destination.getParent());
            Files.move(source, destination, java.nio.file.StandardCopyOption.REPLACE_EXISTING);
        });
        var request = request(project, "0.1.0-updated");

        String original = Files.readString(project.resolve("zero-scaffold.json"));
        assertThrows(IOException.class, () -> service.apply(request));
        String id = Files.readString(project.resolve(".zero/scaffold/LATEST")).trim();
        Path transaction = project.resolve(".zero/scaffold/transactions").resolve(id);
        assertEquals("RECOVERY_REQUIRED", Files.readString(transaction.resolve("state"), StandardCharsets.UTF_8).trim());
        service.rollback(project);
        assertEquals(original, Files.readString(project.resolve("zero-scaffold.json")));
        assertTrue(service.plan(request(project, "0.1.0-SNAPSHOT")).changes().isEmpty());
        assertEquals(before, Files.readString(application, StandardCharsets.UTF_8));
    }

    @Test
    void rollbackPreflightsUserChangesBeforeRestoringAnything() throws Exception {
        Path project = generate("edited-after");
        var service = new ScaffoldUpgradeService();
        var transaction = service.apply(request(project, "0.1.0-updated"));
        Path manifest = project.resolve("zero-scaffold.json");
        String updatedPom = Files.readString(project.resolve("pom.xml"));
        Files.writeString(manifest, "manual edit");
        assertThrows(ScaffoldUpgradeService.ScaffoldUpgradeException.class, () -> service.rollback(project));
        assertEquals("manual edit", Files.readString(manifest));
        assertEquals(updatedPom, Files.readString(project.resolve("pom.xml")));
        assertEquals("COMMITTED", Files.readString(transaction.directory().resolve("state")).trim());
    }

    @Test
    void concurrentApplyIsRejectedAndLockIsReleased() throws Exception {
        Path project = generate("lock");
        var request = request(project, "0.1.0-updated");
        Path lock = project.resolve(".zero/scaffold/upgrade.lock");
        Files.createDirectories(lock.getParent());
        java.nio.channels.FileChannel channel = java.nio.channels.FileChannel.open(lock,
                java.nio.file.StandardOpenOption.CREATE, java.nio.file.StandardOpenOption.WRITE);
        java.nio.channels.FileLock held = channel.lock();
        try {
            ScaffoldUpgradeService.ScaffoldUpgradeException failure = assertThrows(
                    ScaffoldUpgradeService.ScaffoldUpgradeException.class,
                    () -> new ScaffoldUpgradeService().apply(request));
            assertTrue(failure.getMessage().startsWith("SCAFFOLD-UPGRADE-LOCKED|"));
        } finally {
            held.release();
            channel.close();
        }
        assertEquals("COMMITTED", new ScaffoldUpgradeService().apply(request).state());
    }

    @Test
    void abortRemovesNewFileCreatedDuringPartialCommit() throws Exception {
        Path project = generate("new-file");
        Path added = project.resolve("src/main/java/group/zn/sample/game/SampleGameApplicationServer.java");
        Path extension = Files.writeString(added.resolveSibling("Business.java"), "// extension");
        ScaffoldUpgradeService service = new ScaffoldUpgradeService((source, destination) -> {
            Files.move(source, destination, java.nio.file.StandardCopyOption.REPLACE_EXISTING);
            if (destination.equals(added)) throw new IOException("failed after installing new file");
        });
        var expanded = new ProjectScaffoldRequest("sample-game", "group.zn.sample.game", project,
                "0.1.0-SNAPSHOT", ScaffoldCatalog.standard().require("local"),
                Path.of("../templates"), "", List.of("net"), false);
        assertThrows(IOException.class, () -> service.apply(expanded));
        assertTrue(Files.isRegularFile(added));
        assertEquals("SCAFFOLD-RECOVERY-REQUIRED", assertThrows(
                ScaffoldUpgradeService.ScaffoldUpgradeException.class, () -> service.apply(expanded)).code());
        service.abort(project);
        assertTrue(Files.notExists(added));
        assertEquals("// extension", Files.readString(extension));
        assertTrue(service.plan(request(project, "0.1.0-SNAPSHOT")).changes().isEmpty());
    }

    @Test
    void missingOriginalCannotTurnAnUpdateIntoADeletion() throws Exception {
        Path project = generate("damaged");
        var service = new ScaffoldUpgradeService();
        var transaction = service.apply(request(project, "0.1.0-updated"));
        String updated = Files.readString(project.resolve("pom.xml"));
        Files.delete(transaction.directory().resolve("before/pom.xml"));
        assertThrows(ScaffoldUpgradeService.ScaffoldUpgradeException.class, () -> service.rollback(project));
        assertEquals(updated, Files.readString(project.resolve("pom.xml")));
    }

    @Test
    void legacyTransactionWithConsumedStagingStillChecksUserEdits() throws Exception {
        Path project = generate("consumed");
        var service = new ScaffoldUpgradeService();
        String original = Files.readString(project.resolve("pom.xml"));
        var transaction = service.apply(request(project, "0.1.0-updated"));
        for (String path : transaction.paths()) Files.delete(transaction.directory().resolve("after").resolve(path));
        Path pom = project.resolve("pom.xml");
        String updated = Files.readString(pom);
        Files.writeString(pom, "user edit");
        assertThrows(ScaffoldUpgradeService.ScaffoldUpgradeException.class, () -> service.rollback(project));
        assertEquals("user edit", Files.readString(pom));
        Files.writeString(pom, updated);
        service.rollback(project);
        assertEquals(original, Files.readString(pom));
    }

    @Test
    void stagedApplyHasNoTemporaryFilesOutsideTransaction() throws Exception {
        Path project = generate("staging");
        var service = new ScaffoldUpgradeService();
        var transaction = service.apply(request(project, "0.1.0-updated"));

        assertEquals("COMMITTED", transaction.state());
        assertTrue(Files.isDirectory(transaction.directory().resolve("before")));
        assertTrue(Files.isDirectory(transaction.directory().resolve("after")));
        try (var stream = Files.list(project)) {
            assertTrue(stream.noneMatch(path -> path.getFileName().toString().startsWith(".zero-manifest-")));
        }
    }

    private Path generate(final String name) throws IOException {
        Path project = temporary.resolve(name);
        new ProjectScaffoldGenerator(ScaffoldCatalog.standard().capabilityModel()).generate(request(project, "0.1.0-SNAPSHOT"));
        return project;
    }

    private ProjectScaffoldRequest request(final Path output, final String version) {
        ScaffoldCatalog catalog = ScaffoldCatalog.standard();
        return new ProjectScaffoldRequest("sample-game", "group.zn.sample.game", output, version,
                catalog.require("local"), Path.of("../templates"), "", List.of(), false);
    }
}
