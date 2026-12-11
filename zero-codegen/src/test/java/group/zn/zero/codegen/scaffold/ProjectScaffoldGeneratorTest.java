package group.zn.zero.codegen.scaffold;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/** 项目模板选择与渲染 focused tests。 */
class ProjectScaffoldGeneratorTest {

    @TempDir
    private Path temporaryDirectory;

    @Test
    void catalogShouldSelectTemplatesFromOneCapabilityModel() {
        ScaffoldCatalog catalog = ScaffoldCatalog.standard();
        ScaffoldSelector selector = new ScaffoldSelector(catalog);

        assertEquals(8, catalog.templates().size());
        assertEquals("world-shard", selector.select("open world shard migration").id());
        assertEquals("scene-sync", selector.select("aoi scene visibility").id());
        assertTrue(catalog.templates().stream().allMatch(template ->
                template.capabilityIds().stream().allMatch(id -> catalog.capabilityModel().capability(id).isPresent())));
    }

    @Test
    void generatorShouldRenderCapabilitiesDependenciesAndKnownFiles() throws IOException {
        ScaffoldCatalog catalog = ScaffoldCatalog.standard();
        ScaffoldTemplate template = catalog.require("local");
        Path templateRoot = temporaryDirectory.resolve("templates");
        createMinimalTemplate(templateRoot.resolve(template.directory()), template);
        Path output = temporaryDirectory.resolve("generated");
        ProjectScaffoldRequest request = new ProjectScaffoldRequest(
                "sample-game",
                "group.zn.sample.game",
                output,
                "0.1.0-SNAPSHOT",
                template,
                templateRoot,
                "local rpg",
                List.of(),
                false);

        ProjectScaffoldGenerator.ProjectScaffoldResult result =
                new ProjectScaffoldGenerator(catalog.capabilityModel()).generate(request);

        assertTrue(result.fileCount() > 16);
        String pom = Files.readString(output.resolve("pom.xml"), StandardCharsets.UTF_8);
        String manifest = Files.readString(output.resolve("zero-scaffold.json"), StandardCharsets.UTF_8);
        String selections = Files.readString(output.resolve("config/wizard-selections.properties"), StandardCharsets.UTF_8);
        assertTrue(selections.contains("zero.wizard.architecture=single"));
        assertFalse(pom.contains("<artifactId>zero-server-starter</artifactId>"));
        assertFalse(pom.contains("<artifactId>zero-codegen</artifactId>"));
        assertTrue(pom.contains("<artifactId>zero-runtime-bootstrap</artifactId>"));
        assertTrue(pom.contains("<artifactId>zero-player</artifactId>"));
        assertTrue(manifest.contains("zero.actor.scheduler"));
        assertTrue(manifest.contains("zero-runtime"));
        assertFalse(pom.contains("__"));
        assertFalse(manifest.contains("__"));
        JsonArray files = JsonParser.parseString(manifest).getAsJsonObject().getAsJsonArray("files");
        assertEquals(result.fileCount(), files.size());
        Set<String> paths = new java.util.HashSet<>();
        files.forEach(value -> paths.add(value.getAsJsonObject().get("path").getAsString()));
        assertEquals(files.size(), paths.size());
        assertTrue(files.get(0).getAsJsonObject().get("path").getAsString()
                .compareTo(files.get(files.size() - 1).getAsJsonObject().get("path").getAsString()) <= 0);
        files.forEach(value -> {
            JsonObject file = value.getAsJsonObject();
            String sha256 = file.get("sha256").getAsString();
            boolean selfManaged = file.get("path").getAsString().equals("zero-scaffold.json");
            assertEquals("generated", file.get("owner").getAsString());
            assertFalse(file.get("template").getAsString().isBlank());
            assertTrue(selfManaged ? sha256.isEmpty() : sha256.matches("[0-9a-f]{64}"));
        });
        boolean hasManifest = false;
        boolean hasAssembly = false;
        boolean hasConfig = false;
        for (var value : files) {
            String path = value.getAsJsonObject().get("path").getAsString();
            hasManifest |= path.equals("zero-scaffold.json");
            hasAssembly |= path.endsWith("RuntimeAssembly.java");
            hasConfig |= path.equals("config/application.properties.example");
        }
        assertTrue(hasManifest && hasAssembly && hasConfig);
        assertThrows(IllegalStateException.class, () ->
                new ProjectScaffoldGenerator(catalog.capabilityModel()).generate(request));
    }

    @Test
    void networkSelectionIncludesListenerRuntimeAndDefaultDoesNot() throws Exception {
        var catalog = ScaffoldCatalog.standard();
        Path output = temporaryDirectory.resolve("network-game");
        new ProjectScaffoldGenerator(catalog.capabilityModel()).generate(new ProjectScaffoldRequest(
                "network-game", "group.zn.network.game", output, "0.1.0-SNAPSHOT", catalog.require("runtime"),
                Path.of("../templates"), "", List.of("net"), false));
        String pom = Files.readString(output.resolve("pom.xml"));
        String config = Files.readString(output.resolve("config/application.properties.example"));
        assertTrue(pom.contains("<artifactId>zero-net</artifactId>"));
        assertTrue(pom.contains("<artifactId>zero-runtime-net</artifactId>"));
        assertTrue(config.contains("zero.net.host=127.0.0.1"));
        assertTrue(config.contains("zero.net.port=0"));
        String assembly = Files.readString(output.resolve("src/main/java/group/zn/network/game/RuntimeAssembly.java"));
        assertTrue(assembly.contains("NetworkAdmissionDecision.rejected("));
        assertFalse(assembly.contains("NetworkRateLimiter.permitAll()"));
        assertFalse(pom.contains("<artifactId>zero-server-starter</artifactId>"));
        assertTrue(config.contains("zero.net.lifecycle.enabled=true"));
        assertFalse(assembly.contains("NetworkRuntime.module()"));

        Path local = temporaryDirectory.resolve("local-no-network");
        new ProjectScaffoldGenerator(catalog.capabilityModel()).generate(new ProjectScaffoldRequest(
                "local-game", "group.zn.local.game", local, "0.1.0-SNAPSHOT", catalog.require("runtime"),
                Path.of("../templates"), "", List.of(), false));
        String localPom = Files.readString(local.resolve("pom.xml"));
        assertFalse(localPom.contains("<artifactId>zero-net</artifactId>"));
        assertFalse(localPom.contains("<artifactId>zero-runtime-net</artifactId>"));
    }

    @Test
    void jsonProtocolSelectionAddsItsExplicitAdapterDependency() throws Exception {
        var catalog = ScaffoldCatalog.standard();
        Path output = temporaryDirectory.resolve("json-game");
        var selections = ScaffoldSelections.fromIds(Map.of("protocol", "json"));
        new ProjectScaffoldGenerator(catalog.capabilityModel()).generate(new ProjectScaffoldRequest(
                "json-game", "group.zn.json.game", output, "0.1.0-SNAPSHOT", catalog.require("local"),
                Path.of("../templates"), "", List.of(), false, selections));
        String pom = Files.readString(output.resolve("pom.xml"));
        String protocol = Files.readString(output.resolve("src/main/protocol/Game.si"));
        assertTrue(pom.contains("<artifactId>zero-protocol-json</artifactId>"));
        assertTrue(protocol.contains("@codec(json-gson)"));
    }

    @Test
    void adapterSelectionsGenerateTypedContractsAndLocalLifecycleTests() throws Exception {
        var catalog = ScaffoldCatalog.standard();
        Path output = temporaryDirectory.resolve("adapter-contracts");
        var selections = ScaffoldSelections.fromIds(Map.of(
                "login", "oauth", "configuration", "remote", "observability", "trace",
                "governance", "rpc", "gm", "rest", "hotUpdate", "config-cluster"));

        new ProjectScaffoldGenerator(catalog.capabilityModel()).generate(new ProjectScaffoldRequest(
                "adapter-contracts", "group.zn.adapters", output, "0.1.0-SNAPSHOT", catalog.require("local"),
                Path.of("../templates"), "", List.of(), false, selections));

        String contract = Files.readString(output.resolve("src/main/java/group/zn/adapters/WizardAdapterRequirements.java"));
        String documentation = Files.readString(output.resolve("ADAPTER_CONTRACTS.md"));
        String test = Files.readString(output.resolve("src/test/java/group/zn/adapters/WizardAdapterRequirementsTest.java"));
        String manifest = Files.readString(output.resolve("config/wizard-selections.properties"));
        assertTrue(contract.contains("OidcAdapter"));
        assertTrue(contract.contains("RemoteConfigProvider"));
        assertTrue(contract.contains("TraceRuntime"));
        assertTrue(contract.contains("RpcCallOptions"));
        assertTrue(contract.contains("GmRestTransportAdapter"));
        assertTrue(documentation.contains("required; not connected"));
        assertTrue(test.contains("applicationAdaptersStartAndCloseInOrder"));
        assertTrue(test.contains("selectedPortsFailClosedUntilBound"));
        assertTrue(manifest.contains("hotUpdate=config-cluster"));
    }

    @Test
    void advancedSelectionsGenerateOwnedRuntimeAndVerificationSources() throws Exception {
        var catalog = ScaffoldCatalog.standard();
        var generator = new ProjectScaffoldGenerator(catalog.capabilityModel());
        for (var choice : Map.of("protocol", "protobuf", "transport", "kcp", "architecture", "cluster").entrySet()) {
            var selection = ScaffoldSelections.fromIds(Map.of(choice.getKey(), choice.getValue()));
            Path output = temporaryDirectory.resolve("supported-" + choice.getValue());
            generator.generate(new ProjectScaffoldRequest("supported", "group.zn.supported", output,
                    "0.1.0-SNAPSHOT", catalog.require("local"), Path.of("../templates"), "", List.of(), false, selection));
            String manifest = Files.readString(output.resolve("zero-scaffold.json"));
            String expected = switch (choice.getValue()) {
                case "protobuf" -> "LocalGameProtobufTest.java";
                case "kcp" -> "LocalGameKcpTest.java";
                default -> "DeploymentProcessesTest.java";
            };
            assertTrue(manifest.contains(expected));
            assertTrue(Files.isRegularFile(output.resolve("src/test/java/group/zn/supported/" + expected)));
        }
    }

    @Test
    void kubernetesSelectionRendersDeploymentFilesAndMatchingListenerConfiguration() throws Exception {
        var catalog = ScaffoldCatalog.standard();
        Path output = temporaryDirectory.resolve("kubernetes-game");
        var selections = ScaffoldSelections.fromIds(Map.of("transport", "tcp", "architecture", "kubernetes"));

        new ProjectScaffoldGenerator(catalog.capabilityModel()).generate(new ProjectScaffoldRequest(
                "kubernetes-game", "group.zn.kubernetes.game", output, "0.1.0-SNAPSHOT", catalog.require("local"),
                Path.of("../templates"), "", List.of(), false, selections));

        assertTrue(Files.readString(output.resolve("Dockerfile")).contains("EXPOSE 9000/tcp"));
        assertTrue(Files.readString(output.resolve(".dockerignore")).contains("target"));
        assertTrue(Files.readString(output.resolve("src/test/java/group/zn/kubernetes/game/LocalGameServerTest.java"))
                .contains("publicBindIsRestrictedToExplicitDeploymentSelections"));
        String manifest = Files.readString(output.resolve("config/wizard-selections.properties"));
        assertTrue(manifest.contains("architecture=kubernetes"));
        String selectedComponents = manifest.lines().filter(line -> line.startsWith("components="))
                .findFirst().orElseThrow().substring("components=".length());
        assertTrue(List.of(selectedComponents.split(",")).contains("net"), selectedComponents);

        String javaCommand = Path.of(System.getProperty("java.home"), "bin",
                System.getProperty("os.name").toLowerCase().contains("win") ? "java.exe" : "java").toString();
        Path resourceScript = Path.of("../scripts/GenerateKubernetesResources.java").toAbsolutePath().normalize();
        Process process = new ProcessBuilder(javaCommand, resourceScript.toString(), "--projectDir", output.toString())
                .redirectErrorStream(true).start();
        String result;
        try (var reader = process.inputReader(StandardCharsets.UTF_8)) {
            result = reader.lines().collect(java.util.stream.Collectors.joining("\n"));
        }
        assertEquals(0, process.waitFor(), result);
        assertTrue(result.contains("zero-kubernetes-resources=ok"));
        String values = Files.readString(output.resolve("deploy/helm/kubernetes-game/values.yaml"));
        assertTrue(values.contains("port: 9000"));
        String deployment = Files.readString(output.resolve("deploy/helm/kubernetes-game/templates/deployment.yaml"));
        assertTrue(deployment.contains("tcpSocket:"));
        assertTrue(deployment.contains("containerPort: {{ .Values.service.port }}"));
    }

    @Test
    void localTcpTemplateRetainsItsStarterDependency() throws IOException {
        var catalog = ScaffoldCatalog.standard();
        Path output = temporaryDirectory.resolve("local-tcp");
        new ProjectScaffoldGenerator(catalog.capabilityModel()).generate(new ProjectScaffoldRequest(
                "local-tcp", "group.zn.local.tcp", output, "0.1.0-SNAPSHOT", catalog.require("local"),
                Path.of("../templates"), "", List.of("net"), false));
        assertTrue(Files.readString(output.resolve("pom.xml")).contains("<artifactId>zero-server-starter</artifactId>"));
        assertTrue(Files.readString(output.resolve("src/main/java/group/zn/local/tcp/LocalTcpApplicationServer.java"))
                .contains("ZeroServerTcpApplication"));
        assertTrue(Files.readString(output.resolve("src/main/java/group/zn/local/tcp/LocalTcpApplicationServer.java"))
                .contains("ServerFactory.tcpUnmanaged"));
        assertTrue(Files.exists(output.resolve("src/main/java/group/zn/local/tcp/LocalGameLifecycle.java")));
        assertTrue(Files.exists(output.resolve("src/test/java/group/zn/local/tcp/LocalGameServerTest.java")));
        String manifest = Files.readString(output.resolve("zero-scaffold.json"));
        assertTrue(manifest.contains("\"connectsExternalMiddleware\": false"));
        assertTrue(manifest.contains("\"requiresExternalServices\": false"));
    }

    @Test
    void externalGameplaySelectionKeepsBusinessTemplateAndExplicitAdapterConfiguration() throws IOException {
        var catalog = ScaffoldCatalog.standard();
        Path output = temporaryDirectory.resolve("external-game");
        var request = new ProjectScaffoldRequest("sample-game", "group.zn.sample.game", output,
                "0.1.0-SNAPSHOT", catalog.require("local"), Path.of("../templates"), "", List.of("redis"), false);

        new ProjectScaffoldGenerator(catalog.capabilityModel()).generate(request);
        String assembly = Files.readString(output.resolve("src/main/java/group/zn/sample/game/RuntimeAssembly.java"));
        String config = Files.readString(output.resolve("config/application.properties.example"));
        assertTrue(assembly.contains("RedisRuntime.module()"));
        assertTrue(assembly.contains("ZeroRuntimeExecutors.localPrototype"));
        assertTrue(config.contains("zero.mode=external-test"));
        assertTrue(config.contains("zero.adapter.data.redis.enabled=true"));
    }

    @Test
    void realTemplatesSeparateBuildToolsAndGenerateOnlySelectedDependencies() throws Exception {
        ScaffoldCatalog catalog = ScaffoldCatalog.standard();
        Path root = Path.of("../templates").toAbsolutePath().normalize();
        for (String id : List.of("runtime", "local", "room")) {
            Path output = temporaryDirectory.resolve(id);
            new ProjectScaffoldGenerator(catalog.capabilityModel()).generate(new ProjectScaffoldRequest(
                    "sample-game", "group.zn.sample.game", output, "0.1.0-SNAPSHOT", catalog.require(id),
                    root, "", List.of(), false));
            var document = javax.xml.parsers.DocumentBuilderFactory.newInstance().newDocumentBuilder()
                    .parse(output.resolve("pom.xml").toFile());
            var xpath = javax.xml.xpath.XPathFactory.newInstance().newXPath();
            assertEquals("0", xpath.evaluate("count(/project/dependencies/dependency[artifactId='zero-codegen'])", document));
            assertEquals("0", xpath.evaluate("count(/project/dependencies/dependency[artifactId='zero-server-starter'])", document));
            String buildTools = xpath.evaluate("count(/project/build/plugins/plugin/dependencies/dependency[artifactId='zero-codegen'])", document);
            assertEquals(id.equals("runtime") ? "0" : "1", buildTools);
            String player = xpath.evaluate("count(/project/dependencies/dependency[artifactId='zero-player'])", document);
            assertEquals(id.equals("local") ? "1" : "0", player);
            assertEquals(!id.equals("runtime"), Files.exists(output.resolve("src/main/protocol")));
        }
    }

    @Test
    void forceGenerationRefusesToOverwriteModifiedGeneratedFile() throws Exception {
        ScaffoldCatalog catalog = ScaffoldCatalog.standard();
        Path output = temporaryDirectory.resolve("force-conflict");
        ProjectScaffoldRequest initial = new ProjectScaffoldRequest(
                "force-game", "group.zn.force.game", output, "0.1.0-SNAPSHOT", catalog.require("local"),
                Path.of("../templates"), "", List.of(), false);
        ProjectScaffoldGenerator generator = new ProjectScaffoldGenerator(catalog.capabilityModel());
        generator.generate(initial);

        Path application = output.resolve("src/main/java/group/zn/force/game/ForceGameApplication.java");
        String changed = Files.readString(application, StandardCharsets.UTF_8) + "\n// user change\n";
        Files.writeString(application, changed, StandardCharsets.UTF_8);
        ProjectScaffoldRequest forced = new ProjectScaffoldRequest(
                "force-game", "group.zn.force.game", output, "0.1.0-SNAPSHOT", catalog.require("local"),
                Path.of("../templates"), "", List.of(), true);

        assertThrows(IllegalStateException.class, () -> generator.generate(forced));
        assertEquals(changed, Files.readString(application, StandardCharsets.UTF_8));
    }

    private void createMinimalTemplate(final Path root, final ScaffoldTemplate template) throws IOException {
        Files.createDirectories(root);
        write(root, "pom.xml.tpl", "<dependencies>\n__FRAMEWORK_DEPENDENCIES_XML__\n</dependencies>\n");
        write(root, template.protocolTemplate(), "protocol __PROJECT_NAME__\n");
        write(root, "protoId.txt.tpl", "1=__PACKAGE__\n");
        write(root, "Application.java.tpl", "package __PACKAGE__; class __APP_CLASS__ {}\n");
        write(root, "ApplicationTest.java.tpl", "package __PACKAGE__; class __TEST_CLASS__ {}\n");
        write(root, "README.md.tpl", "__TEMPLATE_NAME__ __SUMMARY_PREFIX__\n");
        write(root, "BUSINESS_GUIDE.md.tpl", "__TEMPLATE_USE_CASE__\n");
        write(root, "COMPONENTS.md.tpl", "__TEMPLATE_DESCRIPTION__\n");
        write(root, "NEXT_STEPS.md.tpl", "__PRODUCTION_GAP__\n");
        write(root, "zero-scaffold.json.tpl", "{\n"
                + "  \"schemaVersion\": 1,\n"
                + "  \"ownershipSchemaVersion\": 1,\n"
                + "  \"files\": [\n__OWNERSHIP_FILES__\n  ],\n"
                + "  \"project\": __PROJECT_NAME_JSON__,\n"
                + "  \"components\": [\n__FRAMEWORK_COMPONENTS_JSON__\n  ],\n"
                + "  \"capabilities\": [\n__RUNTIME_CAPABILITIES_JSON__\n  ]\n}\n");
    }

    private void write(final Path root, final String file, final String content) throws IOException {
        Path target = root.resolve(file);
        Files.createDirectories(target.getParent());
        Files.writeString(target, content, StandardCharsets.UTF_8);
    }
}
