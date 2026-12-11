package group.zn.zero.rpc.client;

import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.common.RpcAttemptSummary;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.time.Duration;
import java.time.Instant;
import java.util.HashSet;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.ScheduledThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.function.Function;

/**
 * RPC 客户端的有限重试 owner。只由组合根装配，代理负责幂等/请求响应准入。
 * 借用的 IO 执行器必须快速接受任务，计时器须开启 removeOnCancel；二者均不由本类关闭。
 * 每个名额含整个逻辑调用及尚未返回的提交动作；取消不伪装远端业务已停止。
 * @author zn
 */
public final class RpcRetryExecutor implements AutoCloseable {
    /** 不可变运行预算和借用资源。 */
    private final RpcRetryPolicy policy;
    private final int maxInflight;
    private final Executor executor;
    private final ScheduledExecutorService scheduler;
    /** 由本 owner 监视器保护，不在持锁期间调用 Call。 */
    private final Set<Call<?>> calls = new HashSet<>();
    private boolean closed;

    /**
     * 创建无自有线程的 owner；最多 maxInflight 个逻辑调用、每调用两个计时任务。
     * @param policy 显式选择的安全重试预算。
     * @param maxInflight 逻辑调用上限，1..65536，等待退避也占名额。
     * @param executor 受管非阻塞提交的 IO 执行器。
     * @param scheduler 开启取消即移除的受管计时器。
     */
    public RpcRetryExecutor(final RpcRetryPolicy policy, final int maxInflight, final Executor executor,
            final ScheduledExecutorService scheduler) {
        this.policy = Objects.requireNonNull(policy, "policy");
        this.executor = Objects.requireNonNull(executor, "executor");
        this.scheduler = Objects.requireNonNull(scheduler, "scheduler");
        if (maxInflight < 1 || maxInflight > 65_536
                || !(scheduler instanceof ScheduledThreadPoolExecutor timer) || !timer.getRemoveOnCancelPolicy()) {
            throw new IllegalArgumentException("invalid rpc retry resources");
        }
        this.maxInflight = maxInflight;
    }

    /** 只供已核验方法语义的客户端代理使用；所有尝试共享入口时刻的总期限。 */
    <T> CompletionStage<RpcResult<T>> execute(final RpcRequest context, final long startedAt,
            final long timeoutMillis, final Function<Instant, CompletionStage<RpcResult<T>>> attempt) {
        return start(context, startedAt, TimeUnit.MILLISECONDS.toNanos(timeoutMillis), attempt, false);
    }

    /**
     * 供明确校验过只读语义的组合根使用。每次尝试必须使用给定截止时间并保留原调用身份。
     * 观察取消不影响实际工作。期限或关闭结束本地等待后，仍等待已进入的提交动作返回，
     * 使上层可以安全保留实际工作名额。不会等待远端业务终止。
     * @param context 原请求上下文，必须为请求响应。
     * @param remainingNanos 原逻辑调用的剩余预算，不大于300秒。
     * @param attempt 提交一次实际尝试并返回运输观察阶段。
     * @param <T> 业务响应类型。
     * @return 只读完成阶段，线程安全。
     */
    public <T> CompletionStage<RpcResult<T>> executeReadOnly(final RpcRequest context, final long remainingNanos,
            final Function<Instant, CompletionStage<RpcResult<T>>> attempt) {
        if (Objects.requireNonNull(context, "context").mode() != RpcMode.REQUEST_RESPONSE
                || remainingNanos <= 0 || remainingNanos > TimeUnit.SECONDS.toNanos(300)) {
            throw new IllegalArgumentException("invalid read retry request budget");
        }
        long startedAt = System.nanoTime();
        long untilRequestDeadline = TimeUnit.NANOSECONDS.convert(Duration.between(Instant.now(), context.timeoutAt()));
        return start(context, startedAt, Math.min(remainingNanos, Math.max(0L, untilRequestDeadline)),
                Objects.requireNonNull(attempt, "attempt"), true);
    }

    private <T> CompletionStage<RpcResult<T>> start(final RpcRequest context, final long startedAt,
            final long timeoutNanos, final Function<Instant, CompletionStage<RpcResult<T>>> attempt,
            final boolean waitForSubmission) {
        Call<T> call = new Call<>(context, startedAt, timeoutNanos, attempt, waitForSubmission);
        synchronized (this) {
            if (closed || calls.size() >= maxInflight) {
                return CompletableFuture.completedFuture(call.failure(RpcErrorCode.TRANSPORT_UNAVAILABLE,
                        closed ? "rpc retry owner closed; request not sent" : "rpc logical call budget exhausted; request not sent"));
            }
            calls.add(call);
        }
        call.start();
        return call.stage();
    }

    /** @return 包括退避和未返回提交动作的占用数，线程安全。 */
    public synchronized int inFlight() { return calls.size(); }

    private synchronized void release(final Call<?> call) { calls.remove(call); }

    /** 停止准入、取消本 owner 的计时与观察；不关闭借用资源，不承诺中止远端执行。可重复调用。 */
    @Override public void close() {
        Call<?>[] current;
        synchronized (this) {
            closed = true;
            current = calls.toArray(Call<?>[]::new);
        }
        for (Call<?> call : current) call.stop();
    }

    /** 每个逻辑调用的串行状态；transport 提交在锁外，防止堵住总期限和取消。 */
    private final class Call<T> {
        private final RpcRequest context;
        private final long startedAt;
        private final long timeoutNanos;
        private final Function<Instant, CompletionStage<RpcResult<T>>> attempt;
        private final CompletableFuture<RpcResult<T>> result = new CompletableFuture<>();
        private final CompletableFuture<Void> submissionFinished;
        private ScheduledFuture<?> deadline;
        private ScheduledFuture<?> retry;
        private CompletableFuture<RpcResult<T>> pending;
        private boolean dispatching;
        private boolean awaiting;
        private boolean released;
        private int attempts;
        private int unknown;

        private Call(final RpcRequest context, final long startedAt, final long timeoutNanos,
                final Function<Instant, CompletionStage<RpcResult<T>>> attempt, final boolean waitForSubmission) {
            this.context = context;
            this.startedAt = startedAt;
            this.timeoutNanos = timeoutNanos;
            this.attempt = attempt;
            submissionFinished = waitForSubmission ? new CompletableFuture<>() : null;
            result.whenComplete((value, failure) -> cleanup());
        }

        private CompletionStage<RpcResult<T>> stage() {
            return submissionFinished == null ? result
                    : result.thenCombine(submissionFinished, (value, ignored) -> value).minimalCompletionStage();
        }

        private long remaining() { return timeoutNanos - (System.nanoTime() - startedAt); }

        private synchronized void start() {
            if (result.isDone()) return;
            try {
                deadline = scheduler.schedule(this::expire, Math.max(0, remaining()), TimeUnit.NANOSECONDS);
                dispatch();
            } catch (RuntimeException | Error failure) {
                finish(failure(RpcErrorCode.TRANSPORT_UNAVAILABLE, "rpc retry scheduling rejected; no automatic resend"));
            }
        }

        private synchronized void dispatch() {
            retry = null;
            if (result.isDone()) return;
            if (remaining() <= 0) { expire(); return; }
            dispatching = true;
            try { executor.execute(this::send); }
            catch (RuntimeException | Error failure) {
                dispatching = false;
                finish(failure(RpcErrorCode.TRANSPORT_UNAVAILABLE, "rpc attempt dispatch rejected; no automatic resend"));
            }
        }

        private void send() {
            Instant until;
            synchronized (this) {
                if (result.isDone() || remaining() <= 0 || !context.timeoutAt().isAfter(Instant.now())) {
                    dispatching = false;
                    if (!result.isDone()) expire();
                    cleanup();
                    return;
                }
                attempts++;
                awaiting = true;
                until = Instant.now().plusNanos(Math.min(remaining(), TimeUnit.MILLISECONDS.toNanos(policy.attemptTimeoutMillis())));
                if (until.isAfter(context.timeoutAt())) until = context.timeoutAt();
            }
            CompletableFuture<RpcResult<T>> sent = null;
            try {
                sent = Objects.requireNonNull(attempt.apply(until), "rpc attempt stage").toCompletableFuture();
                synchronized (this) {
                    pending = sent;
                    if (result.isDone()) sent.cancel(false);
                }
            } catch (RuntimeException | Error failure) {
                synchronized (this) {
                    if (!result.isDone()) finish(failure(RpcErrorCode.INVOCATION_FAILED,
                            "rpc attempt submission failed; execution outcome may be unknown"));
                }
            } finally {
                synchronized (this) { dispatching = false; if (result.isDone()) cleanup(); }
            }
            if (sent != null) sent.whenComplete(this::completed);
        }

        private synchronized void completed(final RpcResult<T> value, final Throwable failure) {
            if (result.isDone()) return;
            pending = null;
            // 调度器繁忙时，迟到响应可能先于总期限任务回调。
            if (remaining() <= 0 || !context.timeoutAt().isAfter(Instant.now())) {
                expire();
                return;
            }
            awaiting = false;
            if (failure != null || value == null) {
                unknown++;
                finish(failure(RpcErrorCode.INVOCATION_FAILED, "rpc attempt completion failed; execution outcome unknown"));
                return;
            }
            boolean transientFailure = !value.success() && (RpcErrorCode.REQUEST_TIMEOUT.code().equals(value.errorCode().code())
                    || RpcErrorCode.TRANSIENT_TRANSPORT_FAILURE.code().equals(value.errorCode().code()));
            if (transientFailure || RpcErrorCode.TRANSPORT_UNAVAILABLE.code().equals(value.errorCode().code())
                    || RpcErrorCode.CODEC_FAILED.code().equals(value.errorCode().code())
                    || RpcErrorCode.INVOCATION_FAILED.code().equals(value.errorCode().code())) unknown++;
            if (!transientFailure || attempts == policy.maxAttempts()) { finish(value); return; }
            long delay = TimeUnit.MILLISECONDS.toNanos(policy.delayMillis(attempts));
            if (remaining() <= delay) { finish(value); return; }
            try { retry = scheduler.schedule(this::dispatch, delay, TimeUnit.NANOSECONDS); }
            catch (RuntimeException | Error rejected) {
                finish(failure(RpcErrorCode.TRANSPORT_UNAVAILABLE, "rpc retry scheduling rejected; no automatic resend"));
            }
        }

        private synchronized void expire() {
            if (!result.isDone()) finish(failure(RpcErrorCode.REQUEST_TIMEOUT,
                    "rpc total deadline exceeded; previous execution outcomes may be unknown"));
        }

        private synchronized void stop() {
            if (!result.isDone()) finish(failure(RpcErrorCode.TRANSPORT_UNAVAILABLE,
                    "rpc retry owner closed; previous execution outcomes may be unknown"));
        }

        private RpcResult<T> failure(final RpcErrorCode code, final String message) {
            return RpcResult.<T>failure(code, message).withRemoteContext(context.traceId(), "", context.serviceName(), context.methodName());
        }

        private void finish(final RpcResult<T> value) {
            RpcResult<T> observed = value.withAttempts(new RpcAttemptSummary(attempts, unknown + (awaiting ? 1 : 0)));
            // 已结算调用先归还名额，完成回调可能立即发起另一调用。
            if (!dispatching && pending == null) cleanup();
            result.complete(observed);
        }

        private synchronized void cleanup() {
            if (released) return;
            if (deadline != null) deadline.cancel(false);
            if (retry != null) retry.cancel(false);
            if (pending != null && !pending.isDone()) pending.cancel(false);
            if (!dispatching) {
                released = true;
                release(this);
                if (submissionFinished != null) submissionFinished.complete(null);
            }
        }
    }
}
