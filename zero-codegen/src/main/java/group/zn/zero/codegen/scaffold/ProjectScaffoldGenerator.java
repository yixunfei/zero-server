package group.zn.zero.codegen.scaffold;

import group.zn.zero.runtime.capability.MavenCoordinate;
import group.zn.zero.runtime.capability.RuntimeCapabilityModel;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/** 基于受控模板文件映射生成本地游戏项目。 */
public final class ProjectScaffoldGenerator {

    /** 已冻结、完成引用校验的显式组件目录。 */
    private final ScaffoldComponents components;

    public ProjectScaffoldGenerator(final RuntimeCapabilityModel capabilityModel) {
        this(new ScaffoldComponents(capabilityModel));
    }

    /**
     * 使用应用自己的组件目录生成项目；不扫描 classpath，不修改目录。
     * @param components 已校验的不可变组件目录；不可为空。
     * @throws NullPointerException 目录为空时抛出。
     */
    public ProjectScaffoldGenerator(final ScaffoldComponents components) {
        this.components = Objects.requireNonNull(components, "components");
    }

    /**
     * 完整渲染后事务创建项目；force 允许非空目录但拒绝覆盖不同内容。
     *
     * @param request 生成请求。
     * @return 生成结果。
     * @throws IOException 模板读取或项目写入失败。
     */
    public ProjectScaffoldResult generate(final ProjectScaffoldRequest request) throws IOException {
        Objects.requireNonNull(request, "request");
        validateSelections(request);
        Path staged = Files.createTempDirectory("zero-scaffold-stage-");
        Throwable failure = null;
        try {
            ProjectScaffoldRequest rendering = new ProjectScaffoldRequest(request.projectName(), request.packageName(),
                    staged, request.zeroVersion(), request.template(), request.templateRoot(),
                    request.selectedFromKeywords(), request.components(), false, request.selections());
            ProjectScaffoldResult result = renderProject(rendering);
            new ScaffoldCreationTransaction().commit(staged, request);
            return new ProjectScaffoldResult(request.outputDirectory(), result.templateId(), result.projectName(), result.fileCount());
        } catch (IOException | RuntimeException | Error ex) {
            failure = ex;
            throw ex;
        } finally {
            try {
                deleteStaging(staged);
            } catch (IOException cleanup) {
                if (failure != null) failure.addSuppressed(cleanup);
                else throw cleanup;
            }
        }
    }

    private static void deleteStaging(final Path staged) throws IOException {
        try (var paths = Files.walk(staged)) {
            for (Path path : paths.sorted(java.util.Comparator.reverseOrder()).toList()) Files.delete(path);
        }
    }

    /** 仅供升级服务在独占 scratch 中渲染，不创建事务元数据。 */
    ProjectScaffoldResult renderProject(final ProjectScaffoldRequest current) throws IOException {
        validateSelections(current);
        Path target = current.outputDirectory();
        Path sourceRoot = current.templateRoot().resolve(current.template().directory()).normalize();
        if (!sourceRoot.startsWith(current.templateRoot()) || !Files.isDirectory(sourceRoot)) {
            throw new IllegalStateException("template directory not found: " + sourceRoot);
        }
        String applicationClass = ScaffoldJavaNames.applicationClass(current.projectName());
        String testClass = applicationClass + "Test";
        String serverClass = applicationClass + "Server";
        String clientClass = applicationClass + "TcpClient";
        String packagePath = current.packageName().replace('.', '/');
        var selection = components.resolve(current.template().capabilityIds(), resolvedComponents(current));
        Map<String, String> values = placeholders(current, applicationClass, testClass, serverClass, clientClass, packagePath, selection);
        List<FileMapping> mappings = mappings(current.template(), current.selections(), applicationClass, testClass,
                serverClass, clientClass, packagePath, sourceRoot, selection);
        Files.createDirectories(target);
        for (FileMapping mapping : mappings) {
            if (mapping.output().equals("zero-scaffold.json")) {
                continue;
            }
            render(sourceRoot, target, mapping, values);
        }
        var assembly = new ScaffoldAssemblyRenderer();
        String assemblyOutput = "src/main/java/" + packagePath + "/RuntimeAssembly.java";
        String adapterRequirementsOutput = "src/main/java/" + packagePath + "/WizardAdapterRequirements.java";
        String adapterRequirementsTestOutput = "src/test/java/" + packagePath + "/WizardAdapterRequirementsTest.java";
        String configOutput = "config/application.properties.example";
        String selectionOutput = "config/wizard-selections.properties";
        String adapterContractsOutput = "ADAPTER_CONTRACTS.md";
        String assemblyContent = assembly.render(current, selection);
        String configContent = assembly.configExample(current, selection);
        write(target, assemblyOutput, assemblyContent);
        write(target, adapterRequirementsOutput,
                ScaffoldAdapterContracts.javaSource(current.packageName(), current.selections()));
        write(target, adapterRequirementsTestOutput,
                ScaffoldAdapterContracts.testSource(current.packageName(), current.selections()));
        write(target, configOutput, configContent);
        write(target, selectionOutput, ScaffoldConfiguration.selectionExample(current,
                selection.components(), current.template().id().equals("local") && selection.components().contains("net")
                        ? current.packageName() + "." + serverClass : ""));
        write(target, adapterContractsOutput, ScaffoldAdapterContracts.documentation(current.selections()));
        writeOwnershipManifest(target, mappings, assemblyOutput, adapterRequirementsOutput,
                adapterRequirementsTestOutput, configOutput, selectionOutput, adapterContractsOutput, current, values);
        return new ProjectScaffoldResult(target, current.template().id(), current.projectName(), mappings.size() + 6);
    }

    private List<String> resolvedComponents(final ProjectScaffoldRequest request) {
        List<String> selected = new ArrayList<>(request.components());
        selected.addAll(request.selections().runtimeComponents());
        return selected.stream().distinct().sorted().toList();
    }

    private Map<String, String> placeholders(
            final ProjectScaffoldRequest request,
            final String applicationClass,
            final String testClass,
            final String serverClass,
            final String clientClass,
            final String packagePath,
            final ScaffoldComponents.Selection selection) {
        ScaffoldTemplate template = request.template();
        Map<String, String> values = new LinkedHashMap<>();
        values.put("__PROJECT_NAME__", request.projectName());
        values.put("__PACKAGE__", request.packageName());
        values.put("__PACKAGE_PATH__", packagePath);
        values.put("__APP_CLASS__", applicationClass);
        values.put("__SERVER_CLASS__", serverClass);
        values.put("__CLIENT_CLASS__", clientClass);
        values.put("__TEST_CLASS__", testClass);
        values.put("__ZERO_VERSION__", request.zeroVersion());
        values.put("__TEMPLATE_NAME__", template.id());
        values.put("__TEMPLATE_DESCRIPTION__", template.description());
        values.put("__TEMPLATE_USE_CASE__", template.useCase());
        values.put("__PROTOCOL_FILE__", template.protocolOutput());
        values.put("__SUMMARY_PREFIX__", template.summaryPrefix());
        values.put("__PRODUCTION_GAP__", template.productionGap());
        values.put("__PROTOCOL_CODEC_ANNOTATION__",
                request.selections().protocol() == ScaffoldSelections.ApplicationProtocol.JSON
                        ? "@codec(json-gson)\n" : "");
        addJsonPlaceholders(values, request);
        ScaffoldKcpSupport.placeholders(values, request.selections());
        List<ScaffoldDependency> dependencies = new ArrayList<>(template.directDependencies());
        for (MavenCoordinate coordinate : selection.artifacts()) {
            dependencies.add(new ScaffoldDependency(coordinate, ""));
        }
        if (request.selections().protocol() == ScaffoldSelections.ApplicationProtocol.JSON) {
            dependencies.add(new ScaffoldDependency(MavenCoordinate.zero("zero-protocol-json"), ""));
        }
        for (String artifact : request.selections().adapterArtifacts()) {
            dependencies.add(new ScaffoldDependency(MavenCoordinate.zero(artifact), ""));
        }
        // 只有 local TCP 示例入口使用聚合 Starter，runtime 网络组件保持独立依赖闭包。
        if (template.id().equals("local") && selection.components().contains("net")) {
            dependencies.add(new ScaffoldDependency(MavenCoordinate.zero("zero-server-starter"), ""));
        }
        dependencies = dependencies.stream().distinct().sorted().toList();
        values.put("__FRAMEWORK_DEPENDENCIES_XML__", dependenciesXml(dependencies));
        values.put("__FRAMEWORK_COMPONENTS_JSON__", jsonLines(dependencies.stream()
                .map(dependency -> dependency.coordinate().artifactId()).distinct().sorted().toList()));
        values.put("__RUNTIME_CAPABILITIES_JSON__", jsonLines(selection.capabilities()));
        values.put("__SELECTED_COMPONENTS_JSON__", jsonLines(selection.components()));
        values.put("__SELECTED_PROVIDERS_JSON__", jsonLines(selection.providers()));
        values.put("__SELECTED_COMPONENTS__", String.join(", ", selection.components()));
        values.put("__RUNTIME_PROFILE__", selection.external() ? "external-test" : "local");
        values.put("__EXTERNAL_COMPONENTS__", Boolean.toString(components.requiresExternalServices(selection)));
        values.put("__DEFAULT_START__", Boolean.toString(!selection.external()));
        values.put("__WIZARD_TRANSPORT__", request.selections().transport().id());
        values.put("__WIZARD_LOGIN__", request.selections().login().id());
        values.put("__ALLOW_EXTERNAL_BIND__", Boolean.toString(
                request.selections().architecture() == ScaffoldSelections.Architecture.KUBERNETES));
        values.put("__DEFAULT_HOST__", request.selections().architecture() == ScaffoldSelections.Architecture.KUBERNETES
                ? "0.0.0.0" : "127.0.0.1");
        values.put("__OPENS_NETWORK_PORTS__", Boolean.toString(template.id().equals("local")
                && selection.components().contains("net")));
        ScaffoldProtocolSupport.placeholders(values, request);
        values.put("__CONFIG_DEFAULTS__", ScaffoldConfiguration.defaults(selection));
        values.put("__DIAGNOSIS_STATUS__", "report.missingConfigKeys().isEmpty() ? \"ok\" : \"incomplete\"");
        values.put("__DIAGNOSIS_KEYS__", "report.missingConfigKeys()");
        values.put("__CATALOG_ID_JSON__", jsonString(components.catalogId()));
        request.selections().ids().forEach((key, value) ->
                values.put("__WIZARD_" + key.toUpperCase(Locale.ROOT) + "_JSON__", jsonString(value)));
        values.put("__WIZARD_ARCHITECTURE_ID__", request.selections().architecture().id());
        boolean cluster = request.selections().architecture() == ScaffoldSelections.Architecture.CLUSTER;
        values.put("__DEPLOYMENT_ROLES__", cluster ? "center,logic-1,logic-2" : "center,logic-1");
        values.put("__DEPLOYMENT_EXTRA_ROLE__", cluster ? "role.logic-2.type=LOGIC" : "");
        return values;
    }

    private void addJsonPlaceholders(
            final Map<String, String> values,
            final ProjectScaffoldRequest request) {
        ScaffoldTemplate template = request.template();
        values.put("__PROJECT_NAME_JSON__", jsonString(request.projectName()));
        values.put("__PACKAGE_JSON__", jsonString(request.packageName()));
        values.put("__ZERO_VERSION_JSON__", jsonString(request.zeroVersion()));
        values.put("__TEMPLATE_NAME_JSON__", jsonString(template.id()));
        values.put("__TEMPLATE_DESCRIPTION_JSON__", jsonString(template.description()));
        values.put("__TEMPLATE_USE_CASE_JSON__", jsonString(template.useCase()));
        values.put("__PROTOCOL_FILE_JSON__", jsonString(template.protocolOutput()));
        values.put("__SUMMARY_PREFIX_JSON__", jsonString(template.summaryPrefix()));
        values.put("__PRODUCTION_GAP_JSON__", jsonString(template.productionGap()));
    }

    private String dependenciesXml(final List<ScaffoldDependency> dependencies) {
        List<String> rendered = new ArrayList<>();
        for (ScaffoldDependency dependency : dependencies) {
            MavenCoordinate coordinate = dependency.coordinate();
            StringBuilder xml = new StringBuilder();
            xml.append("        <dependency>\n")
                    .append("            <groupId>").append(coordinate.groupId()).append("</groupId>\n")
                    .append("            <artifactId>").append(coordinate.artifactId()).append("</artifactId>\n")
                    .append("            <version>${zero.version}</version>");
            if (!dependency.scope().isEmpty()) {
                xml.append("\n            <scope>").append(dependency.scope()).append("</scope>");
            }
            xml.append("\n        </dependency>");
            rendered.add(xml.toString());
        }
        return String.join("\n", rendered);
    }

    private String jsonLines(final List<String> values) {
        return values.stream().map(value -> "    " + jsonString(value)).collect(java.util.stream.Collectors.joining(",\n"));
    }

    private List<FileMapping> mappings(
            final ScaffoldTemplate template,
            final ScaffoldSelections selections,
            final String applicationClass,
            final String testClass,
            final String serverClass,
            final String clientClass,
            final String packagePath,
            final Path sourceRoot,
            final ScaffoldComponents.Selection selection) {
        List<FileMapping> result = new ArrayList<>(List.of(
                new FileMapping("pom.xml.tpl", "pom.xml"),
                new FileMapping("Application.java.tpl",
                        "src/main/java/" + packagePath + '/' + applicationClass + ".java"),
                new FileMapping("ApplicationTest.java.tpl",
                        "src/test/java/" + packagePath + '/' + testClass + ".java"),
                new FileMapping("README.md.tpl", "README.md"),
                new FileMapping("BUSINESS_GUIDE.md.tpl", "BUSINESS_GUIDE.md"),
                new FileMapping("COMPONENTS.md.tpl", "COMPONENTS.md"),
                new FileMapping("NEXT_STEPS.md.tpl", "NEXT_STEPS.md"),
                new FileMapping("zero-scaffold.json.tpl", "zero-scaffold.json")));
        if ("local".equals(template.id())) {
            if (selections.protocol() == ScaffoldSelections.ApplicationProtocol.PROTOBUF) {
                result.add(new FileMapping("game.proto.tpl", "src/main/proto/game.proto"));
                result.add(new FileMapping("LocalGameProtobufAdapter.java.tpl",
                        "src/main/java/" + packagePath + "/LocalGameProtobufAdapter.java"));
                result.add(new FileMapping("LocalGameProtobufTest.java.tpl",
                        "src/test/java/" + packagePath + "/LocalGameProtobufTest.java"));
            }
            addIfPresent(result, sourceRoot, "LocalGameBO.java.tpl", "src/main/java/" + packagePath + "/LocalGameBO.java");
            addIfPresent(result, sourceRoot, "LocalGameObservation.java.tpl", "src/main/java/" + packagePath + "/LocalGameObservation.java");
            addIfPresent(result, sourceRoot, "LocalGameFixture.java.tpl", "src/main/java/" + packagePath + "/LocalGameFixture.java");
            addIfPresent(result, sourceRoot, "LocalGameFlow.java.tpl", "src/main/java/" + packagePath + "/LocalGameFlow.java");
            if (selections.protocol() == ScaffoldSelections.ApplicationProtocol.JSON) {
                addIfPresent(result, sourceRoot, "LocalGameJsonAdapter.java.tpl",
                        "src/main/java/" + packagePath + "/LocalGameJsonAdapter.java");
            }
            addIfPresent(result, sourceRoot, "LocalGameAsyncTest.java.tpl", "src/test/java/" + packagePath + "/LocalGameAsyncTest.java");
            boolean networkSource = selection.components().contains("net")
                    && requestTransportSupportsServer(selection, template);
            if (networkSource) {
                if (selections.transport() == ScaffoldSelections.Transport.KCP) {
                    result.add(new FileMapping("LocalGameKcpTest.java.tpl",
                            "src/test/java/" + packagePath + "/LocalGameKcpTest.java"));
                    result.add(new FileMapping("LocalKcpTestControl.java.tpl",
                            "src/test/java/" + packagePath + "/LocalKcpTestControl.java"));
                }
                addIfPresent(result, sourceRoot, "LocalGameNetworkLifecycleTest.java.tpl",
                        "src/test/java/" + packagePath + "/LocalGameNetworkLifecycleTest.java");
                if (requestUsesTcpSmoke(selections, selection)) {
                    addIfPresent(result, sourceRoot, "LocalGameServerTest.java.tpl",
                            "src/test/java/" + packagePath + "/LocalGameServerTest.java");
                }
                addIfPresent(result, sourceRoot, "LocalGameLifecycle.java.tpl",
                        "src/main/java/" + packagePath + "/LocalGameLifecycle.java");
                addIfPresent(result, sourceRoot, "LocalGameServer.java.tpl",
                        "src/main/java/" + packagePath + '/' + serverClass + ".java");
                // The server entrypoint has a reusable TCP smoke helper reference in its source,
                // therefore it must be present for every network transport.  The helper is used
                // only by the TCP/none smoke path; WebSocket keeps the same business endpoint
                // but its application-owned client is intentionally not exercised here.
                addIfPresent(result, sourceRoot, "LocalGameTcpClient.java.tpl",
                        "src/main/java/" + packagePath + '/' + clientClass + ".java");
            }
        }
        if (template.generatesProtocol()) {
            result.add(new FileMapping(template.protocolTemplate(), template.protocolOutput()));
            result.add(new FileMapping("protoId.txt.tpl", "src/main/protocol/protoId.txt"));
        }
        if (selections.architecture() == ScaffoldSelections.Architecture.KUBERNETES) {
            result.add(new FileMapping("Dockerfile.k8s.tpl", "Dockerfile"));
            result.add(new FileMapping("dockerignore.k8s.tpl", ".dockerignore"));
        }
        ScaffoldWrapper.FILES.forEach(path -> result.add(new FileMapping("<wrapper>/" + path, path)));
        addDeploymentMappings(result, selections, packagePath);
        return List.copyOf(result);
    }

    private static void addDeploymentMappings(final List<FileMapping> mappings,
            final ScaffoldSelections selections, final String packagePath) {
        if (selections.architecture() != ScaffoldSelections.Architecture.CENTER_LOGIC
                && selections.architecture() != ScaffoldSelections.Architecture.CLUSTER) return;
        for (String name : List.of("DeploymentTopology", "DeploymentAdapter", "DeploymentRoleMain", "DeploymentRegistry")) {
            mappings.add(new FileMapping("<deployment>/" + name + ".java.tpl", "src/main/java/" + packagePath + "/" + name + ".java"));
        }
        for (String name : List.of("LocalProcessAdapter", "DeploymentProcessesTest")) {
            mappings.add(new FileMapping("<deployment>/" + name + ".java.tpl", "src/test/java/" + packagePath + "/" + name + ".java"));
        }
        mappings.add(new FileMapping("<deployment>/topology.properties.tpl", "config/topology.properties"));
        mappings.add(new FileMapping("<deployment>/ROLE_DEPLOYMENT.md.tpl", "ROLE_DEPLOYMENT.md"));
    }

    private void validateSelections(final ProjectScaffoldRequest request) {
        ScaffoldSelections selections = request.selections();
        if (selections.transport() != ScaffoldSelections.Transport.NONE && !request.template().id().equals("local")) {
            throw new IllegalArgumentException("selected transport requires the local network template");
        }
        if (selections.protocol() == ScaffoldSelections.ApplicationProtocol.JSON && !request.template().id().equals("local")) {
            throw new IllegalArgumentException("JSON business dispatcher is currently wired only in the local template");
        }
        if (selections.protocol() == ScaffoldSelections.ApplicationProtocol.PROTOBUF && !request.template().id().equals("local")) {
            throw new IllegalArgumentException("Protobuf business mapping requires the local template");
        }
        if (selections.architecture() == ScaffoldSelections.Architecture.KUBERNETES
                && (!request.template().id().equals("local")
                || !List.of(ScaffoldSelections.Transport.TCP, ScaffoldSelections.Transport.WEBSOCKET)
                        .contains(selections.transport()))) {
            throw new IllegalArgumentException("Kubernetes scaffold requires local template with TCP or WebSocket transport");
        }
    }

    private boolean requestTransportSupportsServer(
            final ScaffoldComponents.Selection selection, final ScaffoldTemplate template) {
        return template.id().equals("local") && selection.components().contains("net");
    }

    private boolean requestUsesTcpSmoke(final ScaffoldSelections selections,
            final ScaffoldComponents.Selection selection) {
        // The selection is encoded in the generated placeholder; TCP is the only local client smoke.
        // WebSocket and UDP still receive a server entrypoint and adapter contract, but no TCP client test.
        return selections.transport() == ScaffoldSelections.Transport.TCP
                || selections.transport() == ScaffoldSelections.Transport.NONE
                && selection.components().contains("net");
    }

    private void addIfPresent(final List<FileMapping> mappings, final Path sourceRoot,
            final String template, final String output) {
        if (Files.isRegularFile(sourceRoot.resolve(template))) {
            mappings.add(new FileMapping(template, output));
        }
    }

    private void render(
            final Path sourceRoot,
            final Path targetRoot,
            final FileMapping mapping,
            final Map<String, String> values) throws IOException {
        if (mapping.template().startsWith("<wrapper>/")) {
            write(targetRoot, mapping.output(), ScaffoldWrapper.read(mapping.output()));
            if (mapping.output().equals("mvnw")) ScaffoldWrapper.executable(targetRoot.resolve(mapping.output()));
            return;
        }
        if (mapping.template().startsWith("<deployment>/")) {
            Path shared = sourceRoot.getParent().resolve("deployment-scaffold");
            String content = Files.readString(shared.resolve(mapping.template().substring("<deployment>/".length())), StandardCharsets.UTF_8);
            write(targetRoot, mapping.output(), ScaffoldTemplateTokens.render(content, values));
            return;
        }
        Path template = sourceRoot.resolve(mapping.template()).normalize();
        Path output = targetRoot.resolve(mapping.output()).normalize();
        if (!template.startsWith(sourceRoot) || !output.startsWith(targetRoot)) {
            throw new IllegalStateException("scaffold mapping escapes its root");
        }
        String content = Files.readString(template, StandardCharsets.UTF_8);
        content = ScaffoldTemplateTokens.render(content, values);
        write(targetRoot, mapping.output(), content);
    }

    private void write(
            final Path targetRoot,
            final String relativePath,
            final String content) throws IOException {
        Path output = targetRoot.resolve(relativePath).normalize();
        if (!output.startsWith(targetRoot)) {
            throw new IllegalStateException("scaffold output escapes its root");
        }
        if (Files.isRegularFile(output)) {
            String existing = Files.readString(output, StandardCharsets.UTF_8);
            if (!existing.equals(content)) {
                throw new IllegalStateException(
                        "scaffold output conflict; refusing to overwrite modified file: " + relativePath);
            }
            return;
        }
        Files.createDirectories(Objects.requireNonNull(output.getParent(), "output.parent"));
        Files.writeString(output, content.replace("\r\n", "\n").replace("\r", "\n"), StandardCharsets.UTF_8);
    }

    private void writeOwnershipManifest(
            final Path target,
            final List<FileMapping> mappings,
            final String assemblyOutput,
            final String adapterRequirementsOutput,
            final String adapterRequirementsTestOutput,
            final String configOutput,
            final String selectionOutput,
            final String adapterContractsOutput,
            final ProjectScaffoldRequest request,
            final Map<String, String> values) throws IOException {
        List<OwnedFile> files = new ArrayList<>();
        for (FileMapping mapping : mappings) {
            if (!mapping.output().equals("zero-scaffold.json")) {
                files.add(new OwnedFile(mapping.output(), "generated", mapping.template(), sha256(target.resolve(mapping.output()))));
            }
        }
        files.add(new OwnedFile(assemblyOutput, "generated", "<runtime-assembly>", sha256(target.resolve(assemblyOutput))));
        files.add(new OwnedFile(adapterRequirementsOutput, "generated", "<wizard-adapter-contracts>",
                sha256(target.resolve(adapterRequirementsOutput))));
        files.add(new OwnedFile(adapterRequirementsTestOutput, "generated", "<wizard-adapter-contract-tests>",
                sha256(target.resolve(adapterRequirementsTestOutput))));
        files.add(new OwnedFile(configOutput, "generated", "<configuration>", sha256(target.resolve(configOutput))));
        files.add(new OwnedFile(selectionOutput, "generated", "<wizard-selections>", sha256(target.resolve(selectionOutput))));
        files.add(new OwnedFile(adapterContractsOutput, "generated", "<wizard-adapter-contracts-doc>",
                sha256(target.resolve(adapterContractsOutput))));
        files.add(new OwnedFile("zero-scaffold.json", "generated", "zero-scaffold.json.tpl", ""));
        files.sort(java.util.Comparator.comparing(OwnedFile::path));
        StringBuilder rendered = new StringBuilder();
        for (OwnedFile file : files) {
            if (rendered.length() > 0) rendered.append(",\n");
            rendered.append("    {\"path\": ").append(jsonString(file.path()))
                    .append(", \"owner\": ").append(jsonString(file.owner()))
                    .append(", \"template\": ").append(jsonString(file.template()))
                    .append(", \"sha256\": ").append(jsonString(file.sha256())).append("}");
        }
        values.put("__OWNERSHIP_FILES__", rendered.toString());
        String manifest = Files.readString(
                request.templateRoot().resolve(request.template().directory()).resolve("zero-scaffold.json.tpl"),
                StandardCharsets.UTF_8);
        manifest = ScaffoldTemplateTokens.render(manifest, values);
        write(target, "zero-scaffold.json", manifest);
    }

    private String sha256(final Path file) throws IOException {
        try {
            byte[] digest = MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(file));
            StringBuilder result = new StringBuilder();
            for (byte value : digest) result.append(String.format(Locale.ROOT, "%02x", value));
            return result.toString();
        } catch (NoSuchAlgorithmException exception) {
            throw new IllegalStateException("SHA-256 unavailable", exception);
        }
    }

    private record OwnedFile(String path, String owner, String template, String sha256) {
    }

    private String jsonString(final String value) {
        StringBuilder builder = new StringBuilder(value.length() + 2).append('"');
        for (int index = 0; index < value.length(); index++) {
            char current = value.charAt(index);
            switch (current) {
                case '"' -> builder.append("\\\"");
                case '\\' -> builder.append("\\\\");
                case '\b' -> builder.append("\\b");
                case '\f' -> builder.append("\\f");
                case '\n' -> builder.append("\\n");
                case '\r' -> builder.append("\\r");
                case '\t' -> builder.append("\\t");
                default -> appendJsonCharacter(builder, current);
            }
        }
        return builder.append('"').toString();
    }

    private void appendJsonCharacter(final StringBuilder builder, final char value) {
        if (value < 0x20) {
            builder.append(String.format(Locale.ROOT, "\\u%04x", (int) value));
        } else {
            builder.append(value);
        }
    }

    private record FileMapping(String template, String output) {
    }

    /** @param outputDirectory 生成目录。 @param templateId 模板 ID。 @param projectName 项目名。 @param fileCount 文件数。 */
    public record ProjectScaffoldResult(
            Path outputDirectory,
            String templateId,
            String projectName,
            int fileCount) {
    }
}
