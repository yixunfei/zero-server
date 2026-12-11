package group.zn.zero.wizard;

import com.google.gson.Gson;
import com.google.gson.GsonBuilder;
import com.google.gson.JsonParseException;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import com.sun.net.httpserver.HttpHandler;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutorService;

import static group.zn.zero.wizard.WizardModels.ComponentSource;
import static group.zn.zero.wizard.WizardModels.SourceKind;
import static group.zn.zero.wizard.WizardModels.WizardPlan;
import static group.zn.zero.wizard.WizardModels.WizardRequest;

/** Small standalone REST server for desktop clients and automation. */
public final class WizardService implements AutoCloseable {
    private static final int MAX_BODY_BYTES = 1_000_000;
    private final Path repositoryRoot;
    private final WizardEngine engine;
    private final ComponentSources sources;
    private final WizardTasks tasks;
    private final Gson gson = new GsonBuilder().disableHtmlEscaping().create();
    private HttpServer server;
    private ExecutorService executor;

    /** Creates a service bound to a zeroServer checkout. */
    public WizardService(final Path repositoryRoot) {
        this.repositoryRoot = repositoryRoot.toAbsolutePath().normalize();
        engine = new WizardEngine(this.repositoryRoot);
        sources = new ComponentSources();
        tasks = new WizardTasks(this.repositoryRoot);
    }

    /** Starts HTTP endpoints on the requested port. */
    public void start(final int port) throws IOException {
        if (server != null) {
            throw new IllegalStateException("service is already started");
        }
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", port), 0);
        executor = Executors.newVirtualThreadPerTaskExecutor();
        server.setExecutor(executor);
        server.createContext("/api/v1/schema", guarded(exchange -> json(exchange, 200, WizardSchema.questions())));
        server.createContext("/api/v1/source/local", guarded(this::localSource));
        server.createContext("/api/v1/source/github", guarded(this::githubSource));
        server.createContext("/api/v1/plan", guarded(this::plan));
        server.createContext("/api/v1/generate", guarded(this::generate));
        server.createContext("/api/v1/tasks", guarded(this::task));
        server.createContext("/", guarded(exchange -> error(exchange, 404, "NOT_FOUND", "unknown endpoint")));
        server.start();
    }

    /** Returns the bound port; useful when the service was started with port zero. */
    public int boundPort() {
        if (server == null) {
            throw new IllegalStateException("service is not started");
        }
        return server.getAddress().getPort();
    }

    /** Stops the service and its executor. */
    @Override public void close() {
        if (server != null) server.stop(0);
        if (executor != null) executor.close();
        tasks.close();
    }

    private void localSource(final HttpExchange exchange) throws IOException {
        if (!method(exchange, "GET")) return;
        ComponentSource source = sources.inspectLocal(repositoryRoot);
        json(exchange, 200, sources.catalog(source, repositoryRoot));
    }

    private void githubSource(final HttpExchange exchange) throws IOException {
        if (!method(exchange, "POST")) return;
        Map<?, ?> body;
        try {
            body = gson.fromJson(read(exchange), Map.class);
        } catch (PayloadTooLargeException exception) {
            error(exchange, 413, "REQUEST_TOO_LARGE", "request body exceeds 1000000 bytes");
            return;
        } catch (RuntimeException exception) {
            error(exchange, 400, "INVALID_JSON", "request body must be a JSON object");
            return;
        }
        if (body == null) {
            error(exchange, 400, "INVALID_REQUEST", "request body is required");
            return;
        }
        Object rawUrl = body.get("url");
        String url = rawUrl == null ? "" : String.valueOf(rawUrl);
        ComponentSource source = sources.inspectGitHub(url);
        json(exchange, "error".equals(source.status()) ? 422 : 200, sources.catalog(source, repositoryRoot));
    }

    private void plan(final HttpExchange exchange) throws IOException {
        if (!method(exchange, "POST")) return;
        WizardRequest request = request(exchange);
        if (request == null) return;
        if (!valid(exchange, request)) return;
        json(exchange, 200, engine.plan(request));
    }

    private void generate(final HttpExchange exchange) throws IOException {
        if (!method(exchange, "POST")) return;
        WizardRequest request = request(exchange);
        if (request == null) return;
        if (!valid(exchange, request)) return;
        WizardPlan plan = engine.plan(request);
        json(exchange, plan.generationAllowed() ? 202 : 409,
                plan.generationAllowed() ? tasks.start(plan) : plan);
    }

    private void task(final HttpExchange exchange) throws IOException {
        if (!method(exchange, "GET")) return;
        String[] parts = exchange.getRequestURI().getPath().split("/");
        if (parts.length != 5 || parts[4].isBlank()) {
            error(exchange, 400, "TASK_ID_REQUIRED", "task id is required");
            return;
        }
        var snapshot = tasks.get(parts[4]);
        if (snapshot == null) {
            error(exchange, 404, "TASK_NOT_FOUND", "unknown task");
            return;
        }
        json(exchange, 200, snapshot);
    }

    private boolean method(final HttpExchange exchange, final String expected) throws IOException {
        if (expected.equalsIgnoreCase(exchange.getRequestMethod())) return true;
        exchange.getResponseHeaders().set("Allow", expected);
        json(exchange, 405, new WizardModels.ErrorBody("METHOD_NOT_ALLOWED", expected, Map.of()));
        return false;
    }

    private WizardRequest request(final HttpExchange exchange) throws IOException {
        try {
            WizardRequest request = gson.fromJson(read(exchange), WizardRequest.class);
            if (request == null) {
                error(exchange, 400, "INVALID_REQUEST", "request body is required");
            }
            return request;
        } catch (JsonParseException | IllegalArgumentException | NullPointerException exception) {
            error(exchange, 400, "INVALID_JSON", "request body is not a valid WizardRequest");
            return null;
        } catch (PayloadTooLargeException exception) {
            error(exchange, 413, "REQUEST_TOO_LARGE", "request body exceeds 1000000 bytes");
            return null;
        }
    }

    private boolean valid(final HttpExchange exchange, final WizardRequest request) throws IOException {
        List<String> errors = WizardRequestValidator.validate(request, repositoryRoot);
        if (!errors.isEmpty()) {
            json(exchange, 422, new WizardModels.ErrorBody("INVALID_REQUEST", "request validation failed",
                    Map.of("fields", String.join("; ", errors))));
            return false;
        }
        return true;
    }

    private String read(final HttpExchange exchange) throws IOException, PayloadTooLargeException {
        if (exchange.getRequestBody() == null) {
            return "";
        }
        try (InputStream input = exchange.getRequestBody()) {
            byte[] bytes = input.readNBytes(MAX_BODY_BYTES + 1);
            if (bytes.length > MAX_BODY_BYTES) {
                throw new PayloadTooLargeException();
            }
            return new String(bytes, StandardCharsets.UTF_8);
        }
    }

    private void error(final HttpExchange exchange, final int status, final String code,
                       final String message) throws IOException {
        json(exchange, status, new WizardModels.ErrorBody(code, message, Map.of()));
    }

    private void json(final HttpExchange exchange, final int status, final Object body) throws IOException {
        byte[] bytes = gson.toJson(body).getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().set("Content-Type", "application/json; charset=utf-8");
        exchange.getResponseHeaders().set("Cache-Control", "no-store");
        exchange.sendResponseHeaders(status, bytes.length);
        try (OutputStream output = exchange.getResponseBody()) { output.write(bytes); }
    }

    private HttpHandler guarded(final HttpHandler handler) {
        return exchange -> {
            try {
                handler.handle(exchange);
            } catch (RuntimeException exception) {
                error(exchange, 500, "INTERNAL_ERROR", "request could not be completed");
            } finally {
                exchange.close();
            }
        };
    }

    private static final class PayloadTooLargeException extends IOException {
        private static final long serialVersionUID = 1L;
    }
}
