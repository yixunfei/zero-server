package group.zn.zero.rpc.query;

import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.spi.RpcHandler;
import group.zn.zero.security.SecurityContextBridge;
import java.time.Instant;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.atomic.AtomicBoolean;

/** 已验身份之后的路由、权限、载荷和在途准入；不改变通用 RPC SPI。 @author zn */
final class QueryGuard {
    /** 本 profile 唯一权限。 */
    static final String PERMISSION = "prototype.query#1";
    /** 受控响应 topic 前缀。 */
    private final java.util.regex.Pattern replyPattern;
    /** 只接受显式 caller 主体。 */
    private final String subject;
    /** 真实业务未结束前占用的实例预算。 */
    private final int maxInflight;
    /** 业务在途预算。 */
    private int inFlight;
    /** 排空时禁止新准入。 */
    private boolean accepting = true;
    /** 停止且已准入业务实际完成；观察者取消不能影响它。 */
    private final CompletableFuture<Void> drained = new CompletableFuture<>();

    QueryGuard(final String namespace, final String subject) {
        this(namespace, subject, QueryRuntimeOptions.defaults().maxInflight());
    }

    QueryGuard(final String namespace, final String subject, final int maxInflight) {
        if (maxInflight < 1 || maxInflight > 65_536) throw QuerySettings.invalid();
        this.maxInflight = maxInflight;
        this.replyPattern = java.util.regex.Pattern.compile(
                java.util.regex.Pattern.quote(namespace + ".reply.caller.") + "[a-f0-9]{32}");
        this.subject = subject;
    }

    /** 包装已绑定 handler；同步验证身份，不将 ThreadLocal 延后读取。 */
    RpcHandler protect(final RpcHandler delegate) {
        return request -> invoke(request, delegate);
    }

    private CompletionStage<RpcResponse> invoke(final RpcRequest request, final RpcHandler delegate) {
        var context = SecurityContextBridge.current().orElse(null);
        if (context == null || !context.subject().equals(subject) || !context.allows(PERMISSION)
                || context.expired(Instant.now()) || !request.serviceName().equals("prototype.query:v1")
                || !request.methodName().equals("1") || request.mode() != RpcMode.REQUEST_RESPONSE
                || !replyPattern.matcher(request.replyTopic()).matches()
                || request.payload().length > QueryText.MAX_BYTES + 16) {
            return rejected(request, RpcErrorCode.INVALID_REQUEST);
        }
        synchronized (this) {
            if (!accepting || inFlight >= maxInflight) return rejected(request, RpcErrorCode.TRANSPORT_UNAVAILABLE);
            inFlight++;
        }
        var result = new CompletableFuture<RpcResponse>();
        var finished = new AtomicBoolean();
        try {
            java.util.Objects.requireNonNull(delegate.handle(request), "handlerStage").whenComplete((response, failure) -> {
                release(finished);
                if (failure != null) result.completeExceptionally(failure);
                else if (response == null) result.completeExceptionally(QuerySettings.invalid());
                else result.complete(response);
            });
        } catch (RuntimeException | Error failure) {
            release(finished);
            throw failure;
        }
        return result;
    }

    private void release(final AtomicBoolean finished) {
        if (!finished.compareAndSet(false, true)) return;
        boolean done;
        synchronized (this) { inFlight--; done = !accepting && inFlight == 0; }
        if (done) drained.complete(null);
    }

    private CompletionStage<RpcResponse> rejected(final RpcRequest request, final RpcErrorCode code) {
        return CompletableFuture.completedFuture(new RpcResponse(request.correlationId(), request.traceId(),
                code, "query rejected", new byte[0]));
    }

    /** 停止新请求；已执行只读请求允许完成。 */
    void stop() {
        boolean done;
        synchronized (this) { accepting = false; done = inFlight == 0; }
        if (done) drained.complete(null);
    }

    /** @return 独立排空信号；取消不取消真实业务或内部排空。 */
    CompletionStage<Void> drained() { return drained.copy(); }

    /** @return 真实业务在途数量，无 IO，线程安全。 */
    synchronized int inFlight() { return inFlight; }
}
