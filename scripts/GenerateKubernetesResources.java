import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Properties;
import java.util.Set;

/** Generates a deterministic Helm chart from a scaffold selection manifest. */
public final class GenerateKubernetesResources {
    private GenerateKubernetesResources() {
    }

    /** Generates resources below {@code deploy/helm/<project>}. */
    public static void main(final String[] args) throws IOException {
        Map<String, String> options = parse(args);
        Path project = Path.of(required(options, "projectDir")).toAbsolutePath().normalize();
        Path manifest = project.resolve("config/wizard-selections.properties").normalize();
        if (!manifest.startsWith(project) || !Files.isRegularFile(manifest)) {
            throw new IOException("wizard selection manifest not found: " + manifest);
        }
        Properties selections = new Properties();
        try (var reader = Files.newBufferedReader(manifest, StandardCharsets.UTF_8)) {
            selections.load(reader);
        }
        String architecture = selections.getProperty("architecture", "single");
        if (!"kubernetes".equals(architecture)) {
            throw new IllegalArgumentException("Kubernetes resources require architecture=kubernetes");
        }
        String transport = selections.getProperty("transport", "none");
        if (!Set.of("tcp", "websocket").contains(transport)) {
            throw new IllegalArgumentException("Kubernetes resources require transport=tcp or transport=websocket");
        }
        String projectName = sanitize(selections.getProperty("projectName", project.getFileName().toString()));
        Path chart = project.resolve("deploy/helm").resolve(projectName).normalize();
        if (!chart.startsWith(project)) {
            throw new IOException("chart output escapes project directory");
        }
        writeChart(chart, projectName, selections);
        System.out.println("zero-kubernetes-resources=ok|chart=" + chart);
    }

    private static void writeChart(final Path chart, final String projectName,
                                   final Properties selections) throws IOException {
        Map<String, String> files = new LinkedHashMap<>();
        files.put("Chart.yaml", chartYaml(projectName));
        files.put("values.yaml", valuesYaml(projectName, selections));
        files.put("templates/_helpers.tpl", helpers(projectName));
        files.put("templates/deployment.yaml", deployment(projectName));
        files.put("templates/service.yaml", service(projectName));
        files.put("templates/configmap.yaml", configMap(projectName, selections));
        files.put("templates/NOTES.txt", notes(projectName));
        // 先检查全部冲突，避免重跑时覆盖用户部署参数或在冲突前写入部分资源。
        for (Map.Entry<String, String> file : files.entrySet()) {
            Path target = chart.resolve(file.getKey());
            if (Files.exists(target) && (!Files.isRegularFile(target)
                    || !Files.readString(target, StandardCharsets.UTF_8).equals(file.getValue()))) {
                throw new IOException("refusing to overwrite modified Kubernetes resource: " + target);
            }
        }
        for (Map.Entry<String, String> file : files.entrySet()) {
            Path target = chart.resolve(file.getKey()).normalize();
            if (!target.startsWith(chart)) {
                throw new IOException("chart file escapes output directory");
            }
            Files.createDirectories(target.getParent());
            Files.writeString(target, file.getValue(), StandardCharsets.UTF_8);
        }
    }

    private static String chartYaml(final String projectName) {
        return "apiVersion: v2\nname: " + projectName + "\ndescription: zeroServer generated deployment\ntype: application\nversion: 0.1.0\nappVersion: \"0.1\"\n";
    }

    private static String valuesYaml(final String projectName, final Properties selections) {
        String transport = selections.getProperty("transport", "none");
        int port = 9000;
        String portName = "websocket".equals(transport) ? "ws" : "tcp";
        return "replicaCount: 1\nimage:\n  repository: " + projectName
                + "\n  tag: latest\n  pullPolicy: IfNotPresent\nservice:\n  type: ClusterIP\n  port: " + port
                + "\n  protocol: " + portName + "\nhealth:\n  port: " + port
                + "\nsecret:\n  existingName: \"\""
                + "\nnetwork:\n  host: 0.0.0.0\n  port: " + port
                + "\nconfig:\n  architecture: " + selections.getProperty("architecture", "kubernetes")
                + "\n  transport: " + transport + "\n  protocol: " + selections.getProperty("protocol", "binary-dsl") + "\n";
    }

    private static String helpers(final String projectName) {
        return "{{- define \"" + projectName + ".name\" -}}\n{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix \"-\" }}\n{{- end }}\n";
    }

    private static String deployment(final String projectName) {
        return "apiVersion: apps/v1\nkind: Deployment\nmetadata:\n  name: {{ include \"" + projectName + ".name\" . }}\nspec:\n  replicas: {{ .Values.replicaCount }}\n  selector:\n    matchLabels:\n      app.kubernetes.io/name: {{ include \"" + projectName + ".name\" . }}\n  template:\n    metadata:\n      labels:\n        app.kubernetes.io/name: {{ include \"" + projectName + ".name\" . }}\n    spec:\n      containers:\n        - name: " + projectName + "\n          image: \"{{ .Values.image.repository }}:{{ .Values.image.tag }}\"\n          imagePullPolicy: {{ .Values.image.pullPolicy }}\n          envFrom:\n            - configMapRef:\n                name: {{ include \"" + projectName + ".name\" . }}\n          {{ if .Values.secret.existingName }}\n            - secretRef:\n                name: {{ .Values.secret.existingName | quote }}\n          {{ end }}\n          ports:\n            - name: {{ .Values.service.protocol }}\n              containerPort: {{ .Values.service.port }}\n              protocol: TCP\n          readinessProbe:\n            tcpSocket:\n              port: {{ .Values.health.port }}\n          livenessProbe:\n            tcpSocket:\n              port: {{ .Values.health.port }}\n";
    }

    private static String service(final String projectName) {
        return "apiVersion: v1\nkind: Service\nmetadata:\n  name: {{ include \"" + projectName + ".name\" . }}\nspec:\n  type: {{ .Values.service.type }}\n  selector:\n    app.kubernetes.io/name: {{ include \"" + projectName + ".name\" . }}\n  ports:\n    - name: {{ .Values.service.protocol }}\n      protocol: TCP\n      port: {{ .Values.service.port }}\n      targetPort: {{ .Values.service.protocol }}\n";
    }

    private static String configMap(final String projectName, final Properties selections) {
        return "apiVersion: v1\nkind: ConfigMap\nmetadata:\n  name: {{ include \"" + projectName + ".name\" . }}\ndata:\n  ZERO_ARCHITECTURE: \"{{ .Values.config.architecture }}\"\n  ZERO_TRANSPORT: \"{{ .Values.config.transport }}\"\n  ZERO_PROTOCOL: \"{{ .Values.config.protocol }}\"\n  ZERO_NET_HOST: \"{{ .Values.network.host }}\"\n  ZERO_NET_PORT: \"{{ .Values.network.port }}\"\n  ZERO_NODE_ID: \"{{ .Release.Name }}-{{ .Release.Revision }}\"\n";
    }

    private static String notes(final String projectName) {
        return "Deployment " + projectName + " is configured with TCP readiness and liveness probes.\n"
                + "Build the image with docker build -t " + projectName + ":latest . and set secret.existingName to a secret managed outside this chart when required.\n";
    }

    private static Map<String, String> parse(final String[] args) {
        Map<String, String> values = new LinkedHashMap<>();
        for (int index = 0; index < args.length; index++) {
            if (!args[index].startsWith("--") || index + 1 >= args.length) {
                throw new IllegalArgumentException("expected --key value arguments");
            }
            values.put(args[index].substring(2), args[++index]);
        }
        return values;
    }

    private static String required(final Map<String, String> values, final String key) {
        String value = values.get(key);
        if (value == null || value.isBlank()) {
            throw new IllegalArgumentException("missing --" + key);
        }
        return value;
    }

    private static String sanitize(final String value) {
        String normalized = value == null ? "zero-server" : value.toLowerCase(java.util.Locale.ROOT).replaceAll("[^a-z0-9-]", "-");
        if (normalized.length() > 63) normalized = normalized.substring(0, 63);
        return normalized.replaceAll("^-+|-+$", "").replaceAll("-{2,}", "-").isBlank()
                ? "zero-server" : normalized.replaceAll("^-+|-+$", "").replaceAll("-{2,}", "-");
    }
}
