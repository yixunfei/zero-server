package group.zn.zero.rpc;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityContextBridge;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 确定性实际工作/观察分离测试；不使用真实传输，不以此冒充跨进程证据。 @author zn */
class RpcWorkScopeTest {
    /** 排队就占名额；停止和观察者取消都不能释放仍排队/运行的工作。 */
    @Test void queueAndActualStageRetainPermitAfterObserverCancellation() {
        var queue = new ArrayDeque<Runnable>();
        var work = new RpcWorkScope(queue::add, 1);
        var actual = new CompletableFuture<String>();
        var invoked = new AtomicInteger();
        var observed = work.submit(() -> { invoked.incrementAndGet(); return actual; }).toCompletableFuture();
        observed.cancel(true);
        var overloaded = assertThrows(CompletionException.class,
                () -> work.submit(() -> CompletableFuture.completedStage("not-run")).toCompletableFuture().join());
        assertEquals(RpcErrorCode.OVERLOADED, ((ZeroException) overloaded.getCause()).errorCode());
        assertEquals(1, queue.size());
        var stopObserver = work.stop().toCompletableFuture();
        assertTrue(work.stopped()); assertFalse(stopObserver.isDone());
        stopObserver.cancel(true);
        assertFalse(work.stop().toCompletableFuture().isDone());
        queue.remove().run();
        assertEquals(1, invoked.get()); assertFalse(actual.isCancelled());
        assertFalse(work.stop().toCompletableFuture().isDone());
        actual.complete("done");
        assertTrue(work.stop().toCompletableFuture().isDone());
        var closed = assertThrows(CompletionException.class,
                () -> work.submit(() -> CompletableFuture.completedStage("not-run")).toCompletableFuture().join());
        assertEquals(RpcErrorCode.CLOSED, ((ZeroException) closed.getCause()).errorCode());
    }

    /** 拒绝、action抛错和空stage都明确失败，名额不泄漏；空action在准入前拒绝。 */
    @Test void failedStartsDoNotLeakCapacity() {
        var rejected = new RpcWorkScope(command -> { throw new RejectedExecutionException("closed executor"); }, 1);
        var failure = assertThrows(CompletionException.class,
                () -> rejected.submit(() -> CompletableFuture.completedStage("no")).toCompletableFuture().join());
        assertTrue(failure.getCause() instanceof RejectedExecutionException);
        assertTrue(rejected.stop().toCompletableFuture().isDone());
        var queue = new ArrayDeque<Runnable>(); var work = new RpcWorkScope(queue::add, 1);
        assertThrows(NullPointerException.class, () -> work.submit(null));
        var thrown = work.submit(() -> { throw new IllegalArgumentException("bad phase"); }).toCompletableFuture();
        queue.remove().run();
        assertTrue(assertThrows(CompletionException.class, thrown::join).getCause() instanceof IllegalArgumentException);
        var empty = work.submit(() -> null).toCompletableFuture(); queue.remove().run();
        assertTrue(assertThrows(CompletionException.class, empty::join).getCause() instanceof NullPointerException);
        assertTrue(work.stop().toCompletableFuture().isDone());
    }

    /** 捕获调用身份与执行器已有身份隔离；未认证调用不会继承线程上一次身份。 */
    @Test void restoresWorkerIdentityAndClearsItForAnonymousInvocation() {
        var queue = new ArrayDeque<Runnable>(); var work = new RpcWorkScope(queue::add, 2);
        var caller = identity("caller"); var worker = identity("worker");
        var signed = SecurityContextBridge.with(caller, () -> work.submit(() -> {
            assertEquals(caller, SecurityContextBridge.current().orElseThrow());
            throw new IllegalStateException("simulated phase failure");
        })).toCompletableFuture();
        var anonymous = work.submit(() -> {
            assertTrue(SecurityContextBridge.current().isEmpty()); return CompletableFuture.completedStage("anonymous");
        }).toCompletableFuture();
        SecurityContextBridge.with(worker, () -> {
            queue.remove().run(); assertEquals(worker, SecurityContextBridge.current().orElseThrow());
            queue.remove().run(); assertEquals(worker, SecurityContextBridge.current().orElseThrow());
            return null;
        });
        assertTrue(SecurityContextBridge.current().isEmpty());
        assertThrows(CompletionException.class, signed::join);
        assertEquals("anonymous", anonymous.join());
        assertTrue(work.stop().toCompletableFuture().isDone());
    }

    /** 通知观察者前归还已结束工作；内联续段可以使用释放的名额，不误报过载。 */
    @Test void completedObserverCanSubmitNextWork() {
        var queue = new ArrayDeque<Runnable>(); var work = new RpcWorkScope(queue::add, 1);
        var first = work.submit(() -> CompletableFuture.completedStage("first"));
        var next = first.thenCompose(value -> work.submit(() -> CompletableFuture.completedStage(value + "-next"))).toCompletableFuture();
        queue.remove().run(); assertFalse(next.isDone());
        queue.remove().run(); assertEquals("first-next", next.join());
        assertTrue(work.stop().toCompletableFuture().isDone());
    }

    private static SecurityContext identity(final String subject) {
        Instant now = Instant.now();
        return new SecurityContext(subject, now.minusSeconds(1), now.plusSeconds(60), "test", "local", "local",
                "trace", "call", Set.of(), Map.of());
    }
}
