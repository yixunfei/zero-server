package group.zn.zero.codegen.scaffold;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/** 验证脚手架升级的归属判断、三路比较与事务恢复。 */
class ScaffoldUpgradeServiceTest {

    @TempDir
    private Path temporary;

    @Test
    void modifiedGeneratedFileMustBeRejectedWithoutChangingBytes() throws Exception {
        Path project = generate("conflict");
        Path application = project.resolve("src/main/java/group/zn/sample/game/SampleGameApplication.java");
        String original = Files.readString(application, StandardCharsets.UTF_8);
        Files.writeString(application, original + "\n// user change\n", StandardCharsets.UTF_8);
        String changed = Files.readString(application, StandardCharsets.UTF_8);

        ScaffoldUpgradeService service = new ScaffoldUpgradeService();
        ScaffoldUpgradeService.ScaffoldChangePlan plan = service.plan(request(project));

        assertTrue(plan.hasConflicts());
        assertTrue(plan.changes().stream().anyMatch(change -> change.status().equals("conflict")));
        ScaffoldUpgradeService.ScaffoldUpgradeException failure = assertThrows(
                ScaffoldUpgradeService.ScaffoldUpgradeException.class, () -> service.apply(request(project)));
        assertTrue(failure.getMessage().startsWith("SCAFFOLD-CONFLICT|"));
        assertEquals(changed, Files.readString(application, StandardCharsets.UTF_8));
        assertFalse(Files.exists(project.resolve(".zero/scaffold/LATEST")));
    }

    @Test
    void unchangedProjectProducesAnEmptyPlanAndApplyIsIdempotent() throws Exception {
        Path project = generate("idempotent");
        ScaffoldUpgradeService service = new ScaffoldUpgradeService();

        ScaffoldUpgradeService.ScaffoldChangePlan plan = service.plan(request(project));

        assertFalse(plan.hasConflicts());
        assertTrue(plan.changes().isEmpty(), plan.summary());
        ScaffoldUpgradeService.ScaffoldTransaction transaction = service.apply(request(project));
        assertEquals("COMMITTED", transaction.state());
        assertTrue(Files.isRegularFile(transaction.directory().resolve("state")));
    }

    @Test
    void newlyRenderedFileIsAddedAndDoesNotBecomePermanentConflict() throws Exception {
        Path project = generate("new-rendered-file");
        ScaffoldCatalog catalog = ScaffoldCatalog.standard();
        ProjectScaffoldRequest expanded = new ProjectScaffoldRequest(
                "sample-game", "group.zn.sample.game", project, "0.1.0-SNAPSHOT", catalog.require("local"),
                Path.of("../templates"), "", List.of("net"), false);
        ScaffoldUpgradeService service = new ScaffoldUpgradeService();

        ScaffoldUpgradeService.ScaffoldChangePlan plan = service.plan(expanded);

        assertFalse(plan.hasConflicts(), plan.summary());
        assertTrue(plan.changes().stream().anyMatch(change ->
                change.status().equals("generator-added")
                        && change.path().endsWith("SampleGameApplicationServer.java")));
        service.apply(expanded);
        assertTrue(Files.isRegularFile(project.resolve(
                "src/main/java/group/zn/sample/game/SampleGameApplicationServer.java")));
        assertTrue(service.plan(expanded).changes().isEmpty());
        service.rollback(project);
        assertFalse(Files.exists(project.resolve(
                "src/main/java/group/zn/sample/game/SampleGameApplicationServer.java")));
        assertTrue(service.plan(request(project)).changes().isEmpty());
    }

    @Test
    void rejectsEmptyUnknownOrIncompleteOwnershipBeforeAdoption() throws Exception {
        Path project = generate("invalid");
        Path file = project.resolve(ScaffoldOwnershipManifest.PATH);
        String original = Files.readString(file);
        var service = new ScaffoldUpgradeService();
        for (String invalid : List.of(
                "{\"ownershipSchemaVersion\":1,\"files\":[\n]}",
                original.replace("\"ownershipSchemaVersion\": 1", "\"ownershipSchemaVersion\": 2"),
                original.replace("\"path\": \"pom.xml\"", "\"path\": \".zero/scaffold/LATEST\""),
                original.replace("\"path\": \"pom.xml\"", "\"path\": \"src//pom.xml\""),
                original.replace("\"files\": [", "\"files\": [\n    {\"owner\": \"user\"},"),
                original.replace("\"files\": [", "\"files\": [], \"files\": ["))) {
            Files.writeString(file, invalid);
            assertTrue(service.plan(request(project)).requiresMigration());
            assertThrows(ScaffoldUpgradeService.ScaffoldUpgradeException.class, () -> service.migrate(project));
            assertEquals(invalid, Files.readString(file));
        }
    }

    @Test
    void neverTakesOverAUserOwnedTemplatePath() throws Exception {
        Path project = generate("user-owned");
        Path file = project.resolve(ScaffoldOwnershipManifest.PATH);
        String changed = Files.readString(file).replace(
                "\"path\": \"pom.xml\", \"owner\": \"generated\"",
                "\"path\": \"pom.xml\", \"owner\": \"user\"");
        Files.writeString(file, changed);
        var service = new ScaffoldUpgradeService();
        assertEquals(List.of("pom.xml"), service.plan(request(project)).conflicts());
        assertThrows(ScaffoldUpgradeService.ScaffoldUpgradeException.class, () -> service.apply(request(project)));
        assertEquals(changed, Files.readString(file));
    }

    @Test
    void userExtensionKeepsItsOwnershipAndUncommittedEditsOnUpgrade() throws Exception {
        Path project = generate("user-extension");
        Path file = project.resolve(ScaffoldOwnershipManifest.PATH);
        var manifest = ScaffoldOwnershipManifest.read(project).orElseThrow();
        var entries = new java.util.ArrayList<>(manifest.files().values());
        var extension = new ScaffoldOwnershipManifest.OwnedFile(
                "Business.java", "user", "manual", ScaffoldOwnershipManifest.hashContent("// original"));
        entries.add(extension);
        Files.writeString(file, manifest.migrated(entries));
        Files.writeString(project.resolve("Business.java"), "// edited");

        var service = new ScaffoldUpgradeService();
        service.apply(request(project));
        assertEquals(extension, ScaffoldOwnershipManifest.read(project).orElseThrow().files().get("Business.java"));
        assertEquals("// edited", Files.readString(project.resolve("Business.java")));
        assertTrue(service.plan(request(project)).changes().isEmpty());
    }

    @Test
    void unknownFileWithIdenticalBytesStillBelongsToTheUser() throws Exception {
        Path project = generate("reserved");
        String path = "src/main/java/group/zn/sample/game/SampleGameApplicationServer.java";
        var expanded = new ProjectScaffoldRequest("sample-game", "group.zn.sample.game", project,
                "0.1.0-SNAPSHOT", ScaffoldCatalog.standard().require("local"),
                Path.of("../templates"), "", List.of("net"), false);
        var service = new ScaffoldUpgradeService();
        String planned = service.plan(expanded).rendered().get(path);
        Files.writeString(project.resolve(path), planned);
        assertEquals(List.of(path), service.plan(expanded).conflicts());
        assertThrows(ScaffoldUpgradeService.ScaffoldUpgradeException.class, () -> service.apply(expanded));
        assertEquals(planned, Files.readString(project.resolve(path)));
    }

    @Test
    void explicitMigrationUpgradesLegacyManifestWithoutChangingGeneratedFiles() throws Exception {
        Path project = generate("migration");
        Path manifest = project.resolve("zero-scaffold.json");
        String original = Files.readString(manifest, StandardCharsets.UTF_8);
        String legacy = original.replace("\"ownershipSchemaVersion\": 1,", "");
        Files.writeString(manifest, legacy, StandardCharsets.UTF_8);
        String application = Files.readString(
                project.resolve("src/main/java/group/zn/sample/game/SampleGameApplication.java"), StandardCharsets.UTF_8);

        ScaffoldUpgradeService service = new ScaffoldUpgradeService();
        try (var ignored = ScaffoldUpgradeService.acquireLock(project)) {
            ScaffoldUpgradeService.ScaffoldUpgradeException failure = assertThrows(
                    ScaffoldUpgradeService.ScaffoldUpgradeException.class, () -> service.migrate(project));
            assertEquals("SCAFFOLD-UPGRADE-LOCKED", failure.code());
            assertEquals(legacy, Files.readString(manifest, StandardCharsets.UTF_8));
        }
        String migrated = service.migrate(project);

        assertTrue(migrated.contains("\"ownershipSchemaVersion\": 1"));
        assertTrue(migrated.contains("\"catalogId\""));
        assertTrue(migrated.contains("\"projectName\": \"sample-game\""));
        assertFalse(service.plan(request(project)).requiresMigration());
        assertEquals(application, Files.readString(
                project.resolve("src/main/java/group/zn/sample/game/SampleGameApplication.java"), StandardCharsets.UTF_8));
    }

    @Test
    void rollbackRestoresPreviousBytesAndIsSafeToRepeat() throws Exception {
        Path project = generate("rollback");
        Path application = project.resolve(
                "src/main/java/group/zn/sample/game/SampleGameApplication.java");
        String before = Files.readString(application, StandardCharsets.UTF_8);
        ScaffoldUpgradeService service = new ScaffoldUpgradeService();
        ProjectScaffoldRequest upgraded = new ProjectScaffoldRequest("sample-game", "group.zn.sample.game", project,
                "0.1.0-next", ScaffoldCatalog.standard().require("local"), Path.of("../templates"), "", List.of(), false);

        ScaffoldUpgradeService.ScaffoldTransaction transaction = service.apply(upgraded);
        assertEquals("COMMITTED", transaction.state());
        String id = service.rollback(project);
        assertEquals(transaction.id(), id);
        assertEquals(before, Files.readString(application, StandardCharsets.UTF_8));
        assertEquals(id, service.rollback(project));
    }

    @Test
    void malformedOwnershipFieldsRequireMigration() {
        String content = "{\n  \"ownershipSchemaVersion\": 1,\n  \"files\": [\n"
                + "    {\"path\": \"src/App.java\", \"owner\": \"attacker\", \"template\": \"\", \"sha256\": \"bad\"}\n"
                + "  ]\n}\n";

        ScaffoldOwnershipManifest manifest = ScaffoldOwnershipManifest.parse(content);

        assertFalse(manifest.isUsable());
        assertTrue(manifest.migrationReason().isPresent());
        assertFalse(manifest.rejectedEntries().isEmpty());
    }

    @Test
    void missingGeneratedFileIsReportedAndBlocksApply() throws Exception {
        Path project = generate("missing-generated");
        Path application = project.resolve("src/main/java/group/zn/sample/game/SampleGameApplication.java");
        Files.delete(application);

        ScaffoldUpgradeService.ScaffoldChangePlan plan = new ScaffoldUpgradeService().plan(request(project));

        assertTrue(plan.changes().stream().anyMatch(change -> change.path().endsWith("SampleGameApplication.java")
                && change.status().equals("conflict")));
        assertTrue(plan.hasConflicts());
    }

    @Test
    void legacyManifestWithoutOwnershipBaselineRequiresMigration() throws Exception {
        Path project = generate("legacy");
        Files.writeString(project.resolve("zero-scaffold.json"),
                "{\n  \"schemaVersion\": 1,\n  \"project\": \"sample-game\"\n}\n", StandardCharsets.UTF_8);
        ScaffoldUpgradeService service = new ScaffoldUpgradeService();

        ScaffoldUpgradeService.ScaffoldChangePlan plan = service.plan(request(project));

        assertTrue(plan.requiresMigration());
        ScaffoldUpgradeService.ScaffoldUpgradeException failure = assertThrows(
                ScaffoldUpgradeService.ScaffoldUpgradeException.class, () -> service.apply(request(project)));
        assertTrue(failure.getMessage().startsWith("SCAFFOLD-MIGRATION-REQUIRED|"));
    }

    private Path generate(final String name) throws IOException {
        Path project = temporary.resolve(name);
        ScaffoldCatalog catalog = ScaffoldCatalog.standard();
        new ProjectScaffoldGenerator(catalog.capabilityModel()).generate(request(project));
        return project;
    }

    private ProjectScaffoldRequest request(final Path output) {
        ScaffoldCatalog catalog = ScaffoldCatalog.standard();
        return new ProjectScaffoldRequest("sample-game", "group.zn.sample.game", output,
                "0.1.0-SNAPSHOT", catalog.require("local"), Path.of("../templates"), "", List.of(), false);
    }
}
