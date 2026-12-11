package group.zn.zero.event.handler;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.event.BasicZeroEvent;
import group.zn.zero.event.EventType;
import java.util.ArrayDeque;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;

/** 基础设施失败与业务失败分别保留，终止后不得重新执行副作用。 @author zn */
class RetryingEventHandlerFailureTest {
    /** 只读测试事件。 */
    private static final BasicZeroEvent EVENT = new BasicZeroEvent("retry", EventType.INTERNAL, "trace");

    @Test void successOnRetryDoesNotEnqueueRemainingBudget() {
        var queue = new ArrayDeque<Runnable>();
        var calls = new AtomicInteger();
        var handler = new RetryingEventHandler(event -> {
            if (calls.incrementAndGet() == 1) throw new IllegalStateException("retry");
            return CompletableFuture.completedFuture(null);
        }, 16, failure -> true, queue::add);
        var result = handler.handle(EVENT);
        assertFalse(result.toCompletableFuture().isDone());
        assertEquals(1, queue.size());
        queue.remove().run();
        assertNull(result.toCompletableFuture().join());
        assertEquals(2, calls.get());
        assertEquals(0, queue.size());
    }

    @Test void policyFailureKeepsBothCausesWithoutMutatingEither() {
        var business = new IllegalStateException("private business detail");
        var policy = new IllegalArgumentException("private policy detail");
        var handler = new RetryingEventHandler(event -> { throw business; }, 3,
                failure -> { throw policy; }, Runnable::run);
        assertControlFailure(handler, policy, business, "event retry policy failed");
    }

    @Test void rejectedRetryKeepsBothCausesWithoutMutatingEither() {
        var business = new IllegalStateException("private business detail");
        var rejection = new RejectedExecutionException("private executor detail");
        var handler = new RetryingEventHandler(event -> { throw business; }, 3,
                failure -> true, command -> { throw rejection; });
        assertControlFailure(handler, rejection, business, "event retry dispatch failed");
    }

    @Test void taskDeliveredAfterRejectionCannotInvokeDelegateAgain() {
        var task = new AtomicReference<Runnable>();
        var calls = new AtomicInteger();
        var handler = new RetryingEventHandler(event -> {
            calls.incrementAndGet();
            throw new IllegalStateException("retry");
        }, 3, failure -> true, command -> {
            task.set(command);
            throw new RejectedExecutionException("rejected");
        });
        var result = handler.handle(EVENT);
        assertThrows(CompletionException.class, () -> result.toCompletableFuture().join());
        task.get().run();
        assertEquals(1, calls.get());
    }

    @Test void nullSignalIsTerminalEvenWhenPolicyWouldRetryEverything() {
        var calls = new AtomicInteger();
        var policies = new AtomicInteger();
        var handler = new RetryingEventHandler(event -> { calls.incrementAndGet(); return null; }, 3,
                failure -> { policies.incrementAndGet(); return true; }, Runnable::run);
        var failed = assertThrows(CompletionException.class, () -> handler.handle(EVENT).toCompletableFuture().join());
        var failure = assertInstanceOf(ZeroException.class, failed.getCause());
        assertInstanceOf(NullPointerException.class, failure.getCause());
        assertEquals(1, calls.get());
        assertEquals(0, policies.get());
    }

    @Test void nullSignalAfterRetryRetainsPriorBusinessFailure() {
        var calls = new AtomicInteger();
        var business = new IllegalStateException("first attempt");
        var handler = new RetryingEventHandler(event -> {
            if (calls.incrementAndGet() == 1) throw business;
            return null;
        }, 3, failure -> true, Runnable::run);
        var failed = assertThrows(CompletionException.class, () -> handler.handle(EVENT).toCompletableFuture().join());
        var failure = assertInstanceOf(ZeroException.class, failed.getCause());
        assertSame(business, failure.getSuppressed()[0]);
        assertEquals(2, calls.get());
    }

    private void assertControlFailure(final RetryingEventHandler handler, final Throwable cause,
            final Throwable business, final String message) {
        var thrown = assertThrows(CompletionException.class, () -> handler.handle(EVENT).toCompletableFuture().join());
        var failure = assertInstanceOf(ZeroException.class, thrown.getCause());
        assertEquals(SystemErrorCode.SYSTEM_ERROR, failure.errorCode());
        assertEquals(message, failure.message());
        assertSame(cause, failure.getCause());
        assertSame(business, failure.getSuppressed()[0]);
        assertEquals(0, business.getSuppressed().length);
        assertEquals(0, cause.getSuppressed().length);
    }
}
