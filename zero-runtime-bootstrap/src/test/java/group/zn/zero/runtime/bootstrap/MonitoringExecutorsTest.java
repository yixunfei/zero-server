package group.zn.zero.runtime.bootstrap;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.AbstractExecutorService;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;

/** 受管资源懒启动、有界拒绝、累计等待和异常清理。 @author zn */
class MonitoringExecutorsTest {
    @Test
    void lazyBoundedResourcesAndNoInlineRejection() throws Exception {
        CountDownLatch release = new CountDownLatch(1);
        try (var resources = new MonitoringExecutors()) {
            var http = (ThreadPoolExecutor) resources.httpExecutor();
            assertEquals(0, http.getPoolSize());
            assertEquals(1, ((java.util.concurrent.ScheduledThreadPoolExecutor) resources.scheduler()).getCorePoolSize());
            Runnable blocked = () -> {
                try { release.await(); } catch (InterruptedException failure) { Thread.currentThread().interrupt(); }
            };
            try {
                for (int i = 0; i < 18; i++) { http.execute(blocked); }
                assertThrows(RejectedExecutionException.class, () -> http.execute(() -> { throw new AssertionError("inline"); }));
                assertEquals(16, http.getQueue().size());
            } finally { release.countDown(); }
        }
    }

    @Test
    void allShutdownBeforeSharedBudgetAndAllFailuresCollected() {
        var first = new FakeExecutor();
        var second = new FakeExecutor();
        first.other = second;
        first.throwShutdown = true;
        first.throwNow = true;
        assertThrows(ZeroException.class, () -> MonitoringExecutors.shutdown(List.of(first, second), Duration.ofMillis(20)));
        assertTrue(first.stopped && second.stopped && first.forced && second.forced);
        assertTrue(second.waitNanos <= first.waitNanos);
        assertFalse(Thread.currentThread().isInterrupted());
    }

    @Test
    void interruptedCloseRestoresFlagAndStillCleansAll() {
        var first = new FakeExecutor();
        var second = new FakeExecutor();
        first.interrupt = true;
        try {
            assertThrows(ZeroException.class, () -> MonitoringExecutors.shutdown(List.of(first, second), Duration.ofMillis(20)));
            assertTrue(Thread.currentThread().isInterrupted());
            assertTrue(first.forced && second.forced);
        } finally { Thread.interrupted(); }
    }

    /** 可控执行器；不用长时间挂住真实非daemon线程来测试预算。 */
    private static final class FakeExecutor extends AbstractExecutorService {
        /** 断言全部资源先shutdown。 */
        private FakeExecutor other;
        /** shutdown故障注入。 */
        private boolean throwShutdown;
        /** shutdownNow故障注入。 */
        private boolean throwNow;
        /** await中断注入。 */
        private boolean interrupt;
        /** 记录关闭准入。 */
        private boolean stopped;
        /** 记录强制关闭请求。 */
        private boolean forced;
        /** 实际传入的剩余预算。 */
        private long waitNanos;
        @Override public void shutdown() {
            stopped = true;
            if (throwShutdown) { throw new IllegalStateException("shutdown"); }
        }
        @Override public List<Runnable> shutdownNow() {
            forced = true;
            if (throwNow) { throw new IllegalStateException("shutdownNow"); }
            return List.of();
        }
        @Override public boolean isShutdown() { return stopped; }
        @Override public boolean isTerminated() { return false; }
        @Override public boolean awaitTermination(final long timeout, final TimeUnit unit) throws InterruptedException {
            if (other != null) { assertTrue(other.stopped); }
            waitNanos = unit.toNanos(timeout);
            if (interrupt) { throw new InterruptedException("test"); }
            return false;
        }
        @Override public void execute(final Runnable command) { throw new UnsupportedOperationException(); }
    }
}
