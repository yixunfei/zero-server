package group.zn.zero.ownership.prototype;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityContextBridge;
import group.zn.zero.security.SecurityMetadataAssertion;
import java.nio.file.Path;
import java.time.Instant;
import java.util.Map;
import java.util.Set;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/** 信任身份、签名期限与精确方法权限缺一不可。 @author zn */
class OwnerPrototypeSecurityTest {
    /** 当前测试材料。 */
    @TempDir Path directory;

    /** 签名有效但错误主体或权限仍不可提交，reply 不能指向任意 topic。 */
    @Test void authorizesExactSubjectPermissionAndReplyScope() throws Exception {
        var security = new OwnerPrototypeSecurity(new OwnerPrototypeFixture(directory).load());
        var request = request("zero.owner.unit.reply.caller." + "a".repeat(32));
        assertFalse(security.authorized(request));
        assertTrue(SecurityContextBridge.with(security.context("trace"), () -> security.authorized(request)));
        assertFalse(SecurityContextBridge.with(context("other", Set.of("prototype.owner#commit")), () -> security.authorized(request)));
        assertFalse(SecurityContextBridge.with(context("trusted", Set.of()), () -> security.authorized(request)));
        assertFalse(SecurityContextBridge.with(security.context("trace"), () -> security.authorized(request("other.topic"))));
    }

    /** 签名错、过期、超部署期限或声明超长有效期均拒绝。 */
    @Test void verifiesSignatureAndBoundedLifetime() throws Exception {
        var f = new OwnerPrototypeFixture(directory);
        var settings = f.load();
        var security = new OwnerPrototypeSecurity(settings);
        var snapshot = SecurityMetadataAssertion.signed(security.context("trace"), "unit", security.assertion());
        assertNotNull(security.verifier().verify(snapshot, Instant.now()).toCompletableFuture().join());
        assertNull(security.verifier().verify(snapshot, settings.expiresAt()).toCompletableFuture().join());
        byte[] otherKey = new byte[32]; otherKey[0] = 1;
        var wrong = SecurityMetadataAssertion.signed(security.context("trace"), "unit", SecurityMetadataAssertion.digest(otherKey));
        assertNull(security.verifier().verify(wrong, Instant.now()).toCompletableFuture().join());
        Instant now = Instant.now();
        var longContext = new SecurityContext("trusted", now, now.plusSeconds(90), "kafka", "local", "local",
                "trace", "trace", Set.of("prototype.owner#commit"), Map.of());
        var tooLong = SecurityMetadataAssertion.signed(longContext, "unit", security.assertion());
        assertNull(security.verifier().verify(tooLong, now).toCompletableFuture().join());
    }

    private static SecurityContext context(final String subject, final Set<String> permissions) {
        Instant now = Instant.now();
        return new SecurityContext(subject, now, now.plusSeconds(30), "kafka", "local", "local", "trace", "trace", permissions, Map.of());
    }

    private static RpcRequest request(final String reply) {
        return new RpcRequest("call", reply, "zero.owned-state", "commit", "trace", Instant.now().plusSeconds(10),
                RpcMode.REQUEST_RESPONSE, new byte[0]);
    }
}
