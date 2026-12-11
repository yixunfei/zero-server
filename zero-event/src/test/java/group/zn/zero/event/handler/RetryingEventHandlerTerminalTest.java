package group.zn.zero.event.handler;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.event.BasicZeroEvent;
import group.zn.zero.event.EventType;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.Executor;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/** 成功及终止失败不得依赖仍开放的重试执行域。 @author zn */
class RetryingEventHandlerTerminalTest {
    /** 每次测试只读的业务事件。 */
    private static final BasicZeroEvent EVENT = new BasicZeroEvent("retry", EventType.INTERNAL, "trace");

    @Test void immediateSuccessDoesNotConsultPolicyOrExecutor() {
        var submissions = new AtomicInteger();
        var policies = new AtomicInteger();
        var handler = new RetryingEventHandler(event -> CompletableFuture.completedFuture(null), 16,
                failure -> { policies.incrementAndGet(); return true; }, rejecting(submissions));
        assertNull(handler.handle(EVENT).toCompletableFuture().join());
        assertEquals(0, submissions.get());
        assertEquals(0, policies.get());
    }

    @Test void asynchronousSuccessDoesNotConsultStoppedExecutor() {
        var submissions = new AtomicInteger();
        var gate = new CompletableFuture<Void>();
        var handler = new RetryingEventHandler(event -> gate, 3, failure -> true, rejecting(submissions));
        var result = handler.handle(EVENT);
        gate.complete(null);
        assertNull(result.toCompletableFuture().join());
        assertEquals(0, submissions.get());
    }

    @Test void permanentFailurePreservesOriginalCauseWithoutScheduling() {
        var expected = new IllegalArgumentException("business rejected");
        var submissions = new AtomicInteger();
        var policies = new AtomicInteger();
        var handler = new RetryingEventHandler(event -> CompletableFuture.failedFuture(expected), 3,
                failure -> { policies.incrementAndGet(); return false; }, rejecting(submissions));
        var failure = assertThrows(CompletionException.class, () -> handler.handle(EVENT).toCompletableFuture().join());
        assertSame(expected, failure.getCause());
        assertEquals(1, policies.get());
        assertEquals(0, submissions.get());
        assertEquals(0, expected.getSuppressed().length);
    }

    @Test void fatalErrorDoesNotConsultPolicyOrExecutor() {
        var expected = new AssertionError("fatal");
        var submissions = new AtomicInteger();
        var policies = new AtomicInteger();
        var handler = new RetryingEventHandler(event -> { throw expected; }, 16,
                failure -> { policies.incrementAndGet(); return true; }, rejecting(submissions));
        var failure = assertThrows(CompletionException.class, () -> handler.handle(EVENT).toCompletableFuture().join());
        assertSame(expected, failure.getCause());
        assertEquals(0, policies.get());
        assertEquals(0, submissions.get());
    }

    @Test void exhaustedBudgetDoesNotConsultPolicy() {
        var expected = new IllegalStateException("last attempt");
        var policies = new AtomicInteger();
        var handler = new RetryingEventHandler(event -> { throw expected; }, 1,
                failure -> { policies.incrementAndGet(); return true; }, Runnable::run);
        var failure = assertThrows(CompletionException.class, () -> handler.handle(EVENT).toCompletableFuture().join());
        assertSame(expected, failure.getCause());
        assertEquals(0, policies.get());
    }

    @Test void directExecutorRespectsSixteenAttemptBudget() {
        var attempts = new AtomicInteger();
        var submissions = new AtomicInteger();
        var expected = new IllegalStateException("retryable");
        var handler = new RetryingEventHandler(event -> { attempts.incrementAndGet(); throw expected; }, 16,
                failure -> true, command -> { submissions.incrementAndGet(); command.run(); });
        var failure = assertThrows(CompletionException.class, () -> handler.handle(EVENT).toCompletableFuture().join());
        assertSame(expected, failure.getCause());
        assertEquals(16, attempts.get());
        assertEquals(15, submissions.get());
    }

    private static Executor rejecting(final AtomicInteger submissions) {
        return command -> {
            submissions.incrementAndGet();
            throw new RejectedExecutionException("retry executor stopped");
        };
    }
}
