package group.zn.zero.wizard;

import java.util.List;
import java.util.Map;

/** Shared immutable contracts used by the CLI, REST API and Flutter client. */
public final class WizardModels {
    private WizardModels() {
    }

    /** Capability maturity shown to users. */
    public enum Status { IMPLEMENTED, LIMITED, PROTOTYPE, PLANNED, UNAVAILABLE }

    /** Supported component source kinds. */
    public enum SourceKind { LOCAL, GITHUB }

    /** A generated configuration input with environment and scope semantics. */
    public record ConfigurationSpec(String key, String label, String type, String defaultValue,
                                    boolean required, String scope, String developmentValue,
                                    String productionValue, boolean sensitive, String description) {
    }

    /** A runtime or build dependency and its related configuration inputs. */
    public record DependencySpec(String id, String label, String kind, boolean required,
                                 List<String> configurationKeys, String description) {
        public DependencySpec {
            configurationKeys = configurationKeys == null ? List.of() : List.copyOf(configurationKeys);
        }
    }

    /** One implementation range or strategy for a capability. */
    public record ImplementationVariant(String id, String label, String scope, String implementation,
                                        List<ConfigurationSpec> configuration, List<DependencySpec> dependencies,
                                        Status status, String gap) {
        public ImplementationVariant {
            configuration = configuration == null ? List.of() : List.copyOf(configuration);
            dependencies = dependencies == null ? List.of() : List.copyOf(dependencies);
        }
    }

    /** Implementation and operational detail shown for a module or option. */
    public record ImplementationDetail(String implementation, List<String> configuration,
                                       List<String> dependencies, List<String> externalServices,
                                       List<String> notes, List<ConfigurationSpec> configurationSpecs,
                                       List<DependencySpec> dependencySpecs,
                                       List<ImplementationVariant> variants) {
        public ImplementationDetail(final String implementation, final List<String> configuration,
                                    final List<String> dependencies, final List<String> externalServices,
                                    final List<String> notes) {
            this(implementation, configuration, dependencies, externalServices, notes,
                    List.of(), List.of(), List.of());
        }

        public ImplementationDetail {
            configuration = configuration == null ? List.of() : List.copyOf(configuration);
            dependencies = dependencies == null ? List.of() : List.copyOf(dependencies);
            externalServices = externalServices == null ? List.of() : List.copyOf(externalServices);
            notes = notes == null ? List.of() : List.copyOf(notes);
            configurationSpecs = configurationSpecs == null ? List.of() : List.copyOf(configurationSpecs);
            dependencySpecs = dependencySpecs == null ? List.of() : List.copyOf(dependencySpecs);
            variants = variants == null ? List.of() : List.copyOf(variants);
        }
    }

    /** A wizard choice definition. */
    public record Option(String id, String label, String description, Status status, String gap,
                         ImplementationDetail detail, List<String> values) {
        public Option {
            detail = detail == null ? new ImplementationDetail("", List.of(), List.of(), List.of(), List.of()) : detail;
            values = List.copyOf(values);
        }
    }

    /** A question displayed by all clients. */
    public record Question(String id, String label, String description, boolean required,
                           String dependsOn, String module, ImplementationDetail detail,
                           List<Option> options) {
        public Question {
            module = module == null || module.isBlank() ? id : module;
            detail = detail == null ? new ImplementationDetail("", List.of(), List.of(), List.of(), List.of()) : detail;
            options = List.copyOf(options);
        }
    }

    /** A source registered with the wizard. */
    public record ComponentSource(String id, SourceKind kind, String location, String revision,
                                  String digest, String status, String message) {
    }

    /** User choices submitted by a client. */
    public record WizardRequest(String projectName, String packageName, String template,
                                String transport, String applicationProtocol, String loginFlow,
                                String dataStore, String cache, String architecture,
                                String communicationGovernance, String configuration,
                                String observability, String gm, String hotUpdate,
                                List<String> components, String sourceId, String outputDir,
                                boolean runVerification) {
        public WizardRequest {
            components = components == null ? List.of() : List.copyOf(components);
        }
    }

    /** Resolved plan shown before generation. */
    public record WizardPlan(WizardRequest request, String template, List<String> modules,
                             List<String> dependencies, List<String> configuration,
                             List<String> externalServices, List<String> gaps,
                             List<String> warnings, List<PlanModule> moduleDetails,
                             List<MissingCapability> missingCapabilities,
                             Status status, boolean generationAllowed, String command) {
        public WizardPlan {
            modules = List.copyOf(modules);
            dependencies = List.copyOf(dependencies);
            configuration = List.copyOf(configuration);
            externalServices = List.copyOf(externalServices);
            gaps = List.copyOf(gaps);
            warnings = List.copyOf(warnings);
            moduleDetails = moduleDetails == null ? List.of() : List.copyOf(moduleDetails);
            missingCapabilities = missingCapabilities == null ? List.of() : List.copyOf(missingCapabilities);
        }
    }

    /** A missing framework capability summarized for implementation planning. */
    public record MissingCapability(String module, String capability, Status status, String scope,
                                    String reason, List<String> suggestedModules) {
        public MissingCapability {
            suggestedModules = suggestedModules == null ? List.of() : List.copyOf(suggestedModules);
        }
    }

    /** Resolved detail for one selected wizard capability. */
    public record PlanModule(String id, String label, String selection, Status status,
                             ImplementationDetail detail, List<String> gaps, List<String> warnings) {
        public PlanModule {
            detail = detail == null ? new ImplementationDetail("", List.of(), List.of(), List.of(), List.of()) : detail;
            gaps = gaps == null ? List.of() : List.copyOf(gaps);
            warnings = warnings == null ? List.of() : List.copyOf(warnings);
        }
    }

    /** A generated or running task snapshot. */
    public record TaskSnapshot(String id, String state, int progress, String message,
                               String outputDir, String result, List<String> logs) {
        public TaskSnapshot {
            logs = List.copyOf(logs);
        }
    }

    /** JSON envelope used by API errors. */
    public record ErrorBody(String code, String message, Map<String, String> details) {
    }
}
