import 'dart:convert';

import 'data_domain_acceptance_config.dart';

const dataDocumentUserMain = 'example.DocumentExtension';

/// Two ordinary user files. Business code borrows only the high-level API;
/// the composition root closes the generated owner, never a driver or pool.
Map<String, String> dataDomainExtensionFiles(
    DataDomainAcceptanceProfile profile) {
  final service = switch (profile.provider) {
    'postgresql' => 'PostgresqlJsonDocumentService',
    'mongo' => 'MongoJsonDocumentService',
    'redis' => 'RedisJsonDocumentService',
    _ => 'JsonDocumentService',
  };
  final binding = profile.http
      ? '''try (var server = DocumentHttpServer.open(0, api -> new DocumentRules(api)::execute);
             var client = java.net.http.HttpClient.newHttpClient()) {
            String token = System.getenv("ZERO_DOCUMENT_HTTP_TOKEN");
            var uri = java.net.URI.create("http://127.0.0.1:" + server.port() + "/v1/documents/execute");
            exercise(text -> {
                try {
                    return client.send(java.net.http.HttpRequest.newBuilder(uri)
                            .timeout(java.time.Duration.ofSeconds(8)).header("Authorization", "Bearer " + token)
                            .header("Content-Type", "application/json")
                            .POST(java.net.http.HttpRequest.BodyPublishers.ofString(text)).build(),
                            java.net.http.HttpResponse.BodyHandlers.ofString()).body();
                } catch (java.io.IOException failure) { throw new IllegalStateException("HTTP acceptance failed"); }
                catch (InterruptedException failure) {
                    Thread.currentThread().interrupt(); throw new IllegalStateException("HTTP acceptance interrupted");
                }
            });
        }'''
      : profile.persistent
          ? '''try (var owner = new $service()) {
            exercise(new DocumentRules(owner::execute)::execute);
        }'''
          : '''var owner = new $service();
        exercise(new DocumentRules(owner::execute)::execute);''';
  return {
    'src/main/java/example/DocumentRules.java': _rules,
    'src/main/java/example/DocumentExtension.java': _main
        .replaceAll(
            '@SERVICE_IMPORT@', profile.http ? 'DocumentHttpServer' : service)
        .replaceAll('@DOMAIN@', jsonEncode(profile.domains.first))
        .replaceAll('@BINDING@', binding),
  };
}

const _rules = r'''package example;

import group.zn.zero.data.json.StrictDocumentJson;
import java.math.BigDecimal;
import java.util.Objects;
import java.util.function.Function;

/** User-owned, stateless score rule; no resources, retry or framework glue. @author zn */
public final class DocumentRules {
    /** Borrowed high-level API; lifetime belongs to the composition root. */
    private final Function<String, String> api;
    /** @param api Borrowed JSON API. */
    public DocumentRules(final Function<String, String> api) { this.api = Objects.requireNonNull(api); }
    /** @param request Strict JSON command. @return Original envelope or explicit rule rejection; thread-safe. */
    public String execute(final String request) {
        var value = StrictDocumentJson.parse(request);
        var operation = value.get("operation");
        if (operation != null && operation.isJsonPrimitive()
                && ("create".equals(operation.getAsString()) || "update".equals(operation.getAsString()))
                && value.has("document") && value.get("document").isJsonObject()) {
            var score = value.getAsJsonObject("document").get("score");
            if (score != null && score.isJsonPrimitive() && score.getAsJsonPrimitive().isNumber()
                    && score.getAsBigDecimal().compareTo(BigDecimal.TEN) > 0) {
                return "{\"ok\":false,\"errorCode\":\"ZERO-DOCUMENT-INVALID-REQUEST\"}";
            }
        }
        return api.apply(request);
    }
}
''';

const _main = r'''package example;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import group.zn.zero.prototype.@SERVICE_IMPORT@;
import java.util.UUID;
import java.util.function.Function;

/** User-owned composition and executable business acceptance, no middleware setup. @author zn */
public final class DocumentExtension {
    /** Explicit selected domain. */
    private static final String DOMAIN = @DOMAIN@;
    private DocumentExtension() { }
    /** @param args None. @throws Exception Owned lifecycle or acceptance failure. */
    public static void main(final String[] args) throws Exception {
        if (args.length != 0) throw new IllegalArgumentException("no arguments");
        @BINDING@
        System.out.println("USER_DOCUMENT_EXTENSION_PASSED");
    }
    private static void exercise(final Function<String, String> api) {
        String id = "user-" + UUID.randomUUID();
        var rejected = write("create", id, "0", "create-" + id, 11);
        expectError(api.apply(rejected.toString()), "ZERO-DOCUMENT-INVALID-REQUEST");
        expectError(api.apply(command("read", id).toString()), "ZERO-DOCUMENT-NOT-FOUND");
        var accepted = write("create", id, "0", "create-" + id, 7);
        expectOk(api.apply(accepted.toString()));
        expectOk(api.apply(accepted.toString()));
        var result = JsonParser.parseString(api.apply(command("read", id).toString())).getAsJsonObject();
        if (result.getAsJsonObject("result").getAsJsonObject("document").get("score").getAsInt() != 7) {
            throw new AssertionError("user rule storage mismatch");
        }
        var highUpdate = write("update", id, "1", "update-" + id, 12);
        expectError(api.apply(highUpdate.toString()), "ZERO-DOCUMENT-INVALID-REQUEST");
        var remove = command("delete", id);
        remove.addProperty("expectedVersion", "1"); remove.addProperty("operationId", "delete-" + id);
        expectOk(api.apply(remove.toString()));
    }
    private static JsonObject command(final String operation, final String id) {
        var value = new JsonObject(); value.addProperty("domain", DOMAIN);
        value.addProperty("operation", operation); value.addProperty("id", id); return value;
    }
    private static JsonObject write(final String operation, final String id, final String version,
            final String operationId, final int score) {
        var value = command(operation, id); value.addProperty("expectedVersion", version);
        value.addProperty("operationId", operationId); var document = new JsonObject();
        document.addProperty("score", score); value.add("document", document); return value;
    }
    private static void expectOk(final String response) {
        if (!JsonParser.parseString(response).getAsJsonObject().get("ok").getAsBoolean()) {
            throw new AssertionError("user operation failed");
        }
    }
    private static void expectError(final String response, final String code) {
        var value = JsonParser.parseString(response).getAsJsonObject();
        if (value.get("ok").getAsBoolean() || !code.equals(value.get("errorCode").getAsString())) {
            throw new AssertionError("user rule error mismatch");
        }
    }
}
''';
