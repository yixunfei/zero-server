package group.zn.zero.net.probe;

import com.google.gson.Strictness;
import com.google.gson.stream.JsonReader;
import com.google.gson.stream.JsonToken;
import group.zn.zero.security.AuthenticationProvider;
import group.zn.zero.security.SecurityContext;
import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.time.Duration;
import java.time.Instant;
import java.util.HashMap;
import java.util.HexFormat;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.atomic.AtomicBoolean;

/** 单个诊断服务身份；启动快照仅含摘要，无玩家权限或热轮换。线程安全。 @author zn */
public final class ProbeServiceIdentity implements AuthenticationProvider {
    /** 主体名。 */
    private final String subject;
    /** 固定摘要，不对外暴露。 */
    private final byte[] digest;
    /** 权威有效期。 */
    private final Instant expires;
    /** 单调寿命起点。 */
    private final long loaded = System.nanoTime();
    /** 单调最大寿命。 */
    private final long lifetime;
    /** 一旦过期不可复活。 */
    private final AtomicBoolean expired = new AtomicBoolean();

    private ProbeServiceIdentity(final Map<String, String> fields) {
        subject = fields.get("subject");
        String hash = fields.get("tokenSha256");
        expires = Instant.parse(fields.get("expiresAt"));
        lifetime = Duration.between(Instant.now(), expires).toNanos();
        if (!subject.matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}") || !hash.matches("[0-9a-f]{64}")
                || lifetime <= 0 || lifetime > Duration.ofDays(365).toNanos()) {
            throw new IllegalArgumentException("invalid diagnostic identity");
        }
        digest = HexFormat.of().parseHex(hash);
    }

    /** 启动时读取严格 JSON，最大 16 KiB；无写入，不在 IO 线程调用。
     * @param path 外部配置 @return 不可变身份 @throws IOException 文件或配置非法，不包含秘密内容 */
    public static ProbeServiceIdentity load(final Path path) throws IOException {
        try {
            String text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(KcpProbeSettings.read(path, 16384))).toString();
            Map<String, String> fields = new HashMap<>();
            try (var reader = new JsonReader(new StringReader(text))) {
                reader.setStrictness(Strictness.STRICT);
                reader.beginObject();
                while (reader.hasNext()) {
                    String name = reader.nextName();
                    if (fields.containsKey(name) || fields.size() == 3 || reader.peek() != JsonToken.STRING) {
                        throw new IOException("invalid diagnostic identity");
                    }
                    fields.put(name, reader.nextString());
                }
                reader.endObject();
                if (reader.peek() != JsonToken.END_DOCUMENT
                        || !fields.keySet().equals(Set.of("subject", "tokenSha256", "expiresAt"))) {
                    throw new IOException("invalid diagnostic identity");
                }
            }
            return new ProbeServiceIdentity(fields);
        } catch (RuntimeException | IOException failure) { throw new IOException("invalid diagnostic identity file"); }
    }

    /** 接受 SecurityNetworkPolicy 已计算的摘要；只授予 network.request，常数时间比较。
     * @param request 摘要请求 @return 已完成认证结果；无 IO，线程安全 */
    @Override public CompletionStage<AuthenticationResult> authenticate(final AuthenticationRequest request) {
        String hash = request.credentialReference();
        if (hash == null || !hash.matches("[0-9a-f]{64}")
                || !MessageDigest.isEqual(digest, HexFormat.of().parseHex(hash))) {
            return CompletableFuture.completedFuture(AuthenticationResult.rejected());
        }
        Instant now = Instant.now();
        long remaining = lifetime - (System.nanoTime() - loaded);
        if (expired.get() || remaining <= 0 || !expires.isAfter(now)) {
            expired.set(true);
            return CompletableFuture.completedFuture(AuthenticationResult.expired());
        }
        Instant until = now.plusNanos(remaining);
        if (until.isAfter(expires)) { until = expires; }
        return CompletableFuture.completedFuture(AuthenticationResult.accepted(new SecurityContext(subject, now, until,
                request.transport(), request.peerAddress(), request.peerAddress(), request.traceId(), request.traceId(),
                Set.of("network.request"), Map.of())));
    }
}
