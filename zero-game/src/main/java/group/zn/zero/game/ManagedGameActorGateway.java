package group.zn.zero.game;

import group.zn.zero.actor.LaneKey;
import group.zn.zero.actor.error.ActorErrorCode;
import group.zn.zero.actor.remote.ActorDispatchOptions;
import group.zn.zero.actor.remote.ActorRouteResolver;
import group.zn.zero.actor.remote.RemoteActorGateway;
import group.zn.zero.actor.scheduler.ActorScheduler;
import group.zn.zero.core.error.ErrorCode;
import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityContextBridge;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * 显式选择的受管异步 Actor 网关：准入 → IO 域解析/投递 → 真实完成 → 释放名额。
 * 不拥有执行器、发现或传输资源；线程安全，不直接修改 Actor 状态，不自动重试。
 * 并发解析不保证跨调用 FIFO；需要同 lane 请求顺序的调用方必须串行提交。
 * 传输超时从发送阶段开始，不包含排队和发现耗时；发现端须自行配置有限 IO 超时。
 * @author zn
 */
public final class ManagedGameActorGateway implements AutoCloseable {
    /** 复用原网关的消息构造、路由校验及本地/远程分发。 */
    private final GameActorGateway delegate;
    /** 组合根借用的非内联受管远程 IO 执行域。 */
    private final Executor executor;
    /** 包含排队、解析及投递等待的在途上限。 */
    private final int maxInFlight;
    /** 仅保护准入状态；外部回调不得在锁内执行。 */
    private final Object admissionLock = new Object();
    /** admissionLock 保护的在途计数。 */
    private int inFlight;
    /** admissionLock 保护的关闭标记。 */
    private boolean closed;

    /** 创建未启动资源的异步网关，不接管传入资源的生命周期。
     * @param scheduler 本地状态修改调度器。
     * @param resolver 可阻塞的路由解析器；须有自己的远程 IO 超时且可并发调用。
     * @param remoteGateway 远程投递入口；oneway 成功只代表传输接收。
     * @param options 传输阶段的预算及选项，不是端到端 deadline。
     * @param executor 受管远程 IO 域，必须执行或明确拒绝，禁止在入口线程内联执行。
     * @param maxInFlight 正在途上限；调用方取消副本不提前归还名额。
     * @throws NullPointerException 必需依赖为空。
     * @throws IllegalArgumentException 上限不是正数。 */
    public ManagedGameActorGateway(final ActorScheduler scheduler, final ActorRouteResolver resolver,
            final RemoteActorGateway remoteGateway, final ActorDispatchOptions options,
            final Executor executor, final int maxInFlight) {
        if (maxInFlight <= 0) throw new IllegalArgumentException("maxInFlight must be positive");
        this.delegate = new GameActorGateway(scheduler, resolver, remoteGateway, options);
        this.executor = Objects.requireNonNull(executor, "executor");
        this.maxInFlight = maxInFlight;
    }

    /** 捕获当前可信身份并提交异步解析；线程安全，不等待发现或业务完成。
     * @param context 显式请求上下文；traceId 来自该对象。
     * @param laneKey 目标 lane；顺序仍由调用方和实际调度器负责。
     * @param command 业务命令；调用方在完成前不得并发修改它。
     * @return 私有只读完成信号；转换副本的取消/修改不取消业务或回滚副作用。
     * @throws NullPointerException 参数为空；容量、关闭和执行故障由返回阶段报告。 */
    public CompletionStage<Void> dispatch(final GameRequestContext context, final LaneKey laneKey,
            final Object command) {
        Objects.requireNonNull(context, "context");
        Objects.requireNonNull(laneKey, "laneKey");
        Objects.requireNonNull(command, "command");
        Invocation invocation = new Invocation(context, laneKey, command, SecurityContextBridge.current().orElse(null));
        ErrorCode rejection = admit();
        if (rejection != null) {
            return CompletableFuture.failedStage(ZeroException.of(rejection, "managed actor admission rejected", null));
        }
        invocation.submit();
        return invocation.result.minimalCompletionStage();
    }

    /** 幂等停止新准入；已准入调用继续完成。不阻塞、不关闭借用资源、不撤回已发送消息。 */
    @Override public void close() {
        synchronized (admissionLock) { closed = true; }
    }

    private ErrorCode admit() {
        synchronized (admissionLock) {
            if (closed) return ActorErrorCode.SCHEDULER_CLOSED;
            if (inFlight >= maxInFlight) return ActorErrorCode.CAPACITY_EXCEEDED;
            inFlight++;
            return null;
        }
    }

    private void release() {
        synchronized (admissionLock) { inFlight--; }
    }

    /** 每次准入独立持有完成及调度令牌，避免重复回调或拒绝后的迟到任务。 @author zn */
    private final class Invocation {
        /** 显式 trace 上下文。 */
        private final GameRequestContext context;
        /** 本次目标 lane。 */
        private final LaneKey laneKey;
        /** 不复制、不修改的业务命令引用。 */
        private final Object command;
        /** 入口捕获的可信身份；空表示显式无身份作用域。 */
        private final SecurityContext identity;
        /** 执行器运行和拒绝之间的唯一所有权。 */
        private final AtomicBoolean started = new AtomicBoolean();
        /** 完成与归还名额仅允许一次。 */
        private final AtomicBoolean finished = new AtomicBoolean();
        /** 不对外暴露的可写信号。 */
        private final CompletableFuture<Void> result = new CompletableFuture<>();

        private Invocation(final GameRequestContext context, final LaneKey laneKey, final Object command,
                final SecurityContext identity) {
            this.context = context;
            this.laneKey = laneKey;
            this.command = command;
            this.identity = identity;
        }

        private void submit() {
            try {
                executor.execute(() -> {
                    if (started.compareAndSet(false, true)) run();
                });
            } catch (RuntimeException | Error failure) {
                if (started.compareAndSet(false, true)) {
                    finish(ZeroException.of(ActorErrorCode.EXECUTOR_REJECTED,
                            "managed actor executor rejected", failure));
                }
            }
        }

        private void run() {
            try {
                CompletionStage<Void> stage = identity == null
                        ? SecurityContextBridge.without(() -> delegate.dispatch(context, laneKey, command))
                        : SecurityContextBridge.with(identity, () -> delegate.dispatch(context, laneKey, command));
                if (stage == null) {
                    finish(new NullPointerException("actor dispatch completion signal"));
                    return;
                }
                stage.whenComplete((ignored, failure) -> finish(failure));
            } catch (RuntimeException | Error failure) {
                finish(failure);
            }
        }

        private void finish(final Throwable failure) {
            if (!finished.compareAndSet(false, true)) return;
            release();
            if (failure == null) {
                result.complete(null);
                return;
            }
            Throwable cause = failure;
            while (cause instanceof CompletionException && cause.getCause() != null) cause = cause.getCause();
            ErrorCode code = cause instanceof ZeroException zero ? zero.errorCode() : SystemErrorCode.SYSTEM_ERROR;
            result.completeExceptionally(ZeroException.of(code, "managed actor dispatch failed", cause));
        }
    }
}
