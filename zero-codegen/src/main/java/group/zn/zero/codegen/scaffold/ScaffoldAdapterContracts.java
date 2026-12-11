package group.zn.zero.codegen.scaffold;

import java.util.ArrayList;
import java.util.List;
import java.util.Objects;

/** Renders selected framework choices as explicit, locally verifiable adapter contracts. */
final class ScaffoldAdapterContracts {

    private ScaffoldAdapterContracts() {
    }

    static List<Requirement> selected(final ScaffoldSelections selections) {
        Objects.requireNonNull(selections, "selections");
        List<Requirement> result = new ArrayList<>();
        addTransport(result, selections.transport());
        addProtocol(result, selections.protocol());
        addLogin(result, selections.login());
        addGovernance(result, selections.governance());
        addArchitecture(result, selections.architecture());
        addConfiguration(result, selections.configuration());
        addObservability(result, selections.observability());
        addGm(result, selections.gm());
        addHotUpdate(result, selections.hotUpdate());
        return List.copyOf(result);
    }

    static String javaSource(final String packageName, final ScaffoldSelections selections) {
        StringBuilder source = new StringBuilder("package ").append(packageName).append(";\n\n")
                .append("import java.util.List;\n\n")
                .append("/** Typed adapter requirements derived from the wizard selection snapshot. */\n")
                .append("public final class WizardAdapterRequirements {\n")
                .append("    private WizardAdapterRequirements() { }\n\n")
                .append("    /** Returns immutable, ordered requirements; no provider is created or connected. */\n")
                .append("    public static List<Requirement> selected() {\n        return List.of(\n");
        List<Requirement> requirements = selected(selections);
        for (int index = 0; index < requirements.size(); index++) {
            Requirement item = requirements.get(index);
            source.append("                new Requirement(")
                    .append(javaString(item.question())).append(", ")
                    .append(javaString(item.selection())).append(", ")
                    .append(javaString(item.frameworkPort())).append(", ")
                    .append(stringList(item.modules())).append(", ")
                    .append(item.externalServiceRequired()).append(", ")
                    .append(javaString(item.localVerification())).append(')')
                    .append(index + 1 == requirements.size() ? "\n" : ",\n");
        }
        return source.append("        );\n    }\n\n")
                .append("    /** Creates a contract-checked adapter lifecycle from explicit app bindings. */\n")
                .append("    public static BindingSet bind(final java.util.Map<String, Adapter> adapters) {\n")
                .append("        java.util.Objects.requireNonNull(adapters, \"adapters\");\n")
                .append("        var remaining = new java.util.LinkedHashMap<>(adapters);\n")
                .append("        var allowed = selected().stream().map(item -> item.question() + \"=\" + item.selection()).collect(java.util.stream.Collectors.toSet());\n")
                .append("        if (!allowed.containsAll(remaining.keySet())) throw new IllegalArgumentException(\"unexpected wizard adapters\");\n")
                .append("        var bindings = new java.util.ArrayList<Binding>();\n")
                .append("        for (Requirement requirement : selected()) {\n")
                .append("            String key = requirement.question() + \"=\" + requirement.selection();\n")
                .append("            Adapter adapter = remaining.remove(key);\n")
                .append("            if (adapter == null) throw new IllegalStateException(\"missing wizard adapter: \" + key);\n")
                .append("            bindings.add(new Binding(requirement, adapter));\n")
                .append("        }\n")
                .append("        if (!remaining.isEmpty()) throw new IllegalArgumentException(\"unexpected wizard adapters: \" + remaining.keySet());\n")
                .append("        return new BindingSet(bindings);\n")
                .append("    }\n\n")
                .append("    /** Immutable description of one application-owned adapter binding. */\n")
                .append("    public record Requirement(String question, String selection, String frameworkPort,\n")
                .append("            List<String> modules, boolean externalServiceRequired, String localVerification) {\n")
                .append("        public Requirement { modules = List.copyOf(modules); }\n")
                .append("    }\n\n")
                .append("    /** Application-owned adapter lifecycle; startup and shutdown are called by the binding set. */\n")
                .append("    public interface Adapter extends AutoCloseable {\n")
                .append("        void start() throws Exception;\n")
                .append("        @Override void close() throws Exception;\n")
                .append("    }\n\n")
                .append("    /** Starts selected adapters in order and compensates in reverse order. */\n")
                .append("    public static final class BindingSet implements AutoCloseable {\n")
                .append("        private final List<Binding> bindings;\n")
                .append("        private int attempted;\n")
                .append("        private boolean started;\n")
                .append("        private boolean closed;\n")
                .append("        private BindingSet(final List<Binding> bindings) { this.bindings = List.copyOf(bindings); }\n")
                .append("        public synchronized void start() throws Exception {\n")
                .append("            if (closed || started) throw new IllegalStateException(\"adapter lifecycle is single-use\");\n")
                .append("            started = true;\n")
                .append("            try { while (attempted < bindings.size()) bindings.get(attempted++).adapter().start(); }\n")
                .append("            catch (Exception | Error failure) { closed = true; closeAttempted(failure); throw failure; }\n")
                .append("        }\n")
                .append("        @Override public synchronized void close() throws Exception {\n")
                .append("            if (closed) return; closed = true; Exception failure = closeAttempted(null);\n")
                .append("            if (failure != null) throw failure;\n")
                .append("        }\n")
                .append("        private Exception closeAttempted(final Throwable original) {\n")
                .append("            Exception failure = null;\n")
                .append("            while (attempted > 0) { try { bindings.get(--attempted).adapter().close(); }\n")
                .append("                catch (Exception cleanup) { if (original != null) original.addSuppressed(cleanup);\n")
                .append("                    else if (failure == null) failure = cleanup; else failure.addSuppressed(cleanup); } }\n")
                .append("            return failure;\n")
                .append("        }\n")
                .append("    }\n\n")
                .append("    private record Binding(Requirement requirement, Adapter adapter) { }\n")
                .append("}\n").toString();
    }

    static String testSource(final String packageName, final ScaffoldSelections selections) {
        List<String> expected = selected(selections).stream()
                .map(item -> item.question() + "=" + item.selection()).toList();
        String expectedList = "java.util.Set.of(" + expected.stream().map(ScaffoldAdapterContracts::javaString)
                .collect(java.util.stream.Collectors.joining(", ")) + ")";
        return "package " + packageName + ";\n\n"
                + "import static org.junit.jupiter.api.Assertions.assertEquals;\n"
                + "import static org.junit.jupiter.api.Assertions.assertThrows;\n"
                + "import java.util.Set;\n"
                + "import java.util.ArrayList;\n"
                + "import java.util.LinkedHashMap;\n"
                + "import java.util.stream.Collectors;\n"
                + "import org.junit.jupiter.api.Test;\n\n"
                + "/** Verifies generated adapter requirements without connecting providers. */\n"
                + "class WizardAdapterRequirementsTest {\n"
                + "    @Test\n"
                + "    void selectionSnapshotMatchesDeclaredPorts() {\n"
                + "        assertEquals(" + expectedList + ", WizardAdapterRequirements.selected().stream()\n"
                + "                .map(item -> item.question() + \"=\" + item.selection()).collect(Collectors.toSet()));\n"
                + "    }\n\n"
                + "    @Test\n"
                + "    void selectedPortsFailClosedUntilBound() {\n"
                + "        if (WizardAdapterRequirements.selected().isEmpty()) {\n"
                + "            try (var bindings = WizardAdapterRequirements.bind(java.util.Map.of())) { assertEquals(0, WizardAdapterRequirements.selected().size()); }\n"
                + "            catch (Exception failure) { throw new AssertionError(failure); }\n"
                + "        } else { assertThrows(IllegalStateException.class, () -> WizardAdapterRequirements.bind(java.util.Map.of())); }\n"
                + "    }\n"
                + "\n"
                + "    @Test\n"
                + "    void applicationAdaptersStartAndCloseInOrder() throws Exception {\n"
                + "        var calls = new ArrayList<String>();\n"
                + "        var adapters = new LinkedHashMap<String, WizardAdapterRequirements.Adapter>();\n"
                + "        for (var requirement : WizardAdapterRequirements.selected()) {\n"
                + "            String key = requirement.question() + \"=\" + requirement.selection();\n"
                + "            adapters.put(key, new WizardAdapterRequirements.Adapter() {\n"
                + "                public void start() { calls.add(\"start:\" + key); }\n"
                + "                public void close() { calls.add(\"close:\" + key); }\n"
                + "            });\n"
                + "        }\n"
                + "        try (var bindings = WizardAdapterRequirements.bind(adapters)) { bindings.start(); }\n"
                + "        var expected = new ArrayList<String>();\n"
                + "        for (String key : adapters.keySet()) expected.add(\"start:\" + key);\n"
                + "        var reverse = new ArrayList<>(adapters.keySet()); java.util.Collections.reverse(reverse);\n"
                + "        for (String key : reverse) expected.add(\"close:\" + key);\n"
                + "        assertEquals(expected, calls);\n"
                + "    }\n"
                + "\n"
                + "    @Test\n"
                + "    void failedStartupCompensatesAttemptedAdapters() {\n"
                + "        if (WizardAdapterRequirements.selected().isEmpty()) return;\n"
                + "        var calls = new ArrayList<String>();\n"
                + "        var adapters = new LinkedHashMap<String, WizardAdapterRequirements.Adapter>();\n"
                + "        String first = WizardAdapterRequirements.selected().getFirst().question() + \"=\" + WizardAdapterRequirements.selected().getFirst().selection();\n"
                + "        for (var requirement : WizardAdapterRequirements.selected()) {\n"
                + "            String key = requirement.question() + \"=\" + requirement.selection();\n"
                + "            adapters.put(key, new WizardAdapterRequirements.Adapter() {\n"
                + "                public void start() { calls.add(\"start:\" + key); throw new IllegalStateException(\"startup\"); }\n"
                + "                public void close() { calls.add(\"close:\" + key); throw new IllegalArgumentException(\"cleanup\"); }\n"
                + "            });\n"
                + "        }\n"
                + "        var bindings = WizardAdapterRequirements.bind(adapters);\n"
                + "        var failure = assertThrows(IllegalStateException.class, bindings::start);\n"
                + "        assertEquals(1, failure.getSuppressed().length);\n"
                + "        assertEquals(java.util.List.of(\"start:\" + first, \"close:\" + first), calls);\n"
                + "        assertThrows(IllegalStateException.class, bindings::start);\n"
                + "    }\n\n"
                + "    @Test\n"
                + "    void unexpectedAdapterBindingIsRejected() {\n"
                + "        assertThrows(IllegalArgumentException.class, () -> WizardAdapterRequirements.bind(java.util.Map.of(\"unknown=selection\", new WizardAdapterRequirements.Adapter() {\n"
                + "            public void start() { } public void close() { }\n"
                + "        })));\n"
                + "    }\n"
                + "}\n";
    }

    static String documentation(final ScaffoldSelections selections) {
        StringBuilder result = new StringBuilder("# Wizard adapter contracts\n\n")
                .append("This generated project records selected integration boundaries. It does not create credentials,\n")
                .append("instantiate integration providers or connect external services. A selected local network server\n")
                .append("does open a listener. Generated contract tests check binding, lifecycle and failure compensation;\n")
                .append("the per-capability tests listed below live in the framework modules. Bind each integration in the application\n")
                .append("composition root before using that capability.\n\n")
                .append("| Selection | Framework port | Required modules | External service | Framework verification boundary |\n")
                .append("| --- | --- | --- | --- | --- |\n");
        for (Requirement item : selected(selections)) {
            result.append("| `").append(item.question()).append("=").append(item.selection()).append("` | `")
                    .append(item.frameworkPort()).append("` | `")
                    .append(String.join(", ", item.modules())).append("` | ")
                    .append(item.externalServiceRequired() ? "required; not connected" : "none implied")
                    .append(" | ").append(item.localVerification()).append(" |\n");
        }
        if (selected(selections).isEmpty()) {
            result.append("| none | no adapter required | — | none | standard local scaffold smoke |\n");
        }
        return result.append("\nThe complete, machine-readable selection snapshot is `config/wizard-selections.properties`;\n")
                .append("`WizardAdapterRequirements.selected()` exposes these contracts to application code.\n")
                .append("No `draft.*` value is an active runtime property. Do not describe a contract-only selection\n")
                .append("as an installed provider or production-ready integration.\n").toString();
    }

    private static void addTransport(final List<Requirement> result, final ScaffoldSelections.Transport value) {
        switch (value) {
            case NONE -> { }
            case TCP -> add(result, "transport", value.id(), "group.zn.zero.net.ServerFactory.tcp",
                    List.of("zero-net", "zero-runtime-net"), false, "local network scaffold lifecycle test");
            case UDP -> add(result, "transport", value.id(), "group.zn.zero.net.ServerFactory.udp",
                    List.of("zero-net", "zero-runtime-net"), false, "local listener start/close; reliability and authentication are application-owned");
            case WEBSOCKET -> add(result, "transport", value.id(), "group.zn.zero.net.ServerFactory.websocket",
                    List.of("zero-net", "zero-runtime-net"), false, "local WebSocket server lifecycle and frame-boundary tests");
            case KCP -> add(result, "transport", value.id(), "group.zn.zero.runtime.kcp.KcpRuntime",
                    List.of("zero-net-kcp", "zero-runtime-kcp"), false, "generated KcpServer, real local KCP exchange; authenticated TCP/TLS control connection remains application-owned");
        }
    }

    private static void addProtocol(final List<Requirement> result, final ScaffoldSelections.ApplicationProtocol value) {
        switch (value) {
            case BINARY_DSL -> { }
            case JSON -> add(result, "protocol", value.id(), "zero-protocol-json JSON codec and generated dispatcher",
                    List.of("zero-protocol-json"), false, "generated JSON codec and dispatcher project test");
            case PROTOBUF -> add(result, "protocol", value.id(), "ProtobufCodegenRunner + ProtobufProtocolCodec",
                    List.of("zero-codegen", "zero-protocol"), false, "versioned game.proto, pinned protoc Java/C# output, explicit business DTO mapping and TCP response verification");
        }
    }

    private static void addLogin(final List<Requirement> result, final ScaffoldSelections.LoginFlow value) {
        switch (value) {
            case LOCAL_DEMO -> { }
            case TOKEN -> add(result, "login", value.id(), "group.zn.zero.security.AuthenticationProvider",
                    List.of("zero-security"), false, "local fail-closed authentication contract test");
            case OAUTH -> add(result, "login", value.id(), "group.zn.zero.security.OidcAdapter",
                    List.of("zero-security"), true, "local OIDC adapter contract tests; provider HTTP/JWT keys remain injected");
            case ANONYMOUS -> add(result, "login", value.id(), "application-owned bounded anonymous session policy",
                    List.of("zero-player"), false, "local session policy tests; production account identity is not inferred");
        }
    }

    private static void addGovernance(
            final List<Requirement> result, final ScaffoldSelections.CommunicationGovernance value) {
        switch (value) {
            case NONE -> { }
            case BASIC -> add(result, "communication-governance", value.id(), "ProductionNetworkConfig + network lifecycle",
                    List.of("zero-net", "zero-runtime-net"), false, "local listener lifecycle and policy boundary tests");
            case RPC -> add(result, "communication-governance", value.id(), "RpcCallOptions + RPC transport adapter",
                    List.of("zero-rpc", "zero-rpc-kafka", "zero-runtime-kafka"), true, "local RPC contract tests; Kafka broker is not contacted");
            case CLUSTER -> add(result, "communication-governance", value.id(), "RPC + Nacos discovery + ownership adapters",
                    List.of("zero-rpc", "zero-rpc-kafka", "zero-runtime-kafka", "zero-discovery-nacos", "zero-runtime-nacos", "zero-ownership"),
                    true, "local adapter contract tests; no discovery or broker connection");
        }
    }

    private static void addArchitecture(final List<Requirement> result, final ScaffoldSelections.Architecture value) {
        switch (value) {
            case SINGLE -> { }
            case CENTER_LOGIC -> add(result, "architecture", value.id(), "center/logic RPC process contract",
                    List.of("zero-rpc", "zero-rpc-kafka", "zero-runtime-kafka"), true,
                    "two real JVMs with test-only loopback adapter; Kafka is not connected");
            case CLUSTER -> add(result, "architecture", value.id(), "cluster node identity + RPC + discovery + ownership contracts",
                    List.of("zero-rpc", "zero-rpc-kafka", "zero-runtime-kafka", "zero-discovery-nacos", "zero-runtime-nacos", "zero-ownership"),
                    true, "three real JVMs with test-only loopback adapter; external discovery and ownership remain application-owned");
            case KUBERNETES -> add(result, "architecture", value.id(), "Helm resource generator",
                    List.of("zero-runtime-bootstrap"), false, "local rendered resource and manifest checks; no cluster is contacted");
        }
    }

    private static void addConfiguration(final List<Requirement> result, final ScaffoldSelections.Configuration value) {
        if (value == ScaffoldSelections.Configuration.REMOTE) {
            add(result, "configuration", value.id(), "RemoteConfigProvider + RemoteConfigManager",
                    List.of("zero-hot-update"), true, "local provider contract tests; config center is not contacted");
        }
    }

    private static void addObservability(final List<Requirement> result, final ScaffoldSelections.Observability value) {
        switch (value) {
            case BASIC -> { }
            case PRODUCTION -> add(result, "observability", value.id(), "PrometheusHttpEndpoint + Grafana/alert resources",
                    List.of("zero-monitor", "zero-log"), false, "local metrics endpoint/resource tests; remote scrape and alert delivery are not tested");
            case TRACE -> add(result, "observability", value.id(), "TraceRuntime + OtlpTransport",
                    List.of("zero-log", "zero-runtime-log"), true, "local span/context tests; OTLP endpoint is not contacted");
        }
    }

    private static void addGm(final List<Requirement> result, final ScaffoldSelections.Gm value) {
        switch (value) {
            case NONE -> { }
            case REST -> add(result, "gm", value.id(), "GmRestTransportAdapter + GmIdentityProvider",
                    List.of("zero-gm", "zero-gm-rest"), false, "local fail-closed request and authorization contract tests; no HTTP listener is opened");
            case RPC -> add(result, "gm", value.id(), "GM command endpoint + RPC transport",
                    List.of("zero-gm", "zero-rpc", "zero-rpc-kafka", "zero-runtime-kafka"), true,
                    "local command/authorization tests; no RPC transport is started");
        }
    }

    private static void addHotUpdate(final List<Requirement> result, final ScaffoldSelections.HotUpdate value) {
        switch (value) {
            case NONE -> { }
            case CONFIG -> add(result, "hotUpdate", value.id(), "LocalConfigHotReloadService + ZeroConfigHotReloadFactory",
                    List.of("zero-hot-update", "zero-server-starter"), false, "local CSV validation, authorization, atomic publish, and close tests");
            case CONFIG_WATCH -> add(result, "hotUpdate", value.id(), "LocalConfigFileWatcher + LocalConfigHotReloadService",
                    List.of("zero-hot-update", "zero-server-starter"), false, "local WatchService debounce, reload, and close tests");
            case CONFIG_CLUSTER -> add(result, "hotUpdate", value.id(), "DefaultClusterConfigCoordinator + application ClusterConfigNode",
                    List.of("zero-hot-update", "zero-rpc", "zero-rpc-kafka", "zero-runtime-kafka"), true,
                    "local prepare/apply/rollback coordinator tests; node transport and durable release history remain injected");
            case ACTIVITY -> add(result, "hotUpdate", value.id(), "activity ClassLoader installer + GM release boundary",
                    List.of("zero-hot-update", "zero-gm"), false, "local load/replace/unload contract tests; no artifact is loaded or published");
            case CODE -> add(result, "hotUpdate", value.id(), "ManagedCglibPatchService + backup/audit ports",
                    List.of("zero-hot-update"), false, "local fail-closed patch and restore contract tests; no class is replaced");
        }
    }

    private static void add(final List<Requirement> result, final String question, final String selection,
            final String port, final List<String> modules, final boolean external,
            final String verification) {
        result.add(new Requirement(question, selection, port, modules, external, verification));
    }

    private static String stringList(final List<String> values) {
        return "List.of(" + values.stream().map(ScaffoldAdapterContracts::javaString)
                .collect(java.util.stream.Collectors.joining(", ")) + ")";
    }

    private static String javaString(final String value) {
        return "\"" + value.replace("\\", "\\\\").replace("\"", "\\\"")
                .replace("\n", "\\n").replace("\r", "\\r") + "\"";
    }

    record Requirement(String question, String selection, String frameworkPort, List<String> modules,
            boolean externalServiceRequired, String localVerification) {
        Requirement {
            modules = List.copyOf(modules);
        }
    }
}
