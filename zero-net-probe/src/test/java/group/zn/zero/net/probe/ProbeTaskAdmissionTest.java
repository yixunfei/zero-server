package group.zn.zero.net.probe;

import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.util.ArrayList;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 准入发生在底层提交前；关闭不提前释放运行任务，也不遗留未运行名额。 @author zn */
class ProbeTaskAdmissionTest {
    /** 队列内 64 个任务即占满；关闭后的迟到调用不能执行已取消业务。 */
    @Test void boundsPendingTasksAndCancelsOnClose() {
        var queue = new ArrayList<Runnable>();
        var executed = new AtomicInteger();
        var admission = new ProbeTaskAdmission(queue::add, 64);
        for (int i = 0; i < 64; i++) { admission.execute(executed::incrementAndGet); }
        assertThrows(RejectedExecutionException.class, () -> admission.execute(executed::incrementAndGet));
        assertEquals(64, queue.size()); assertEquals(64, admission.inFlight());
        admission.close(); admission.close();
        assertEquals(0, admission.inFlight());
        queue.forEach(Runnable::run);
        assertEquals(0, executed.get());
        assertThrows(RejectedExecutionException.class, () -> admission.execute(() -> { }));
    }

    /** 执行器拒绝和同步任务异常都只释放一次名额。 */
    @Test void rejectedSubmissionAndTaskFailureReleaseCapacity() {
        var reject = new ProbeTaskAdmission(task -> { throw new RejectedExecutionException("test"); }, 1);
        assertThrows(RejectedExecutionException.class, () -> reject.execute(() -> { }));
        assertEquals(0, reject.inFlight());
        var direct = new ProbeTaskAdmission(Runnable::run, 1);
        assertThrows(IllegalStateException.class, () -> direct.execute(() -> { throw new IllegalStateException("test"); }));
        assertEquals(0, direct.inFlight());
        direct.execute(() -> assertEquals(1, direct.inFlight()));
        assertEquals(0, direct.inFlight());
    }

    /** 关闭发生在运行中时保持名额，直到真实执行退出。 */
    @Test void closeDoesNotReleaseRunningTaskEarly() throws Exception {
        try (var runtime = ZeroRuntimeExecutors.remoteIo("udp-admission")) {
            var entered = new CountDownLatch(1);
            var release = new CountDownLatch(1);
            var finished = new CompletableFuture<Void>();
            var admission = new ProbeTaskAdmission(task -> runtime.remoteIoExecutor().execute(() -> {
                try { task.run(); finished.complete(null); }
                catch (Throwable failure) { finished.completeExceptionally(failure); }
            }), 1);
            admission.execute(() -> {
                entered.countDown();
                try { assertTrue(release.await(3, TimeUnit.SECONDS)); }
                catch (InterruptedException ex) { Thread.currentThread().interrupt(); throw new IllegalStateException(ex); }
            });
            try {
                assertTrue(entered.await(3, TimeUnit.SECONDS));
                admission.close(); assertEquals(1, admission.inFlight());
            } finally { release.countDown(); }
            finished.get(3, TimeUnit.SECONDS); assertEquals(0, admission.inFlight());
        }
    }
}
