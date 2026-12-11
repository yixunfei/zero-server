package group.zn.zero.data.json;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import com.google.gson.JsonParser;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.envelope.InMemoryEnvelopeStore;
import group.zn.zero.data.envelope.ZeroDataEnvelope;
import group.zn.zero.data.envelope.ZeroDataEnvelopeStore;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;

/** 文档 CRUD、并发、重放、预算及结果未知回归。@author zn */
final class JsonDocumentRepositoryTest {
    /** 创建独立内存测试仓库。 */
    private JsonDocumentRepository repository() {
        return new JsonDocumentRepository("json-v1", "players", new BoundedDocumentMemoryStore(100, 65_536));
    }

    @Test void lifecycleReplayAndTombstone() {
        var repository = repository();
        assertEquals("1", repository.mutate("create", "p1", 0, "c1", "{\"score\":1}").get("version").getAsString());
        assertEquals("1", repository.mutate("create", "p1", 0, "c1", "{\"score\":1}").get("version").getAsString());
        assertCode(DocumentErrorCode.IDEMPOTENCY_CONFLICT,
                () -> repository.mutate("create", "p1", 0, "c1", "{\"score\":2}"));
        repository.mutate("update", "p1", 1, "u1", "{\"score\":2}");
        assertCode(DocumentErrorCode.VERSION_CONFLICT,
                () -> repository.mutate("update", "p1", 1, "u2", "{}"));
        repository.mutate("delete", "p1", 2, "d1", null);
        assertTrue(repository.read("p1").get("deleted").getAsBoolean());
        assertEquals("3", repository.mutate("delete", "p1", 2, "d1", null).get("version").getAsString());
        assertCode(DocumentErrorCode.VERSION_CONFLICT,
                () -> repository.mutate("create", "p1", 0, "c2", "{}"));
        assertCode(DocumentErrorCode.VERSION_CONFLICT,
                () -> repository.mutate("update", "p1", 3, "u3", "{}"));
    }

    /** 仓库信封多一层结构，不能使业务深度上限处的有效文档写入后无法回读。 */
    @Test void maximumDocumentDepthRoundTrips() {
        var repo = repository();
        String document = "{\"a\":".repeat(32) + "0" + "}".repeat(32);
        repo.mutate("create", "p1", 0, "c1", document);
        assertEquals(document, repo.read("p1").get("document").toString());
        assertEquals("1", repo.mutate("create", "p1", 0, "c1", document).get("version").getAsString());
        assertCode(DocumentErrorCode.INVALID_REQUEST, () -> repo.mutate("update", "p1", 1, "u1",
                "{\"a\":" + document + "}"));
    }

    /** 持久数据必须为合法 UTF-8，元数据的字符串类型也须精确，防止损坏被隐式转换。 */
    @Test void invalidEncodedPayloadAndCoercedMetadataAreRejected() {
        var store = new InMemoryEnvelopeStore();
        var repo = new JsonDocumentRepository("json-v1", "players", store);
        String payload = "{\"operationId\":\"c1\",\"requestHash\":\"" + "1".repeat(64)
                + "\",\"deleted\":false,\"document\":{\"text\":\"X\"}}";
        byte[] malformed = payload.getBytes(java.nio.charset.StandardCharsets.UTF_8);
        malformed[payload.indexOf('X')] = (byte) 0xff;
        for (byte[] bytes : List.of(malformed, payload.replace("\"c1\"", "10").getBytes(java.nio.charset.StandardCharsets.UTF_8),
                payload.replace("\"" + "1".repeat(64) + "\"", "[\"" + "1".repeat(64) + "\"]")
                        .getBytes(java.nio.charset.StandardCharsets.UTF_8))) {
            store.save(new ZeroDataEnvelope("json-v1", "players", "p1", 1, 101, 101, 1, bytes));
            assertCode(DocumentErrorCode.CORRUPT_DOCUMENT, () -> repo.read("p1"));
        }
    }

    @Test void competingVersionsHaveOneWinner() throws Exception {
        var repository = repository();
        repository.mutate("create", "p1", 0, "c1", "{}");
        var latch = new CountDownLatch(1);
        try (var executor = Executors.newFixedThreadPool(2)) {
            var first = executor.submit(() -> update(repository, latch, "u1"));
            var second = executor.submit(() -> update(repository, latch, "u2"));
            latch.countDown();
            assertEquals(1, first.get(5, TimeUnit.SECONDS) + second.get(5, TimeUnit.SECONDS));
        }
        assertEquals("2", repository.read("p1").get("version").getAsString());
    }

    private int update(final JsonDocumentRepository repository, final CountDownLatch latch, final String id)
            throws InterruptedException {
        latch.await();
        try {
            repository.mutate("update", "p1", 1, id, "{}");
            return 1;
        } catch (ZeroException failure) {
            assertEquals(DocumentErrorCode.VERSION_CONFLICT.code(), failure.code());
            return 0;
        }
    }

    @Test void strictJsonAndApiRejectBadInput() {
        var api = new JsonDocumentApi(Map.of("players", repository()));
        for (String invalid : List.of("{\"a\":1,\"a\":2}", "{\"a\":NaN}", "{} trailing",
                "{\"v\":\"\\ud800\"}", "{\"x\":" + "[".repeat(40) + "0" + "]".repeat(40) + "}")) {
            assertCode(DocumentErrorCode.INVALID_REQUEST, () -> StrictDocumentJson.parse(invalid));
        }
        assertTrue(api.execute("{\"operation\":\"read\",\"domain\":\"other\",\"id\":\"x\"}")
                .contains("DOMAIN-NOT-FOUND"));
        assertTrue(api.execute("{\"operation\":\"read\",\"domain\":\"players\",\"id\":\"x\",\"extra\":1}")
                .contains("INVALID-REQUEST"));
        assertFalse(JsonParser.parseString(api.execute("{}")).getAsJsonObject().get("ok").getAsBoolean());
    }

    @Test void strictJsonPreservesExactUtf8BudgetAndUnicodeValidation() {
        // 八字节对象包装；覆盖短文本快速判定及必须逐码元计数的边界。
        for (String unit : List.of("a", "é", "汉", "😀", "\\u0061")) {
            int unitBytes = unit.getBytes(java.nio.charset.StandardCharsets.UTF_8).length;
            int count = (StrictDocumentJson.MAX_BYTES - 8) / unitBytes;
            String value = unit.repeat(count) + "a".repeat((StrictDocumentJson.MAX_BYTES - 8) % unitBytes);
            String exact = "{\"v\":\"" + value + "\"}";
            assertEquals(StrictDocumentJson.MAX_BYTES,
                    exact.getBytes(java.nio.charset.StandardCharsets.UTF_8).length);
            assertTrue(StrictDocumentJson.parse(exact).has("v"));
            assertCode(DocumentErrorCode.INVALID_REQUEST,
                    () -> StrictDocumentJson.parse("{\"v\":\"" + value + "a\"}"));
        }
        for (int padding : List.of(0, StrictDocumentJson.MAX_BYTES / 3)) {
            for (String invalid : List.of("\ud800", "\udc00", "\ud800a", "\\ud800", "\\udc00")) {
                assertCode(DocumentErrorCode.INVALID_REQUEST,
                        () -> StrictDocumentJson.parse("{\"v\":\"" + "a".repeat(padding) + invalid + "\"}"));
            }
        }
        assertEquals("汉😀", StrictDocumentJson.parse("{\"v\":\"汉😀\"}").get("v").getAsString());
    }

    @Test void unknownWriteCanBeQueriedAndRetriedWithoutSecondWrite() {
        for (var failure : List.of(ZeroException.of(group.zn.zero.data.error.DataErrorCode.WRITE_FAILED),
                new IllegalStateException("provider acknowledgement unavailable"))) {
            var store = new AckLossStore(failure);
            var repository = new JsonDocumentRepository("json-v1", "players", store);
            assertCode(DocumentErrorCode.WRITE_UNKNOWN, () -> repository.mutate("create", "p1", 0, "c1", "{}"));
            assertEquals("c1", repository.read("p1").get("operationId").getAsString());
            assertEquals("1", repository.mutate("create", "p1", 0, "c1", "{}").get("version").getAsString());
            assertEquals(1, store.writes);
        }
    }

    @Test void memoryBudgetAndMutableResultsDoNotCorruptStoredValues() {
        var repository = new JsonDocumentRepository("json-v1", "players", new BoundedDocumentMemoryStore(1, 65_536));
        repository.mutate("create", "p1", 0, "c1", "{}").addProperty("version", "99");
        assertEquals("1", repository.read("p1").get("version").getAsString());
        assertCode(DocumentErrorCode.WRITE_UNKNOWN, () -> repository.mutate("create", "p2", 0, "c2", "{}"));
        assertCode(DocumentErrorCode.INVALID_REQUEST,
                () -> repository.mutate("create", "p2", 0, "c2", "{\"x\":\"" + "a".repeat(65_536) + "\"}"));
    }

    private void assertCode(final DocumentErrorCode code, final Runnable action) {
        assertEquals(code.code(), assertThrows(ZeroException.class, action::run).code());
    }

    /** 模拟已提交后丢失确认，不自动重试。 */
    private static final class AckLossStore implements ZeroDataEnvelopeStore {
        /** 权威状态。 */
        private final InMemoryEnvelopeStore delegate = new InMemoryEnvelopeStore();
        /** 实际调用次数。 */
        private int writes;
        private final RuntimeException failure;
        private AckLossStore(final RuntimeException failure) { this.failure = failure; }
        @Override public Optional<ZeroDataEnvelope> findById(final String id) { return delegate.findById(id); }
        @Override public List<ZeroDataEnvelope> findAll() { return delegate.findAll(); }
        @Override public void save(final ZeroDataEnvelope envelope) { delegate.save(envelope); }
        @Override public boolean saveIfVersion(final ZeroDataEnvelope envelope, final long version) {
            writes++;
            delegate.saveIfVersion(envelope, version);
            throw failure;
        }
        @Override public void deleteById(final String id) { delegate.deleteById(id); }
        @Override public long count() { return delegate.count(); }
    }
}

