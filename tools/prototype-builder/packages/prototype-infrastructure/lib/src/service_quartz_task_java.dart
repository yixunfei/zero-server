const serviceQuartzTaskJava = r'''package group.zn.zero.prototype;

import java.util.List;
import java.util.Objects;
import java.util.Properties;
import java.util.TimeZone;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Supplier;
import org.quartz.CronScheduleBuilder;
import org.quartz.Job;
import org.quartz.JobBuilder;
import org.quartz.JobExecutionContext;
import org.quartz.Scheduler;
import org.quartz.SchedulerException;
import org.quartz.TriggerBuilder;
import org.quartz.impl.StdSchedulerFactory;

/** Quartz 只触发日历时间，实际用户动作在职责受管执行域运行。 @author zn */
final class ServiceQuartzTask {
    private static final String DISPATCH = "dispatch";
    private final String id;
    private final CronScheduleBuilder cron;
    private final Executor executor;
    private final AtomicBoolean ready;
    private final Supplier<? extends CompletionStage<?>> action;
    private final AtomicLong failures = new AtomicLong();
    private Scheduler scheduler;
    private boolean sealed;
    private CompletableFuture<Void> active = CompletableFuture.completedFuture(null);
    private CompletionStage<Void> draining;

    ServiceQuartzTask(final String id, final CronScheduleBuilder cron, final Executor executor,
            final AtomicBoolean ready, final Supplier<? extends CompletionStage<?>> action) {
        this.id = id;
        this.cron = cron;
        this.executor = executor;
        this.ready = ready;
        this.action = action;
    }

    static CronScheduleBuilder schedule(final int hour, final int minute, final int second) {
        if (hour == -1 && minute == -1 && second == -1) {
            throw new IllegalArgumentException("Quartz UTC schedule requires a fixed time field");
        }
        var fields = List.of(second, minute, hour).stream()
                .map(value -> value == -1 ? "*" : value.toString()).toList();
        return CronScheduleBuilder.cronSchedule(String.join(" ", fields) + " * * ?")
                .inTimeZone(TimeZone.getTimeZone("UTC")).withMisfireHandlingInstructionDoNothing();
    }

    void start() {
        var options = new Properties();
        options.setProperty("org.quartz.scheduler.instanceName", "zero-quartz-" + UUID.randomUUID());
        options.setProperty("org.quartz.threadPool.class", "org.quartz.simpl.SimpleThreadPool");
        options.setProperty("org.quartz.threadPool.threadCount", "1");
        options.setProperty("org.quartz.jobStore.class", "org.quartz.simpl.RAMJobStore");
        options.setProperty("org.quartz.jobStore.misfireThreshold", "1000");
        try {
            scheduler = new StdSchedulerFactory(options).getScheduler();
            scheduler.getContext().put(DISPATCH, this);
            scheduler.scheduleJob(JobBuilder.newJob(Dispatch.class).build(),
                    TriggerBuilder.newTrigger().withSchedule(cron).build());
            scheduler.start();
        } catch (SchedulerException failure) {
            throw new IllegalStateException("Quartz startup failed for " + id, failure);
        }
    }

    long failureCount() { return failures.get(); }

    void tick() {
        final CompletableFuture<Void> stage;
        synchronized (this) {
            if (sealed || !ready.get() || !active.isDone()) return;
            stage = new CompletableFuture<>();
            active = stage;
        }
        try {
            executor.execute(() -> invoke(stage));
        } catch (RuntimeException | Error failure) {
            finish(stage, failure);
        }
    }

    private void invoke(final CompletableFuture<Void> stage) {
        try {
            Objects.requireNonNull(action.get(), "Quartz action stage")
                    .whenComplete((ignored, failure) -> finish(stage, failure));
        } catch (RuntimeException | Error failure) {
            finish(stage, failure);
        }
    }

    private void finish(final CompletableFuture<Void> stage, final Throwable failure) {
        if (failure != null) failures.incrementAndGet();
        stage.complete(null);
    }

    synchronized CompletionStage<Void> quiesce() {
        if (draining != null) return draining;
        sealed = true;
        var selected = scheduler;
        if (selected == null) {
            draining = active.minimalCompletionStage();
            return draining;
        }
        // Stop Quartz workers without waiting for the user's asynchronous stage on a scheduler thread.
        draining = CompletableFuture.runAsync(() -> {
            try { selected.shutdown(true); }
            catch (SchedulerException failure) {
                throw new IllegalStateException("Quartz shutdown failed for " + id, failure);
            }
        }, work -> Thread.ofVirtual().name("quartz-" + id + "-stop").start(work))
                .thenCombine(active, (stopped, drained) -> (Void) null).minimalCompletionStage();
        return draining;
    }

    /** Quartz creates this job for each firing. The instance scheduler supplies its owner. */
    public static final class Dispatch implements Job {
        @Override public void execute(final JobExecutionContext context) throws org.quartz.JobExecutionException {
            try {
                ((ServiceQuartzTask) context.getScheduler().getContext().get(DISPATCH)).tick();
            } catch (SchedulerException failure) {
                throw new org.quartz.JobExecutionException(failure);
            }
        }
    }
}
''';
