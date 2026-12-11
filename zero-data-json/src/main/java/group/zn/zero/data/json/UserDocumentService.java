package group.zn.zero.data.json;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.Objects;
import java.util.Set;
import java.util.regex.Pattern;

/**
 * 用户私有文档服务；同一可信主体只能访问其逻辑 key，不接受客户端指定 owner、domain 或存储 id。
 * 主体必须由已认证入口提供，或由可信离线调用方固定；本服务不校验 token、会话到期或业务字段权限。
 * 同步且线程安全，借用线程安全的独立仓库，不创建线程、监听或连接，也不管理仓库生命周期。
 * 外部存储调用必须进入受管 IO 域；离线内存演示可在主线程调用。
 * @author zn
 */
public final class UserDocumentService {
    /** 序列化文档的协议上限；为仓库信封预留空间，不保证满足后端更低的可配置预算。 */
    public static final int MAX_DOCUMENT_BYTES = StrictDocumentJson.MAX_BYTES - 1024;
    /** 主体、逻辑 key 和操作标识保持精确、大小写敏感，不进行规范化。 */
    private static final Pattern IDENTIFIER = Pattern.compile("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}");
    /** 版本以十进制字符串传输，不接受浮点、符号或前导零。 */
    private static final Pattern VERSION = Pattern.compile("0|[1-9][0-9]{0,18}");
    /** 借用的私有文档仓库；不得同时向不可信调用方开放其原始存储键接口。 */
    private final JsonDocumentRepository repository;

    /**
     * 借用独立私有文档域，不取得资源、不读写数据。
     * @param repository 线程安全的 CAS 仓库，调用方负责其 store 的关闭
     * @throws NullPointerException 仓库为空
     */
    public UserDocumentService(final JsonDocumentRepository repository) {
        this.repository = Objects.requireNonNull(repository, "repository");
    }

    /**
     * 执行当前主体的单文档请求；并发安全，无自动重试或后端回退。
     * read 只接受 operation/key；create/update 还要求 expectedVersion/operationId/document，
     * delete 要求 expectedVersion/operationId 且不得携带 document。未知或重复字段均拒绝。
     * 创建版本为字符串 "0"，更新/删除为正版本，最大 Long.MAX_VALUE - 1；document 必须是对象。
     * 主体和请求校验在存储访问前完成；请求上限 64KiB，序列化 document 上限 63KiB。
     * 这些是协议上限，store 更低容量/字节预算的拒绝或故障保持仓库原错误语义。
     * @param trustedSubject 已认证入口提供的主体，1..128 个 ASCII 字母/数字/下划线/点/横线，首字符须字母或数字
     * @param input 严格 JSON 请求；key/operationId 使用与主体相同的标识规则
     * @return 独立可变 JSON，含 key/version/operationId/deleted 及未删除时的 document；无内部存储键
     * @throws ZeroException 主体或输入非法、文档缺失、CAS/幂等冲突、读失败或写结果未知
     * @throws IllegalStateException JVM 缺失必需 SHA-256 算法
     * 写超时/异常可能已提交，必须用同一主体和 key 查询；仅最后操作未被覆盖时支持原意图回放。
     * 删除保留墓碑，不复用版本；不提供跨文档事务、完整历史收据、网络认证或字段级授权。
     */
    public JsonObject execute(final String trustedSubject, final String input) {
        if (!identifier(trustedSubject)) throw ZeroException.of(UserDocumentErrorCode.INVALID_SUBJECT);
        JsonObject request = StrictDocumentJson.parse(input);
        String operation = string(request, "operation");
        boolean read = "read".equals(operation);
        boolean delete = "delete".equals(operation);
        if (!read && !delete && !"create".equals(operation) && !"update".equals(operation)) throw invalid();
        Set<String> fields = read ? Set.of("operation", "key")
                : delete ? Set.of("operation", "key", "expectedVersion", "operationId")
                : Set.of("operation", "key", "expectedVersion", "operationId", "document");
        if (!request.keySet().equals(fields)) throw invalid();
        String key = string(request, "key");
        if (!identifier(key)) throw invalid();
        String id = storageKey(trustedSubject, key);
        JsonObject result = read ? repository.read(id) : mutate(request, operation, id, delete);
        result.remove("id");
        result.addProperty("key", key);
        return result;
    }

    private JsonObject mutate(final JsonObject request, final String operation, final String id, final boolean delete) {
        String operationId = string(request, "operationId");
        if (!identifier(operationId)) throw invalid();
        long version = version(string(request, "expectedVersion"));
        if ("create".equals(operation) != (version == 0)) throw invalid();
        String document = null;
        if (!delete) {
            if (!request.get("document").isJsonObject()) throw invalid();
            document = request.get("document").toString();
            if (document.getBytes(StandardCharsets.UTF_8).length > MAX_DOCUMENT_BYTES) throw invalid();
        }
        return repository.mutate(operation, id, version, operationId, document);
    }

    private static long version(final String value) {
        if (!VERSION.matcher(value).matches()) throw invalid();
        try {
            long parsed = Long.parseLong(value);
            if (parsed == Long.MAX_VALUE) throw invalid();
            return parsed;
        } catch (NumberFormatException failure) { throw invalid(); }
    }

    private static String string(final JsonObject object, final String field) {
        var value = object.get(field);
        if (value == null || !value.isJsonPrimitive() || !value.getAsJsonPrimitive().isString()) throw invalid();
        return value.getAsString();
    }

    private static boolean identifier(final String value) {
        return value != null && value.length() <= 128 && IDENTIFIER.matcher(value).matches();
    }

    private static String storageKey(final String subject, final String key) {
        // 带版本域且分隔符不属于合法标识，避免拼接歧义；更换算法/域前缀需要显式数据迁移。
        String material = "zero.user-document.v1\n" + subject + "\n" + key;
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256")
                    .digest(material.getBytes(StandardCharsets.US_ASCII)));
        } catch (NoSuchAlgorithmException failure) {
            throw new IllegalStateException("required SHA-256 unavailable", failure);
        }
    }

    private static ZeroException invalid() { return ZeroException.of(DocumentErrorCode.INVALID_REQUEST); }
}
