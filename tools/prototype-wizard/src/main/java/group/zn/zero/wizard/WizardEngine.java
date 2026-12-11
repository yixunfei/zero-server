package group.zn.zero.wizard;

import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Set;

import static group.zn.zero.wizard.WizardModels.Status;
import static group.zn.zero.wizard.WizardModels.MissingCapability;
import static group.zn.zero.wizard.WizardModels.Option;
import static group.zn.zero.wizard.WizardModels.PlanModule;
import static group.zn.zero.wizard.WizardModels.Question;
import static group.zn.zero.wizard.WizardModels.WizardPlan;
import static group.zn.zero.wizard.WizardModels.WizardRequest;

/** Resolves user choices into a deterministic plan without writing files. */
public final class WizardEngine {
    private static final Set<String> TEMPLATES = Set.of(
            "local", "room", "scene-sync", "frame-sync", "npc-tick", "ranking-season", "world-shard", "runtime");
    private static final Set<String> COMPONENTS = Set.of(
            "bootstrap", "actor", "event", "protocol", "rpc", "data", "cache", "log", "monitor",
            "discovery", "redis", "kafka", "nacos", "mongo", "postgresql", "net", "protocol-json",
            "custom-actor");
    private final Path repositoryRoot;

    /** Creates an engine backed by a zeroServer checkout. */
    public WizardEngine(final Path repositoryRoot) {
        this.repositoryRoot = repositoryRoot.toAbsolutePath().normalize();
    }

    /** Builds a stable plan from a request. */
    public WizardPlan plan(final WizardRequest request) {
        List<String> gaps = new ArrayList<>();
        List<String> warnings = new ArrayList<>();
        List<String> modules = new ArrayList<>();
        List<String> dependencies = new ArrayList<>();
        List<String> configuration = new ArrayList<>();
        List<String> external = new ArrayList<>();
        String template = request == null ? "local" : normalizedTemplate(request.template());
        gaps.addAll(WizardRequestValidator.validate(request, repositoryRoot));
        if (request == null) {
            return new WizardPlan(null, template, List.of(), List.of(), List.of(), List.of(),
                    gaps.stream().distinct().toList(), List.of(), List.of(), List.of(), Status.UNAVAILABLE, false, "");
        }
        validateBasic(request, template, gaps);
        modules.addAll(templateModules(template));
        dependencies.addAll(templateDependencies(template));
        List<String> resolvedComponents = resolvedComponents(request);
        addComponentDependencies(resolvedComponents, modules, dependencies, external);
        List<String> unknown = request.components().stream().filter(id -> !COMPONENTS.contains(id)).toList();
        unknown.forEach(id -> gaps.add("unknown component: " + id));
        if ("websocket".equals(request.transport())) {
            warnings.add("WebSocket 已接入生成的二进制帧入口；认证、TLS、容量和业务 handler 策略仍需应用验证");
        }
        warnings.add(request.runVerification()
                ? "generation will run the local scaffold verification command"
                : "generation verification is disabled; the result will not be tested or run");
        List<PlanModule> moduleDetails = selectedModuleDetails(request);
        moduleDetails.forEach(module -> {
            gaps.addAll(module.gaps());
            warnings.addAll(module.warnings());
            List<String> artifacts = module.detail().dependencies().stream()
                    .filter(WizardEngine::isMavenArtifact).toList();
            modules.addAll(artifacts);
            dependencies.addAll(artifacts);
            external.addAll(module.detail().externalServices());
        });
        List<MissingCapability> missingCapabilities = new ArrayList<>(missingCapabilities(moduleDetails));
        addAssemblyGaps(request, moduleDetails, missingCapabilities);
        missingCapabilities.forEach(item -> gaps.add(item.reason()));
        configuration.addAll(moduleDetails.stream().flatMap(module -> module.detail().configurationSpecs().stream())
                .map(spec -> spec.key()).distinct().toList());
        warnings.add("配置为按需草案；生产占位值、API 参数与部署草案需应用显式绑定，不会自动注入运行时");
        Status status = gaps.isEmpty() ? (external.isEmpty() ? Status.PROTOTYPE : Status.LIMITED) : Status.UNAVAILABLE;
        boolean allowed = gaps.isEmpty() && TEMPLATES.contains(template);
        String command = "java scripts/RunLocalPrototype.java --template " + template
                + " --projectName " + request.projectName() + " --packageName " + request.packageName()
                + " --outputDir " + request.outputDir()
                + " --transport " + request.transport()
                + " --protocol " + request.applicationProtocol()
                + " --login " + request.loginFlow()
                + " --governance " + request.communicationGovernance()
                + " --gm " + request.gm()
                + " --hotupdate " + request.hotUpdate()
                + " --configuration " + request.configuration()
                + " --observability " + request.observability()
                + " --architecture " + request.architecture();
        if (!resolvedComponents.isEmpty()) command += " --components " + String.join(",", resolvedComponents);
        if (!request.runVerification()) command += " --skipVerification";
        return new WizardPlan(request, template, modules.stream().distinct().sorted().toList(),
                dependencies.stream().distinct().sorted().toList(), configuration.stream().distinct().sorted().toList(),
                external.stream().distinct().sorted().toList(), gaps.stream().distinct().toList(), warnings,
                moduleDetails, missingCapabilities, status, allowed, command);
    }

    private static List<MissingCapability> missingCapabilities(final List<PlanModule> modules) {
        return modules.stream().filter(module -> !module.gaps().isEmpty())
                .flatMap(module -> module.gaps().stream().map(gap -> new MissingCapability(
                        module.id(), module.selection(), module.status(),
                        module.detail().variants().isEmpty() ? "selected" : module.detail().variants().stream()
                                .map(variant -> variant.scope()).distinct().sorted().collect(java.util.stream.Collectors.joining(", ")),
                        gap, module.detail().dependencies())))
                .toList();
    }

    /** Resolves supported scaffold components; returns an immutable ordered list without changing the request. */
    public static List<String> resolvedComponents(final WizardRequest request) {
        List<String> result = new ArrayList<>(request.components());
        if (request.dataStore() != null && !"none".equals(request.dataStore())) result.add(request.dataStore());
        if (request.cache() != null && !"none".equals(request.cache())) result.add("cache");
        if ("redis".equals(request.cache())) result.add("redis");
        if (request.transport() != null && !"none".equals(request.transport())) result.add("net");
        if ("json".equals(request.applicationProtocol())) result.add("protocol-json");
        if ("protobuf".equals(request.applicationProtocol())) result.add("protocol");
        if ("basic".equals(request.communicationGovernance())) result.add("net");
        if ("production".equals(request.observability()) || "trace".equals(request.observability())) {
            result.addAll(List.of("log", "monitor"));
        }
        return result.stream().distinct().sorted().toList();
    }

    private static void addAssemblyGaps(final WizardRequest request, final List<PlanModule> modules,
                                        final List<MissingCapability> missing) {
        Set<String> supported = Set.of("scenario", "protocol", "storage", "cache", "configuration", "observability");
        for (PlanModule module : modules) {
            boolean baseline = switch (module.id()) {
                case "transport" -> "none".equals(request.transport())
                        || (Set.of("tcp", "udp", "websocket", "kcp").contains(request.transport()))
                        && "local".equals(request.template());
                case "login" -> Set.of("local-demo", "token", "oauth", "anonymous").contains(request.loginFlow());
                case "architecture" -> Set.of("single", "center-logic", "cluster").contains(request.architecture())
                        || "kubernetes".equals(request.architecture()) && "local".equals(request.template())
                        && Set.of("tcp", "websocket").contains(request.transport());
                case "communication-governance", "gm", "hot-update" -> true;
                default -> supported.contains(module.id());
            };
            if (module.id().equals("observability")) baseline = true;
            if (module.id().equals("protocol") && Set.of("json", "protobuf").contains(request.applicationProtocol())
                    && !"local".equals(request.template())) baseline = false;
            if (module.id().equals("architecture") && "kubernetes".equals(request.architecture()) && !baseline) {
                missing.add(new MissingCapability(module.id(), module.selection(), Status.UNAVAILABLE,
                        "生成工程", "Kubernetes chart 需要 local 模板和可验证的 TCP/WebSocket 监听；当前 transport/template 组合不提供可探测的容器服务",
                        List.of("zero-codegen", "zero-net", "zero-runtime-net")));
            }
            if (!baseline && module.gaps().isEmpty()) missing.add(new MissingCapability(module.id(),
                    module.selection() + "：生成器装配", Status.UNAVAILABLE, "生成工程",
                    module.label() + "没有可验证的生成入口，禁止静默忽略",
                    List.of("zero-codegen", String.join(", ", module.detail().dependencies().stream()
                            .filter(WizardEngine::isMavenArtifact).toList()))));
        }
    }

    private static boolean isMavenArtifact(final String value) {
        return value != null && value.matches("zero-[a-z0-9]+(?:-[a-z0-9]+)*");
    }

    private static List<PlanModule> selectedModuleDetails(final WizardRequest request) {
        List<PlanModule> result = new ArrayList<>();
        for (Question question : WizardSchema.questions()) {
            String selection = selection(question.id(), request);
            if (selection == null || question.options().isEmpty()) continue;
            Option option = question.options().stream().filter(item -> item.id().equals(selection)).findFirst().orElse(null);
            if (option == null) continue;
            List<String> moduleGaps = option.status() == Status.PLANNED || option.status() == Status.UNAVAILABLE
                    ? List.of(option.gap().isBlank() ? option.label() + " is not implemented" : option.gap()) : List.of();
            List<String> moduleWarnings = option.status() == Status.LIMITED || option.status() == Status.PROTOTYPE
                    ? (option.gap().isBlank() ? List.of() : List.of(option.gap())) : List.of();
            result.add(new PlanModule(question.id(), question.label(), option.label(), option.status(),
                    option.detail(), moduleGaps, moduleWarnings));
        }
        return result;
    }

    private static String selection(final String questionId, final WizardRequest request) {
        return switch (questionId) {
            case "scenario" -> request.template();
            case "transport" -> request.transport();
            case "protocol" -> request.applicationProtocol();
            case "login" -> request.loginFlow();
            case "storage" -> request.dataStore();
            case "cache" -> request.cache();
            case "architecture" -> request.architecture();
            case "communication-governance" -> request.communicationGovernance();
            case "configuration" -> request.configuration();
            case "observability" -> request.observability();
            case "gm" -> request.gm();
            case "hot-update" -> request.hotUpdate();
            default -> null;
        };
    }

    private static void validateBasic(final WizardRequest request, final String template, final List<String> gaps) {
        if (request.projectName() == null || !request.projectName().matches("[A-Za-z0-9_.-]+")) {
            gaps.add("projectName must contain only letters, digits, '.', '_' or '-'");
        }
        if (request.packageName() == null || !request.packageName().matches("[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z_][A-Za-z0-9_]*)+")) {
            gaps.add("packageName must be a dotted Java package");
        }
        if (!TEMPLATES.contains(template)) gaps.add("unknown template: " + template);
    }

    private static String normalizedTemplate(final String template) {
        return template == null || template.isBlank() ? "local" : template.toLowerCase(Locale.ROOT);
    }

    private static void addComponentDependencies(final List<String> selected, final List<String> modules,
                                                  final List<String> dependencies, final List<String> external) {
        for (String component : selected) {
            switch (component) {
                case "event" -> add(modules, "zero-event");
                case "actor" -> add(modules, "zero-actor");
                case "protocol" -> add(modules, "zero-protocol");
                case "protocol-json" -> {
                    add(modules, "zero-protocol-json");
                    add(dependencies, "zero-protocol-json");
                }
                case "rpc" -> add(modules, "zero-rpc");
                case "data" -> add(modules, "zero-data");
                case "cache" -> add(modules, "zero-cache");
                case "log" -> add(modules, "zero-log");
                case "monitor" -> add(modules, "zero-monitor");
                case "discovery" -> add(modules, "zero-discovery");
                case "redis", "mongo", "postgresql" -> {
                    add(modules, "zero-data-" + component);
                    external.add(component.toUpperCase(Locale.ROOT));
                }
                case "kafka" -> {
                    add(modules, "zero-rpc-kafka"); external.add("KAFKA");
                }
                case "nacos" -> {
                    add(modules, "zero-discovery-nacos"); external.add("NACOS");
                }
                case "net" -> {
                    add(modules, "zero-net");
                    add(dependencies, "zero-net");
                }
                case "bootstrap", "custom-actor" -> { }
                default -> { }
            }
        }
        if (selected.contains("kafka") && selected.contains("rpc")) dependencies.add("zero-rpc-kafka");
        if (selected.contains("nacos") && selected.contains("discovery")) dependencies.add("zero-discovery-nacos");
    }

    private static List<String> templateModules(final String template) {
        return switch (template) {
            case "runtime" -> new ArrayList<>(List.of("zero-core", "zero-runtime", "zero-runtime-bootstrap"));
            case "local" -> new ArrayList<>(List.of("zero-core", "zero-runtime", "zero-runtime-bootstrap", "zero-event", "zero-actor", "zero-protocol", "zero-player", "zero-scene", "zero-log", "zero-monitor"));
            case "room" -> new ArrayList<>(List.of("zero-core", "zero-runtime", "zero-runtime-bootstrap", "zero-event", "zero-actor", "zero-protocol", "zero-room", "zero-log", "zero-monitor"));
            case "scene-sync" -> new ArrayList<>(List.of("zero-core", "zero-runtime", "zero-runtime-bootstrap", "zero-event", "zero-actor", "zero-protocol", "zero-scene", "zero-aoi", "zero-state-sync", "zero-log", "zero-monitor"));
            case "frame-sync" -> new ArrayList<>(List.of("zero-core", "zero-runtime", "zero-runtime-bootstrap", "zero-event", "zero-actor", "zero-protocol", "zero-frame-sync", "zero-log", "zero-monitor"));
            case "npc-tick" -> new ArrayList<>(List.of("zero-core", "zero-runtime", "zero-runtime-bootstrap", "zero-event", "zero-actor", "zero-protocol", "zero-npc", "zero-log", "zero-monitor"));
            case "ranking-season" -> new ArrayList<>(List.of("zero-core", "zero-runtime", "zero-runtime-bootstrap", "zero-event", "zero-actor", "zero-protocol", "zero-ranking", "zero-log", "zero-monitor"));
            case "world-shard" -> new ArrayList<>(List.of("zero-core", "zero-runtime", "zero-runtime-bootstrap", "zero-event", "zero-actor", "zero-protocol", "zero-world", "zero-ownership", "zero-log", "zero-monitor"));
            default -> new ArrayList<>();
        };
    }

    private static List<String> templateDependencies(final String template) {
        return template.equals("runtime") ? List.of("zero-runtime-bootstrap") : List.of("zero-codegen");
    }

    private static void add(final List<String> values, final String value) {
        if (!values.contains(value)) values.add(value);
    }

}
