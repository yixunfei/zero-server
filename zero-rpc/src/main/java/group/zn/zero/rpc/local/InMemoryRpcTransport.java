package group.zn.zero.rpc.local;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.spi.RpcHandler;
import group.zn.zero.rpc.spi.RpcHandlerRegistry;
import group.zn.zero.rpc.spi.RpcRoute;
import group.zn.zero.rpc.spi.RpcTransport;
import java.time.Duration;
import java.time.Instant;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentMap;
import java.util.concurrent.CompletionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.function.Function;

/**
 * 本地内存 RPC 传输实现。
 *
 * <p>用于阶段 2B 的本地 smoke 和适配器验证，支持 request/response 和 oneway。
 *
 * @author zn
 */
public final class InMemoryRpcTransport implements RpcTransport, RpcHandlerRegistry, AutoCloseable {

    /**
     * 请求路由表。
     */
    private final ConcurrentMap<RpcRoute, RpcHandler> requestHandlers = new ConcurrentHashMap<>();

    /**
     * 传输可用状态。
     */
    private volatile boolean available = true;
    /** 关闭是永久状态，不能通过 available(true) 恢复。 */
    private volatile boolean closed;

    /** 禁止新请求并清理路由；已交给 handler 的阶段仍由 handler 负责完成，不伪造取消。 */
    @Override public synchronized void close() {
        closed = true;
        available = false;
        requestHandlers.clear();
    }

    /**
     * 返回提供者名称。
     *
     * @return 提供者名称；不可为空；线程安全。
     */
    @Override
    public String name() {
        return "memory";
    }

    /**
     * 处理请求并返回响应。
     *
     * @param request RPC 请求；不可为空。
     * @return 响应阶段；不可为空；线程安全。
     * @throws ZeroException 当请求超时、传输不可用或找不到处理器时抛出。
     */
    @Override
    public CompletionStage<RpcResponse> request(final RpcRequest request) {
        return dispatch(request, RpcMode.REQUEST_RESPONSE, response -> validateResponse(request, response));
    }

    /**
     * 发送单向请求。
     *
     * @param request RPC 请求；不可为空。
     * @return 发送完成信号；不可为空；线程安全。
     * @throws ZeroException 当请求超时、传输不可用或找不到处理器时抛出。
     */
    @Override
    public CompletionStage<Void> oneway(final RpcRequest request) {
        return dispatch(request, RpcMode.ONEWAY, ignored -> null);
    }

    private <T> CompletionStage<T> dispatch(final RpcRequest request, final RpcMode mode,
            final Function<RpcResponse, T> decode) {
        RpcRequest current = validate(request, mode);
        RpcHandler handler = requestHandlers.get(new RpcRoute(current.serviceName(), current.methodName()));
        if (handler == null) {
            return failedFuture(RpcErrorCode.SERVICE_NOT_FOUND,
                    "rpc handler not found: " + current.serviceName() + "#" + current.methodName());
        }
        try {
            CompletionStage<RpcResponse> stage = Objects.requireNonNull(handler.handle(current), "handlerStage");
            // 超时和取消只作用于调用方观察，不结束 handler 拥有的实际业务。
            CompletableFuture<RpcResponse> observation = stage.toCompletableFuture().copy();
            long remaining = TimeUnit.NANOSECONDS.convert(Duration.between(Instant.now(), current.timeoutAt()));
            observation.orTimeout(Math.max(0L, remaining), TimeUnit.NANOSECONDS);
            CompletableFuture<T> result = observation.handle((response, failure) -> {
                if (failure instanceof TimeoutException || !current.timeoutAt().isAfter(Instant.now())) {
                    throw ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT, "rpc response deadline exceeded", null);
                }
                if (failure instanceof CompletionException completion) throw completion;
                if (failure != null) throw new CompletionException(failure);
                return decode.apply(response);
            });
            result.whenComplete((value, failure) -> {
                if (result.isCancelled()) observation.cancel(false);
            });
            return result;
        } catch (RuntimeException ex) {
            return failedFuture(RpcErrorCode.HANDLER_FAILED, ex.getMessage(), ex);
        }
    }

    /**
     * 注册请求处理器。
     *
     * @param serviceName 服务名；不可为空。
     * @param methodName 方法名；不可为空。
     * @param handler 处理器；不可为空。
     */
    public synchronized void register(final String serviceName, final String methodName, final RpcHandler handler) {
        if (closed) throw ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE);
        requestHandlers.put(new RpcRoute(serviceName, methodName), Objects.requireNonNull(handler, "handler"));
    }

    /**
     * 清除请求处理器。
     *
     * @param serviceName 服务名；不可为空。
     * @param methodName 方法名；不可为空。
     */
    public synchronized void unregister(final String serviceName, final String methodName) {
        requestHandlers.remove(new RpcRoute(serviceName, methodName));
    }

    /** 独占注册路由；关闭句柄不会删除后来替换的处理器。 */
    @Override
    public synchronized group.zn.zero.rpc.spi.RpcHandlerRegistration registerScoped(final String serviceName,
            final String methodName, final String topic, final String group, final RpcHandler handler) {
        if (closed) throw ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE);
        RpcRoute route = new RpcRoute(serviceName, methodName);
        Objects.requireNonNull(handler, "handler");
        RpcHandler owned = handler::handle;
        if (requestHandlers.putIfAbsent(route, owned) != null) {
            throw ZeroException.of(RpcErrorCode.CONTRACT_INVALID, "rpc route already registered", null);
        }
        return () -> requestHandlers.remove(route, owned);
    }

    /**
     * 设置传输可用状态。
     *
     * @param available 是否可用。
     */
    public synchronized void available(final boolean available) {
        if (closed && available) throw ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE);
        this.available = available;
    }

    /**
     * 返回传输是否可用。
     *
     * @return true 表示可用；线程安全。
     */
    public boolean available() {
        return available;
    }

    private RpcRequest validate(final RpcRequest request, final RpcMode mode) {
        RpcRequest current = Objects.requireNonNull(request, "request");
        if (!available) {
            throw ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE, "rpc transport is unavailable", null);
        }
        if (current.mode() != mode) {
            throw ZeroException.of(RpcErrorCode.INVALID_REQUEST, "rpc mode mismatch: " + current.mode(), null);
        }
        Instant timeoutAt = current.timeoutAt();
        if (!timeoutAt.isAfter(Instant.now())) {
            throw ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT,
                    "rpc request already timed out: " + current.correlationId(),
                    null);
        }
        return current;
    }

    private RpcResponse validateResponse(final RpcRequest request, final RpcResponse response) {
        RpcResponse current = Objects.requireNonNull(response, "response");
        if (!request.correlationId().equals(current.correlationId())) {
            throw ZeroException.of(SystemErrorCode.SYSTEM_ERROR,
                    "rpc response correlationId mismatch: " + current.correlationId(),
                    null);
        }
        if (!request.traceId().equals(current.traceId())) {
            throw ZeroException.of(SystemErrorCode.SYSTEM_ERROR,
                    "rpc response traceId mismatch: " + current.traceId(),
                    null);
        }
        return current;
    }

    private <T> CompletableFuture<T> failedFuture(final group.zn.zero.core.error.ErrorCode errorCode,
                                                  final String message) {
        return failedFuture(errorCode, message, null);
    }

    private <T> CompletableFuture<T> failedFuture(final group.zn.zero.core.error.ErrorCode errorCode,
                                                  final String message,
                                                  final Throwable cause) {
        CompletableFuture<T> future = new CompletableFuture<>();
        future.completeExceptionally(ZeroException.of(errorCode, message, cause));
        return future;
    }
}
