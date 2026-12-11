package group.zn.zero.data.json;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import com.google.gson.JsonObject;
import group.zn.zero.core.error.ErrorCategory;
import group.zn.zero.core.error.ErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.envelope.InMemoryEnvelopeStore;
import group.zn.zero.data.envelope.ZeroDataEnvelope;
import group.zn.zero.data.envelope.ZeroDataEnvelopeStore;
import group.zn.zero.data.error.DataErrorCode;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;

/** 用户文档隔离、存储前拒绝、并发CAS、重放与未知结果回归。@author zn */
final class UserDocumentServiceTest {
    /** 每个测试使用独立有界内存store。 */
    private UserDocumentService service() {
        return service(new BoundedDocumentMemoryStore(100, 65_536));
    }

    private UserDocumentService service(final ZeroDataEnvelopeStore store) {
        return new UserDocumentService(new JsonDocumentRepository("private-v1", "users", store));
    }

    @Test void subjectsAndKeysAreIsolatedAndStorageIdentifiersNeverEscape() {
        var store = new InMemoryEnvelopeStore();
        var service = service(store);
        service.execute("Alice", mutation("create", "profile", "0", "create", "{\"name\":\"Alice\"}"));
        assertCode(DocumentErrorCode.NOT_FOUND, () -> service.execute("Bob", read("profile")));
        service.execute("Bob", mutation("create", "profile", "0", "create", "{\"name\":\"Bob\"}"));
        service.execute("Alice", mutation("create", "settings", "0", "create", "{}"));
        assertEquals("Alice", service.execute("Alice", read("profile")).getAsJsonObject("document").get("name").getAsString());
        assertEquals("Bob", service.execute("Bob", read("profile")).getAsJsonObject("document").get("name").getAsString());
        assertCode(DocumentErrorCode.NOT_FOUND, () -> service.execute("alice", read("profile")));
        var result = service.execute("Alice", read("profile"));
        assertEquals(Set.of("key", "version", "operationId", "deleted", "document"), result.keySet());
        assertEquals("profile", result.get("key").getAsString());
        assertEquals(3, store.count());
        for (var envelope : store.findAll()) {
            assertTrue(envelope.id().matches("[0-9a-f]{64}"));
            assertFalse(result.toString().contains(envelope.id()));
        }
        result.getAsJsonObject("document").addProperty("name", "changed");
        assertEquals("Alice", service.execute("Alice", read("profile")).getAsJsonObject("document").get("name").getAsString());
    }

    @Test void keyDerivationIsStableAndSeparatesConcatenationBoundaries() {
        var store = new InMemoryEnvelopeStore();
        var first = service(store);
        first.execute("ab", mutation("create", "c", "0", "c1", "{\"value\":1}"));
        first.execute("a", mutation("create", "bc", "0", "c1", "{\"value\":2}"));
        var reconstructed = service(store);
        assertEquals(1, reconstructed.execute("ab", read("c")).getAsJsonObject("document").get("value").getAsInt());
        assertEquals(2, reconstructed.execute("a", read("bc")).getAsJsonObject("document").get("value").getAsInt());
    }

    @Test void rejectsUntrustedFieldsAndInvalidSubjectsBeforeStorage() {
        var store = new ObservedStore();
        var service = service(store);
        assertCode(UserDocumentErrorCode.INVALID_SUBJECT, () -> service.execute(null, read("profile")));
        for (String subject : List.of("", " ", "../Bob", "Alice\nBob", "用户", "a".repeat(129))) {
            var failure = assertCode(UserDocumentErrorCode.INVALID_SUBJECT, () -> service.execute(subject, read("profile")));
            assertEquals(ErrorCategory.PERMISSION, failure.category());
            assertEquals("verified subject is required", failure.message());
        }
        for (String field : List.of("owner", "subject", "domain", "id", "rawId", "extra")) {
            JsonObject request = StrictDocumentJson.parse(read("profile"));
            request.addProperty(field, "Bob");
            assertCode(DocumentErrorCode.INVALID_REQUEST, () -> service.execute("Alice", request.toString()));
        }
        assertEquals(0, store.reads);
        assertEquals(0, store.writes);
        assertThrows(NullPointerException.class, () -> new UserDocumentService(null));
    }

    @Test void rejectsMalformedRequestsAndOperationShapesBeforeStorage() {
        var store = new ObservedStore();
        var service = service(store);
        for (String input : List.of("{}", "[]", "{\"operation\":1,\"key\":\"p\"}",
                "{\"operation\":\"read\",\"key\":null}", "{\"operation\":\"read\",\"key\":\"../Bob\"}",
                "{\"operation\":\"read\",\"key\":\"p\",\"key\":\"q\"}",
                "{\"operation\":\"read\",\"key\":\"p\",\"document\":{}}", "{} trailing",
                "{\"operation\":\"drop\",\"key\":\"p\"}",
                mutation("create", "p", "0", "c1", "null"), mutation("create", "p", "0", "c1", "[]"),
                mutation("create", "p", "0", "c1", "{\"a\":1,\"a\":2}"),
                mutation("delete", "p", "1", "d1", "{}"))) {
            assertCode(DocumentErrorCode.INVALID_REQUEST, () -> service.execute("Alice", input));
        }
        assertCode(DocumentErrorCode.INVALID_REQUEST, () -> service.execute("Alice", null));
        assertEquals(0, store.reads);
        assertEquals(0, store.writes);
    }

    @Test void rejectsInvalidVersionsAndOperationIdentifiersBeforeStorage() {
        var store = new ObservedStore();
        var service = service(store);
        for (String version : List.of("-1", "01", "+1", "1.0", "1e2", "", "9223372036854775807", "9223372036854775808")) {
            assertCode(DocumentErrorCode.INVALID_REQUEST,
                    () -> service.execute("Alice", mutation("update", "p", version, "u1", "{}")));
        }
        assertCode(DocumentErrorCode.INVALID_REQUEST, () -> service.execute("Alice", mutation("create", "p", "1", "c1", "{}")));
        assertCode(DocumentErrorCode.INVALID_REQUEST, () -> service.execute("Alice", mutation("update", "p", "0", "u1", "{}")));
        assertCode(DocumentErrorCode.INVALID_REQUEST, () -> service.execute("Alice", mutation("create", "p", "0", "../id", "{}")));
        JsonObject numericVersion = StrictDocumentJson.parse(mutation("create", "p", "0", "c1", "{}"));
        numericVersion.addProperty("expectedVersion", 0);
        assertCode(DocumentErrorCode.INVALID_REQUEST, () -> service.execute("Alice", numericVersion.toString()));
        assertEquals(0, store.reads);
        assertEquals(0, store.writes);
    }

    @Test void protocolBudgetsRejectBeforeStorageAndDoNotPromiseSmallerStoreCapacity() {
        var store = new ObservedStore();
        var service = service(store);
        String oversizedDocument = "{\"v\":\"" + "a".repeat(UserDocumentService.MAX_DOCUMENT_BYTES) + "\"}";
        assertCode(DocumentErrorCode.INVALID_REQUEST,
                () -> service.execute("Alice", mutation("create", "p", "0", "c1", oversizedDocument)));
        String utf8Oversized = "{\"v\":\"" + "界".repeat(UserDocumentService.MAX_DOCUMENT_BYTES / 3) + "\"}";
        assertCode(DocumentErrorCode.INVALID_REQUEST,
                () -> service.execute("Alice", mutation("create", "p", "0", "c1", utf8Oversized)));
        assertCode(DocumentErrorCode.INVALID_REQUEST, () -> service.execute("Alice", " ".repeat(65_537)));
        assertEquals(0, store.reads);
        assertEquals(0, store.writes);
        var smaller = service(new BoundedDocumentMemoryStore(1, 128));
        assertCode(DocumentErrorCode.WRITE_UNKNOWN, () -> smaller.execute("Alice", mutation("create", "p", "0", "c1", "{}")));
    }

    @Test void lifecycleReplayAndTombstonePreserveRepositorySemantics() {
        var service = service();
        String create = mutation("create", "profile", "0", "c1", "{\"owner\":\"Bob\"}");
        assertEquals("1", service.execute("Alice", create).get("version").getAsString());
        assertEquals("1", service.execute("Alice", create).get("version").getAsString());
        assertCode(DocumentErrorCode.NOT_FOUND, () -> service.execute("Bob", read("profile")));
        assertCode(DocumentErrorCode.IDEMPOTENCY_CONFLICT,
                () -> service.execute("Alice", mutation("create", "profile", "0", "c1", "{}")));
        service.execute("Alice", mutation("update", "profile", "1", "u1", "{\"score\":2}"));
        assertCode(DocumentErrorCode.VERSION_CONFLICT, () -> service.execute("Alice", create));
        String delete = "{\"operation\":\"delete\",\"key\":\"profile\",\"expectedVersion\":\"2\",\"operationId\":\"d1\"}";
        var result = service.execute("Alice", delete);
        assertEquals("3", result.get("version").getAsString());
        assertEquals(result, service.execute("Alice", delete));
        assertTrue(service.execute("Alice", read("profile")).get("deleted").getAsBoolean());
        assertFalse(result.has("document"));
        assertCode(DocumentErrorCode.VERSION_CONFLICT, () -> service.execute("Alice", create));
    }

    @Test void competingVersionsHaveExactlyOneCommit() throws Exception {
        var service = service();
        service.execute("Alice", mutation("create", "profile", "0", "c1", "{}"));
        var start = new CountDownLatch(1);
        try (var executor = Executors.newFixedThreadPool(2)) {
            var first = executor.submit(() -> update(service, start, "u1"));
            var second = executor.submit(() -> update(service, start, "u2"));
            start.countDown();
            assertEquals(1, first.get(5, TimeUnit.SECONDS) + second.get(5, TimeUnit.SECONDS));
        }
        assertEquals("2", service.execute("Alice", read("profile")).get("version").getAsString());
    }

    @Test void unknownWriteIsNotRetriedAndCanBeQueriedWithTheSameSubjectAndKey() {
        var store = new ObservedStore();
        store.loseAcknowledgment = true;
        var service = service(store);
        String create = mutation("create", "profile", "0", "c1", "{}");
        assertCode(DocumentErrorCode.WRITE_UNKNOWN, () -> service.execute("Alice", create));
        assertEquals(1, store.writes);
        var result = service.execute("Alice", read("profile"));
        assertEquals("c1", result.get("operationId").getAsString());
        assertFalse(result.has("id"));
        assertEquals(result, service.execute("Alice", create));
        assertEquals(1, store.writes);
        store.failRead = true;
        assertCode(DocumentErrorCode.READ_FAILED, () -> service.execute("Alice", read("profile")));
    }

    private int update(final UserDocumentService service, final CountDownLatch start, final String operationId)
            throws InterruptedException {
        assertTrue(start.await(5, TimeUnit.SECONDS));
        try {
            service.execute("Alice", mutation("update", "profile", "1", operationId, "{}"));
            return 1;
        } catch (ZeroException failure) {
            assertEquals(DocumentErrorCode.VERSION_CONFLICT.code(), failure.code());
            return 0;
        }
    }

    private String read(final String key) { return "{\"operation\":\"read\",\"key\":\"" + key + "\"}"; }

    private String mutation(final String operation, final String key, final String version,
            final String operationId, final String document) {
        return "{\"operation\":\"" + operation + "\",\"key\":\"" + key + "\",\"expectedVersion\":\"" + version
                + "\",\"operationId\":\"" + operationId + "\",\"document\":" + document + "}";
    }

    private ZeroException assertCode(final ErrorCode code, final Runnable action) {
        var failure = assertThrows(ZeroException.class, action::run);
        assertEquals(code.code(), failure.code());
        return failure;
    }

    /** 真实内存CAS加调用计数；可注入提交后确认丢失或读失败，不包含隐式重试。 */
    private static final class ObservedStore implements ZeroDataEnvelopeStore {
        /** 权威内存状态。 */
        private final InMemoryEnvelopeStore delegate = new InMemoryEnvelopeStore();
        /** 实际读次数。 */
        private int reads;
        /** 实际写次数。 */
        private int writes;
        /** 测试提交后确认丢失。 */
        private boolean loseAcknowledgment;
        /** 测试后端读取失败。 */
        private boolean failRead;
        @Override public Optional<ZeroDataEnvelope> findById(final String id) {
            reads++;
            if (failRead) throw ZeroException.of(DataErrorCode.READ_FAILED);
            return delegate.findById(id);
        }
        @Override public List<ZeroDataEnvelope> findAll() { return delegate.findAll(); }
        @Override public void save(final ZeroDataEnvelope envelope) { delegate.save(envelope); }
        @Override public boolean saveIfVersion(final ZeroDataEnvelope envelope, final long version) {
            writes++;
            boolean saved = delegate.saveIfVersion(envelope, version);
            if (loseAcknowledgment) throw ZeroException.of(DataErrorCode.WRITE_FAILED);
            return saved;
        }
        @Override public void deleteById(final String id) { delegate.deleteById(id); }
        @Override public long count() { return delegate.count(); }
    }
}
