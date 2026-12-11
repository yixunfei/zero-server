import 'dart:convert';

/// 组合根拥有存储和受管执行域，HTTP 模块仅借用它们。
String documentHttpServerSource(String service, {required bool persistent}) {
  final required = switch (service) {
    'PostgresqlJsonDocumentService' =>
      'requireEnvironment("ZERO_POSTGRESQL_URL", "ZERO_POSTGRES_USER", "ZERO_POSTGRES_PASSWORD");',
    'MongoJsonDocumentService' =>
      'requireEnvironment("ZERO_MONGO_URI", "ZERO_MONGO_DATABASE");',
    'RedisJsonDocumentService' => 'requireEnvironment("ZERO_REDIS_URI");',
    _ => '',
  };
  return _documentHttpServerTemplate
      .replaceAll('{{service}}', service)
      .replaceAll('{{requiredEnvironment}}', required)
      .replaceAll(
          '{{storageCleanup}}',
          persistent
              ? 'if (storage != null) try { storage.close(); } catch (RuntimeException | Error suppressed) { failure.addSuppressed(suppressed); }'
              : '')
      .replaceAll(
          '{{storageOwner}}',
          persistent
              ? 'storage'
              : '() -> { /* Memory provider has no external resource. */ }');
}

/// 固定 Java 组合根模板；仅替换已审查的 provider 生命周期差异。
const _documentHttpServerTemplate = '''package group.zn.zero.prototype;

import group.zn.zero.data.json.http.DocumentHttpHandler;
import group.zn.zero.data.json.http.DocumentHttpRuntimeOptions;
import group.zn.zero.data.json.http.ServiceTokenAuthentication;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.netty.NettyHttpServer;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import java.nio.file.Path;
import java.time.Duration;
import java.util.Objects;
import java.util.concurrent.CountDownLatch;
import java.util.function.Function;
import java.util.function.UnaryOperator;

/** Generated loopback service identity endpoint; owns all resources. @author zn */
public final class DocumentHttpServer implements AutoCloseable {
    /** Owned network listener. */
    private final NettyHttpServer server;
    /** Bounded cleanup with permanent first-failure responsibility. */
    private final CloseSequence closing;

    /** Package-local assembly seam; the public factory always supplies the selected provider. */
    DocumentHttpServer(ZeroRuntimeExecutors runtime, AutoCloseable storage,
            DocumentHttpHandler handler, NettyHttpServer server) {
        this(runtime, storage, handler, server, DocumentHttpRuntimeOptions.defaults());
    }

    /** Package-local assembly receives the same validated startup snapshot used to acquire resources. */
    DocumentHttpServer(ZeroRuntimeExecutors runtime, AutoCloseable storage,
            DocumentHttpHandler handler, NettyHttpServer server, DocumentHttpRuntimeOptions options) {
        this.server = server;
        closing = new CloseSequence(
                CloseSequence.once(() -> {
                    handler.close();
                    if (!handler.drain(Duration.ofMillis(options.drainMillis()))) {
                        throw new IllegalStateException("HTTP drain incomplete; writes may be unknown");
                    }
                }),
                CloseSequence.once(server::stop),
                CloseSequence.once(runtime),
                CloseSequence.repeatable(new AutoCloseable() {
                    private boolean attempted;
                    @Override public void close() throws Exception {
                        if (attempted) return;
                        if (handler.activeOperations() != 0) {
                            throw new IllegalStateException("HTTP operations still own storage; close again after completion");
                        }
                        attempted = true;
                        storage.close();
                    }
                }));
    }

    /** Starts on loopback; port 0 permits ephemeral test ports. Startup failures release resources.
     * @param port Bind port. @return Owned server; close after use. @throws Exception Configuration/startup failure.
     */
    public static DocumentHttpServer open(final int port) throws Exception {
        return open(port, api -> api);
    }

    /** Binds a user service once before listening. The factory borrows only the JSON API, never its owner.
     * The returned function must be thread-safe; authentication, deadlines and admission apply before each call.
     * Do not close borrowed resources, create executors or retry unknown writes. Startup failure rolls back owners.
     * @param port Bind port. @param factory User service factory. @return Owned server. @throws Exception Startup failure.
     */
    public static DocumentHttpServer open(final int port,
            final UnaryOperator<Function<String, String>> factory) throws Exception {
        return open(port, factory, DocumentHttpRuntimeOptions.loadResource("/document-http-runtime.properties"));
    }

    /** Explicit programmatic full-snapshot override; no implicit merging or provider fallback.
     * @param port Loopback bind port. @param factory User service factory borrowing only the API.
     * @param options Validated non-secret budgets. @return Owned server. @throws Exception Startup failure.
     */
    public static DocumentHttpServer open(final int port,
            final UnaryOperator<Function<String, String>> factory,
            final DocumentHttpRuntimeOptions options) throws Exception {
        if (port < 0 || port > 65535) throw new IllegalArgumentException("port must be 0..65535");
        Objects.requireNonNull(factory, "factory");
        Objects.requireNonNull(options, "options");
        {{requiredEnvironment}}
        String config = System.getenv("ZERO_DOCUMENT_HTTP_AUTH_FILE");
        if (config == null || config.isBlank()) throw new IllegalArgumentException("ZERO_DOCUMENT_HTTP_AUTH_FILE is required");
        var auth = ServiceTokenAuthentication.load(Path.of(config));
        var runtime = ZeroRuntimeExecutors.remoteIo("document-http", Duration.ofMillis(options.closeMillis()));
        {{service}} storage = null;
        DocumentHttpHandler handler = null;
        NettyHttpServer server = null;
        try {
            storage = new {{service}}();
            Function<String, String> application = Objects.requireNonNull(factory.apply(storage::execute), "application");
            handler = new DocumentHttpHandler(application, auth, runtime.remoteIoExecutor(),
                    runtime.scheduledExecutor("document-http"), options.maxInflight(),
                    Duration.ofMillis(options.executionTimeoutMillis()), event -> { });
            server = new NettyHttpServer(ServerOptions.http("127.0.0.1", port).withIoThreads(1, 2)
                    .withMaxFrameLength(65536).withHttpRequestTimeout(Duration.ofMillis(options.transportTimeoutMillis())), handler,
                    runtime.remoteIoExecutor(), group.zn.zero.security.SecurityMetadataVerifier.failClosed(), null,
                    Duration.ofSeconds(3), options.maxConnections(), options.closeMillis());
            server.start();
            return new DocumentHttpServer(runtime, {{storageOwner}}, handler, server, options);
        } catch (Exception | Error failure) {
            if (handler != null) try { handler.close(); } catch (RuntimeException | Error suppressed) { failure.addSuppressed(suppressed); }
            if (server != null) try { server.stop(); } catch (RuntimeException | Error suppressed) { failure.addSuppressed(suppressed); }
            {{storageCleanup}}
            try { runtime.close(); } catch (RuntimeException | Error suppressed) { failure.addSuppressed(suppressed); }
            throw failure;
        }
    }

    /** @return Actual loopback port; thread-safe, no mutation. */
    public int port() { return server.boundPort(); }

    private static void requireEnvironment(final String... names) {
        for (String name : names) {
            String value = System.getenv(name);
            if (value == null || value.isBlank()) throw new IllegalArgumentException(name + " is required");
        }
    }

    /** Stops admission, drains within the configured budget, then closes transport and execution resources.
     * Storage stays owned while a started operation is active. After it exits, call close again to release storage.
     * Thread-safe; a previous failure is reported on every close even after late cleanup succeeds.
     * @throws group.zn.zero.core.error.ZeroException A shutdown step failed; independent cleanup is still attempted.
     */
    @Override public void close() { closing.close(); }

    /** Runs until process shutdown. No secrets or backend exception text are printed.
     * @param args Unused. @throws Exception Only non-sensitive lifecycle failures.
     */
    public static void main(final String[] args) throws Exception {
        try {
            if (args.length != 0) throw new IllegalArgumentException("no arguments");
            String rawPort = System.getenv("ZERO_DOCUMENT_HTTP_PORT");
            var server = open(rawPort == null ? 8080 : Integer.parseInt(rawPort));
            Runtime.getRuntime().addShutdownHook(new Thread(server::close, "document-http-shutdown"));
            System.out.println("DOCUMENT_HTTP_READY 127.0.0.1:" + server.port());
            new CountDownLatch(1).await();
        } catch (Exception failure) {
            throw new IllegalStateException("Document HTTP startup or lifecycle failed; check external configuration");
        }
    }
}
''';

/// 真实 HttpClient 验收；凭据只通过进程环境传入，不输出。
String documentHttpExampleSource(String domain) =>
    '''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.UUID;

/** Executable HTTP acceptance client, not a production token issuer. @author zn */
public final class DocumentHttpExample {
    /** Selected generated domain. */
    private static final String DOMAIN = ${jsonEncode(domain)};
    private DocumentHttpExample() { }

    /** Runs smoke, verify <id>, or unavailable <id>; credentials stay external.
     * @param args Scenario and optional persisted ID. @throws Exception Failed acceptance assertion or transport failure.
     */
    public static void main(final String[] args) throws Exception {
        String mode = args.length == 0 ? "smoke" : args[0];
        if (args.length > 2 || !("smoke".equals(mode) || "verify".equals(mode) || "unavailable".equals(mode))
                || (!"smoke".equals(mode) && args.length != 2)
                || (args.length == 2 && !args[1].matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}"))) {
            throw new IllegalArgumentException("smoke [id], verify id or unavailable id");
        }
        String token = System.getenv("ZERO_DOCUMENT_HTTP_TOKEN");
        String readToken = System.getenv("ZERO_DOCUMENT_HTTP_READ_TOKEN");
        if (token == null || readToken == null) throw new IllegalArgumentException("external acceptance tokens required");
        try (var server = DocumentHttpServer.open(0); var client = HttpClient.newHttpClient()) {
            URI uri = URI.create("http://127.0.0.1:" + server.port() + "/v1/documents/execute");
            String id = args.length > 1 ? args[1] : "http-" + UUID.randomUUID();
            JsonObject read = command("read", id);
            if (args.length > 0 && args[0].equals("unavailable")) {
                expect(send(client, uri, token, read), 503, "ZERO-DOCUMENT-READ-FAILED");
                System.out.println("HTTP_UNAVAILABLE_PASSED"); return;
            }
            if (args.length > 0 && args[0].equals("verify")) {
                tombstone(send(client, uri, token, read));
                System.out.println("HTTP_PERSISTENCE_PASSED"); return;
            }
            expect(send(client, uri, "invalid", read), 401, "ZERO-DOCUMENT-HTTP-UNAUTHORIZED");
            JsonObject create = command("create", id);
            create.addProperty("expectedVersion", "0"); create.addProperty("operationId", "create-" + id);
            create.add("document", JsonParser.parseString("{\\"score\\":1}"));
            expect(send(client, uri, readToken, create), 403, "ZERO-DOCUMENT-HTTP-FORBIDDEN");
            expect(send(client, uri, token, create), 200, null);
            expect(send(client, uri, token, create), 200, null);
            expect(send(client, uri, readToken, read), 200, null);
            JsonObject update = create.deepCopy(); update.addProperty("operation", "update");
            update.addProperty("operationId", "update-" + id); update.addProperty("expectedVersion", "2");
            expect(send(client, uri, token, update), 409, "ZERO-DOCUMENT-VERSION-CONFLICT");
            update.addProperty("expectedVersion", "1");
            expect(send(client, uri, token, update), 200, null);
            JsonObject delete = command("delete", id);
            delete.addProperty("expectedVersion", "2"); delete.addProperty("operationId", "delete-" + id);
            expect(send(client, uri, token, delete), 200, null);
            expect(send(client, uri, token, delete), 200, null);
            tombstone(send(client, uri, token, read));
            expect(send(client, uri, token, create), 409, "ZERO-DOCUMENT-VERSION-CONFLICT");
            var hidden = read.deepCopy(); hidden.addProperty("domain", "hidden.domain");
            expect(send(client, uri, token, hidden), 403, "ZERO-DOCUMENT-HTTP-FORBIDDEN");
            System.out.println("HTTP_SMOKE_PASSED " + id);
        }
    }

    private static JsonObject command(String operation, String id) {
        var result = new JsonObject(); result.addProperty("operation", operation);
        result.addProperty("domain", DOMAIN); result.addProperty("id", id); return result;
    }
    private static HttpResponse<String> send(HttpClient client, URI uri, String token, JsonObject command) throws Exception {
        return client.send(HttpRequest.newBuilder(uri).timeout(Duration.ofSeconds(8))
                .header("Authorization", "Bearer " + token).header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(command.toString())).build(), HttpResponse.BodyHandlers.ofString());
    }
    private static void expect(HttpResponse<String> response, int status, String error) {
        if (response.statusCode() != status) throw new AssertionError("unexpected HTTP status: " + response.statusCode());
        var json = JsonParser.parseString(response.body()).getAsJsonObject();
        if (error != null && !error.equals(json.get("errorCode").getAsString())) throw new AssertionError("unexpected errorCode");
        if (status == 200 && !json.get("ok").getAsBoolean()) throw new AssertionError("API not successful");
    }
    private static void tombstone(HttpResponse<String> response) {
        expect(response, 200, null);
        var result = JsonParser.parseString(response.body()).getAsJsonObject().getAsJsonObject("result");
        if (!result.get("deleted").getAsBoolean() || !"3".equals(result.get("version").getAsString())) {
            throw new AssertionError("persistent tombstone mismatch");
        }
    }
}
''';

const documentHttpReadme = '''## Service identity HTTP API

Optional HTTP binding is enabled for this output. Start `group.zn.zero.prototype.DocumentHttpServer`.
Only 127.0.0.1 is supported; ZERO_DOCUMENT_HTTP_PORT defaults to 8080.
POST /v1/documents/execute accepts the same strict JSON commands with Authorization: Bearer <token>.
All four providers share the same HTTP module. This grants service access to whole domains, without player/tenant ownership rules.

Set ZERO_DOCUMENT_HTTP_AUTH_FILE to a restricted external UTF-8 JSON file:
`{"identities":[{"subject":"service-name","tokenSha256":"<64 lowercase hex SHA-256>","expiresAt":"<future UTC instant within one year>","grants":[{"domain":"<generated domain>","operations":["read"]}]}]}`
Generate at least 32 random bytes as a base64url token (43..128 characters); keep the original token with the caller only.
No working credential or default administrator is generated. Missing/invalid configuration fails startup.
For rotation register new and old tokens together; replace the file and restart to revoke old credentials.

Maximum request and strict JSON response remain 64 KiB (protocol boundary).
`src/main/resources/document-http-runtime.properties` is the actual required startup input, validated before credentials, provider, executors or listener.
The tool writes all six effective project values and their sources to `configuration/document-http.json` as a review summary; editing that JSON does not configure the runtime.
Defaults: 64 actual operations, 256 admitted connections, 3000ms execution response, 10000ms per HTTP input/response phase, 5000ms drain and 5000ms per-resource close.
Connections keep their admission slot until actual close. The single listener also owns one temporary acceptance/rejection slot; the OS backlog is separate.
The transport budget starts on connection acceptance and resets its input timer after each complete request; response timing starts separately on dispatch. Either deadline closes the connection. It is not one cumulative end-to-end request deadline.
Transport timeout includes input and output and must be at least execution timeout. Both clocks can expire while a started operation continues.
Limits are positive and bounded; no zero means default, disabled or unlimited. Every data domain shares this single HTTP entrypoint.
Network and execution shutdown each consume their close budget; the process may need several phases, and blocked user code must finish explicitly.
Advanced user launchers may pass one complete `DocumentHttpRuntimeOptions` snapshot to `open(port, factory, options)`; it replaces the resource snapshot and never merges arbitrary provider properties.
HTTP 401/403/409/429/503 distinguish identity, permission, conflict, overload and unavailable/unknown outcomes.
A started write returning ZERO-DOCUMENT-WRITE-UNKNOWN may have committed. Read the same ID and inspect operationId/version; never automatically retry with a new operationId.
Expired responses keep their capacity reservation until the underlying operation really exits.
Close stops admission, drains, and releases transport/executors. If an operation remains active, its storage owner is retained.
After the user operation actually exits, explicitly close again to release that owner; every close still reports the first failure.
Storage close is attempted once and never automatically retried. Do not interpret a failed close as a completed write or full release.
Framework-level malformed HTTP can return plain transport errors or close the connection.

Build with `mvn verify dependency:build-classpath -Dmdep.outputFile=target/classpath.txt` using Java 21.
Run `DocumentHttpExample` with external ZERO_DOCUMENT_HTTP_TOKEN (all four grants) and ZERO_DOCUMENT_HTTP_READ_TOKEN (read only).
It starts a real ephemeral loopback listener and asserts CRUD, replay, CAS, tombstones and authorization.
`verify <id>` checks persisted tombstones in another JVM; `unavailable <id>` checks unavailable backends.
Maven compilation alone is not behavioral acceptance. In-memory storage is not persistent.

For user business rules, keep a user-owned service that accepts `Function<String, String>` and exposes `execute(String)`.
Bind it with `DocumentHttpServer.open(port, api -> new YourDocumentService(api)::execute)`.
The factory runs once on the startup thread before listening and borrows the high-level API only.
The business function must be thread-safe and return the existing strict JSON envelope with boolean `ok`.
It runs inside the existing authenticated, authorized, bounded IO boundary; it owns no driver, pool, executor or close action.
Factory exceptions/null results roll back resources. Invalid/oversized output never becomes success; after a started write its outcome is unknown.
The default `open(port)` uses the original document API. User source files outside ownership are preserved by regeneration.

No remote TLS, player authorization, hot revocation, distributed limits, durable audit or production capacity claim is made.
DocumentHttpHandler exposes a nonblocking redacted observation callback; this generated launcher leaves it unbound until an observability sink is selected.
''';
