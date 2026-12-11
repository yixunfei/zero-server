package group.zn.zero.data.json;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.envelope.ZeroDataEnvelope;
import group.zn.zero.data.envelope.ZeroDataEnvelopeStore;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.Objects;
import java.util.Optional;

/**
 * JSON 文档 CAS 仓库；通过调用方提供的独立信封 store 隔离数据域。
 * 同步 IO 必须在受管 IO 执行域或可信 CLI 主线程调用。删除写墓碑，版本不复用。
 * 不维护历史收据；仅在最后一次操作未被后续写覆盖时回放相同 operationId。
 * @author zn
 */
public final class JsonDocumentRepository {
    /** JSON 专用信封 schema/codec，禁止与业务映射信封混读。 */
    private static final int FORMAT = 101;
    /** 独立存储命名空间。 */
    private final String namespace;
    /** 独立存储集合。 */
    private final String collection;
    /** 调用方管理生命周期的线程安全 CAS store。 */
    private final ZeroDataEnvelopeStore store;

    /**
     * 创建仓库；不读写存储，可并发使用。
     * @param namespace JSON 专用命名空间
     * @param collection 独立集合
     * @param store 已隔离且支持原子 CAS 的 store，资源由调用者关闭
     */
    public JsonDocumentRepository(final String namespace, final String collection,
            final ZeroDataEnvelopeStore store) {
        this.namespace = text(namespace);
        this.collection = text(collection);
        this.store = Objects.requireNonNull(store, "store");
    }

    /**
     * 查询当前文档或墓碑；并发安全，不修改数据。
     * @param id 1..128 个 ASCII 标识字符
     * @return 独立可变 JSON；不存在时抛出 NOT_FOUND
     * @throws ZeroException 后端读取失败或存储格式不匹配
     */
    public JsonObject read(final String id) {
        return response(load(text(id)).orElseThrow(() -> ZeroException.of(DocumentErrorCode.NOT_FOUND)));
    }

    /**
     * 执行 create/update/delete；单文档 CAS，跨文档不保证事务。
     * @param operation create/update/delete
     * @param id 文档标识
     * @param expectedVersion 创建为 0，更新/删除为正数
     * @param operationId 稳定意图标识；最后一次写可回放
     * @param document 创建/更新的 JSON 对象文本；删除为 null
     * @return 本次或最后一次相同意图结果，独立可变 JSON
     * @throws ZeroException 非法输入、冲突、读取失败、写结果未知；不自动重试
     */
    public JsonObject mutate(final String operation, final String id, final long expectedVersion,
            final String operationId, final String document) {
        text(id);
        text(operationId);
        boolean create = "create".equals(operation);
        boolean delete = "delete".equals(operation);
        if ((!create && !delete && !"update".equals(operation))
                || expectedVersion < 0 || expectedVersion == Long.MAX_VALUE
                || (create != (expectedVersion == 0)) || (delete && document != null)) {
            throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
        }
        JsonObject content = delete ? null : StrictDocumentJson.parse(document);
        String hash = hash(operation, id, expectedVersion, document);
        Optional<ZeroDataEnvelope> previous = load(id);
        if (previous.isPresent()) {
            JsonObject prior = decode(previous.get());
            if (operationId.equals(prior.get("operationId").getAsString())) {
                if (!hash.equals(prior.get("requestHash").getAsString())) {
                    throw ZeroException.of(DocumentErrorCode.IDEMPOTENCY_CONFLICT);
                }
                return response(previous.get());
            }
            if (prior.get("deleted").getAsBoolean()) throw ZeroException.of(DocumentErrorCode.VERSION_CONFLICT);
        }
        if (previous.map(ZeroDataEnvelope::version).orElse(0L) != expectedVersion) {
            throw ZeroException.of(DocumentErrorCode.VERSION_CONFLICT);
        }
        JsonObject payload = new JsonObject();
        payload.addProperty("operationId", operationId);
        payload.addProperty("requestHash", hash);
        payload.addProperty("deleted", delete);
        if (!delete) payload.add("document", content);
        byte[] bytes = payload.toString().getBytes(StandardCharsets.UTF_8);
        if (bytes.length > StrictDocumentJson.MAX_BYTES) throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
        ZeroDataEnvelope next = new ZeroDataEnvelope(namespace, collection, id, expectedVersion + 1,
                FORMAT, FORMAT, System.currentTimeMillis(), bytes);
        boolean saved;
        try {
            saved = store.saveIfVersion(next, expectedVersion);
        } catch (RuntimeException failure) {
            throw ZeroException.of(DocumentErrorCode.WRITE_UNKNOWN, "query original document before retry", failure);
        }
        if (!saved) {
            Optional<ZeroDataEnvelope> concurrent = load(id);
            if (concurrent.isPresent()) {
                JsonObject latest = decode(concurrent.get());
                if (operationId.equals(latest.get("operationId").getAsString())) {
                    if (hash.equals(latest.get("requestHash").getAsString())) return response(concurrent.get());
                    throw ZeroException.of(DocumentErrorCode.IDEMPOTENCY_CONFLICT);
                }
            }
            throw ZeroException.of(DocumentErrorCode.VERSION_CONFLICT);
        }
        return response(next);
    }

    private Optional<ZeroDataEnvelope> load(final String id) {
        try {
            return store.findById(id);
        } catch (RuntimeException failure) {
            throw ZeroException.of(DocumentErrorCode.READ_FAILED, "document read failed", failure);
        }
    }

    private JsonObject response(final ZeroDataEnvelope envelope) {
        JsonObject result = decode(envelope);
        result.remove("requestHash");
        result.addProperty("id", envelope.id());
        result.addProperty("version", Long.toString(envelope.version()));
        return result;
    }

    private JsonObject decode(final ZeroDataEnvelope envelope) {
        if (!namespace.equals(envelope.namespace()) || !collection.equals(envelope.collection())
                || envelope.schemaVersion() != FORMAT || envelope.codecVersion() != FORMAT) {
            throw ZeroException.of(DocumentErrorCode.CORRUPT_DOCUMENT);
        }
        try {
            JsonObject value = StrictDocumentJson.parseEnvelope(envelope.payload());
            boolean deleted = value.get("deleted").getAsBoolean();
            if (!value.keySet().equals(deleted
                    ? java.util.Set.of("operationId", "requestHash", "deleted")
                    : java.util.Set.of("operationId", "requestHash", "deleted", "document"))
                    || (!deleted && !value.get("document").isJsonObject())
                    || !value.get("deleted").getAsJsonPrimitive().isBoolean()
                    || !value.getAsJsonPrimitive("operationId").isString()
                    || !value.getAsJsonPrimitive("requestHash").isString()
                    || !value.get("requestHash").getAsString().matches("[a-f0-9]{64}")) {
                throw ZeroException.of(DocumentErrorCode.CORRUPT_DOCUMENT);
            }
            text(value.get("operationId").getAsString());
            return value;
        } catch (RuntimeException failure) {
            throw ZeroException.of(DocumentErrorCode.CORRUPT_DOCUMENT, "invalid stored document", failure);
        }
    }

    private static String text(final String value) {
        if (value == null || !value.matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}")) {
            throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
        }
        return value;
    }

    private static String hash(final String operation, final String id, final long version, final String document) {
        // 原始 JSON 文本属于意图；格式变化也视为不同命令。
        String input = operation + "\n" + id + "\n" + version + "\n" + (document == null ? "" : document);
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(input.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException failure) {
            throw new IllegalStateException("required SHA-256 unavailable", failure);
        }
    }
}

