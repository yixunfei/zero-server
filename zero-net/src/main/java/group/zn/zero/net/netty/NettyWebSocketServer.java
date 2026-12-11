package group.zn.zero.net.netty;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.core.lifecycle.AbstractLifecycle;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IServer;
import group.zn.zero.net.ServerFrameHandler;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.net.lifecycle.ProductionNetworkConnectionAttributes;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ProtocolFrameCodec;
import io.netty.bootstrap.ServerBootstrap;
import io.netty.channel.Channel;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInitializer;
import io.netty.channel.ChannelOption;
import io.netty.channel.SimpleChannelInboundHandler;
import io.netty.channel.socket.SocketChannel;
import io.netty.handler.codec.http.HttpObjectAggregator;
import io.netty.handler.codec.http.HttpServerCodec;
import io.netty.handler.codec.http.websocketx.BinaryWebSocketFrame;
import io.netty.handler.codec.http.websocketx.TextWebSocketFrame;
import io.netty.handler.codec.http.websocketx.WebSocketDecoderConfig;
import io.netty.handler.codec.http.websocketx.WebSocketFrame;
import io.netty.handler.codec.http.websocketx.WebSocketFrameAggregator;
import io.netty.handler.codec.http.websocketx.WebSocketServerProtocolHandler;
import io.netty.handler.ssl.SslContext;
import io.netty.handler.ssl.SslHandler;
import java.net.InetSocketAddress;
import java.util.List;
import java.util.Objects;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicReference;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * Netty WebSocket 协议帧服务器。
 *
 * <p>握手完成后才发布 {@link ConnectionListener#onOpen(IConnection)}。应用消息使用
 * binary WebSocket frame，解码后的帧通过受管业务执行器交给 handler；文本消息会被拒绝，
 * 以免把 JSON 文本误当作 zero 二进制帧。JSON 应用协议可通过 {@code ProtocolFrame}
 * payload 搭配独立 JSON codec 使用。</p>
 *
 * @author zn
 */
public final class NettyWebSocketServer extends AbstractLifecycle implements IServer {

    /** 服务配置。 */
    private final ServerOptions options;
    /** 握手路径。 */
    private final String path;
    /** 应用协议帧编解码器。 */
    private final ProtocolFrameCodec frameCodec;
    /** 业务帧处理器。 */
    private final ServerFrameHandler frameHandler;
    /** 连接生命周期监听器。 */
    private final ConnectionListener connectionListener;
    /** 受管业务执行器。 */
    private final Executor handlerExecutor;
    /** 实际绑定地址。 */
    private final AtomicReference<InetSocketAddress> boundAddress = new AtomicReference<>();
    /** 共享或独占的 Netty 资源。 */
    private final NettyIoResources borrowedResources;
    /** 可选服务端 TLS 上下文；借用方不释放，由组合根在所有服务终止后释放。 */
    private final SslContext tlsContext;
    /** 运行期资源。 */
    private volatile NettyServerResources resources;
    /** 可选共享准入；旧入口每次启动使用私有 256/1 预算。 */
    private final NettyConnectionAdmission admissionBudget;
    /** 包含 HTTP 头、Upgrade 和可选首次应用认证的绝对期限。 */
    private final NettyInitializationOptions initialization;
    /** 首字节起算的部分应用读取期限。 */
    private final NettyPartialReadOptions partialRead;
    /** 组合根显式共享的写期限与额度；listener不重置在途责任。 */
    private final NettyOutboundPolicy outboundPolicy;
    /** 本服务停止的总等待期限，毫秒。 */
    private final long closeMillis;
    /** 最近一次启动取得的资源实际终止信号。 */
    private volatile java.util.concurrent.CompletableFuture<Void> termination =
            java.util.concurrent.CompletableFuture.completedFuture(null);

    /**
     * 创建 WebSocket 服务。
     *
     * @param options WebSocket 配置；不可为空。
     * @param path 握手路径；必须以 {@code /} 开头。
     * @param frameCodec 协议帧编解码器；不可为空。
     * @param frameHandler 帧处理器；不可为空。
     * @param connectionListener 连接监听器；不可为空。
     * @param handlerExecutor 业务执行器；不可为空。
     */
    public NettyWebSocketServer(final ServerOptions options, final String path,
            final ProtocolFrameCodec frameCodec, final ServerFrameHandler frameHandler,
            final ConnectionListener connectionListener, final Executor handlerExecutor) {
        this(options, path, frameCodec, frameHandler, connectionListener, handlerExecutor, null);
    }

    /**
     * 创建可借用 IO 资源的 WebSocket 服务。
     *
     * @param options WebSocket 配置；不可为空。
     * @param path 握手路径；必须以 {@code /} 开头。
     * @param frameCodec 协议帧编解码器；不可为空。
     * @param frameHandler 帧处理器；不可为空。
     * @param connectionListener 连接监听器；不可为空。
     * @param handlerExecutor 业务执行器；不可为空。
     * @param ioResources 可选共享资源；调用方负责其生命周期。
     */
    public NettyWebSocketServer(final ServerOptions options, final String path,
            final ProtocolFrameCodec frameCodec, final ServerFrameHandler frameHandler,
            final ConnectionListener connectionListener, final Executor handlerExecutor,
            final NettyIoResources ioResources) {
        this(options, path, frameCodec, frameHandler, connectionListener, handlerExecutor,
                ioResources, NettyIoResources.DEFAULT_CLOSE_MILLIS);
    }

    /**
     * 显式配置服务关闭期限；其余参数契约与借用资源构造器一致，构造不取得资源。
     * @param closeMillis 监听、子连接和自有 IO 组的单次停止总等待期限，1..300000 毫秒。
     *        借用组仍由调用方关闭，其期限由 NettyIoResources.open 配置。
     * @throws IllegalArgumentException 期限越界、服务类型或路径非法。
     * @throws NullPointerException 必填参数为空。
     */
    public NettyWebSocketServer(final ServerOptions options, final String path,
            final ProtocolFrameCodec frameCodec, final ServerFrameHandler frameHandler,
            final ConnectionListener connectionListener, final Executor handlerExecutor,
            final NettyIoResources ioResources, final long closeMillis) {
        this(options, path, frameCodec, frameHandler, connectionListener, handlerExecutor, ioResources, closeMillis, null);
    }

    /**
     * 借用共享流连接预算；HTTP Upgrade 之前计入容量，其余参数同关闭期限构造器。
     * @param admissionBudget 可选共享预算，null 使用私有 256/1；调用方负责全服务 seal。
     * @throws IllegalArgumentException 配置或路径非法；构造不取得 IO/端口。
     */
    public NettyWebSocketServer(final ServerOptions options, final String path,
            final ProtocolFrameCodec frameCodec, final ServerFrameHandler frameHandler,
            final ConnectionListener connectionListener, final Executor handlerExecutor,
            final NettyIoResources ioResources, final long closeMillis, final NettyConnectionAdmission admissionBudget) {
        this(options, path, frameCodec, frameHandler, connectionListener, handlerExecutor, ioResources,
                closeMillis, admissionBudget, NettyInitializationOptions.defaults());
    }

    /**
     * 配置从 accept 起计算的初始化期限；其余参数与共享预算构造器一致，不取得资源。
     * @param initialization 绝对期限与终点；应用模式不会在 HTTP Upgrade 完成时自动结束。
     * @throws NullPointerException 必填参数为空。
     * @throws IllegalArgumentException 配置非法；在取得 IO/端口之前拒绝。
     */
    public NettyWebSocketServer(final ServerOptions options, final String path,
            final ProtocolFrameCodec frameCodec, final ServerFrameHandler frameHandler,
            final ConnectionListener connectionListener, final Executor handlerExecutor,
            final NettyIoResources ioResources, final long closeMillis, final NettyConnectionAdmission admissionBudget,
            final NettyInitializationOptions initialization) {
        this(options, path, frameCodec, frameHandler, connectionListener, handlerExecutor,
                ioResources, closeMillis, admissionBudget, initialization, NettyPartialReadOptions.defaults());
    }

    /**
     * 显式配置部分应用帧读取期限；其余契约与初始化构造器相同，构造不取得资源。
     * @param partialRead 从首字节起算；后续进展不续期，完整帧后的业务/写出不计入。
     * @throws NullPointerException 必填参数为空。
     * @throws IllegalArgumentException 配置非法，在取得资源前拒绝。
     */
    public NettyWebSocketServer(final ServerOptions options, final String path,
            final ProtocolFrameCodec frameCodec, final ServerFrameHandler frameHandler,
            final ConnectionListener connectionListener, final Executor handlerExecutor,
            final NettyIoResources ioResources, final long closeMillis, final NettyConnectionAdmission admissionBudget,
            final NettyInitializationOptions initialization, final NettyPartialReadOptions partialRead) {
        this(options, path, frameCodec, frameHandler, connectionListener, handlerExecutor,
                ioResources, closeMillis, admissionBudget, initialization, partialRead,
                new NettyOutboundPolicy(java.time.Duration.ofSeconds(10), options.tuning().maxPendingBytesTotal()));
    }

    /**
     * 显式借用服务出站额度，允许TCP/WS共用；其余契约与部分读取构造器相同。
     * @param outboundPolicy 写期限及总额度；不取得线程，关闭listener不重置计数，未结束写继续占额。
     * @throws NullPointerException 必填参数为空。
     * @throws IllegalArgumentException 策略与options总额度不一致或其他配置非法；取得IO前拒绝。
     */
    public NettyWebSocketServer(final ServerOptions options, final String path,
            final ProtocolFrameCodec frameCodec, final ServerFrameHandler frameHandler,
            final ConnectionListener connectionListener, final Executor handlerExecutor,
            final NettyIoResources ioResources, final long closeMillis, final NettyConnectionAdmission admissionBudget,
            final NettyInitializationOptions initialization, final NettyPartialReadOptions partialRead,
            final NettyOutboundPolicy outboundPolicy) {
        this(options, path, frameCodec, frameHandler, connectionListener, handlerExecutor, ioResources,
                closeMillis, admissionBudget, initialization, partialRead, outboundPolicy, null);
    }

    /**
     * 可选借用服务端 TLS 上下文；其余契约与出站策略构造器相同，构造不取得资源。
     * TLS、HTTP Upgrade、可选应用认证共用从 accept 起的初始化总期限，不分段续期。
     * 仅在 TLS 和 Upgrade 均成功后发布 onOpen，并设置 TLS_ESTABLISHED；业务认证仍由调用方完成。
     * @param tlsContext null 为原明文 WS；非空须为服务端上下文。调用方负责全部借用服务终止后的释放，
     *        以及证书、协议和信任配置；本服务不读取材料、不自动降级或轮换证书。
     * @throws IllegalArgumentException 客户端上下文、策略与 options 不一致或其他配置非法；取得 IO 前拒绝。
     * @throws NullPointerException 必填参数为空。
     */
    public NettyWebSocketServer(final ServerOptions options, final String path,
            final ProtocolFrameCodec frameCodec, final ServerFrameHandler frameHandler,
            final ConnectionListener connectionListener, final Executor handlerExecutor,
            final NettyIoResources ioResources, final long closeMillis, final NettyConnectionAdmission admissionBudget,
            final NettyInitializationOptions initialization, final NettyPartialReadOptions partialRead,
            final NettyOutboundPolicy outboundPolicy, final SslContext tlsContext) {
        NettyIoResources.validateCloseMillis(closeMillis);
        if (tlsContext != null && tlsContext.isClient()) {
            throw new IllegalArgumentException("server TLS context required");
        }
        this.tlsContext = tlsContext;
        this.outboundPolicy = Objects.requireNonNull(outboundPolicy, "outboundPolicy");
        outboundPolicy.validate(Objects.requireNonNull(options, "options"));
        this.initialization = Objects.requireNonNull(initialization, "initialization");
        this.partialRead = Objects.requireNonNull(partialRead, "partialRead");
        this.closeMillis = closeMillis;
        this.options = Objects.requireNonNull(options, "options");
        if (options.serverType() != ServerType.WEBSOCKET) {
            throw new IllegalArgumentException("WebSocket options required");
        }
        this.path = normalizePath(path);
        this.frameCodec = Objects.requireNonNull(frameCodec, "frameCodec");
        this.frameHandler = Objects.requireNonNull(frameHandler, "frameHandler");
        this.connectionListener = Objects.requireNonNull(connectionListener, "connectionListener");
        this.handlerExecutor = Objects.requireNonNull(handlerExecutor, "handlerExecutor");
        this.borrowedResources = ioResources;
        this.admissionBudget = admissionBudget;
    }

    /** @return 实际绑定地址；未启动时返回配置地址；线程安全。 */
    @Override
    public String bindAddress() {
        InetSocketAddress current = boundAddress.get();
        return current == null ? options.bindAddress() : current.getHostString() + ":" + current.getPort();
    }

    /** @return 实际绑定端口；未启动时返回配置端口。 */
    public int boundPort() {
        InetSocketAddress current = boundAddress.get();
        return current == null ? options.port() : current.getPort();
    }

    /** @return 握手路径；不可为空；线程安全。 */
    public String path() {
        return path;
    }

    /** @return 不可变有效关闭期限，毫秒；线程安全。 */
    public long closeMillis() { return closeMillis; }

    /**
     * 最近一次启动取得的连接和自有组实际终止信号；未启动时已完成，借用组不在其中。
     * IO 线程调用 stop 仅发起关闭，应观察该信号；取消返回的副本不取消实际清理。
     * @return 独立完成信号，线程安全；关闭失败保留异常。
     */
    public CompletionStage<Void> termination() { return termination.copy(); }

    /**
     * 停止本监听器接入，保留已有连接排空；不关闭借用 IO 或其他监听器。
     * @return parent 真关闭并越过 accept 屏障的独立信号，不代表 children 已结束；线程安全、幂等。
     */
    public CompletionStage<Void> stopAccepting() {
        NettyServerResources current = resources;
        return current == null ? java.util.concurrent.CompletableFuture.completedFuture(null) : current.stopAccepting();
    }

    /** 停止接入和新应用帧，等待已接纳帧处理及响应写入结束；不关闭已有连接。
     * @return 独立排空信号，取消不影响实际请求。线程安全，重复调用不重开准入。
     */
    public CompletionStage<Void> drainRequests() {
        NettyServerResources current = resources;
        return current == null ? java.util.concurrent.CompletableFuture.completedFuture(null) : current.drainRequests();
    }

    /** 旧资源未收敛不能覆盖 owner；同向重复启动保留原幂等行为。 */
    @Override protected void beforeStartRequest() {
        if (state() != group.zn.zero.core.lifecycle.LifecycleState.RUNNING
                && state() != group.zn.zero.core.lifecycle.LifecycleState.STARTING && resources != null) {
            var previous = resources.termination();
            if (!previous.isDone() || previous.isCompletedExceptionally()) {
                throw ZeroException.of(NetErrorCode.INVALID_LIFECYCLE_STATE, "previous network resources have not terminated successfully", null);
            }
        }
    }

    /** @return WebSocket；不可为空；线程安全。 */
    @Override
    public ServerType serverType() {
        return ServerType.WEBSOCKET;
    }

    /** 启动 Netty WebSocket 服务。 */
    @Override
    protected void doStart() {
        try {
            var budget = admissionBudget == null ? new NettyConnectionAdmission(256, 1) : admissionBudget;
            NettyServerResources current = new NettyServerResources(options, borrowedResources, closeMillis, budget);
            resources = current;
            termination = current.termination();
            ServerBootstrap bootstrap = new ServerBootstrap()
                    .group(current.io().boss(), current.io().workers())
                    .channel(NettyTransportFactory.serverChannel(options.tuning().transport()))
                    .option(ChannelOption.AUTO_READ, false)
                    .option(ChannelOption.MAX_MESSAGES_PER_READ, 1)
                    .option(ChannelOption.SO_BACKLOG, options.tuning().backlog())
                    .handler(current.acceptGate(initialization))
                    .childOption(ChannelOption.WRITE_BUFFER_WATER_MARK, new io.netty.channel.WriteBufferWaterMark(
                            options.tuning().writeLowWaterMark(), options.tuning().writeHighWaterMark()))
                    .childHandler(new ChannelInitializer<SocketChannel>() {
                        @Override
                        protected void initChannel(final SocketChannel channel) {
                            if (!NettyAcceptedChannel.initialize(channel)) return;
                            if (tlsContext != null) {
                                SslHandler ssl = tlsContext.newHandler(channel.alloc());
                                ssl.setHandshakeTimeoutMillis(initialization.timeout().toMillis());
                                channel.pipeline().addLast("ssl", ssl);
                            }
                            var decoderConfig = WebSocketDecoderConfig.newBuilder()
                                    .maxFramePayloadLength(options.maxFrameLength()).allowExtensions(true).build();
                            channel.pipeline()
                                    .addLast("http", new HttpServerCodec())
                                    .addLast("readDeadlineInstaller", new NettyWebSocketReadDeadline(decoderConfig, partialRead))
                                    .addLast("httpAggregator", new HttpObjectAggregator(options.maxFrameLength()))
                                    .addLast("websocket", new WebSocketServerProtocolHandler(
                                            path, null, false, true, initialization.timeout().toMillis(), decoderConfig))
                                    .addLast("websocketAggregator", new WebSocketFrameAggregator(options.maxFrameLength()))
                                    .addLast("frameHandler", new WebSocketFrameHandler(
                                            frameCodec, frameHandler, connectionListener, handlerExecutor,
                                            options, outboundPolicy));
                        }
                    });
            Channel serverChannel = current.bind(bootstrap.bind(options.host(), options.port()));
            boundAddress.set((InetSocketAddress) serverChannel.localAddress());
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
            cleanupAfterFailure(ex);
            throw ZeroException.of(NetErrorCode.START_FAILED, "start netty WebSocket server interrupted", ex);
        } catch (Exception ex) {
            cleanupAfterFailure(ex);
            throw ZeroException.of(NetErrorCode.START_FAILED, "start netty WebSocket server failed", ex);
        } catch (Error failure) {
            cleanupAfterFailure(failure);
            throw failure;
        }
    }

    /** 停止 Netty WebSocket 服务。 */
    @Override
    protected void doStop() {
        try {
            if (resources != null) {
                NettyServerResources current = resources;
                current.close();
                if (current.termination().isDone() && !current.termination().isCompletedExceptionally()) resources = null;
            }
        } finally {
            boundAddress.set(null);
        }
    }

    private void cleanupAfterFailure(final Throwable failure) {
        try {
            doStop();
        } catch (RuntimeException | Error cleanup) {
            if (cleanup != failure) {
                failure.addSuppressed(cleanup);
            }
        }
    }

    private static String normalizePath(final String value) {
        String normalized = Objects.requireNonNull(value, "path").trim();
        if (normalized.isEmpty() || normalized.charAt(0) != '/' || normalized.contains("?")) {
            throw new IllegalArgumentException("WebSocket path must start with '/' and contain no query");
        }
        return normalized;
    }

    /** WebSocket frame 生命周期与业务派发处理器。 */
    static final class WebSocketFrameHandler extends SimpleChannelInboundHandler<WebSocketFrame> {

        /** 应用协议帧编解码器。 */
        private final ProtocolFrameCodec frameCodec;
        /** 业务帧处理器。 */
        private final ServerFrameHandler frameHandler;
        /** 生命周期监听器。 */
        private final ConnectionListener connectionListener;
        /** 业务执行器。 */
        private final Executor handlerExecutor;
        /** 服务预算配置。 */
        private final ServerOptions options;
        /** 同一服务可跨TCP/WS显式共用预算，不在连接内重新创建。 */
        private final NettyOutboundPolicy outboundBudget;
        /** 帧数/字节双重入站上限及原请求期限，跨Executor不重置。 */
        private final NettyInboundRequests requests;
        /** 每连接最多排队一次异常通知和关闭，避免失败响应继续绕过发送准入。 */
        private final AtomicBoolean failed = new AtomicBoolean();
        /** 连接；握手完成后发布。 */
        private volatile NettyWebSocketConnection connection;
        /** 是否已发布 onOpen。 */
        private boolean opened;

        WebSocketFrameHandler(final ProtocolFrameCodec frameCodec,
                final ServerFrameHandler frameHandler, final ConnectionListener connectionListener,
                final Executor handlerExecutor, final ServerOptions options, final OutboundBudget outboundBudget) {
            this(frameCodec, frameHandler, connectionListener, handlerExecutor, options,
                    new NettyOutboundPolicy(java.time.Duration.ofSeconds(10), outboundBudget));
        }

        /** 明确借用服务策略，不为新连接/传输重新创建预算。 */
        WebSocketFrameHandler(final ProtocolFrameCodec frameCodec,
                final ServerFrameHandler frameHandler, final ConnectionListener connectionListener,
                final Executor handlerExecutor, final ServerOptions options, final NettyOutboundPolicy outboundBudget) {
            this.frameCodec = frameCodec;
            this.frameHandler = frameHandler;
            this.connectionListener = connectionListener;
            this.handlerExecutor = handlerExecutor;
            this.options = options;
            this.requests = new NettyInboundRequests(options);
            this.outboundBudget = outboundBudget;
        }

        @Override
        public void handlerAdded(final ChannelHandlerContext context) {
            NettyAcceptedChannel.registerRequests(context.channel(), requests);
        }

        @Override
        public void userEventTriggered(final ChannelHandlerContext context, final Object event) {
            if (event instanceof WebSocketServerProtocolHandler.HandshakeComplete) {
                SslHandler ssl = context.pipeline().get(SslHandler.class);
                if (ssl != null && !ssl.handshakeFuture().isSuccess()) { context.close(); return; }
                if (!NettyAcceptedChannel.transportReady(context.channel())) { context.close(); return; }
                connection = new NettyWebSocketConnection(
                        context.channel().id().asLongText(), context.channel(), frameCodec,
                        options, outboundBudget);
                if (ssl != null) {
                    connection.attributes().put(ProductionNetworkConnectionAttributes.TLS_ESTABLISHED, Boolean.TRUE);
                }
                opened = true;
                safeOpen(context, connection);
            }
            context.fireUserEventTriggered(event);
        }

        @Override
        public void channelInactive(final ChannelHandlerContext context) {
            requests.close();
            if (opened && connection != null) {
                safeClose(connection);
            }
            context.fireChannelInactive();
        }

        @Override
        protected void channelRead0(final ChannelHandlerContext context, final WebSocketFrame frame) {
            if (requests.draining() || !NettyAcceptedChannel.initializationAllowed(context.channel())) return;
            if (!(frame instanceof BinaryWebSocketFrame binary)) {
                if (frame instanceof TextWebSocketFrame) {
                    fail(context, ZeroException.of(NetErrorCode.INVALID_MESSAGE,
                            "text WebSocket frames are not supported by binary protocol endpoint", null));
                }
                return;
            }
            if (connection == null) {
                fail(context, ZeroException.of(NetErrorCode.UNAUTHENTICATED,
                        "WebSocket handshake is not complete", null));
                return;
            }
            byte[] encoded = new byte[binary.content().readableBytes()];
            binary.content().getBytes(binary.content().readerIndex(), encoded);
            final ProtocolFrame decoded;
            try {
                decoded = frameCodec.decode(encoded);
            } catch (RuntimeException ex) {
                fail(context, ex);
                return;
            }
            NettyInboundRequests.Request request;
            try {
                request = requests.admit(context, decoded,
                        group.zn.zero.net.RequestDeadline.after(options.frameRequestTimeout()), cause -> fail(context, cause));
            } catch (RuntimeException ex) { fail(context, ex); return; }
            if (request == null) return;
            try {
                handlerExecutor.execute(() -> dispatch(context, decoded, request));
            } catch (RuntimeException | Error ex) {
                request.complete();
                fail(context, ZeroException.of(NetErrorCode.HANDLER_FAILED,
                        "submit WebSocket handler failed", ex));
            }
        }

        @Override
        public void exceptionCaught(final ChannelHandlerContext context, final Throwable cause) {
            fail(context, cause);
        }

        private void dispatch(final ChannelHandlerContext context, final ProtocolFrame frame,
                final NettyInboundRequests.Request request) {
            if (failed.get() || !NettyAcceptedChannel.initializationAllowed(context.channel())) { request.complete(); return; }
            try {
                request.enter("handler");
                CompletionStage<List<ProtocolFrame>> stage = Objects.requireNonNull(
                        group.zn.zero.security.SecurityContextBridge.without(
                                () -> frameHandler.handle(connection, frame, request.deadline())), "handlerStage");
                stage.whenComplete((responses, cause) -> {
                    if (failed.get()) { request.complete(); return; }
                    if (cause != null) {
                        request.complete();
                        fail(context, cause);
                        return;
                    }
                    try {
                        request.enter("response-write");
                        connection.sendFrames(Objects.requireNonNull(responses, "responses"), request.deadline())
                                .whenComplete((ignored, writeFailure) -> {
                                    request.complete();
                                    if (writeFailure != null) {
                                        fail(context, writeFailure);
                                    }
                                });
                    } catch (RuntimeException | Error ex) {
                        request.complete();
                        fail(context, ex);
                    }
                });
            } catch (RuntimeException | Error ex) {
                request.complete();
                fail(context, ex);
            }
        }

        private void fail(final ChannelHandlerContext context, final Throwable cause) {
            if (!failed.compareAndSet(false, true)) return;
            Throwable failure = cause == null ? new IllegalStateException("unknown WebSocket failure") : cause;
            if (context.executor().inEventLoop()) {
                notifyAndClose(context, failure);
            } else {
                try {
                    context.executor().execute(() -> notifyAndClose(context, failure));
                } catch (RuntimeException rejected) {
                    failure.addSuppressed(rejected);
                    // EventLoop 已拒绝投递，仍发起关闭并报告失败，不建立补偿队列/执行器。
                    notifyAndClose(context, failure);
                }
            }
        }

        private void notifyAndClose(final ChannelHandlerContext context, final Throwable failure) {
            try {
                connectionListener.onException(connection, failure);
            } catch (RuntimeException listenerFailure) {
                context.fireExceptionCaught(listenerFailure);
            } finally {
                context.close().addListener(done -> {
                    if (!done.isSuccess()) {
                        context.fireExceptionCaught(ZeroException.of(NetErrorCode.CONNECTION_CLOSE_FAILED,
                                "WebSocket failure cleanup could not close connection", done.cause()));
                    }
                });
            }
        }

        private void safeOpen(final ChannelHandlerContext context, final NettyWebSocketConnection current) {
            try {
                connectionListener.onOpen(current);
            } catch (RuntimeException ex) {
                fail(context, ex);
            }
        }

        private void safeClose(final NettyWebSocketConnection current) {
            try {
                connectionListener.onClose(current);
            } catch (RuntimeException ex) {
                connectionListener.onException(current, ex);
            }
        }
    }
}
