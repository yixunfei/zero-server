package group.zn.zero.rpc.security;

import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.spi.RpcHandler;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityMetadataVerifier;
import java.time.Duration;
import java.time.Instant;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.LongSupplier;
import java.util.function.Supplier;

/**
 * 一个服务共享的可信委托准入门：验签、排队和实际工作共用有限名额。
 * 不创建线程、注册路由或拥有业务资源；组合根先停止/排空，再注销路由及关闭借用的执行器。
 * 不实现幂等或防重放，传输重投仍须服从显式的操作语义。
 * @author zn
 */
public final class RpcRequestGate {
    /** 固定链路边界；响应主题必须以此前缀加32位小写十六进制实例标识组成。 */
    public record Route(String service, String method, String topic, String group,
            String replyPrefix, String permission) {
        /** 全部字段须显式、有界；空路由不能回退到传输默认值。 */
        public Route {
            for (String value : java.util.List.of(service, method, topic, group, replyPrefix, permission)) {
                if (value.isBlank() || value.length() > 256) throw new IllegalArgumentException("invalid RPC gate route");
            }
        }
        private boolean accepts(final RpcRequest request) {
            String reply = request.replyTopic();
            if (!service.equals(request.serviceName()) || !method.equals(request.methodName())
                    || !topic.equals(request.topic()) || !group.equals(request.group())
                    || request.mode() != RpcMode.REQUEST_RESPONSE || !reply.startsWith(replyPrefix)
                    || reply.length() != replyPrefix.length() + 32) return false;
            for (int i = replyPrefix.length(); i < reply.length(); i++) {
                char ch = reply.charAt(i);
                if (!(ch >= '0' && ch <= '9' || ch >= 'a' && ch <= 'f')) return false;
            }
            return true;
        }
    }

    /** 显式传递身份和原剩余预算，跨异步续段不读取ThreadLocal。 */
    @FunctionalInterface
    public interface Handler {
        /** 返回实际工作完成阶段；不能为空，不用观察超时/取消的替身表示实际工作已结束。 */
        CompletionStage<RpcResponse> handle(RpcRequest request, SecurityContext identity, LongSupplier remainingNanos);
    }

    private final int capacity;
    private final int payloadBytes;
    private final Set<String> subjects;
    private final SecurityMetadataVerifier verifier;
    private final Executor executor;
    private final Supplier<Instant> clock;
    private final LongSupplier ticker;
    private final CompletableFuture<Void> drained = new CompletableFuture<>();
    private boolean stopped;
    private int active;

    /**
     * 纯装配，不取得资源；同一服务的多个protect结果共用本实例预算。
     * @param capacity 验签/排队/实际工作总名额，1..65536。
     * @param payloadBytes 请求和响应各自最大字节数，1..1048576。
     * @param subjects 允许的可信主体，非空有限集合；取得不可变副本。
     * @param verifier 部署签名验证器，快速返回阶段；借用、不关闭。
     * @param executor 受管业务执行器，借用、不关闭；应有界或同步拒绝。
     */
    public RpcRequestGate(final int capacity, final int payloadBytes, final Set<String> subjects,
            final SecurityMetadataVerifier verifier, final Executor executor) {
        this(capacity, payloadBytes, subjects, verifier, executor, Instant::now, System::nanoTime);
    }

    /** 包内时钟用于验证排队/异步验签期间的墙钟回拨，不提供运行时绕过入口。 */
    RpcRequestGate(final int capacity, final int payloadBytes, final Set<String> subjects,
            final SecurityMetadataVerifier verifier, final Executor executor,
            final Supplier<Instant> clock, final LongSupplier ticker) {
        if (capacity < 1 || capacity > 65536 || payloadBytes < 1 || payloadBytes > 1048576
                || subjects.isEmpty() || subjects.size() > 10000) throw new IllegalArgumentException("invalid RPC gate budget");
        this.capacity = capacity;
        this.payloadBytes = payloadBytes;
        this.subjects = Set.copyOf(subjects);
        for (String subject : this.subjects) {
            if (subject.isBlank() || subject.length() > 256) throw new IllegalArgumentException("invalid RPC gate subject");
        }
        this.verifier = Objects.requireNonNull(verifier, "verifier");
        this.executor = Objects.requireNonNull(executor, "executor");
        this.clock = Objects.requireNonNull(clock, "clock");
        this.ticker = Objects.requireNonNull(ticker, "ticker");
    }

    /**
     * 包装一个固定路由，交给既有registerScoped；不自动注册或启动监听。
     * @param route 已审查链路，不能为空。
     * @param handler 借用实际业务，须线程安全且快速返回；业务授权仍由业务入口负责。
     * @return 线程安全handler；独立观察阶段的取消不归还实际名额。
     */
    public RpcHandler protect(final Route route, final Handler handler) {
        Objects.requireNonNull(route, "route"); Objects.requireNonNull(handler, "handler");
        return request -> accept(Objects.requireNonNull(request, "request"), route, handler);
    }

    private CompletionStage<RpcResponse> accept(final RpcRequest request, final Route route, final Handler handler) {
        long start = ticker.getAsLong();
        final long budget;
        try { budget = Duration.between(clock.get(), request.timeoutAt()).toNanos(); }
        catch (ArithmeticException invalid) { return rejected(request, RpcErrorCode.INVALID_REQUEST); }
        if (budget <= 0) return rejected(request, RpcErrorCode.REQUEST_TIMEOUT);
        if (!route.accepts(request) || request.payload().length > payloadBytes) return rejected(request, RpcErrorCode.INVALID_REQUEST);
        synchronized (this) {
            if (stopped || active >= capacity) return rejected(request, RpcErrorCode.TRANSPORT_UNAVAILABLE);
            active++;
        }
        var call = new Call(request, start, budget);
        try {
            RpcRequestAssertion.verify(request, verifier, clock, ticker).whenComplete((identity, failure) -> {
                if (call.remaining() == 0) {
                    call.finish(error(request, RpcErrorCode.REQUEST_TIMEOUT));
                } else if (failure != null || identity == null || !subjects.contains(identity.subject()) || !identity.allows(route.permission())) {
                    call.finish(error(request, RpcErrorCode.INVALID_REQUEST));
                } else {
                    try { executor.execute(() -> execute(call, identity, handler)); }
                    catch (RuntimeException | Error rejected) { call.finish(error(request, RpcErrorCode.TRANSPORT_UNAVAILABLE)); }
                }
            });
        } catch (RuntimeException | Error failure) { call.finish(error(request, RpcErrorCode.INVALID_REQUEST)); }
        return call.result.minimalCompletionStage();
    }

    private void execute(final Call call, final SecurityContext identity, final Handler handler) {
        if (!mayStart()) { call.finish(error(call.request, RpcErrorCode.TRANSPORT_UNAVAILABLE)); return; }
        if (call.remaining() == 0 || identity.expired(clock.get())) {
            call.finish(error(call.request, RpcErrorCode.REQUEST_TIMEOUT)); return;
        }
        try {
            Objects.requireNonNull(handler.handle(call.request, identity, call::remaining), "actual RPC work")
                    .whenComplete((response, failure) -> {
                        if (failure != null || response == null) call.finish(error(call.request, RpcErrorCode.HANDLER_FAILED));
                        else if (call.remaining() == 0) call.finish(error(call.request, RpcErrorCode.REQUEST_TIMEOUT));
                        else if (!call.request.correlationId().equals(response.correlationId())
                                || !call.request.traceId().equals(response.traceId()) || response.payload().length > payloadBytes) {
                            call.finish(error(call.request, RpcErrorCode.HANDLER_FAILED));
                        } else call.finish(response);
                    });
        } catch (RuntimeException | Error failure) { call.finish(error(call.request, RpcErrorCode.HANDLER_FAILED)); }
    }

    /** 与stop互斥的开始判定；已获准开始的业务由实际阶段持有名额。 */
    private synchronized boolean mayStart() { return !stopped; }

    private static RpcResponse error(final RpcRequest request, final RpcErrorCode code) {
        return new RpcResponse(request.correlationId(), request.traceId(), code,
                "RPC request rejected or outcome unknown; inspect operation result before recovery", new byte[0]);
    }
    private static CompletionStage<RpcResponse> rejected(final RpcRequest request, final RpcErrorCode code) {
        return CompletableFuture.completedFuture(error(request, code)).minimalCompletionStage();
    }

    /** 停止准入；已排队的工作不再调用业务，已执行的阶段须实际完成才排空。线程安全、幂等。 */
    public void stop() {
        boolean done;
        synchronized (this) { stopped = true; done = active == 0; }
        if (done) drained.complete(null);
    }
    /** @return 只读排空信号，不等待/取消实际工作；观察者取消不修改内部信号。 */
    public CompletionStage<Void> drained() { return drained.minimalCompletionStage(); }
    /** @return 验签、排队和实际工作共用的占用数，线程安全，无IO。 */
    public synchronized int inFlight() { return active; }

    /** 单请求实际所有权；完成路径可能由验证器、执行器或业务线程进入。 */
    private final class Call {
        private final RpcRequest request;
        private final long start;
        private final long budget;
        private final AtomicBoolean finished = new AtomicBoolean();
        private final CompletableFuture<RpcResponse> result = new CompletableFuture<>();
        Call(final RpcRequest request, final long start, final long budget) {
            this.request = request; this.start = start; this.budget = budget;
        }
        long remaining() {
            if (!request.timeoutAt().isAfter(clock.get())) return 0;
            return Math.max(0, budget - (ticker.getAsLong() - start));
        }
        void finish(final RpcResponse response) {
            if (!finished.compareAndSet(false, true)) return;
            boolean done;
            synchronized (RpcRequestGate.this) { active--; done = stopped && active == 0; }
            if (done) drained.complete(null);
            result.complete(response);
        }
    }
}
