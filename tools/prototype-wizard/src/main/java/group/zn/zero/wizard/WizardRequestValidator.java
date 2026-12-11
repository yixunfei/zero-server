package group.zn.zero.wizard;

import java.nio.file.Path;
import javax.lang.model.SourceVersion;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;

import static group.zn.zero.wizard.WizardModels.WizardRequest;

/** Validates the request boundary shared by CLI and REST callers. */
public final class WizardRequestValidator {
    private static final Set<String> TEMPLATES = Set.of(
            "local", "room", "scene-sync", "frame-sync", "npc-tick", "ranking-season", "world-shard", "runtime");
    private static final Set<String> TRANSPORTS = Set.of("none", "tcp", "udp", "websocket", "kcp");
    private static final Set<String> PROTOCOLS = Set.of("binary-dsl", "json", "protobuf");
    private static final Set<String> LOGINS = Set.of("local-demo", "token", "oauth", "anonymous");
    private static final Set<String> STORES = Set.of("none", "postgresql", "mongo", "redis");
    private static final Set<String> CACHES = Set.of("none", "local", "redis");
    private static final Set<String> ARCHITECTURES = Set.of("single", "center-logic", "cluster", "kubernetes");
    private static final Set<String> COMMUNICATION_GOVERNANCE = Set.of("none", "basic", "rpc", "cluster");
    private static final Set<String> CONFIGURATIONS = Set.of("file", "env", "remote");
    private static final Set<String> OBSERVABILITY = Set.of("basic", "production", "trace");
    private static final Set<String> GM = Set.of("none", "rest", "rpc");
    private static final Set<String> HOT_UPDATES = Set.of("none", "config", "config-watch", "config-cluster", "activity", "code");
    private static final Set<String> COMPONENTS = Set.of(
            "bootstrap", "actor", "event", "protocol", "rpc", "data", "cache", "log", "monitor",
            "discovery", "redis", "kafka", "nacos", "mongo", "postgresql", "net", "protocol-json",
            "custom-actor");

    private WizardRequestValidator() {
    }

    /** Returns all malformed request fields; an empty list means the request is structurally valid. */
    public static List<String> validate(final WizardRequest request, final Path repositoryRoot) {
        List<String> errors = new ArrayList<>();
        if (request == null) {
            return List.of("request body is required");
        }
        require(request.projectName(), "projectName", errors);
        if (request.projectName() != null && !request.projectName().matches("[A-Za-z0-9_.-]+")) {
            errors.add("projectName must contain only letters, digits, '.', '_' or '-'");
        }
        require(request.packageName(), "packageName", errors);
        if (request.packageName() != null) {
            if (!request.packageName().matches("[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z_][A-Za-z0-9_]*)+")) {
                errors.add("packageName must be a dotted Java package");
            } else if (java.util.Arrays.stream(request.packageName().split("\\."))
                    .anyMatch(SourceVersion::isKeyword)) {
                errors.add("packageName segments must not be Java keywords");
            }
        }
        choice(request.template(), "template", TEMPLATES, true, errors);
        choice(request.transport(), "transport", TRANSPORTS, false, errors);
        choice(request.applicationProtocol(), "applicationProtocol", PROTOCOLS, false, errors);
        choice(request.loginFlow(), "loginFlow", LOGINS, false, errors);
        choice(request.dataStore(), "dataStore", STORES, false, errors);
        choice(request.cache(), "cache", CACHES, false, errors);
        choice(request.architecture(), "architecture", ARCHITECTURES, false, errors);
        choice(request.communicationGovernance(), "communicationGovernance", COMMUNICATION_GOVERNANCE, false, errors);
        choice(request.configuration(), "configuration", CONFIGURATIONS, false, errors);
        choice(request.observability(), "observability", OBSERVABILITY, false, errors);
        choice(request.gm(), "gm", GM, false, errors);
        choice(request.hotUpdate(), "hotUpdate", HOT_UPDATES, false, errors);
        validateSourceId(request.sourceId(), errors);
        if (request.components() == null) {
            errors.add("components must be an array");
        } else {
            request.components().forEach(component -> {
                if (component == null || !COMPONENTS.contains(component)) {
                    errors.add("unknown component: " + component);
                }
            });
        }
        validateOutputDirectory(request.outputDir(), repositoryRoot, errors);
        return List.copyOf(errors);
    }

    private static void require(final String value, final String field, final List<String> errors) {
        if (value == null || value.isBlank()) {
            errors.add(field + " is required");
        }
    }

    private static void choice(final String value, final String field, final Set<String> allowed,
                               final boolean blankMeansDefault, final List<String> errors) {
        if ((value == null || value.isBlank()) && blankMeansDefault) {
            return;
        }
        if (value == null || value.isBlank() || !allowed.contains(value)) {
            errors.add(field + " must be one of " + String.join(",", allowed));
        }
    }

    private static void validateOutputDirectory(final String value, final Path repositoryRoot,
                                                final List<String> errors) {
        if (value == null || value.isBlank()) {
            errors.add("outputDir is required");
            return;
        }
        if (value.indexOf('\0') >= 0 || value.chars().anyMatch(Character::isISOControl)) {
            errors.add("outputDir contains a control character");
            return;
        }
        try {
            Path output = Path.of(value);
            Path normalized = (output.isAbsolute() ? output : repositoryRoot.resolve(output)).normalize();
            if (normalized.equals(repositoryRoot) || normalized.getParent() == null) {
                errors.add("outputDir must identify a child project directory");
            } else if (!output.isAbsolute() && !normalized.startsWith(repositoryRoot)) {
                errors.add("relative outputDir must stay within the repository root");
            }
        } catch (RuntimeException exception) {
            errors.add("outputDir is not a valid path");
        }
    }

    private static void validateSourceId(final String value, final List<String> errors) {
        if ("local".equals(value) || value != null
                && value.matches("github:[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+")) {
            return;
        }
        errors.add("sourceId must be local or a public GitHub owner/repository ID");
    }
}
