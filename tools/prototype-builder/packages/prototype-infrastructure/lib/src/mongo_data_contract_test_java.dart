import 'dart:convert';

/// 真实provider契约测试；显式运行quality时要求操作者提供Mongo和可选HTTP凭据。
String mongoDataContractTest(String domain, {required bool http}) =>
    _mongoDataContractTest
        .replaceAll('@DOMAIN@', jsonEncode(domain))
        .replaceAll('@HTTP@', http ? _httpTests : '');

const _mongoDataContractTest = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import group.zn.zero.data.mongo.MongoDriverSettings;
import java.io.ByteArrayOutputStream;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;
import java.util.UUID;
import java.util.regex.Pattern;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 仓库外真实Mongo CRUD、失败及关闭；每项使用随机文档ID，不删除旧数据。 @author zn */
class MongoDataContractTest {
    /** 此生成工程的显式数据域。 */
    private static final String DOMAIN = @DOMAIN@;

    @Test void crudCasReplayTombstoneAndRestart() {
        String id = "contract-" + UUID.randomUUID();
        try (var service = new MongoJsonDocumentService()) {
            String create = write("create", id, "0", "create-" + id);
            String first = service.execute(create);
            assertTrue(ok(first)); assertEquals(first, service.execute(create));
            assertTrue(ok(service.execute(read(id))));
            assertTrue(service.execute(write("update", id, "2", "stale-" + id)).contains("VERSION-CONFLICT"));
            assertTrue(ok(service.execute(write("update", id, "1", "update-" + id))));
            var remove = command("delete", id); remove.addProperty("expectedVersion", "2"); remove.addProperty("operationId", "delete-" + id);
            assertTrue(ok(service.execute(remove.toString())));
            assertTrue(service.execute(read(id)).contains("\"deleted\":true"));
            assertFalse(ok(service.execute(create)));
            service.close(); service.close();
        }
        try (var restarted = new MongoJsonDocumentService()) {
            assertTrue(restarted.execute(read(id)).contains("\"deleted\":true"));
        }
    }

    @Test void strictRequestsAndUnselectedDomainsNeverCreateData() {
        try (var service = new MongoJsonDocumentService()) {
            assertFalse(ok(service.execute("{}")));
            var hidden = command("read", "absent"); hidden.addProperty("domain", "hidden.domain");
            assertFalse(ok(service.execute(hidden.toString())));
            assertFalse(ok(service.execute("{\"operation\":\"read\",\"operation\":\"create\"}")));
        }
    }

    @Test void closedClientDoesNotPretendSuccess() {
        var service = new MongoJsonDocumentService(); service.close(); service.close();
        assertTrue(service.execute(read("closed")).contains("READ-FAILED"));
    }

    @Test void unavailableOperationDoesNotFallbackAndCanRecoverOnNextInstance() {
        String absent = "availability-" + UUID.randomUUID();
        String saved = System.getProperty(MongoDriverSettings.PROPERTY_MONGO_URI);
        System.setProperty(MongoDriverSettings.PROPERTY_MONGO_URI, "mongodb://127.0.0.1:1/?connectTimeoutMS=100&serverSelectionTimeoutMS=100");
        // Mongo驱动按既有契约延迟连接；操作时必须返回明确失败，不把不存在当成功。
        try (var unavailable = new MongoJsonDocumentService()) {
            assertTrue(unavailable.execute(read(absent)).contains("READ-FAILED"));
        } finally {
            if (saved == null) System.clearProperty(MongoDriverSettings.PROPERTY_MONGO_URI);
            else System.setProperty(MongoDriverSettings.PROPERTY_MONGO_URI, saved);
        }
        try (var service = new MongoJsonDocumentService()) { assertTrue(service.execute(read(absent)).contains("NOT-FOUND")); }
    }

    @Test void invalidDatabaseRollsBackCreatedClientBeforeExposure() {
        String saved = System.getProperty(MongoDriverSettings.PROPERTY_MONGO_DATABASE);
        System.setProperty(MongoDriverSettings.PROPERTY_MONGO_DATABASE, "invalid/database");
        try { assertThrows(RuntimeException.class, MongoJsonDocumentService::new); }
        finally {
            if (saved == null) System.clearProperty(MongoDriverSettings.PROPERTY_MONGO_DATABASE);
            else System.setProperty(MongoDriverSettings.PROPERTY_MONGO_DATABASE, saved);
        }
        try (var service = new MongoJsonDocumentService()) { assertTrue(service.execute(read("availability-" + UUID.randomUUID())).contains("NOT-FOUND")); }
    }

    @Test void documentedCliExampleRunsAgainstRealProvider() {
        MongoJsonDocumentExample.main(new String[0]);
        String id = "cli-restart-" + UUID.randomUUID();
        try (var service = new MongoJsonDocumentService()) {
            var create = command("create", id); create.addProperty("expectedVersion", "0"); create.addProperty("operationId", "create-" + id);
            create.add("document", JsonParser.parseString("{\"persistent\":true}"));
            assertTrue(ok(service.execute(create.toString())));
        }
        MongoJsonDocumentExample.main(new String[] {"verify", id});
        assertThrows(IllegalArgumentException.class, () -> MongoJsonDocumentExample.main(new String[] {"verify"}));
    }

    @Test void allDomainsContractClientAndPersistentRestartAreReal() {
        var original = System.out;
        var bytes = new ByteArrayOutputStream();
        try (var capture = new PrintStream(bytes, true, StandardCharsets.UTF_8)) {
            System.setOut(capture);
            DataDocumentAcceptance.main(new String[0]);
        } finally { System.setOut(original); }
        var match = Pattern.compile("PERSISTENT_DOCUMENT_RESTART_PROBE domain=(\\S+) live=(\\S+) tombstone=(\\S+)")
                .matcher(bytes.toString(StandardCharsets.UTF_8));
        int checked = 0;
        while (match.find()) {
            DataDocumentAcceptance.main(new String[] {"verify", match.group(1), match.group(2), match.group(3)});
            checked++;
        }
        assertTrue(checked > 0);
        assertThrows(IllegalArgumentException.class, () -> DataDocumentAcceptance.main(new String[] {"unknown"}));
        assertThrows(IllegalArgumentException.class,
                () -> DataDocumentAcceptance.main(new String[] {"verify", DOMAIN, "bad id", "tombstone"}));
    }
@HTTP@
    private static boolean ok(final String response) { return JsonParser.parseString(response).getAsJsonObject().get("ok").getAsBoolean(); }
    private static JsonObject command(final String operation, final String id) {
        var value = new JsonObject(); value.addProperty("operation", operation); value.addProperty("domain", DOMAIN); value.addProperty("id", id); return value;
    }
    private static String read(final String id) { return command("read", id).toString(); }
    private static String write(final String operation, final String id, final String version, final String operationId) {
        var value = command(operation, id); value.addProperty("expectedVersion", version); value.addProperty("operationId", operationId);
        value.add("document", JsonParser.parseString("{\"score\":1}")); return value.toString();
    }
}
''';

const _httpTests = r'''
    @Test void invalidHttpArgumentsFailBeforeConfigurationOrProviderResources() {
        assertThrows(IllegalArgumentException.class, () -> DocumentHttpServer.open(-1));
        assertThrows(IllegalArgumentException.class, () -> DocumentHttpServer.open(65536));
        assertThrows(NullPointerException.class, () -> DocumentHttpServer.open(0, null));
        assertThrows(IllegalArgumentException.class, () -> DocumentHttpExample.main(new String[] {"unknown"}));
        assertThrows(IllegalArgumentException.class, () -> DocumentHttpExample.main(new String[] {"verify"}));
        assertThrows(IllegalArgumentException.class, () -> DocumentHttpExample.main(new String[] {"smoke", "bad id"}));
    }

    @Test void documentedHttpCrudAuthorizationAndRestartRunOnRealSockets() throws Exception {
        String id = "http-contract-" + UUID.randomUUID();
        DocumentHttpExample.main(new String[] {"smoke", id});
        DocumentHttpExample.main(new String[] {"verify", id});
    }

    @Test void userFactoryIsBoundOnceAndStillUsesAuthorizationAndResponseBudget() throws Exception {
        var factories = new java.util.concurrent.atomic.AtomicInteger();
        var calls = new java.util.concurrent.atomic.AtomicInteger();
        String token = System.getenv("ZERO_DOCUMENT_HTTP_TOKEN");
        String readToken = System.getenv("ZERO_DOCUMENT_HTTP_READ_TOKEN");
        String oversized = "{\"ok\":true,\"result\":\"" + "x".repeat(65_536) + "\"}";
        int port;
        try (var server = DocumentHttpServer.open(0, api -> {
            factories.incrementAndGet();
            return text -> {
                calls.incrementAndGet();
                var value = JsonParser.parseString(text).getAsJsonObject();
                return switch (value.get("id").getAsString()) {
                    case "user-rule" -> "{\"ok\":false,\"errorCode\":\"ZERO-DOCUMENT-INVALID-REQUEST\"}";
                    case "oversized" -> oversized;
                    case "invalid-output" -> "{\"ok\":\"true\"}";
                    case "user-exception" -> throw new IllegalStateException("user rule failed");
                    default -> api.apply(text);
                };
            };
        }); var client = java.net.http.HttpClient.newHttpClient()) {
            port = server.port();
            assertTrue(port > 0);
            var read = command("read", "user-rule");
            assertEquals(401, http(client, port, "invalid", read).statusCode());
            assertEquals(403, http(client, port, readToken, command("create", "user-rule")).statusCode());
            assertEquals(0, calls.get());
            assertEquals(400, http(client, port, token, read).statusCode());
            assertEquals(404, http(client, port, token, command("read", "user-" + UUID.randomUUID())).statusCode());
            for (String id : new String[] {"oversized", "invalid-output", "user-exception"}) {
                assertEquals(500, http(client, port, token, command("read", id)).statusCode());
                var unknown = http(client, port, token, command("create", id));
                assertEquals(503, unknown.statusCode());
                assertTrue(unknown.body().contains("ZERO-DOCUMENT-WRITE-UNKNOWN"));
                assertTrue(unknown.body().length() < 1024);
            }
            assertEquals(1, factories.get());
        }
        try (var released = new java.net.ServerSocket(port)) { assertEquals(port, released.getLocalPort()); }
    }

    @Test void factoryFailureOrNullResultRollsBackAcquiredStorage() {
        var borrowed = new java.util.concurrent.atomic.AtomicReference<java.util.function.Function<String, String>>();
        assertThrows(IllegalStateException.class, () -> DocumentHttpServer.open(0, api -> {
            borrowed.set(api); throw new IllegalStateException("user factory failed");
        }));
        assertTrue(borrowed.get().apply(read("factory-" + UUID.randomUUID())).contains("READ-FAILED"));
        assertThrows(NullPointerException.class, () -> DocumentHttpServer.open(0, api -> { borrowed.set(api); return null; }));
        assertTrue(borrowed.get().apply(read("factory-" + UUID.randomUUID())).contains("READ-FAILED"));
    }

    @Test void bindFailureRollsBackAndPortCanBeReused() throws Exception {
        try (var occupied = new java.net.ServerSocket(0)) {
            assertThrows(Exception.class, () -> DocumentHttpServer.open(occupied.getLocalPort()));
        }
        int port;
        try (var server = DocumentHttpServer.open(0)) { port = server.port(); server.close(); server.close(); }
        try (var released = new java.net.ServerSocket(port)) { assertEquals(port, released.getLocalPort()); }
    }

    @Test void interruptedClosePreservesCauseAndReleasesListener() throws Exception {
        var server = DocumentHttpServer.open(0); int port = server.port();
        Thread.currentThread().interrupt();
        try {
            try { server.close(); }
            catch (IllegalStateException cleanup) { assertTrue(cleanup.getCause() != null); }
            assertTrue(Thread.currentThread().isInterrupted());
        } finally { Thread.interrupted(); server.close(); }
        try (var released = new java.net.ServerSocket(port)) { assertEquals(port, released.getLocalPort()); }
    }

    private static java.net.http.HttpResponse<String> http(java.net.http.HttpClient client, int port,
            String token, JsonObject command) throws Exception {
        return client.send(java.net.http.HttpRequest.newBuilder(
                java.net.URI.create("http://127.0.0.1:" + port + "/v1/documents/execute"))
                .timeout(java.time.Duration.ofSeconds(8)).header("Authorization", "Bearer " + token)
                .header("Content-Type", "application/json")
                .POST(java.net.http.HttpRequest.BodyPublishers.ofString(command.toString())).build(),
                java.net.http.HttpResponse.BodyHandlers.ofString());
    }
''';
