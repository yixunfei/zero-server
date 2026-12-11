package group.zn.zero.wizard;

import org.junit.jupiter.api.Test;

import java.nio.file.Path;
import java.util.List;

import static group.zn.zero.wizard.WizardModels.WizardRequest;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Verifies the shared request contract used by CLI, plan and generation. */
class WizardRequestValidatorTest {
    private final Path root = Path.of(".").toAbsolutePath().normalize();

    @Test
    void acceptsTheDocumentedLocalRequest() {
        assertTrue(WizardRequestValidator.validate(request(), root).isEmpty());
    }

    @Test
    void reportsRequiredFieldsInvalidChoicesComponentsAndPath() {
        WizardRequest request = new WizardRequest("bad name", "not-a-package", "unsupported", "alien",
                "binary-dsl", "local-demo", "none", "none", "single", "none", "file", "basic", "none", "none",
                List.of("unknown"), "local", ".", false);

        List<String> errors = WizardRequestValidator.validate(request, root);

        assertFalse(errors.isEmpty());
        assertTrue(errors.stream().anyMatch(error -> error.startsWith("projectName")));
        assertTrue(errors.stream().anyMatch(error -> error.startsWith("packageName")));
        assertTrue(errors.stream().anyMatch(error -> error.startsWith("transport")));
        assertTrue(errors.stream().anyMatch(error -> error.startsWith("unknown component")));
        assertTrue(errors.stream().anyMatch(error -> error.startsWith("outputDir")));
    }

    @Test
    void nullRequestProducesAValidationError() {
        assertTrue(WizardRequestValidator.validate(null, root).contains("request body is required"));
    }

    @Test
    void relativeOutputDirectoryCannotEscapeTheRepositoryRoot() {
        WizardRequest request = new WizardRequest("demo", "group.example.demo", "local", "none", "binary-dsl",
                "local-demo", "none", "none", "single", "none", "file", "basic", "none", "none", List.of(), "local", "../outside", false);

        assertTrue(WizardRequestValidator.validate(request, root).stream()
                .anyMatch(error -> error.contains("stay within the repository root")));
    }

    @Test
    void packageSegmentsCannotUseJavaKeywords() {
        WizardRequest request = new WizardRequest("demo", "group.example.final", "local", "none", "binary-dsl",
                "local-demo", "none", "none", "single", "none", "file", "basic", "none", "none", List.of(), "local", "target/demo", false);

        assertTrue(WizardRequestValidator.validate(request, root).stream()
                .anyMatch(error -> error.contains("must not be Java keywords")));
    }

    @Test
    void acceptsTheStableIdReturnedByPublicGithubCatalogInspection() {
        WizardRequest request = new WizardRequest("demo", "group.example.demo", "local", "none", "binary-dsl",
                "local-demo", "none", "none", "single", "none", "file", "basic", "none", "none", List.of(), "github:owner/repo",
                "target/demo", false);

        assertTrue(WizardRequestValidator.validate(request, root).isEmpty());
    }

    @Test
    void rejectsTheRemovedMixedObservabilityValues() {
        WizardRequest request = new WizardRequest("demo", "group.example.demo", "local", "none", "binary-dsl",
                "local-demo", "none", "none", "single", "none", "file", "gm", "none", "none",
                List.of(), "local", "target/demo", false);

        assertTrue(WizardRequestValidator.validate(request, root).stream()
                .anyMatch(error -> error.startsWith("observability must be one of")));
    }

    private static WizardRequest request() {
        return new WizardRequest("demo", "group.example.demo", "local", "none", "binary-dsl",
                "local-demo", "none", "none", "single", "none", "file", "basic", "none", "none", List.of(), "local", "target/demo", false);
    }
}
