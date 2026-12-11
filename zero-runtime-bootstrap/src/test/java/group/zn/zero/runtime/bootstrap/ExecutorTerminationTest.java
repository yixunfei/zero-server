package group.zn.zero.runtime.bootstrap;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotSame;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import java.time.Duration;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import org.junit.jupiter.api.Test;

/** 真实在途任务验证中断不等于结束、并发关闭和失败不可冒充成功。 @author zn */
class ExecutorTerminationTest {
    @Test void uncooperativeTaskTimesOutAndRepeatedCloseKeepsOriginalFailure() throws Exception {
        var executors = ZeroRuntimeExecutors.remoteIo("termination-budget", Duration.ofMillis(40));
        var worker = (ExecutorService) executors.remoteIoExecutor();
        var task = new ControlledTask();
        worker.execute(task);
        ZeroException original;
        try {
            assertTrue(task.started.await(2, TimeUnit.SECONDS));
            long start = System.nanoTime();
            original = assertThrows(ZeroException.class, executors::close);
            long elapsed = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start);
            System.out.println("executor closeMillis=40 actualElapsedMillis=" + elapsed);
            assertTrue(elapsed >= 35 && elapsed < 1000, "single configured deadline: " + elapsed);
            assertTrue(original.getCause() instanceof TimeoutException);
            assertTrue(task.interrupted.await(1, TimeUnit.SECONDS));
            assertFalse(worker.isTerminated(), "shutdownNow cannot claim actual termination");
            var repeated = assertThrows(ZeroException.class, executors::close);
            assertNotSame(original, repeated);
            assertSame(original, repeated.getCause());
            assertEquals(original.errorCode(), repeated.errorCode());
            assertThrows(IllegalStateException.class, () -> executors.scheduledExecutor("late"));
        } finally {
            task.release.countDown();
            assertTrue(worker.awaitTermination(2, TimeUnit.SECONDS));
        }
        // 迟到结束不重写首次失败结果，更不能重新给关闭过程一份预算。
        assertSame(original, assertThrows(ZeroException.class, executors::close).getCause());
    }

    @Test void explicitFailureInsideTryWithResourcesKeepsTimeoutAndSuppressedClose() throws Exception {
        var executors = ZeroRuntimeExecutors.remoteIo("termination-twr", Duration.ofMillis(40));
        var worker = (ExecutorService) executors.remoteIoExecutor();
        var task = new ControlledTask();
        worker.execute(task);
        try {
            assertTrue(task.started.await(2, TimeUnit.SECONDS));
            var failure = assertThrows(ZeroException.class, () -> {
                try (executors) { executors.close(); }
            });
            assertTrue(failure.getCause() instanceof TimeoutException);
            assertEquals(1, failure.getSuppressed().length);
            assertTrue(failure.getSuppressed()[0] instanceof ZeroException);
            var suppressed = (ZeroException) failure.getSuppressed()[0];
            assertNotSame(failure, suppressed);
            assertSame(failure, suppressed.getCause());
            assertEquals(failure.errorCode(), suppressed.errorCode());
            assertFalse(worker.isTerminated());
        } finally {
            task.release.countDown();
            assertTrue(worker.awaitTermination(2, TimeUnit.SECONDS));
        }
    }

    @Test void concurrentCloseRejectsUntilFirstCloseActuallyTerminates() throws Exception {
        var executors = ZeroRuntimeExecutors.remoteIo("termination-concurrent", Duration.ofSeconds(1));
        var worker = (ExecutorService) executors.remoteIoExecutor();
        var task = new ControlledTask();
        worker.execute(task);
        var completion = new CompletableFuture<Void>();
        Thread closer = null;
        try {
            assertTrue(task.started.await(2, TimeUnit.SECONDS));
            closer = Thread.ofPlatform().start(() -> {
                try { executors.close(); completion.complete(null); }
                catch (Throwable failure) { completion.completeExceptionally(failure); }
            });
            long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(1);
            while (!worker.isShutdown() && System.nanoTime() < deadline) Thread.onSpinWait();
            assertTrue(worker.isShutdown());
            var concurrent = assertThrows(ZeroException.class, executors::close);
            assertTrue(concurrent.getMessage().contains("already in progress"));
            assertFalse(completion.isDone());
            assertFalse(worker.isTerminated());
            task.release.countDown();
            completion.get(2, TimeUnit.SECONDS);
            assertTrue(worker.isTerminated());
            executors.close();
        } finally {
            task.release.countDown();
            if (!worker.isShutdown()) worker.shutdownNow();
            assertTrue(worker.awaitTermination(2, TimeUnit.SECONDS));
            if (closer != null) {
                closer.join(2000);
                assertFalse(closer.isAlive());
            }
        }
    }

    /** 仅测试使用的有界不配合任务；真实执行忽略中断，finally显式放行且另有三秒保护期限。 */
    private static final class ControlledTask implements Runnable {
        /** 已实际进入工作线程。 */
        private final CountDownLatch started = new CountDownLatch(1);
        /** 测试拥有者允许实际完成。 */
        private final CountDownLatch release = new CountDownLatch(1);
        /** 真实工作线程收到了中断请求。 */
        private final CountDownLatch interrupted = new CountDownLatch(1);

        @Override public void run() {
            started.countDown();
            long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
            while (release.getCount() != 0 && System.nanoTime() < deadline) {
                try { release.await(Math.max(0, deadline - System.nanoTime()), TimeUnit.NANOSECONDS); }
                catch (InterruptedException ignored) { interrupted.countDown(); }
            }
        }
    }
}
