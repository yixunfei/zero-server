package group.zn.zero.ownership.rpc;

import group.zn.zero.core.error.ErrorCode;
import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ownership.FencedStateStore;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.OwnershipStore;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.StateCommitRequest;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.RpcWorkScope;
import group.zn.zero.rpc.spi.RpcHandler;
import java.time.Instant;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.function.Predicate;
import java.util.function.LongSupplier;

/** 接收 fence 与提交 fence 的独立职责桥接；成功回包只在持久提交完成后产生。 @author zn */
public final class OwnerRpcReceiver implements RpcHandler {
    /** 本进程及允许资源的身份边界。 */
    private final ProcessIncarnation process;
    /** 原型明确开放的资源，防止共享进程误写其他 generation。 */
    private final OwnershipResource resource;
    /** 本实例独占 topic。 */
    private final String topic;
    /** 权威租约端口。 */
    private final OwnershipStore ownership;
    /** 必须与 ownership 共用权威原子提交边界。 */
    private final FencedStateStore<String> states;
    /** 在调用入口同步校验已经由 transport 验证的可信身份。 */
    private final Predicate<RpcRequest> authorized;
    /** 受管有界执行域。 */
    private final RpcWorkScope work;

    /**
     * 创建无后台资源的接收器，资源未接入租约仍不能提交；构造不执行 IO。
     * @param process 本进程启动 incarnation；不可空。
     * @param resource 本实例服务的精确资源；不可空。
     * @param topic 独占 request topic；不可空白。
     * @param ownership 权威租约；必须与 states 匹配。
     * @param states 原子 fencing 状态存储；不可空。
     * @param authorized 同步身份/权限检查；不能阻塞。
     * @param executor 非内联受管 IO 执行器；借用，不负责关闭。
     * @param maximum 正在途预算；满时明确拒绝，不排无界队列。
     */
    public OwnerRpcReceiver(final ProcessIncarnation process, final OwnershipResource resource, final String topic,
            final OwnershipStore ownership, final FencedStateStore<String> states,
            final Predicate<RpcRequest> authorized, final Executor executor, final int maximum) {
        this.process = Objects.requireNonNull(process);
        this.resource = Objects.requireNonNull(resource);
        this.topic = OwnedStateCommand.text(topic, 249);
        this.ownership = Objects.requireNonNull(ownership);
        this.states = Objects.requireNonNull(states);
        this.authorized = Objects.requireNonNull(authorized);
        work = new RpcWorkScope(executor, maximum, OwnershipErrorCode.CLOSED, OwnershipErrorCode.OVERLOADED);
    }

    /**
     * 验证可信入口后异步核验 lease 并提交；线程安全，不在入口线程访问存储。
     * @param request RPC 命令；不可空。
     * @return 只读回执阶段；超时/取消副本不能撤回已执行提交。
     */
    @Override public CompletionStage<RpcResponse> handle(final RpcRequest request) {
        return handle(request, () -> Long.MAX_VALUE);
    }

    /**
     * 保留可信接收门的单调剩余预算，排队与存储提交前均检查，不重新计时。
     * @param request 已认证的完整请求，不可空。
     * @param remainingNanos 原接收门的线程安全剩余预算；零或负数已到期，不可空。
     * @return 实际提交阶段；取消观察不能撤回提交或提前释放容量。
     */
    public CompletionStage<RpcResponse> handle(final RpcRequest request, final LongSupplier remainingNanos) {
        Objects.requireNonNull(request);
        Objects.requireNonNull(remainingNanos);
        if (work.stopped()) return CompletableFuture.completedStage(rejected(request, OwnershipErrorCode.CLOSED));
        if (!authorized.test(request) || request.mode() != RpcMode.REQUEST_RESPONSE
                || !OwnerRpcRouteResolver.SERVICE.equals(request.serviceName())
                || !OwnerRpcRouteResolver.METHOD.equals(request.methodName()) || !topic.equals(request.topic())
                || request.replyTopic().isBlank() || request.payload().length > OwnerRpcCodec.MAX_BYTES) {
            return CompletableFuture.completedStage(rejected(request, OwnershipErrorCode.INVALID_REQUEST));
        }
        return work.submit(() -> CompletableFuture.completedStage(commit(request, remainingNanos)))
                .handle((response, failure) -> failure == null ? response : failure(request, failure));
    }

    private RpcResponse commit(final RpcRequest request, final LongSupplier remainingNanos) {
        requireTime(request, remainingNanos);
        if (!authorized.test(request)) throw ZeroException.of(OwnershipErrorCode.INVALID_REQUEST);
        var envelope = OwnerRpcCodec.decode(request.payload());
        if (!resource.equals(envelope.command().resource()) || !process.equals(envelope.lease().owner())) {
            throw ZeroException.of(OwnershipErrorCode.WRONG_OWNER);
        }
        ownership.assertCurrent(envelope.lease());
        requireTime(request, remainingNanos);
        if (!authorized.test(request)) throw ZeroException.of(OwnershipErrorCode.INVALID_REQUEST);
        var command = envelope.command();
        var result = states.commit(new StateCommitRequest<>(command.resource(), envelope.lease(),
                command.expectedVersion(), command.requestId(), command.value()));
        return new RpcResponse(request.correlationId(), request.traceId(), SystemErrorCode.OK,
                OwnerRpcCodec.encodeResult(result));
    }

    private static void requireTime(final RpcRequest request, final LongSupplier remainingNanos) {
        if (remainingNanos.getAsLong() <= 0 || !request.timeoutAt().isAfter(Instant.now())) {
            throw ZeroException.of(group.zn.zero.rpc.error.RpcErrorCode.REQUEST_TIMEOUT);
        }
    }

    private static RpcResponse failure(final RpcRequest request, final Throwable failure) {
        Throwable cause = failure;
        while (cause instanceof CompletionException && cause.getCause() != null) cause = cause.getCause();
        if (cause instanceof OwnershipException owned) return rejected(request, owned.errorCode());
        if (cause instanceof ZeroException zero) return rejected(request, zero.errorCode());
        // 未知实现故障交回传输的统一异常处理，不吞掉根因或伪装成业务拒绝。
        throw new CompletionException(cause);
    }

    private static RpcResponse rejected(final RpcRequest request, final ErrorCode error) {
        return new RpcResponse(request.correlationId(), request.traceId(), error, new byte[0]);
    }

    /** 停止新准入并返回真实在途排空屏障；非阻塞、幂等，不释放借用资源或租约。 */
    public CompletionStage<Void> stop() { return work.stop(); }
}
