package group.zn.zero.rpc.security;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityMetadataAssertion;
import group.zn.zero.security.SecurityMetadataVerifier;
import java.time.Instant;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/** 验证真实签名及字段替换；模拟验证器仅用于确定性异步失败/取消交汇。 */
class RpcRequestAssertionTest {
    private final SecurityMetadataAssertion assertion = SecurityMetadataAssertion.digest(new byte[32]);

    private SecurityContext identity(final String subject, final String correlation, final String trace) {
        Instant now = Instant.now();
        return new SecurityContext(subject, now.minusSeconds(1), now.plusSeconds(60),
                "kafka", "caller", "caller", trace, correlation, Set.of("target#lookup"), Map.of());
    }

    private RpcRequest request(final SecurityContext context) {
        return new RpcRequest(context.correlationId(), "test.reply", "target", "lookup", context.traceId(),
                Instant.now().plusSeconds(30), RpcMode.REQUEST_RESPONSE, "test.request", "target-group",
                "partition", null, new byte[]{1, 2, 3}, "");
    }

    private SecurityContext verify(final RpcRequest request) {
        return RpcRequestAssertion.verify(request, SecurityMetadataAssertion.verifier(assertion))
                .toCompletableFuture().join();
    }

    @Test void signedRequestRetainsPayloadAndVerifiedIdentityWithoutMutatingOriginal() {
        var context = identity("alice", "correlation", "trace");
        var original = request(context);
        var signed = RpcRequestAssertion.sign(original, context, assertion);
        assertNull(original.securityMetadata());
        assertArrayEquals(original.payload(), signed.payload());
        assertTrue(signed.securityMetadata().assertionReference().startsWith("rpc-request-v1:"));
        var verified = verify(signed);
        assertEquals("alice", verified.subject());
        assertTrue(verified.allows("target#lookup"));
        assertThrows(IllegalArgumentException.class, () -> RpcRequestAssertion.sign(signed, context, assertion));
    }

    @Test void everyRoutingAndPayloadFieldIsBoundAndCannotBeMovedToAnotherRequest() {
        var context = identity("alice", "correlation", "trace");
        var signed = RpcRequestAssertion.sign(request(context), context, assertion);
        for (int changed = 0; changed < 12; changed++) {
            var altered = new RpcRequest(changed == 0 ? "different" : signed.correlationId(),
                    changed == 1 ? "other.reply" : signed.replyTopic(),
                    changed == 2 ? "other-service" : signed.serviceName(),
                    changed == 3 ? "write" : signed.methodName(),
                    changed == 4 ? "other-trace" : signed.traceId(),
                    changed == 5 ? signed.timeoutAt().plusMillis(1) : signed.timeoutAt(),
                    changed == 6 ? RpcMode.ONEWAY : signed.mode(),
                    changed == 7 ? "other.request" : signed.topic(),
                    changed == 8 ? "other-group" : signed.group(),
                    changed == 9 ? "other-partition" : signed.partitionKey(), signed.securityMetadata(),
                    changed == 10 ? new byte[]{4} : signed.payload(),
                    changed == 11 ? "00-0123456789abcdef0123456789abcdef-0123456789abcdef-01" : signed.traceParent());
            assertNull(verify(altered), "altered field " + changed);
        }
    }

    @Test void identityAndOriginalDeadlineMustMatchBeforeSigning() {
        var context = identity("alice", "correlation", "trace");
        var original = request(context);
        assertThrows(IllegalArgumentException.class, () -> RpcRequestAssertion.sign(original,
                identity("alice", "other", "trace"), assertion));
        assertThrows(IllegalArgumentException.class, () -> RpcRequestAssertion.sign(original,
                identity("alice", "correlation", "other"), assertion));
        var beyond = new RpcRequest("correlation", "reply", "target", "lookup", "trace",
                context.expiresAt().plusMillis(1), RpcMode.REQUEST_RESPONSE, new byte[0]);
        assertThrows(IllegalArgumentException.class, () -> RpcRequestAssertion.sign(beyond, context, assertion));
        var expired = new RpcRequest("correlation", "reply", "target", "lookup", "trace",
                Instant.EPOCH, RpcMode.REQUEST_RESPONSE, new byte[0]);
        assertThrows(IllegalArgumentException.class, () -> RpcRequestAssertion.sign(expired, context, assertion));
        assertNull(verify(expired));
        assertNull(verify(original));
    }

    @Test void invalidSignatureAndFailedOrInconsistentVerifierFailClosed() {
        var context = identity("alice", "correlation", "trace");
        var signed = RpcRequestAssertion.sign(request(context), context, assertion);
        byte[] otherKey = new byte[32]; otherKey[0] = 1;
        assertNull(RpcRequestAssertion.verify(signed, SecurityMetadataAssertion.verifier(
                SecurityMetadataAssertion.digest(otherKey))).toCompletableFuture().join());
        for (SecurityMetadataVerifier verifier : java.util.List.<SecurityMetadataVerifier>of(
                (snapshot, at) -> null,
                (snapshot, at) -> { throw new IllegalArgumentException("sensitive details"); },
                (snapshot, at) -> CompletableFuture.failedFuture(new IllegalStateException("sensitive details")),
                (snapshot, at) -> CompletableFuture.completedFuture(identity("mallory", "correlation", "trace")))) {
            assertNull(RpcRequestAssertion.verify(signed, verifier).toCompletableFuture().join());
        }
    }

    @Test void cancellationOnlyAffectsObserverAndAsyncIdentityStaysExplicit() {
        var context = identity("alice", "correlation", "trace");
        var signed = RpcRequestAssertion.sign(request(context), context, assertion);
        var actual = new CompletableFuture<SecurityContext>();
        var calls = new AtomicInteger();
        var result = RpcRequestAssertion.verify(signed, (snapshot, at) -> { calls.incrementAndGet(); return actual; });
        var observer = result.toCompletableFuture();
        assertTrue(observer.cancel(false));
        assertFalse(actual.isDone());
        actual.complete(context);
        assertEquals(context, result.toCompletableFuture().join());
        assertEquals(1, calls.get());
    }

    @Test void asyncVerificationCannotRenewDeadlineEvenWhenWallClockMovesBackward() {
        var context = identity("alice", "correlation", "trace");
        var signed = RpcRequestAssertion.sign(request(context), context, assertion);
        var wall = new java.util.concurrent.atomic.AtomicReference<>(Instant.now());
        var tick = new java.util.concurrent.atomic.AtomicLong(100);
        var actual = new CompletableFuture<SecurityContext>();
        var result = RpcRequestAssertion.verify(signed, (snapshot, at) -> actual, wall::get, tick::get);
        tick.addAndGet(java.time.Duration.between(wall.get(), signed.timeoutAt()).toNanos());
        wall.set(wall.get().minusSeconds(60));
        actual.complete(context);
        assertNull(result.toCompletableFuture().join());
    }
}
