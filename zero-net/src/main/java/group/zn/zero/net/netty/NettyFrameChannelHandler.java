package group.zn.zero.net.netty;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.ServerFrameHandler;
import group.zn.zero.net.RequestDeadline;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.net.lifecycle.ProductionNetworkConnectionAttributes;
import group.zn.zero.net.lifecycle.ProductionNetworkLifecycle;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityContextBridge;
import group.zn.zero.protocol.ProtocolFrame;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.SimpleChannelInboundHandler;
import java.util.ArrayDeque;
import java.util.List;
import java.util.Objects;
import java.util.Queue;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;

/**
 * Netty 协议帧处理器。
 *
 * @author zn
 */
final class NettyFrameChannelHandler extends SimpleChannelInboundHandler<ProtocolFrame> {

    /**
     * 协议帧处理器。
     */
    private final ServerFrameHandler frameHandler;

    /**
     * 连接监听器。
     */
    private final ConnectionListener connectionListener;

    /**
     * 业务执行器。
     */
    private final Executor handlerExecutor;

    /**
     * 可选 production lifecycle；为空表示保持 local 行为。
     */
    private final ProductionNetworkLifecycle productionLifecycle;

    /**
     * 当前连接。
     */
    private NettyConnection connection;
    /** 服务级出站设置。 */
    private final group.zn.zero.net.ServerOptions options;
    /** 实际使用的 codec。 */
    private final group.zn.zero.protocol.codec.ProtocolFrameCodec codec;
    /** 所有连接共享的出站预算。 */
    private final NettyOutboundPolicy outboundBudget;

    /**
     * 单连接 production lifecycle 会话。
     */
    private NettyProductionLifecycleSession productionSession;

    /** 仅启用 TCP 顺序模式时使用的单连接待处理帧队列；仅 EventLoop 访问。 */
    private final Queue<AcceptedFrame> orderedFrames = new ArrayDeque<>();

    /** 是否已有一个顺序帧正在执行业务或等待响应写入完成；仅 EventLoop 访问。 */
    private AcceptedFrame activeOrderedFrame;

    /** 顺序和并发模式共享的有界入站/期限责任。 */
    private final NettyInboundRequests requests;
    /** 同一连接终止只通知一次，避免超时与晚完成重复失败。 */
    private final java.util.concurrent.atomic.AtomicBoolean failed = new java.util.concurrent.atomic.AtomicBoolean();

    /** Channel 是否仍处于 active 状态；仅 EventLoop 访问。 */
    private boolean channelActive;

    /**
     * 是否已经向业务监听器发出 onOpen。
     */
    private boolean listenerOpened;

    /** Production lifecycle is delayed until an optional TLS handshake succeeds. */
    private boolean productionStarted;

    /**
     * 创建 Netty 协议帧处理器。
     *
     * @param frameHandler 协议帧处理器；不可为空。
     * @param connectionListener 连接监听器；不可为空。
     * @param handlerExecutor 业务执行器；不可为空。
     */
    NettyFrameChannelHandler(
            final ServerFrameHandler frameHandler,
            final ConnectionListener connectionListener,
            final Executor handlerExecutor) {
        this(frameHandler, connectionListener, handlerExecutor, null);
    }

    /**
     * 创建可选启用 production lifecycle 的 Netty 协议帧处理器。
     *
     * @param frameHandler 协议帧处理器；不可为空。
     * @param connectionListener 连接监听器；不可为空。
     * @param handlerExecutor 业务执行器；不可为空。
     * @param productionLifecycle production lifecycle；为空表示不启用。
     */
    NettyFrameChannelHandler(
            final ServerFrameHandler frameHandler,
            final ConnectionListener connectionListener,
            final Executor handlerExecutor,
            final ProductionNetworkLifecycle productionLifecycle) {
        this(frameHandler, connectionListener, handlerExecutor, productionLifecycle,
                group.zn.zero.net.ServerOptions.tcp("localhost", 0),
                new group.zn.zero.protocol.codec.ZeroBinaryFrameCodec(),
                new OutboundBudget(group.zn.zero.net.NetworkTuning.defaults().maxPendingBytesTotal()));
    }

    NettyFrameChannelHandler(final ServerFrameHandler frameHandler, final ConnectionListener connectionListener,
            final Executor handlerExecutor, final ProductionNetworkLifecycle productionLifecycle,
            final group.zn.zero.net.ServerOptions options,
            final group.zn.zero.protocol.codec.ProtocolFrameCodec codec, final OutboundBudget outboundBudget) {
        this(frameHandler, connectionListener, handlerExecutor, productionLifecycle, options, codec,
                new NettyOutboundPolicy(java.time.Duration.ofSeconds(10), outboundBudget));
    }

    /** 借用明确服务策略，所有连接共享同一出站计数。 */
    NettyFrameChannelHandler(final ServerFrameHandler frameHandler, final ConnectionListener connectionListener,
            final Executor handlerExecutor, final ProductionNetworkLifecycle productionLifecycle,
            final group.zn.zero.net.ServerOptions options,
            final group.zn.zero.protocol.codec.ProtocolFrameCodec codec, final NettyOutboundPolicy outboundBudget) {
        this.options = options;
        this.requests = new NettyInboundRequests(options);
        this.codec = codec;
        this.outboundBudget = outboundBudget;
        this.frameHandler = Objects.requireNonNull(frameHandler, "frameHandler");
        this.connectionListener = Objects.requireNonNull(connectionListener, "connectionListener");
        this.handlerExecutor = Objects.requireNonNull(handlerExecutor, "handlerExecutor");
        this.productionLifecycle = productionLifecycle;
    }

    @Override
    public void handlerAdded(final ChannelHandlerContext context) {
        NettyAcceptedChannel.registerRequests(context.channel(), requests);
    }

    /**
     * 建立连接。
     *
     * @param context Netty 上下文；不可为空。
     */
    @Override
    public void channelActive(final ChannelHandlerContext context) {
        if (!NettyAcceptedChannel.initializationAllowed(context.channel())) { context.close(); return; }
        channelActive = true;
        connection = new NettyConnection(context.channel().id().asLongText(), context.channel(), codec, options, outboundBudget);
        io.netty.handler.ssl.SslHandler sslHandler = context.pipeline().get(io.netty.handler.ssl.SslHandler.class);
        if (productionLifecycle != null) {
            productionSession = new NettyProductionLifecycleSession(
                    context,
                    connection,
                    productionLifecycle,
                    requests,
                    (frame, request) -> submitAcceptedFrame(context, frame, request),
                    this::openListener,
                    cause -> notifyListenerException(context, cause));
        }
        if (sslHandler != null) {
            sslHandler.handshakeFuture().addListener(future -> {
                if (future.isSuccess() && NettyAcceptedChannel.transportReady(context.channel())) {
                    connection.attributes().put(ProductionNetworkConnectionAttributes.TLS_ESTABLISHED, Boolean.TRUE);
                    // The handshake callback already runs on this channel's EventLoop. Start the
                    // lifecycle inline so the first decrypted frame cannot overtake initialization.
                    startProductionLifecycle();
                    if (productionLifecycle == null) openListener();
                } else {
                    context.close();
                }
            });
        }
        if (sslHandler == null && NettyAcceptedChannel.transportReady(context.channel())) {
            if (productionLifecycle == null) openListener();
            else startProductionLifecycle();
        }
        context.fireChannelActive();
    }

    /**
     * 关闭连接。
     *
     * @param context Netty 上下文；不可为空。
     */
    @Override
    public void channelInactive(final ChannelHandlerContext context) {
        channelActive = false;
        requests.close();
        discardQueuedFrames();
        if (connection != null) {
            if (productionSession != null) {
                productionSession.onChannelInactive();
            }
            if (listenerOpened) {
                safeClose(connection);
            }
        }
        context.fireChannelInactive();
    }

    /**
     * 处理协议帧。
     *
     * @param context Netty 上下文；不可为空。
     * @param frame 协议帧；不可为空。
     */
    @Override
    protected void channelRead0(final ChannelHandlerContext context, final ProtocolFrame frame) {
        if (requests.draining() || !NettyAcceptedChannel.initializationAllowed(context.channel())) return;
        if (connection == null) {
            fireException(context, ZeroException.of(
                    NetErrorCode.HANDLER_FAILED,
                    "net connection is not active",
                    null));
            return;
        }
        var deadline = RequestDeadline.after(options.frameRequestTimeout());
        if (productionLifecycle != null) {
            if (productionStarted && productionSession != null) productionSession.onFrame(frame, deadline);
            return;
        }
        try {
            var request = requests.admit(context, frame, deadline, failure -> fireException(context, failure));
            if (request != null) submitAcceptedFrame(context, frame, request);
        } catch (RuntimeException | Error failure) { fireException(context, failure); }
    }

    /**
     * 传播异常并关闭连接。
     *
     * @param context Netty 上下文；不可为空。
     * @param cause 异常原因；不可为空。
     */
    @Override
    public void exceptionCaught(final ChannelHandlerContext context, final Throwable cause) {
        if (!failed.compareAndSet(false, true)) return;
        channelActive = false;
        if (productionSession != null) {
            productionSession.onChannelError(cause);
        }
        try {
            safeException(connection, Objects.requireNonNull(cause, "cause"));
        } finally {
            context.close();
        }
    }

    private void submitAcceptedFrame(final ChannelHandlerContext context, final ProtocolFrame frame,
            final NettyInboundRequests.Request request) {
        if (!contextIsActive()) { completeRequest(context, request); return; }
        if (preserveTcpFrameOrder()) {
            orderedFrames.add(new AcceptedFrame(context, frame, admittedIdentity(), request));
            submitNextOrderedFrame();
            return;
        }
        submitConcurrentFrame(context, frame, admittedIdentity(), request);
    }

    /**
     * 使用已有并发模型投递单个业务帧。
     */
    private void submitConcurrentFrame(
            final ChannelHandlerContext context,
            final ProtocolFrame frame,
            final SecurityContext admittedIdentity, final NettyInboundRequests.Request request) {
        try {
            handlerExecutor.execute(() -> invokeHandler(context, frame, admittedIdentity, request));
        } catch (RuntimeException | Error ex) {
            request.complete();
            completeProductionFrame(context);
            ZeroException wrapped = ZeroException.of(NetErrorCode.HANDLER_FAILED, "submit net handler failed", ex);
            fireException(context, wrapped);
        }
    }

    /**
     * 启动单连接顺序队列的下一个帧。只有当前 handler 与全部响应写入完成才会推进队列。
     */
    private void submitNextOrderedFrame() {
        if (activeOrderedFrame != null || !contextIsActive()) {
            return;
        }
        AcceptedFrame next = orderedFrames.poll();
        if (next == null) {
            return;
        }
        activeOrderedFrame = next;
        try {
            handlerExecutor.execute(() -> invokeOrderedHandler(next));
        } catch (RuntimeException | Error ex) {
            failOrderedFrame(next, ex);
        }
    }

    /**
     * 在业务执行器中调用顺序帧 handler，并将后续状态变更切回所属 EventLoop。
     */
    private void invokeOrderedHandler(final AcceptedFrame accepted) {
        try {
            CompletionStage<List<ProtocolFrame>> stage = invokeHandlerStage(
                    accepted.frame(), accepted.securityContext(), accepted.request());
            stage.whenComplete((responses, cause) -> resumeRequest(accepted.context(), accepted.request(),
                    () -> orderedHandlerCompleted(accepted, responses, cause), cause));
        } catch (Throwable ex) {
            resumeRequest(accepted.context(), accepted.request(), () -> failOrderedFrame(accepted, ex), ex);
        }
    }

    /**
     * 在 EventLoop 中写入顺序帧响应。写完成前不允许后续帧开始业务执行。
     */
    private void orderedHandlerCompleted(
            final AcceptedFrame accepted,
            final List<ProtocolFrame> responses,
            final Throwable cause) {
        if (activeOrderedFrame != accepted) return;
        if (!contextIsActive()) {
            releaseActiveFrame(accepted);
            return;
        }
        if (cause != null) {
            failOrderedFrame(accepted, asHandlerException(cause));
            return;
        }
        CompletionStage<Void> sent = writeResponses(responses, accepted.request());
        try {
            sent.whenComplete((ignored, failure) -> resumeRequest(accepted.context(), accepted.request(),
                    () -> orderedResponseCompleted(accepted, failure), failure));
        } catch (RuntimeException | Error ex) {
            failOrderedFrame(accepted, asHandlerException(ex));
        }
    }

    /**
     * 释放顺序帧预算后推进下一帧，保持同一连接的业务和响应因果顺序。
     */
    private void orderedResponseCompleted(final AcceptedFrame accepted, final Throwable cause) {
        if (activeOrderedFrame != accepted) {
            return;
        }
        if (cause != null) {
            failOrderedFrame(accepted, asHandlerException(cause));
            return;
        }
        releaseActiveFrame(accepted);
        submitNextOrderedFrame();
    }

    /**
     * 终止顺序队列，避免失败连接在 close 回调之前继续执行业务帧。
     */
    private void failOrderedFrame(final AcceptedFrame accepted, final Throwable cause) {
        if (activeOrderedFrame != accepted) return;
        releaseActiveFrame(accepted);
        channelActive = false;
        discardQueuedFrames();
        fireException(accepted.context(), asHandlerException(cause));
    }

    private void releaseActiveFrame(final AcceptedFrame accepted) {
        if (activeOrderedFrame != accepted) return;
        activeOrderedFrame = null;
        releaseOrderedFrame(accepted);
    }

    private void discardQueuedFrames() {
        AcceptedFrame queued;
        while ((queued = orderedFrames.poll()) != null) releaseOrderedFrame(queued);
    }

    private void releaseOrderedFrame(final AcceptedFrame accepted) {
        if (accepted.request().complete()) completeProductionFrame(accepted.context());
    }

    private void invokeHandler(final ChannelHandlerContext context, final ProtocolFrame frame,
            final SecurityContext securityContext, final NettyInboundRequests.Request request) {
        try {
            CompletionStage<List<ProtocolFrame>> stage = invokeHandlerStage(frame, securityContext, request);
            stage.whenComplete((responses, cause) -> {
                if (cause != null) {
                    completeRequest(context, request);
                    fireException(context, asHandlerException(cause));
                    return;
                }
                // 写出与 fireException/close 统一串行化到 EventLoop，避免并发关闭导致 write 丢失。
                resumeRequest(context, request, () -> {
                    if (!context.channel().isActive()) {
                        completeRequest(context, request);
                        if (responses != null && !responses.isEmpty()) {
                            fireException(context, ZeroException.of(NetErrorCode.SEND_FAILED,
                                    "connection closed before response write", null));
                        }
                        return;
                    }
                    try {
                        writeResponses(responses, request).whenComplete((ignored, failure) -> {
                            completeRequest(context, request);
                            if (failure != null) {
                                fireException(context, asHandlerException(failure));
                            }
                        });
                    } catch (RuntimeException | Error ex) {
                        completeRequest(context, request);
                        fireException(context, asHandlerException(ex));
                    }
                }, null);
            });
        } catch (Throwable ex) {
            completeRequest(context, request);
            fireException(context, asHandlerException(ex));
        }
    }

    /**
     * 调用业务 handler 并校验帧捕获时的认证上下文仍然有效。
     */
    private CompletionStage<List<ProtocolFrame>> invokeHandlerStage(
            final ProtocolFrame frame,
            final SecurityContext securityContext, final NettyInboundRequests.Request request) {
        request.enter("handler");
        if (!connection.initializationAllowed()) return CompletableFuture.completedFuture(List.of());
        if (securityContext != null && (securityContext.expired(java.time.Instant.now())
                || securityContext != connection.attributes()
                .get(group.zn.zero.net.lifecycle.ProductionNetworkConnectionAttributes.SECURITY_CONTEXT).orElse(null))) {
            throw ZeroException.of(NetErrorCode.UNAUTHENTICATED, "frame authentication changed before execution", null);
        }
        java.util.function.Supplier<CompletionStage<List<ProtocolFrame>>> invoke =
                () -> Objects.requireNonNull(frameHandler.handle(connection, frame, request.deadline()), "handlerStage");
        return securityContext == null ? SecurityContextBridge.without(invoke) : SecurityContextBridge.with(securityContext, invoke);
    }

    private void completeRequest(final ChannelHandlerContext context, final NettyInboundRequests.Request request) {
        if (request.complete()) completeProductionFrame(context);
    }

    private void completeProductionFrame(final ChannelHandlerContext context) {
        if (productionSession == null || !context.channel().isActive()) {
            return;
        }
        if (context.executor().inEventLoop()) productionSession.onFrameCompleted();
        else {
            try { context.executor().execute(productionSession::onFrameCompleted); }
            catch (java.util.concurrent.RejectedExecutionException rejected) { eventLoopRejected(context, rejected); }
        }
    }

    private CompletionStage<Void> writeResponses(final List<ProtocolFrame> responses, final NettyInboundRequests.Request request) {
        try {
            request.enter("response-write");
            Objects.requireNonNull(responses, "responses");
            return Objects.requireNonNull(connection.sendFrames(List.copyOf(responses), request.deadline()),
                    "responseWriteStage");
        } catch (RuntimeException | Error ex) {
            return CompletableFuture.failedStage(asHandlerException(ex));
        }
    }

    /** 返回当前帧接收时的认证身份，避免业务投递期间被后续身份变更替换。 */
    private SecurityContext admittedIdentity() {
        return connection.attributes()
                .get(group.zn.zero.net.lifecycle.ProductionNetworkConnectionAttributes.SECURITY_CONTEXT).orElse(null);
    }

    /** 当前 server 是否明确启用了单连接 TCP 顺序模式。 */
    private boolean preserveTcpFrameOrder() {
        return options.serverType() == group.zn.zero.net.ServerType.TCP
                && options.tuning().preserveTcpFrameOrder();
    }

    /** Channel 未关闭时才允许顺序队列继续推进。 */
    private boolean contextIsActive() {
        return channelActive && connection != null && connection.initializationAllowed();
    }

    /** 实际工作完成后切回EventLoop；拒绝时只归还线程安全owner，不在外部线程推进状态机。 */
    private void resumeRequest(final ChannelHandlerContext context, final NettyInboundRequests.Request request,
            final Runnable task, final Throwable cause) {
        if (context.executor().inEventLoop()) {
            task.run();
        } else {
            try { context.executor().execute(task); }
            catch (java.util.concurrent.RejectedExecutionException rejected) {
                request.complete();
                Throwable failure = cause == null ? ZeroException.of(NetErrorCode.SEND_FAILED,
                        "EventLoop rejected request completion; response outcome may be unknown", rejected) : cause;
                if (cause != null && cause != rejected) cause.addSuppressed(rejected);
                eventLoopRejected(context, failure);
            }
        }
    }

    private ZeroException asHandlerException(final Throwable cause) {
        if (cause instanceof ZeroException zeroException) {
            return zeroException;
        }
        return ZeroException.of(NetErrorCode.HANDLER_FAILED, "net handler failed", cause);
    }

    private void fireException(final ChannelHandlerContext context, final Throwable cause) {
        // context.fireExceptionCaught 从下一个节点开始，会绕过本处理器的监听和关闭逻辑。
        try { context.executor().execute(() -> exceptionCaught(context, cause)); }
        catch (java.util.concurrent.RejectedExecutionException rejected) {
            if (cause != rejected) cause.addSuppressed(rejected);
            eventLoopRejected(context, cause);
        }
    }

    private void notifyListenerException(
            final ChannelHandlerContext context,
            final Throwable cause) {
        Objects.requireNonNull(context, "context");
        Throwable currentCause = Objects.requireNonNull(cause, "cause");
        try { context.executor().execute(() -> safeException(connection, currentCause)); }
        catch (java.util.concurrent.RejectedExecutionException rejected) {
            if (currentCause != rejected) currentCause.addSuppressed(rejected);
            eventLoopRejected(context, currentCause);
        }
    }

    /** EventLoop已拒绝时的最小线程安全终止；禁止访问其顺序队列/production状态。 */
    private void eventLoopRejected(final ChannelHandlerContext context, final Throwable cause) {
        requests.close();
        if (!failed.compareAndSet(false, true)) return;
        try { safeException(connection, asHandlerException(cause)); }
        finally { if (context.channel().isOpen()) context.close(); }
    }

    private void safeOpen(final NettyConnection current) {
        try {
            connectionListener.onOpen(current);
        } catch (RuntimeException ex) {
            safeException(current, ex);
        }
    }

    private void openListener() {
        if (listenerOpened || connection == null || !connection.initializationAllowed()) {
            return;
        }
        listenerOpened = true;
        safeOpen(connection);
    }

    private void startProductionLifecycle() {
        if (productionStarted || productionSession == null || !connection.initializationAllowed()) {
            return;
        }
        productionStarted = true;
        productionSession.start();
    }

    private void safeClose(final NettyConnection current) {
        try {
            connectionListener.onClose(current);
        } catch (RuntimeException ex) {
            safeException(current, ex);
        }
    }

    private void safeException(final NettyConnection current, final Throwable cause) {
        try {
            connectionListener.onException(current, cause);
        } catch (RuntimeException ex) {
            if (current != null) {
                current.close();
            }
            throw ZeroException.of(
                    NetErrorCode.HANDLER_FAILED,
                    "connection listener exception callback failed",
                    ex);
        }
    }

    /** 已通过 lifecycle 门控、等待业务执行的单个帧；仅所属 EventLoop 创建和消费。 */
    private record AcceptedFrame(
            ChannelHandlerContext context,
            ProtocolFrame frame,
            SecurityContext securityContext,
            NettyInboundRequests.Request request) {
    }
}
