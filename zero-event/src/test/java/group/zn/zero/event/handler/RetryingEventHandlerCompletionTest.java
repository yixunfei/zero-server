package group.zn.zero.event.handler;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.event.BasicZeroEvent;
import group.zn.zero.event.EventType;
import java.util.ArrayDeque;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.BiConsumer;
import org.junit.jupiter.api.Test;

/** 通用 CompletionStage 注册及调用方结果副本的所有权隔离。 @author zn */
class RetryingEventHandlerCompletionTest {
    /** 只读测试事件。 */
    private static final BasicZeroEvent EVENT = new BasicZeroEvent("retry", EventType.INTERNAL, "trace");

    @Test void genericStageDoesNotRequireCompletableFutureConversion() {
        var stage = new NonConvertibleStage();
        var handler = new RetryingEventHandler(event -> stage, 1, failure -> true, Runnable::run);
        var result = handler.handle(EVENT);
        stage.complete(null);
        assertNull(result.toCompletableFuture().join());
    }

    @Test void cancellationAndMutationOfCopiesDoNotCancelBusinessOrOriginalResult() {
        var stage = new CompletableFuture<Void>();
        var handler = new RetryingEventHandler(event -> stage, 1, failure -> true, Runnable::run);
        var result = handler.handle(EVENT);
        result.toCompletableFuture().cancel(true);
        result.toCompletableFuture().obtrudeException(new IllegalStateException("caller mutation"));
        assertFalse(stage.isDone());
        assertFalse(result.toCompletableFuture().isDone());
        stage.complete(null);
        assertNull(result.toCompletableFuture().join());
    }

    @Test void callbackDuplicatesAndPostCompletionThrowCannotScheduleTwoRetries() {
        var calls = new AtomicInteger();
        var queue = new ArrayDeque<Runnable>();
        var stage = new DuplicateCallbackStage();
        var handler = new RetryingEventHandler(event -> calls.incrementAndGet() == 1
                ? stage : CompletableFuture.completedFuture(null), 4, failure -> true, queue::add);
        var result = handler.handle(EVENT);
        assertEquals(1, queue.size());
        queue.remove().run();
        assertNull(result.toCompletableFuture().join());
        assertEquals(2, calls.get());
        assertEquals(0, queue.size());
    }

    @Test void lateCallbackAfterRegistrationFailureCannotRestartInvocation() {
        var calls = new AtomicInteger();
        var stage = new RegistrationFailureStage();
        var handler = new RetryingEventHandler(event -> { calls.incrementAndGet(); return stage; },
                3, failure -> true, Runnable::run);
        var result = handler.handle(EVENT);
        var thrown = assertThrows(CompletionException.class, () -> result.toCompletableFuture().join());
        var failure = assertInstanceOf(ZeroException.class, thrown.getCause());
        assertSame(stage.failure, failure.getCause());
        stage.callback.accept(null, new IllegalStateException("late failure"));
        assertEquals(1, calls.get());
        assertSame(failure, assertThrows(CompletionException.class,
                () -> result.toCompletableFuture().join()).getCause());
    }

    /** 不支持可选转换的完成信号，仍正常支持 whenComplete。 @author zn */
    private static final class NonConvertibleStage extends CompletableFuture<Void> {
        @Override public CompletableFuture<Void> toCompletableFuture() {
            throw new UnsupportedOperationException("conversion is not available");
        }
    }

    /** 故意违反回调次数的适配器，验证防御边界不重放业务。 @author zn */
    private static final class DuplicateCallbackStage extends CompletableFuture<Void> {
        @Override public CompletableFuture<Void> whenComplete(final BiConsumer<? super Void, ? super Throwable> action) {
            action.accept(null, new IllegalStateException("retryable"));
            action.accept(null, new IllegalStateException("duplicate"));
            throw new IllegalStateException("registration threw after completion");
        }
    }

    /** 保存回调后抛错，随后回调仍可能被外部适配器调用。 @author zn */
    private static final class RegistrationFailureStage extends CompletableFuture<Void> {
        /** 固定注册错误。 */
        private final IllegalStateException failure = new IllegalStateException("registration failed");
        /** 测试主动交付的迟到完成回调。 */
        private BiConsumer<? super Void, ? super Throwable> callback;

        @Override public CompletableFuture<Void> whenComplete(final BiConsumer<? super Void, ? super Throwable> action) {
            callback = action;
            throw failure;
        }
    }
}
