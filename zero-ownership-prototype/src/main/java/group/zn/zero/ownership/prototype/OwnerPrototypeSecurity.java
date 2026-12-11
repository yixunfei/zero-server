package group.zn.zero.ownership.prototype;

import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityContextBridge;
import group.zn.zero.security.SecurityMetadataAssertion;
import group.zn.zero.security.SecurityMetadataVerifier;
import java.io.IOException;
import java.nio.file.Path;
import java.time.Instant;
import java.util.Arrays;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;

/** 服务主体认证与单资源写权限；完整请求绑定由组合根RpcRequestGate检查，不代表玩家/租户授权。 @author zn */
final class OwnerPrototypeSecurity {
    /** 精确方法权限。 */
    static final String PERMISSION = "prototype.owner#commit";
    /** 外部部署快照。 */
    private final OwnerPrototypeSettings settings;
    /** 应用身份签名器，不输出密钥。 */
    private final SecurityMetadataAssertion assertion;

    OwnerPrototypeSecurity(final OwnerPrototypeSettings settings) {
        this.settings = settings;
        try {
            byte[] key = OwnerPrototypeSettings.read(Path.of(settings.value("hmacKeyFile")), 32);
            try {
                if (key.length != 32) throw OwnerPrototypeSettings.invalid();
                assertion = SecurityMetadataAssertion.digest(key);
            } finally { Arrays.fill(key, (byte) 0); }
        } catch (IOException failure) { throw OwnerPrototypeSettings.invalid(); }
    }

    SecurityMetadataAssertion assertion() { return assertion; }

    SecurityContext context(final String trace) {
        Instant now = Instant.now();
        if (!settings.expiresAt().isAfter(now)) throw OwnerPrototypeSettings.invalid();
        Instant end = settings.expiresAt().isBefore(now.plusSeconds(60)) ? settings.expiresAt() : now.plusSeconds(60);
        return new SecurityContext(settings.value("subject"), now, end, "kafka", "local-broker", "local-broker",
                trace, trace, Set.of(PERMISSION), Map.of());
    }

    SecurityMetadataVerifier verifier() {
        var delegate = SecurityMetadataAssertion.verifier(assertion);
        return (snapshot, now) -> {
            if (!settings.expiresAt().isAfter(now) || snapshot == null
                    || snapshot.expiresAt().isAfter(settings.expiresAt())
                    || snapshot.expiresAt().isAfter(snapshot.issuedAt().plusSeconds(60))) {
                return CompletableFuture.completedFuture(null);
            }
            return delegate.verify(snapshot, now);
        };
    }

    boolean authorized(final RpcRequest request) {
        var context = SecurityContextBridge.current().orElse(null);
        return context != null && settings.expiresAt().isAfter(Instant.now()) && !context.expired(Instant.now())
                && context.subject().equals(settings.value("allowedSubject")) && context.allows(PERMISSION)
                && request.replyTopic().matches(java.util.regex.Pattern.quote(settings.value("namespace"))
                        + "[.]reply[.]caller[.][a-f0-9]{32}");
    }
}
