package group.zn.zero.wizard;

import org.junit.jupiter.api.Test;

import java.nio.file.Path;
import java.util.List;
import java.util.Set;

import static group.zn.zero.wizard.WizardModels.Status;
import static group.zn.zero.wizard.WizardModels.WizardRequest;
import static org.junit.jupiter.api.Assertions.*;

/** Verifies stable planning and explicit reporting of unavailable capabilities. */
class WizardEngineTest {
    private final WizardEngine engine = new WizardEngine(Path.of("."));

    @Test
    void localPlanIsGeneratable() {
        var plan = engine.plan(request("local", "none"));
        assertTrue(plan.generationAllowed());
        assertEquals(Status.PROTOTYPE, plan.status());
        assertTrue(plan.modules().contains("zero-player"));
    }

    @Test
    void websocketChoiceUsesGeneratedNetworkScaffold() {
        var plan = engine.plan(request("local", "websocket"));
        assertTrue(plan.generationAllowed());
        assertEquals(Status.PROTOTYPE, plan.status());
        assertTrue(plan.modules().contains("zero-net"));
        assertTrue(plan.warnings().stream().anyMatch(warning -> warning.contains("WebSocket")));
    }

    @Test
    void tcpChoiceUsesGeneratedNetworkScaffold() {
        var plan = engine.plan(request("local", "tcp"));
        assertTrue(plan.generationAllowed());
        assertTrue(plan.modules().contains("zero-net"));
        assertTrue(plan.command().contains("--transport tcp"));
    }

    @Test
    void jsonChoiceAddsAdapterAndKeepsGenerationAllowed() {
        var plan = engine.plan(new WizardRequest("demo", "group.example.demo", "local", "none", "json",
                "local-demo", "none", "none", "single", "none", "file", "basic", "none", "none",
                List.of(), "local", "target/demo", false));
        assertTrue(plan.generationAllowed());
        assertTrue(plan.modules().contains("zero-protocol-json"));
        assertTrue(plan.dependencies().contains("zero-protocol-json"));
        assertTrue(plan.command().contains("--components protocol-json"));
        assertTrue(plan.warnings().stream().anyMatch(warning -> warning.contains("JSON")));
    }

    @Test
    void selectedGovernanceModulesExposeImplementationDetails() {
        var plan = engine.plan(new WizardRequest("demo", "group.example.demo", "local", "tcp", "binary-dsl",
                "local-demo", "none", "none", "single", "rpc", "env", "production", "rest", "activity",
                List.of(), "local", "target/demo", false));

        assertTrue(plan.generationAllowed());
        assertTrue(plan.moduleDetails().stream().anyMatch(module -> module.id().equals("communication-governance")
                && module.detail().configuration().contains("RpcCallOptions.timeoutMillis")));
        assertTrue(plan.moduleDetails().stream().anyMatch(module -> module.id().equals("gm")
                && module.detail().dependencies().contains("zero-gm-rest")));
        assertTrue(plan.missingCapabilities().isEmpty());
        assertTrue(plan.externalServices().containsAll(List.of("PROMETHEUS", "GRAFANA")));
    }

    @Test
    void remoteConfigurationChoiceProducesAnAdapterContract() {
        var plan = engine.plan(new WizardRequest("demo", "group.example.demo", "local", "none", "binary-dsl",
                "local-demo", "none", "none", "single", "none", "remote", "basic", "none", "none",
                List.of(), "local", "target/demo", false));

        assertTrue(plan.generationAllowed());
        assertEquals(Status.LIMITED, plan.status());
        assertTrue(plan.warnings().stream().anyMatch(warning -> warning.contains("provider")));
        assertTrue(plan.missingCapabilities().isEmpty());
    }

    @Test
    void schemaSeparatesOperationalModules() {
        Set<String> ids = WizardSchema.questions().stream().map(question -> question.id()).collect(java.util.stream.Collectors.toSet());

        assertTrue(ids.containsAll(Set.of("communication-governance", "configuration", "observability", "gm", "hot-update")));
        assertFalse(WizardSchema.questions().stream().filter(question -> question.id().equals("observability"))
                .flatMap(question -> question.options().stream()).anyMatch(option -> option.id().equals("gm")));
    }

    @Test
    void hotReloadDraftUsesRuntimeDefaultsAndSeparateStrategies() {
        var hot = WizardSchema.questions().stream().filter(q -> q.id().equals("hot-update")).findFirst().orElseThrow();
        var manual = hot.options().stream().filter(o -> o.id().equals("config")).findFirst().orElseThrow();
        var watch = hot.options().stream().filter(o -> o.id().equals("config-watch")).findFirst().orElseThrow();
        assertTrue(manual.detail().configurationSpecs().stream().anyMatch(spec ->
                spec.key().equals("zero.config.hot-reload.watch-enabled") && spec.developmentValue().equals("false")));
        assertTrue(watch.detail().configurationSpecs().stream().anyMatch(spec ->
                spec.key().equals("zero.config.hot-reload.debounce-ms") && spec.defaultValue().equals("500")));
        assertTrue(hot.options().stream().filter(o -> Set.of("activity", "code", "config-cluster").contains(o.id()))
                .allMatch(o -> o.status() == Status.LIMITED));
        var activity = hot.options().stream().filter(o -> o.id().equals("activity")).findFirst().orElseThrow();
        assertTrue(activity.detail().configuration().contains("draft.hotUpdate.activityArtifact"));
        assertFalse(activity.detail().configuration().stream().anyMatch(key -> key.startsWith("zero.config.hot-reload.")));
    }

    @Test
    void selectedDatabaseDrivesScaffoldComponentsAndOnlyItsConfiguration() {
        var request = new WizardRequest("demo", "group.example.demo", "local", "none", "binary-dsl",
                "local-demo", "postgresql", "redis", "single", "none", "file", "basic", "none", "none",
                List.of(), "local", "target/demo", false);
        var plan = engine.plan(request);
        assertTrue(plan.generationAllowed());
        assertEquals(List.of("cache", "postgresql", "redis"), WizardEngine.resolvedComponents(request));
        assertTrue(plan.command().contains("--components cache,postgresql,redis"));
        assertTrue(plan.configuration().contains("zero.postgresql.url"));
        assertFalse(plan.configuration().stream().anyMatch(key -> key.contains("mongo") || key.contains("adapter.")));
        var storage = plan.moduleDetails().stream().filter(m -> m.id().equals("storage")).findFirst().orElseThrow();
        assertTrue(storage.detail().dependencySpecs().stream().anyMatch(dep ->
                dep.configurationKeys().contains("zero.postgresql.password")));
    }

    @Test
    void environmentConfigurationUsesExistingLoaderWithoutAnAssemblyGap() {
        var plan = engine.plan(new WizardRequest("demo", "group.example.demo", "local", "none", "binary-dsl",
                "local-demo", "none", "none", "single", "none", "env", "basic", "none", "none",
                List.of(), "local", "target/demo", false));
        assertTrue(plan.generationAllowed());
        assertTrue(plan.missingCapabilities().isEmpty());
        var config = plan.moduleDetails().stream().filter(m -> m.id().equals("configuration")).findFirst().orElseThrow();
        assertTrue(config.detail().implementation().contains("文件 > 系统属性 > 环境变量"));
        assertFalse(config.detail().configurationSpecs().stream().filter(s -> s.key().equals("zero.config.file"))
                .findFirst().orElseThrow().required());
    }

    @Test
    void planCommandPreservesTypedSelectionsAndVerificationSwitch() {
        var plan = engine.plan(new WizardRequest("demo", "group.example.demo", "local", "none", "binary-dsl",
                "local-demo", "none", "none", "single", "none", "env", "basic", "none", "none",
                List.of(), "local", "target/demo", false));

        assertTrue(plan.command().contains("--configuration env"));
        assertTrue(plan.command().contains("--architecture single"));
        assertTrue(plan.command().contains("--skipVerification"));
    }

    @Test
    void kubernetesArchitectureIsAllowedAndProducesDeploymentSelection() {
        var plan = engine.plan(new WizardRequest("demo", "group.example.demo", "local", "tcp", "binary-dsl",
                "local-demo", "none", "none", "kubernetes", "none", "file", "basic", "none", "none",
                List.of(), "local", "target/demo", false));
        assertTrue(plan.generationAllowed());
        assertEquals(Status.LIMITED, plan.status());
        assertTrue(plan.warnings().stream().anyMatch(warning -> warning.contains("chart")));
        assertTrue(plan.command().contains("--architecture kubernetes"));
        assertTrue(plan.command().contains("--components net"));
    }

    @Test
    void governanceConfigurationMatchesTheSelectedImplementation() {
        var governance = WizardSchema.questions().stream()
                .filter(question -> question.id().equals("communication-governance")).findFirst().orElseThrow();
        var rpc = governance.options().stream().filter(option -> option.id().equals("rpc")).findFirst().orElseThrow();
        var cluster = governance.options().stream().filter(option -> option.id().equals("cluster")).findFirst().orElseThrow();
        assertTrue(rpc.detail().configuration().contains("RpcCallOptions.timeoutMillis"));
        assertFalse(rpc.detail().configuration().stream().anyMatch(key -> key.startsWith("ProductionNetworkConfig.")));
        assertTrue(cluster.detail().dependencySpecs().stream().anyMatch(dependency ->
                dependency.id().equals("zero-discovery-nacos")
                        && dependency.configurationKeys().contains("zero.discovery.nacos.server-addr")));
        assertTrue(cluster.detail().configuration().contains("KafkaRpcSettings.consumerGroupId"));
    }

    private static WizardRequest request(final String template, final String transport) {
        return new WizardRequest("demo", "group.example.demo", template, transport, "binary-dsl",
                "local-demo", "none", "none", "single", "none", "file", "basic", "none", "none", List.of(), "local",
                "target/demo", false);
    }
}
