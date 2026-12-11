package group.zn.zero.wizard;

import com.google.gson.Gson;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import static group.zn.zero.wizard.WizardModels.ComponentSource;
import static group.zn.zero.wizard.WizardModels.SourceKind;
import static group.zn.zero.wizard.WizardModels.Status;

/** Reads trusted metadata from the local checkout or a public GitHub repository. */
public final class ComponentSources {
    private static final long MAX_FILE_BYTES = 512_000L;
    private static final Pattern GITHUB = Pattern.compile(
            "https?://github\\.com/([^/]+)/([^/#]+)(?:/tree/([^/#]+))?/?");
    private final HttpClient http;
    private final Gson gson;

    /** Creates a source reader with bounded network timeouts. */
    public ComponentSources() {
        http = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(8)).build();
        gson = new Gson();
    }

    /** Inspects a local zeroServer checkout. */
    public ComponentSource inspectLocal(final Path root) {
        if (!Files.isDirectory(root.resolve("templates"))) {
            return new ComponentSource("local", SourceKind.LOCAL, root.toString(), "working-tree", "",
                    "error", "templates directory is missing");
        }
        try {
            String digest = digest(root.resolve("templates"));
            return new ComponentSource("local", SourceKind.LOCAL, root.toAbsolutePath().toString(),
                    "working-tree", digest, "ready", "local catalog loaded");
        } catch (IOException exception) {
            return new ComponentSource("local", SourceKind.LOCAL, root.toString(), "working-tree", "",
                    "error", exception.getMessage());
        }
    }

    /** Reads a public GitHub repository's catalog metadata without executing its code. */
    public ComponentSource inspectGitHub(final String repositoryUrl) {
        Matcher matcher = GITHUB.matcher(repositoryUrl.trim());
        if (!matcher.matches()) {
            return new ComponentSource("github", SourceKind.GITHUB, repositoryUrl, "", "", "error",
                    "expected https://github.com/{owner}/{repo}[/tree/{revision}]");
        }
        String owner = matcher.group(1);
        String repo = matcher.group(2).replaceAll("\\.git$", "");
        String revision = matcher.group(3) == null ? "HEAD" : matcher.group(3);
        try {
            String body = get("https://raw.githubusercontent.com/" + owner + "/" + repo + "/"
                    + revision + "/wizard.catalog.json");
            validateCatalog(body);
            return new ComponentSource("github:" + owner + "/" + repo, SourceKind.GITHUB,
                    repositoryUrl, revision, sha256(body), "ready", "public catalog loaded");
        } catch (Exception exception) {
            return new ComponentSource("github:" + owner + "/" + repo, SourceKind.GITHUB,
                    repositoryUrl, revision, "", "error", safeMessage(exception));
        }
    }

    /** Returns templates and components visible from a source. */
    public CatalogView catalog(final ComponentSource source, final Path localRoot) {
        if ("error".equals(source.status())) {
            return new CatalogView(source, List.of(), List.of(), List.of(source.message()));
        }
        if (source.kind() == SourceKind.LOCAL) {
            return localCatalog(source, localRoot);
        }
        return githubCatalog(source);
    }

    /** Compact source catalog returned to REST and CLI clients. */
    public record CatalogView(ComponentSource source, List<CatalogItem> templates,
                              List<CatalogItem> components, List<String> errors) {
        public CatalogView {
            templates = List.copyOf(templates);
            components = List.copyOf(components);
            errors = List.copyOf(errors);
        }
    }

    /** A catalog item with capability state and a production gap. */
    public record CatalogItem(String id, String label, String description, Status status, String gap) {
    }

    private CatalogView localCatalog(final ComponentSource source, final Path root) {
        try {
            List<CatalogItem> templates = Files.list(root.resolve("templates"))
                    .filter(Files::isDirectory)
                    .map(path -> new CatalogItem(path.getFileName().toString(), path.getFileName().toString(),
                            "zeroServer built-in scaffold", Status.PROTOTYPE, "see generated NEXT_STEPS.md"))
                    .sorted(Comparator.comparing(CatalogItem::id)).toList();
            List<CatalogItem> components = List.of(
                    item("event", "事件", Status.LIMITED, "持久死信和通知重放需应用接入"),
                    item("actor", "Actor", Status.LIMITED, "跨进程 owner 和恢复需真实环境验证"),
                    item("net", "Netty 网络", Status.LIMITED, "握手、鉴权、TLS 和连接治理需应用接入"),
                    item("mongo", "MongoDB", Status.LIMITED, "schema、索引和容量需应用验证"),
                    item("redis", "Redis", Status.LIMITED, "热 key、恢复和大集合策略需应用验证"),
                    item("postgresql", "PostgreSQL", Status.LIMITED, "查询、索引和迁移需应用定义"),
                    item("kafka", "Kafka RPC", Status.LIMITED, "topic、ACL、超时和恢复需真实环境验证"),
                    item("nacos", "Nacos", Status.LIMITED, "注册、readiness 和故障接管需真实环境验证"));
            return new CatalogView(source, templates, components, List.of());
        } catch (IOException exception) {
            return new CatalogView(source, List.of(), List.of(), List.of(exception.getMessage()));
        }
    }

    private CatalogView githubCatalog(final ComponentSource source) {
        try {
            String body = get(rawCatalogUrl(source.location(), source.revision()));
            JsonObject root = JsonParser.parseString(body).getAsJsonObject();
            List<CatalogItem> items = new ArrayList<>();
            if (root.has("templates")) {
                root.getAsJsonArray("templates").forEach(value -> items.add(gson.fromJson(value, CatalogItem.class)));
            }
            return new CatalogView(source, items, List.of(), List.of());
        } catch (Exception exception) {
            return new CatalogView(source, List.of(), List.of(), List.of(safeMessage(exception)));
        }
    }

    private String get(final String url) throws IOException, InterruptedException {
        HttpRequest request = HttpRequest.newBuilder(URI.create(url)).timeout(Duration.ofSeconds(12))
                .header("Accept", "application/json").GET().build();
        HttpResponse<String> response = http.send(request, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8));
        if (response.statusCode() < 200 || response.statusCode() >= 300) {
            throw new IOException("remote catalog HTTP " + response.statusCode());
        }
        if (response.body().getBytes(StandardCharsets.UTF_8).length > MAX_FILE_BYTES) {
            throw new IOException("remote catalog exceeds size limit");
        }
        return response.body();
    }

    private static void validateCatalog(final String body) {
        JsonObject root = JsonParser.parseString(body).getAsJsonObject();
        if (!root.has("schemaVersion") || root.get("schemaVersion").getAsInt() != 1) {
            throw new IllegalArgumentException("unsupported wizard catalog schema");
        }
    }

    private static String rawCatalogUrl(final String location, final String revision) {
        Matcher matcher = GITHUB.matcher(location);
        if (!matcher.matches()) throw new IllegalArgumentException("invalid GitHub source");
        return "https://raw.githubusercontent.com/" + matcher.group(1) + "/"
                + matcher.group(2).replaceAll("\\.git$", "") + "/" + revision + "/wizard.catalog.json";
    }

    private static String digest(final Path directory) throws IOException {
        try (var files = Files.walk(directory)) {
            String joined = files.filter(Files::isRegularFile).sorted().map(path -> {
                try { return path.toString() + Files.size(path) + Files.getLastModifiedTime(path); }
                catch (IOException exception) { return path.toString(); }
            }).reduce("", String::concat);
            return sha256(joined);
        }
    }

    private static String sha256(final String value) {
        try {
            byte[] digest = MessageDigest.getInstance("SHA-256").digest(value.getBytes(StandardCharsets.UTF_8));
            return java.util.HexFormat.of().formatHex(digest);
        } catch (Exception exception) {
            throw new IllegalStateException("SHA-256 unavailable", exception);
        }
    }

    private static CatalogItem item(final String id, final String label, final Status status, final String gap) {
        return new CatalogItem(id, label, "built-in zeroServer component", status, gap);
    }

    private static String safeMessage(final Exception exception) {
        return exception.getMessage() == null ? exception.getClass().getSimpleName() : exception.getMessage();
    }
}
