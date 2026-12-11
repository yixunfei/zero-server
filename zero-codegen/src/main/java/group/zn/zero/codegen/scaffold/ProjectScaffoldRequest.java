package group.zn.zero.codegen.scaffold;

import java.nio.file.Path;
import java.util.List;
import java.util.Objects;

/** 生成一个本地游戏项目所需的显式输入。 */
public record ProjectScaffoldRequest(
        String projectName,
        String packageName,
        Path outputDirectory,
        String zeroVersion,
        ScaffoldTemplate template,
        Path templateRoot,
        String selectedFromKeywords,
        List<String> components,
        boolean force,
        ScaffoldSelections selections) {

    /** Backward-compatible request constructor for direct codegen clients. */
    public ProjectScaffoldRequest(
            final String projectName,
            final String packageName,
            final Path outputDirectory,
            final String zeroVersion,
            final ScaffoldTemplate template,
            final Path templateRoot,
            final String selectedFromKeywords,
            final List<String> components,
            final boolean force) {
        this(projectName, packageName, outputDirectory, zeroVersion, template, templateRoot,
                selectedFromKeywords, components, force, ScaffoldSelections.defaults());
    }

    public ProjectScaffoldRequest {
        projectName = requireText(projectName, "projectName");
        packageName = requireText(packageName, "packageName");
        outputDirectory = Objects.requireNonNull(outputDirectory, "outputDirectory").toAbsolutePath().normalize();
        zeroVersion = requireText(zeroVersion, "zeroVersion");
        if (!zeroVersion.matches("[A-Za-z0-9][A-Za-z0-9_.-]*") || zeroVersion.contains("__")) {
            throw new IllegalArgumentException("zeroVersion must be a literal Maven version without placeholders");
        }
        template = Objects.requireNonNull(template, "template");
        templateRoot = Objects.requireNonNull(templateRoot, "templateRoot").toAbsolutePath().normalize();
        selectedFromKeywords = Objects.requireNonNull(selectedFromKeywords, "selectedFromKeywords").trim();
        components = List.copyOf(Objects.requireNonNull(components, "components"));
        selections = Objects.requireNonNull(selections, "selections");
        if (!projectName.matches("[A-Za-z0-9_.-]+")) {
            throw new IllegalArgumentException("projectName contains unsupported characters");
        }
        if (!packageName.matches("[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z_][A-Za-z0-9_]*)+")) {
            throw new IllegalArgumentException("packageName must be a valid dotted Java package");
        }
        ScaffoldJavaNames.applicationClass(projectName);
        ScaffoldJavaNames.validatePackage(packageName);
    }

    private static String requireText(final String value, final String label) {
        String checked = Objects.requireNonNull(value, label).trim();
        if (checked.isEmpty()) {
            throw new IllegalArgumentException(label + " must not be blank");
        }
        return checked;
    }
}
