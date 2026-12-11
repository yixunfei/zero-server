package group.zn.zero.data.json.http;

import group.zn.zero.net.http.HttpRequest;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.time.Instant;
import java.util.HexFormat;
import java.util.Map;

/** 测试专用凭据与请求工厂，不用于生成工程默认配置。 @author zn */
final class HttpTestSupport {
    /** 非生产测试 token。 */
    static final String TOKEN = "test_only_" + "x".repeat(50);
    private HttpTestSupport() { }

    static ServiceTokenAuthentication auth(final Path root, final String operations) throws Exception {
        Path file = root.resolve("auth.json");
        Files.writeString(file, config(operations, Instant.now().plusSeconds(3600)));
        return ServiceTokenAuthentication.load(file);
    }

    static String config(final String operations, final Instant expiry) throws Exception {
        String hash = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(TOKEN.getBytes(StandardCharsets.US_ASCII)));
        return """
                {"identities":[{"subject":"test-service","tokenSha256":"%s","expiresAt":"%s",
                "grants":[{"domain":"data.players","operations":[%s]}]}]}
                """.formatted(hash, expiry, operations);
    }

    static String body(final String operation, final String domain) {
        return "{\"operation\":\"" + operation + "\",\"domain\":\"" + domain + "\",\"id\":\"p1\"}";
    }

    static HttpRequest request(final String body) {
        return new HttpRequest("POST", "/v1/documents/execute", Map.of(
                "authorization", "Bearer " + TOKEN, "content-type", "application/json"), body.getBytes(StandardCharsets.UTF_8));
    }
}
