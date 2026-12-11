package group.zn.zero.game;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.actor.error.ActorErrorCode;
import group.zn.zero.core.error.SystemErrorCode;
import java.util.ArrayDeque;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.BiConsumer;
import org.junit.jupiter.api.Test;

/** 非标准 CompletionStage 的边界：不要求 future 转换且仅完成、归还一次。 @author zn */
class ManagedGameActorGatewayCompletionTest {
    @Test void observesStageWithoutCallingItsFutureConversion() {
        var queue = new ArrayDeque<Runnable>();
        var source = new NoFutureStage();
        try (var gateway = ManagedGameActorGatewayTest.gateway(queue::add,
                message -> ManagedGameActorGatewayTest.route(message.laneKey()), (message, route, options) -> source)) {
            var result = ManagedGameActorGatewayTest.dispatch(gateway);
            queue.remove().run();
            assertFalse(result.toCompletableFuture().isDone());
            source.complete(null);
            result.toCompletableFuture().join();
        }
    }

    @Test void duplicateCallbacksAndRegistrationThrowCannotReleaseTwice() {
        var queue = new ArrayDeque<Runnable>();
        var source = new OddStage(true);
        var pending = new CompletableFuture<Void>();
        var calls = new AtomicInteger();
        try (var gateway = ManagedGameActorGatewayTest.gateway(queue::add,
                message -> ManagedGameActorGatewayTest.route(message.laneKey()),
                (message, route, options) -> calls.incrementAndGet() == 1 ? source : pending)) {
            var first = ManagedGameActorGatewayTest.dispatch(gateway);
            queue.remove().run();
            first.toCompletableFuture().join();
            var second = ManagedGameActorGatewayTest.dispatch(gateway);
            queue.remove().run();
            ManagedGameActorGatewayTest.assertCode(ActorErrorCode.CAPACITY_EXCEEDED,
                    ManagedGameActorGatewayTest.dispatch(gateway));
            pending.complete(null);
            second.toCompletableFuture().join();
        }
    }

    @Test void lateCallbackAfterRegistrationFailureCannotReleaseNextCallsSlot() {
        var queue = new ArrayDeque<Runnable>();
        var source = new OddStage(false);
        var pending = new CompletableFuture<Void>();
        var calls = new AtomicInteger();
        try (var gateway = ManagedGameActorGatewayTest.gateway(queue::add,
                message -> ManagedGameActorGatewayTest.route(message.laneKey()),
                (message, route, options) -> calls.incrementAndGet() == 1 ? source : pending)) {
            var first = ManagedGameActorGatewayTest.dispatch(gateway);
            queue.remove().run();
            var failure = ManagedGameActorGatewayTest.assertCode(SystemErrorCode.SYSTEM_ERROR, first);
            assertSame(source.failure, failure.getCause());
            var second = ManagedGameActorGatewayTest.dispatch(gateway);
            queue.remove().run();
            source.callback.accept(null, null);
            ManagedGameActorGatewayTest.assertCode(ActorErrorCode.CAPACITY_EXCEEDED,
                    ManagedGameActorGatewayTest.dispatch(gateway));
            pending.complete(null);
            second.toCompletableFuture().join();
            assertTrue(first.toCompletableFuture().isCompletedExceptionally());
        }
    }

    /** 不提供可写 CompletableFuture 转换的第三方阶段替身。 @author zn */
    private static final class NoFutureStage extends CompletableFuture<Void> {
        /** 测试不应调用该转换；只允许通过 whenComplete 观察。 */
        @Override public CompletableFuture<Void> toCompletableFuture() {
            throw new UnsupportedOperationException("conversion unavailable");
        }
    }

    /** 模拟回调重复、注册抛错或迟到通知的异常阶段。 @author zn */
    private static final class OddStage extends CompletableFuture<Void> {
        /** 是否在注册抛错前先通知完成。 */
        private final boolean notifyFirst;
        /** 注册故障的原始对象。 */
        private final RuntimeException failure = new IllegalStateException("registration failed");
        /** 保存的回调，仅由测试线程访问。 */
        private BiConsumer<? super Void, ? super Throwable> callback;
        private OddStage(final boolean notifyFirst) { this.notifyFirst = notifyFirst; }
        /** 保存并按测试模式通知；总是抛出注册故障，供单次完成仲裁验证。 */
        @Override public CompletableFuture<Void> whenComplete(final BiConsumer<? super Void, ? super Throwable> action) {
            callback = action;
            if (notifyFirst) { action.accept(null, null); action.accept(null, failure); }
            throw failure;
        }
    }
}
