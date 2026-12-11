package group.zn.zero.data.json.http;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import group.zn.zero.data.json.StrictDocumentJson;
import group.zn.zero.security.AuthenticationProvider;
import group.zn.zero.security.SecurityContext;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Instant;
import java.time.Duration;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/** 外部摘要凭据的不可变启动快照；线程安全，不持有原始 token，不支持热撤销。 @author zn */
public final class ServiceTokenAuthentication implements AuthenticationProvider {
    /** 只允许精确 CRUD 权限。 */
    private static final Set<String> OPERATIONS = Set.of("create", "read", "update", "delete");
    /** 不可变凭据集合；摘要不对外暴露。 */
    private final List<Identity> identities;

    private ServiceTokenAuthentication(final List<Identity> identities) { this.identities = List.copyOf(identities); }

    /**
     * 启动时读取严格配置；不修改文件，禁止在 IO 线程调用。
     * @param file 外部凭据文件。
     * @return 不可变 provider；非空。
     * @throws IOException 文件不可读或超预算，错误不含文件内容。
     * @throws IllegalArgumentException 配置非法；不附带可能含秘密的底层异常。
     */
    public static ServiceTokenAuthentication load(final Path file) throws IOException {
        byte[] bytes;
        try (var input = Files.newInputStream(file)) { bytes = input.readNBytes(StrictDocumentJson.MAX_BYTES + 1); }
        if (bytes.length > StrictDocumentJson.MAX_BYTES) throw new IOException("authentication configuration too large");
        try {
            var text = StandardCharsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(bytes)).toString();
            return parse(text);
        } catch (RuntimeException | java.nio.charset.CharacterCodingException failure) {
            throw new IllegalArgumentException("invalid authentication configuration");
        }
    }

    private static ServiceTokenAuthentication parse(final String text) {
        JsonObject root = StrictDocumentJson.parse(text);
        require(root.keySet().equals(Set.of("identities")) && root.get("identities").isJsonArray());
        var entries = root.getAsJsonArray("identities");
        require(!entries.isEmpty() && entries.size() <= 128);
        List<Identity> identities = new ArrayList<>();
        Set<String> hashes = new HashSet<>();
        for (JsonElement value : entries) {
            JsonObject entry = value.getAsJsonObject();
            require(entry.keySet().equals(Set.of("subject", "tokenSha256", "expiresAt", "grants")));
            String subject = string(entry, "subject");
            require(subject.matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}"));
            String hash = string(entry, "tokenSha256");
            require(hash.matches("[0-9a-f]{64}") && hashes.add(hash));
            Instant expires = Instant.parse(string(entry, "expiresAt"));
            require(expires.isAfter(Instant.now()) && expires.isBefore(Instant.now().plusSeconds(31_536_000)));
            Set<String> permissions = grants(entry);
            identities.add(new Identity(subject, HexFormat.of().parseHex(hash), expires, permissions,
                    System.nanoTime(), Duration.between(Instant.now(), expires).toNanos(),
                    new java.util.concurrent.atomic.AtomicBoolean()));
        }
        return new ServiceTokenAuthentication(identities);
    }

    private static Set<String> grants(final JsonObject entry) {
        require(entry.get("grants").isJsonArray());
        var grants = entry.getAsJsonArray("grants");
        require(!grants.isEmpty() && grants.size() <= 128);
        Set<String> permissions = new HashSet<>();
        for (JsonElement value : grants) {
            var grant = value.getAsJsonObject();
            require(grant.keySet().equals(Set.of("domain", "operations")));
            String domain = string(grant, "domain");
            require(domain.matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}"));
            require(grant.get("operations").isJsonArray() && !grant.getAsJsonArray("operations").isEmpty());
            for (JsonElement operation : grant.getAsJsonArray("operations")) {
                require(operation.isJsonPrimitive() && operation.getAsJsonPrimitive().isString());
                require(OPERATIONS.contains(operation.getAsString()));
                require(permissions.add(permission(domain, operation.getAsString())));
            }
        }
        return Set.copyOf(permissions);
    }

    /**
     * 同步计算摘要后返回已完成 stage；线程安全，不访问存储。
     * @param request 本地传输提取的原始 token 和非敏感上下文，调用方不得日志输出此对象。
     * @return 接受或拒绝；不返回原始 token。
     */
    @Override public CompletionStage<AuthenticationResult> authenticate(final AuthenticationRequest request) {
        String token = request.credentialReference();
        if (!token.matches("[A-Za-z0-9_-]{43,128}")) return CompletableFuture.completedFuture(AuthenticationResult.rejected());
        byte[] digest = digest(token);
        Identity matched = null;
        for (Identity identity : identities) {
            if (MessageDigest.isEqual(digest, identity.digest())) matched = identity;
        }
        Instant now = Instant.now();
        if (matched == null) return CompletableFuture.completedFuture(AuthenticationResult.rejected());
        long remaining = matched.remainingNanos(now);
        if (remaining <= 0) return CompletableFuture.completedFuture(AuthenticationResult.expired());
        var context = new SecurityContext(matched.subject(), now, now.plusNanos(remaining), request.transport(),
                request.peerAddress(), "unavailable", request.traceId(), request.traceId(), matched.permissions(), Map.of());
        return CompletableFuture.completedFuture(AuthenticationResult.accepted(context));
    }

    /** @param domain 已校验的域。 @param operation 已校验的操作。 @return 精确权限名；线程安全，无 IO。 */
    public static String permission(final String domain, final String operation) { return domain + ":" + operation; }

    private static byte[] digest(final String token) {
        try { return MessageDigest.getInstance("SHA-256").digest(token.getBytes(StandardCharsets.US_ASCII)); }
        catch (NoSuchAlgorithmException failure) { throw new IllegalStateException("SHA-256 unavailable", failure); }
    }

    private static String string(final JsonObject value, final String name) {
        var field = value.get(name);
        require(field != null && field.isJsonPrimitive() && field.getAsJsonPrimitive().isString());
        return field.getAsString();
    }
    private static void require(final boolean condition) {
        if (!condition) throw new IllegalArgumentException("invalid authentication configuration");
    }

    /** 内部凭据，禁止生成可泄露摘要的诊断字符串。 */
    private record Identity(String subject, byte[] digest, Instant expires, Set<String> permissions,
            long loadedNanos, long lifetimeNanos, java.util.concurrent.atomic.AtomicBoolean expired) {
        /** 墙钟回拨不延长启动时寿命，已判定过期的凭据不复活。 */
        private long remainingNanos(final Instant now) {
            long monotonic = lifetimeNanos - (System.nanoTime() - loadedNanos);
            if (expired.get() || monotonic <= 0 || !expires.isAfter(now)) {
                expired.set(true);
                return 0;
            }
            Duration wall = Duration.between(now, expires);
            return wall.compareTo(Duration.ofNanos(monotonic)) < 0 ? wall.toNanos() : monotonic;
        }
        @Override public String toString() { return "Identity[REDACTED]"; }
    }
}
