package group.zn.zero.runtime.bootstrap;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.core.error.ZeroException;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.Executor;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledThreadPoolExecutor;
import java.util.concurrent.ThreadFactory;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * 独立监控组合根的受管资源：单采样线程、2个HTTP线程/16排队；构造不启线程。
 * 不依赖monitor模块；仅组合根创建和关闭，业务禁止自行建池。 @author zn
 */
public final class MonitoringExecutors implements AutoCloseable {
    /** 累计await预算。 */
    private static final Duration CLOSE_BUDGET = Duration.ofSeconds(3);
    /** 取消任务立即移除的采样调度器。 */
    private final ScheduledThreadPoolExecutor scheduler;
    /** HTTP独立有界池，拒绝时不在dispatcher内联执行。 */
    private final ThreadPoolExecutor http;
    /** 幂等关闭标记，由生命周期锁保护。 */
    private boolean closed;

    /** 创建未启动的资源；线程安全，不启动任何任务。 */
    public MonitoringExecutors() {
        scheduler = new ScheduledThreadPoolExecutor(1, threads("zero-monitor-sampler"));
        scheduler.setRemoveOnCancelPolicy(true);
        scheduler.setExecuteExistingDelayedTasksAfterShutdownPolicy(false);
        scheduler.setContinueExistingPeriodicTasksAfterShutdownPolicy(false);
        http = new ThreadPoolExecutor(2, 2, 0, TimeUnit.MILLISECONDS,
                new ArrayBlockingQueue<>(16), threads("zero-monitor-http"), new ThreadPoolExecutor.AbortPolicy());
    }

    /** 返回受管单线程scheduler；非空，线程安全；调用者不得关闭或新增其他周期任务。 */
    public ScheduledExecutorService scheduler() { return scheduler; }

    /** 返回受管异步HTTP executor；非空，线程安全；超载抛RejectedExecutionException。 */
    public Executor httpExecutor() { return http; }

    /**
     * 同时关闭准入并累计最多等待3秒；未终止者请求中断且报告失败，幂等、线程安全。
     * @throws ZeroException 关闭超时/中断/执行器故障；中断标记在返回前恢复。
     * 不保证native任务可被强制终止，不能从本池工作线程调用并等待自身退出。
     */
    @Override
    public synchronized void close() {
        if (closed) { return; }
        closed = true;
        shutdown(List.of(scheduler, http), CLOSE_BUDGET);
    }

    static void shutdown(final List<ExecutorService> services, final Duration budget) {
        long start = System.nanoTime();
        ZeroException failure = null;
        boolean interrupted = false;
        for (ExecutorService service : services) {
            try { service.shutdown(); }
            catch (RuntimeException cause) { failure = closeFailure(failure, cause); }
        }
        for (ExecutorService service : services) {
            boolean terminated = false;
            try {
                long remaining = Math.max(0L, budget.toNanos() - (System.nanoTime() - start));
                terminated = service.awaitTermination(remaining, TimeUnit.NANOSECONDS);
            } catch (InterruptedException cause) {
                interrupted = true;
                failure = closeFailure(failure, cause);
            } catch (RuntimeException cause) {
                failure = closeFailure(failure, cause);
            }
            if (!terminated) {
                try { service.shutdownNow(); }
                catch (RuntimeException cause) { failure = closeFailure(failure, cause); }
                failure = closeFailure(failure, new IllegalStateException("monitor executor did not terminate"));
            }
        }
        if (interrupted) { Thread.currentThread().interrupt(); }
        if (failure != null) { throw failure; }
    }

    private static ZeroException closeFailure(final ZeroException existing, final Throwable cause) {
        if (existing == null) {
            return ZeroException.of(SystemErrorCode.SYSTEM_ERROR, "monitor executors close failed", cause);
        }
        existing.addSuppressed(cause);
        return existing;
    }

    private static ThreadFactory threads(final String prefix) {
        AtomicInteger number = new AtomicInteger();
        return task -> Thread.ofPlatform().name(prefix + "-" + number.incrementAndGet()).unstarted(task);
    }
}
