const serviceDirectCallPolicyTestJava = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Verifies actual completion ownership and circuit generations with a monotonic test clock. @author zn */
class ServiceDirectCallPolicyTest {
    private final AtomicLong clock = new AtomicLong();

    @Test void observerCancellationDoesNotReleaseActualCapacity() {
        var policy = policy(1, 0, 0, 0);
        var independent = policy(1, 0, 0, 0);
        var actual = new CompletableFuture<String>();
        var observed = policy.submit(() -> actual).toCompletableFuture();
        assertTrue(observed.cancel(false));
        rejected(ServiceDirectCallPolicy.Fault.IN_FLIGHT, policy.submit(ServiceDirectCallPolicyTest::ok));
        assertEquals("ok", independent.submit(ServiceDirectCallPolicyTest::ok).toCompletableFuture().join());
        actual.complete("finished");
        assertEquals("ok", policy.submit(ServiceDirectCallPolicyTest::ok).toCompletableFuture().join());
    }

    @Test void tokenBucketAllowsBurstAndUsesFractionalElapsedCredit() {
        var policy = policy(0, 2, 2, 0);
        for (int count = 0; count < 2; count++) policy.submit(ServiceDirectCallPolicyTest::ok).toCompletableFuture().join();
        rejected(ServiceDirectCallPolicy.Fault.RATE_LIMITED, policy.submit(ServiceDirectCallPolicyTest::ok));
        clock.addAndGet(499_999_999L);
        rejected(ServiceDirectCallPolicy.Fault.RATE_LIMITED, policy.submit(ServiceDirectCallPolicyTest::ok));
        clock.incrementAndGet();
        assertEquals("ok", policy.submit(ServiceDirectCallPolicyTest::ok).toCompletableFuture().join());
        rejected(ServiceDirectCallPolicy.Fault.RATE_LIMITED, policy.submit(ServiceDirectCallPolicyTest::ok));
    }

    @Test void onlyTransportFailuresOpenAndOldCompletionCannotOverrideHalfOpen() {
        var policy = policy(0, 0, 0, 2);
        var old = new CompletableFuture<String>();
        policy.submit(() -> old);
        rejected(RpcErrorCode.TRANSPORT_UNAVAILABLE, policy.submit(() -> failed(RpcErrorCode.TRANSPORT_UNAVAILABLE)));
        rejected(RpcErrorCode.REQUEST_TIMEOUT, policy.submit(() -> failed(RpcErrorCode.REQUEST_TIMEOUT)));
        assertEquals("ok", policy.submit(ServiceDirectCallPolicyTest::ok).toCompletableFuture().join());
        rejected(RpcErrorCode.TRANSIENT_TRANSPORT_FAILURE, policy.submit(() -> failed(RpcErrorCode.TRANSIENT_TRANSPORT_FAILURE)));
        rejected(RpcErrorCode.TRANSPORT_UNAVAILABLE, policy.submit(() -> failed(RpcErrorCode.TRANSPORT_UNAVAILABLE)));
        old.complete("late");
        rejected(ServiceDirectCallPolicy.Fault.CIRCUIT_OPEN, policy.submit(ServiceDirectCallPolicyTest::ok));
        clock.addAndGet(100_000_000L);
        var real = new CompletableFuture<String>();
        var probe = policy.submit(() -> real);
        rejected(ServiceDirectCallPolicy.Fault.CIRCUIT_OPEN, policy.submit(ServiceDirectCallPolicyTest::ok));
        real.completeExceptionally(ZeroException.of(RpcErrorCode.OVERLOADED));
        rejected(RpcErrorCode.OVERLOADED, probe);
        assertEquals("ok", policy.submit(ServiceDirectCallPolicyTest::ok).toCompletableFuture().join());
        assertEquals("ok", policy.submit(ServiceDirectCallPolicyTest::ok).toCompletableFuture().join());
    }

    private ServiceDirectCallPolicy policy(final int capacity, final int rate, final int burst, final int threshold) {
        return new ServiceDirectCallPolicy(new ServiceDirectCallPolicy.Limits(capacity, rate, burst, threshold, 100), clock::get);
    }

    private static CompletionStage<String> ok() { return CompletableFuture.completedStage("ok"); }
    private static CompletionStage<String> failed(final ErrorCode code) {
        return CompletableFuture.failedStage(ZeroException.of(code));
    }
    private static void rejected(final ErrorCode code, final CompletionStage<?> result) {
        var observed = assertThrows(CompletionException.class, () -> result.toCompletableFuture().join());
        assertEquals(code, ((ZeroException) observed.getCause()).errorCode());
    }
}
''';
