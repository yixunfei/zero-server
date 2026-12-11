package group.zn.zero.event.handler;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.event.ZeroEvent;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Predicate;

/**
 * 显式重试单个处理器，最多 16 次；默认总线不重试业务异常。
 * 首次尝试在调用线程同步启动，后续重试使用调用方受管执行器；调用方必须保证处理器副作用幂等。
 * 策略在失败完成线程同步判定，必须短时、非阻塞；成功或终止失败不访问执行器。
 * 不创建线程或阻塞等待；重试全部失败后由总线统一记死信。
 * @author zn
 */
public final class RetryingEventHandler implements EventHandler {
    /** 被装饰的业务处理器。 */
    private final EventHandler delegate;
    /** 包含首次调用的尝试次数。 */
    private final int attempts;
    /** 显式可重试故障策略。 */
    private final Predicate<Throwable> retryable;
    /** 生命周期由调用方管理的执行器。 */
    private final Executor executor;

    /** 创建有界重试，不启动业务或资源。
     * @param delegate 业务处理器；副作用须由调用方保证幂等。
     * @param attempts 包含首次调用的总预算，1 至 16。
     * @param retryable 失败完成路径上的短时非阻塞策略；须线程安全，不保证固定线程。
     * @param executor 调用方受管重试执行器，必须执行或明确拒绝，不得在 IO 线程内联业务。
     * @throws NullPointerException 必需参数为空。
     * @throws IllegalArgumentException 尝试预算越界。 */
    public RetryingEventHandler(final EventHandler delegate, final int attempts,
            final Predicate<Throwable> retryable, final Executor executor) {
        if (attempts < 1 || attempts > 16) throw new IllegalArgumentException("attempts must be between 1 and 16");
        this.delegate = Objects.requireNonNull(delegate, "delegate");
        this.attempts = attempts;
        this.retryable = Objects.requireNonNull(retryable, "retryable");
        this.executor = Objects.requireNonNull(executor, "executor");
    }

    /** 按序尝试同一事件，成功立即结束；不修改事件或外部完成信号。
     * @param event 非空业务事件。
     * @return 本次调用私有的只读完成信号；线程安全，副本取消不取消业务或承诺副作用回滚。
     * @throws NullPointerException 事件为空；业务及控制故障通过返回信号报告。
     * 调用安全性还取决于 delegate 和策略；首次调用在当前线程开始。 */
    @Override public CompletionStage<Void> handle(final ZeroEvent event) {
        Invocation invocation = new Invocation(Objects.requireNonNull(event, "event"));
        invocation.runAttempt(1, null);
        return invocation.result.minimalCompletionStage();
    }

    /** 单次调用的私有推进状态；每个尝试只有一个完成者，最多递进 16 次。 @author zn */
    private final class Invocation {
        /** 本次只读事件引用。 */
        private final ZeroEvent event;
        /** 不向外暴露可写实例；各阶段只完成一次。 */
        private final CompletableFuture<Void> result = new CompletableFuture<>();

        private Invocation(final ZeroEvent event) { this.event = event; }

        private void runAttempt(final int number, final Throwable previous) {
            if (result.isDone()) return;
            CompletionStage<Void> stage;
            try { stage = delegate.handle(event); }
            catch (RuntimeException | Error failure) {
                completed(number, failure);
                return;
            }
            if (stage == null) {
                controlFailure("event handler returned no completion signal",
                        new NullPointerException("handler stage"), previous);
                return;
            }
            AtomicBoolean claimed = new AtomicBoolean();
            try {
                stage.whenComplete((ignored, failure) -> {
                    if (claimed.compareAndSet(false, true)) completed(number, failure);
                });
            } catch (RuntimeException | Error failure) {
                // 回调先完成后注册再抛错时，以已取得的完成为准；迟到回调不能二次推进。
                if (claimed.compareAndSet(false, true)) {
                    controlFailure("event completion registration failed", failure, previous);
                }
            }
        }

        private void completed(final int number, final Throwable failure) {
            if (failure == null) {
                result.complete(null);
                return;
            }
            Throwable cause = unwrap(failure);
            if (number >= attempts || cause instanceof Error) {
                result.completeExceptionally(cause);
                return;
            }
            final boolean retry;
            try { retry = retryable.test(cause); }
            catch (RuntimeException | Error policyFailure) {
                controlFailure("event retry policy failed", policyFailure, cause);
                return;
            }
            if (!retry) {
                result.completeExceptionally(cause);
                return;
            }
            submitNext(number + 1, cause);
        }

        private void submitNext(final int number, final Throwable previous) {
            AtomicBoolean claimed = new AtomicBoolean();
            try {
                executor.execute(() -> {
                    if (claimed.compareAndSet(false, true)) runAttempt(number, previous);
                });
            } catch (RuntimeException | Error failure) {
                // 明确拒绝先取得所有权时，迟到的任务不能再执行有副作用的业务。
                if (claimed.compareAndSet(false, true)) {
                    controlFailure("event retry dispatch failed", failure, previous);
                }
            }
        }

        private void controlFailure(final String message, final Throwable cause, final Throwable previous) {
            ZeroException failure = ZeroException.of(SystemErrorCode.SYSTEM_ERROR, message, cause);
            if (previous != null && previous != cause) failure.addSuppressed(previous);
            result.completeExceptionally(failure);
        }
    }

    private Throwable unwrap(final Throwable failure) {
        Throwable current = failure;
        while (current instanceof CompletionException && current.getCause() != null) current = current.getCause();
        return current;
    }
}
