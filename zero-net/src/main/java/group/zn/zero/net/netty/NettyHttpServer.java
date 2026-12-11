package group.zn.zero.net.netty;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.core.lifecycle.AbstractLifecycle;
import group.zn.zero.net.IServer;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.net.http.HttpRequest;
import group.zn.zero.net.http.HttpRequestHandler;
import group.zn.zero.net.RequestDeadline;
import group.zn.zero.net.http.HttpResponse;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityContextBridge;
import group.zn.zero.security.SecurityMetadataHttpCodec;
import group.zn.zero.security.SecurityMetadataSnapshot;
import group.zn.zero.security.SecurityMetadataVerifier;
import io.netty.bootstrap.ServerBootstrap;
import io.netty.buffer.Unpooled;
import io.netty.channel.Channel;
import io.netty.channel.ChannelFutureListener;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInitializer;
import io.netty.channel.ChannelOption;
import io.netty.channel.SimpleChannelInboundHandler;
import io.netty.channel.socket.SocketChannel;
import io.netty.handler.codec.http.DefaultFullHttpResponse;
import io.netty.handler.codec.http.FullHttpRequest;
import io.netty.handler.codec.http.FullHttpResponse;
import io.netty.handler.codec.http.HttpHeaderNames;
import io.netty.handler.codec.http.HttpHeaders;
import io.netty.handler.codec.http.HttpObjectAggregator;
import io.netty.handler.codec.http.HttpResponseStatus;
import io.netty.handler.codec.http.HttpServerCodec;
import io.netty.handler.codec.http.HttpVersion;
import io.netty.handler.ssl.SslContext;
import java.net.InetSocketAddress;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicReference;

/**
 * Netty HTTP 最小服务器。
 *
 * @author zn
 */
public final class NettyHttpServer extends AbstractLifecycle implements IServer {

    /**
     * 服务器配置。
     */
    private final ServerOptions options;

    /**
     * HTTP 请求处理器。
     */
    private final HttpRequestHandler handler;

    /**
     * 业务执行器。
     */
    private final Executor handlerExecutor;

    /** Received security metadata verifier. */
    private final SecurityMetadataVerifier securityMetadataVerifier;
    /** 请求级 metadata 校验的独立有界超时，不阻塞 EventLoop。 */
    private final java.time.Duration metadataVerificationTimeout;

    /**
     * 实际绑定地址。
     */
    private final AtomicReference<InetSocketAddress> boundAddress = new AtomicReference<>();

    /** 组合根借用的 IO 资源；为空时每次启动创建独占组。 */
    private final NettyIoResources borrowedResources;
    /** 本次启动独占的监听与连接生命周期。 */
    private volatile NettyServerResources resources;
    /** HTTP 连接准入上限；旧入口保持未限制，受限组合根必须显式传入。 */
    private final int maxConnections;
    private final NettyConnectionAdmission sharedAdmission;
    /** 监听、连接与独占 IO 共享的关闭等待预算，单位毫秒。 */
    private final long closeMillis;
    /** 为空时监听 HTTP，非空时仅接受 HTTPS。 */
    private final SslContext tlsContext;
    /** 每条 TLS 连接的握手等待上限。 */
    private final long handshakeMillis;
    /** 最近一次实际启动的终止信号；停止超时不等于终止成功。 */
    private volatile java.util.concurrent.CompletableFuture<Void> termination =
            java.util.concurrent.CompletableFuture.completedFuture(null);

    /**
     * 创建 HTTP 服务器。
     *
     * @param options 服务器配置；不可为空。
     * @param handler HTTP 请求处理器；不可为空。
     * @param handlerExecutor 业务执行器；不可为空；调用方负责生命周期。
     */
    public NettyHttpServer(
            final ServerOptions options,
            final HttpRequestHandler handler,
            final Executor handlerExecutor) {
        this(options, handler, handlerExecutor, SecurityMetadataVerifier.failClosed());
    }

    /**
     * 创建带请求级安全元数据验证器的 HTTP 服务器。
     * @param options 服务配置；不可为空。
     * @param handler 业务处理器；不可为空。
     * @param handlerExecutor 外部管理的业务执行器；不可为空。
     * @param securityMetadataVerifier 校验签名、assertion 引用和有效期的验证器；不可为空。
     * @throws NullPointerException 必填参数为空时抛出；构造不启动线程。
     */
    public NettyHttpServer(
            final ServerOptions options,
            final HttpRequestHandler handler,
            final Executor handlerExecutor,
            final SecurityMetadataVerifier securityMetadataVerifier) {
        this(options, handler, handlerExecutor, securityMetadataVerifier, null);
    }

    /**
     * 创建借用 IO 组的 HTTP 服务；构造不启动线程，停止时只关闭本服务连接。
     * @param options HTTP 配置，transport 必须匹配借用组。
     * @param handler 业务处理器，不可为空。
     * @param handlerExecutor 受管执行器，不可为空。
     * @param securityMetadataVerifier 安全校验器，不可为空。
     * @param ioResources 借用组；为空时创建独占组，非空由调用方负责关闭。
     * @throws NullPointerException 必填参数为空。
     * @throws IllegalArgumentException 配置类型不是 HTTP。
     */
    public NettyHttpServer(final ServerOptions options, final HttpRequestHandler handler,
            final Executor handlerExecutor, final SecurityMetadataVerifier securityMetadataVerifier,
            final NettyIoResources ioResources) {
        this(options, handler, handlerExecutor, securityMetadataVerifier, ioResources, java.time.Duration.ofSeconds(3));
    }

    /**
     * 创建显式校验超时的 HTTP 服务；不创建线程，IO 资源关闭责任与其他构造器一致。
     * @param options HTTP 配置。 @param handler 业务 handler。 @param handlerExecutor 受管业务执行器。
     * @param securityMetadataVerifier 异步校验器。 @param ioResources 借用 IO 组；可为空。
     * @param metadataVerificationTimeout 正数校验超时；必须可表示为纳秒。
     * @throws IllegalArgumentException 配置、超时非法。 @throws NullPointerException 必填参数为空。
     */
    public NettyHttpServer(final ServerOptions options, final HttpRequestHandler handler,
            final Executor handlerExecutor, final SecurityMetadataVerifier securityMetadataVerifier,
            final NettyIoResources ioResources, final java.time.Duration metadataVerificationTimeout) {
        this(options, handler, handlerExecutor, securityMetadataVerifier, ioResources, metadataVerificationTimeout, Integer.MAX_VALUE);
    }

    /** 创建受连接预算约束的 HTTP 服务；构造不启动线程。
     * @param options 网络配置。 @param handler 业务入口。 @param handlerExecutor 受管执行器。
     * @param securityMetadataVerifier 验证器。 @param ioResources 可空借用资源。
     * @param metadataVerificationTimeout 验证期限。 @param maxConnections 正连接上限。
     * @throws IllegalArgumentException 预算或配置非法；无业务变更，可并发处理请求。 */
    public NettyHttpServer(final ServerOptions options, final HttpRequestHandler handler,
            final Executor handlerExecutor, final SecurityMetadataVerifier securityMetadataVerifier,
            final NettyIoResources ioResources, final java.time.Duration metadataVerificationTimeout,
            final int maxConnections) {
        this(options, handler, handlerExecutor, securityMetadataVerifier, ioResources,
                metadataVerificationTimeout, maxConnections, NettyIoResources.DEFAULT_CLOSE_MILLIS);
    }

    /** 创建显式连接和关闭预算的 HTTP 服务；所有校验先于资源取得。
     * @param options 网络配置。 @param handler 业务入口。 @param handlerExecutor 外部受管执行器。
     * @param securityMetadataVerifier 安全验证器。 @param ioResources 可空借用 IO，由调用方关闭。
     * @param metadataVerificationTimeout 安全验证期限。 @param maxConnections 正连接上限。
     * @param closeMillis 1..300000 毫秒；本服务监听/连接和独占 IO 共享一次关闭等待期限。
     * @throws IllegalArgumentException 参数非法。 @throws NullPointerException 必需参数为空。 */
    public NettyHttpServer(final ServerOptions options, final HttpRequestHandler handler,
            final Executor handlerExecutor, final SecurityMetadataVerifier securityMetadataVerifier,
            final NettyIoResources ioResources, final java.time.Duration metadataVerificationTimeout,
            final int maxConnections, final long closeMillis) {
        this(options, handler, handlerExecutor, securityMetadataVerifier, ioResources, metadataVerificationTimeout,
                maxConnections, closeMillis, null, 0);
    }

    /**
     * 创建可选 TLS 的受限 HTTP 监听，握手在 HTTP 解码前完成。
     * @param options HTTP 网络配置。 @param handler 请求入口。
     * @param handlerExecutor 外部受管执行器。 @param securityMetadataVerifier 安全验证器。
     * @param ioResources 可空借用 IO。 @param metadataVerificationTimeout 请求安全验证期限。
     * @param maxConnections 正连接上限。 @param closeMillis 关闭预算，单位毫秒。
     * @param tlsContext 服务端上下文，可空。 @param handshakeMillis TLS 握手上限 1..300000 毫秒，明文为 0。
     * @throws IllegalArgumentException 上下文角色或预算非法；构造不取得资源。
     */
    public NettyHttpServer(final ServerOptions options, final HttpRequestHandler handler,
            final Executor handlerExecutor, final SecurityMetadataVerifier securityMetadataVerifier,
            final NettyIoResources ioResources, final java.time.Duration metadataVerificationTimeout,
            final int maxConnections, final long closeMillis, final SslContext tlsContext, final long handshakeMillis) {
        this(options, handler, handlerExecutor, securityMetadataVerifier, ioResources, metadataVerificationTimeout,
                maxConnections, closeMillis, tlsContext, handshakeMillis, null);
    }

    /**
     * 创建可借用跨监听连接预算的 HTTP 入口。调用方负责封存所借预算，监听只释放自己取得的连接。
     * @param options HTTP 配置。 @param handler 请求入口。 @param handlerExecutor 受管执行器。
     * @param securityMetadataVerifier 安全验证器。 @param ioResources 可空借用 IO。
     * @param metadataVerificationTimeout 校验期限。 @param maxConnections 未借用预算时的连接上限。
     * @param closeMillis 关闭预算。 @param tlsContext 可空 TLS 上下文。 @param handshakeMillis 握手期限。
     * @param sharedAdmission 可空借用的连接预算。
     * @throws IllegalArgumentException 配置非法。构造不启动线程或监听。
     */
    public NettyHttpServer(final ServerOptions options, final HttpRequestHandler handler,
            final Executor handlerExecutor, final SecurityMetadataVerifier securityMetadataVerifier,
            final NettyIoResources ioResources, final java.time.Duration metadataVerificationTimeout,
            final int maxConnections, final long closeMillis, final SslContext tlsContext, final long handshakeMillis,
            final NettyConnectionAdmission sharedAdmission) {
        NettyIoResources.validateCloseMillis(closeMillis);
        if (tlsContext == null ? handshakeMillis != 0
                : !tlsContext.isServer() || handshakeMillis < 1 || handshakeMillis > 300000) {
            throw new IllegalArgumentException("invalid HTTP TLS context or handshake budget");
        }
        this.tlsContext = tlsContext;
        this.handshakeMillis = handshakeMillis;
        this.closeMillis = closeMillis;
        if (maxConnections <= 0) throw new IllegalArgumentException("maxConnections must be positive");
        this.maxConnections = maxConnections;
        this.sharedAdmission = sharedAdmission;
        this.metadataVerificationTimeout = Objects.requireNonNull(metadataVerificationTimeout, "verificationTimeout");
        if (metadataVerificationTimeout.isZero() || metadataVerificationTimeout.isNegative()) {
            throw new IllegalArgumentException("metadata verification timeout must be positive");
        }
        metadataVerificationTimeout.toNanos();
        this.borrowedResources = ioResources;
        this.options = Objects.requireNonNull(options, "options");
        if (options.serverType() != ServerType.HTTP) {
            throw new IllegalArgumentException("NettyHttpServer only supports HTTP options");
        }
        if (handler instanceof HttpRequestHandler.WithDeadline) RequestDeadline.after(options.httpRequestTimeout());
        this.handler = Objects.requireNonNull(handler, "handler");
        this.handlerExecutor = Objects.requireNonNull(handlerExecutor, "handlerExecutor");
        this.securityMetadataVerifier = Objects.requireNonNull(
                securityMetadataVerifier, "securityMetadataVerifier");
    }

    /** @return 有效关闭等待预算（毫秒）；线程安全，无状态变更。 */
    public long closeMillis() { return closeMillis; }

    /** @return 最近启动资源的实际终止副本；取消副本不影响 owner，线程安全。
     * 未启动时已完成；stop 超时后仍可未完成，失败不会伪装成成功。 */
    public CompletionStage<Void> termination() { return termination.copy(); }

    /** 停止接入及派发，等待已派发 HTTP 请求写完响应或连接结束。业务执行器归调用方排空。
     * @return 独立完成信号；取消不影响排空，线程安全。 */
    public CompletionStage<Void> drainRequests() {
        NettyServerResources current = resources;
        return current == null ? java.util.concurrent.CompletableFuture.completedFuture(null) : current.drainRequests();
    }

    /**
     * 返回监听地址。
     *
     * @return 监听地址；不可为空；线程安全。
     */
    @Override
    public String bindAddress() {
        InetSocketAddress current = boundAddress.get();
        if (current == null) {
            return options.bindAddress();
        }
        return current.getHostString() + ":" + current.getPort();
    }

    /**
     * 返回实际绑定端口。
     *
     * @return 端口；未启动且未绑定时返回配置端口。
     */
    public int boundPort() {
        InetSocketAddress current = boundAddress.get();
        return current == null ? options.port() : current.getPort();
    }

    /**
     * 返回服务器类型。
     *
     * @return HTTP；不可为空；线程安全。
     */
    @Override
    public ServerType serverType() {
        return ServerType.HTTP;
    }

    /**
     * 启动 HTTP 服务器。
     *
     * @throws ZeroException 启动失败时抛出，必须绑定 ErrorCode。
     */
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

    @Override
    protected void doStart() {
        try {
            NettyServerResources current = new NettyServerResources(options, borrowedResources,
                    closeMillis, sharedAdmission == null ? new NettyConnectionAdmission(maxConnections, 1) : sharedAdmission);
            resources = current;
            termination = current.termination();
            ServerBootstrap bootstrap = new ServerBootstrap()
                    .group(current.io().boss(), current.io().workers())
                    .channel(NettyTransportFactory.serverChannel(options.tuning().transport()))
                    .option(ChannelOption.AUTO_READ, false)
                    .option(ChannelOption.MAX_MESSAGES_PER_READ, 1)
                    .option(ChannelOption.SO_BACKLOG, options.tuning().backlog())
                    .handler(current.acceptGate())
                    .childOption(ChannelOption.WRITE_BUFFER_WATER_MARK, new io.netty.channel.WriteBufferWaterMark(
                            options.tuning().writeLowWaterMark(), options.tuning().writeHighWaterMark()))
                    .childOption(ChannelOption.TCP_NODELAY, true)
                    .childHandler(new ChannelInitializer<SocketChannel>() {
                        @Override
                        protected void initChannel(final SocketChannel channel) {
                            if (!NettyAcceptedChannel.initialize(channel)) return;
                            if (tlsContext != null) {
                                var ssl = tlsContext.newHandler(channel.alloc());
                                ssl.setHandshakeTimeoutMillis(handshakeMillis);
                                channel.pipeline().addLast("ssl", ssl);
                            }
                            NettyHttpRequestGuard guard = new NettyHttpRequestGuard(
                                    options.maxFrameLength(), options.httpRequestTimeout(),
                                    handler instanceof HttpRequestHandler.WithDeadline);
                            channel.pipeline()
                                    .addLast("httpInputDeadline", guard.inputDeadline())
                                    .addLast("httpCodec", new HttpServerCodec())
                                    .addLast("aggregator", new HttpObjectAggregator(options.maxFrameLength()))
                                    .addLast("httpAdmission", guard)
                                    .addLast("httpHandler", new NettyHttpChannelHandler(
                                            handler, handlerExecutor, securityMetadataVerifier, metadataVerificationTimeout))
                                    .addLast("httpFailures", new HttpFailureObserver());
                            NettyAcceptedChannel.registerRequests(channel, () -> guard.drain(channel));
                        }
                    });
            Channel serverChannel = current.bind(bootstrap.bind(options.host(), options.port()));
            boundAddress.set((InetSocketAddress) serverChannel.localAddress());
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
            cleanupAfterFailure(ex);
            throw ZeroException.of(NetErrorCode.START_FAILED, "start netty http server interrupted", ex);
        } catch (Exception ex) {
            cleanupAfterFailure(ex);
            throw ZeroException.of(NetErrorCode.START_FAILED, "start netty http server failed", ex);
        } catch (Error failure) {
            cleanupAfterFailure(failure);
            throw failure;
        }
    }

    /**
     * 停止 HTTP 服务器。
     *
     * @throws ZeroException 停止失败时抛出，必须绑定 ErrorCode。
     */
    @Override
    protected void doStop() {
        try { shutdownGroups(); }
        finally { boundAddress.set(null); }
    }

    /** 启动清理保留原始异常，资源清理失败作为次要诊断。 */
    private void cleanupAfterFailure(final Throwable failure) {
        try { shutdownGroups(); }
        catch (RuntimeException | Error cleanupFailure) {
            if (cleanupFailure != failure) failure.addSuppressed(cleanupFailure);
        } finally { boundAddress.set(null); }
    }

    private void shutdownGroups() {
        if (resources != null) {
            NettyServerResources current = resources;
            current.close();
            if (current.termination().isDone() && !current.termination().isCompletedExceptionally()) resources = null;
        }
    }

    /** HTTP 终端异常观察点；只记录稳定错误码，避免泄露业务异常文本。 */
    private static final class HttpFailureObserver extends io.netty.channel.ChannelInboundHandlerAdapter {
        /** 业务响应已处理，诊断不再传播到 Netty tail。 */
        @Override public void exceptionCaught(final ChannelHandlerContext context, final Throwable cause) {
            String code = cause instanceof ZeroException error ? error.errorCode().code() : NetErrorCode.HANDLER_FAILED.code();
            System.getLogger(NettyHttpServer.class.getName()).log(System.Logger.Level.ERROR, code);
        }
    }

    /**
     * Netty HTTP 请求处理器。
     *
     * @author zn
     */
    static final class NettyHttpChannelHandler extends SimpleChannelInboundHandler<FullHttpRequest> {

        /**
         * HTTP 请求处理器。
         */
        private final HttpRequestHandler handler;

        /**
         * 业务执行器。
         */
        private final Executor handlerExecutor;

        /** Received security metadata verifier. */
        private final SecurityMetadataVerifier securityMetadataVerifier;
    /** 请求级 metadata 校验的独立有界超时，不阻塞 EventLoop。 */
    private final java.time.Duration metadataVerificationTimeout;

        NettyHttpChannelHandler(
                final HttpRequestHandler handler,
                final Executor handlerExecutor,
                final SecurityMetadataVerifier securityMetadataVerifier) {
            this(handler, handlerExecutor, securityMetadataVerifier, java.time.Duration.ofSeconds(3));
        }

        NettyHttpChannelHandler(final HttpRequestHandler handler, final Executor handlerExecutor,
                final SecurityMetadataVerifier securityMetadataVerifier, final java.time.Duration timeout) {
            this.metadataVerificationTimeout = timeout;
            this.handler = Objects.requireNonNull(handler, "handler");
            this.handlerExecutor = Objects.requireNonNull(handlerExecutor, "handlerExecutor");
            this.securityMetadataVerifier = Objects.requireNonNull(
                    securityMetadataVerifier, "securityMetadataVerifier");
        }

        private record AdmittedRequest(HttpRequest request, RequestDeadline deadline) { }

        @Override
        protected void channelRead0(final ChannelHandlerContext context, final FullHttpRequest request) {
            if (hasDuplicateHeaders(request.headers())) {
                writeUnauthorized(context);
                return;
            }
            var admitted = new AdmittedRequest(toZeroRequest(request), handler instanceof HttpRequestHandler.WithDeadline
                    ? NettyHttpRequestGuard.admittedDeadline(context.channel()) : null);
            if (request.headers().getAll(SecurityMetadataHttpCodec.HEADER).size() > 1) {
                writeUnauthorized(context);
                return;
            }
            String encoded = request.headers().get(SecurityMetadataHttpCodec.HEADER);
            try {
                handlerExecutor.execute(() -> verifyAndSubmit(context, admitted, encoded));
            } catch (RuntimeException | Error ex) {
                writeFailure(context, ex);
            }
        }

        private void verifyAndSubmit(
                final ChannelHandlerContext context, final AdmittedRequest request, final String encoded) {
            try {
                if (encoded == null) {
                    invokeHandler(context, request, null);
                    return;
                }
                SecurityMetadataSnapshot snapshot = SecurityMetadataHttpCodec.decode(encoded);
                if (snapshot.expired(java.time.Instant.now()) || snapshot.issuedAt().isAfter(java.time.Instant.now())) {
                    writeUnauthorized(context);
                    return;
                }
                verifyWithinDeadline(context, request, snapshot);
            } catch (RuntimeException invalidMetadata) {
                writeUnauthorized(context);
            } catch (Error failure) {
                writeFailure(context, ZeroException.of(NetErrorCode.HANDLER_FAILED,
                        "HTTP security verifier failed", failure));
            }
        }

        /** 独立完成屏障处理超时/校验竞争；回调只在 EventLoop 提交一次结果。 */
        private void verifyWithinDeadline(final ChannelHandlerContext context,
                final AdmittedRequest request, final SecurityMetadataSnapshot snapshot) {
            var bounded = new java.util.concurrent.CompletableFuture<SecurityContext>();
            var timeout = context.executor().schedule(
                    () -> bounded.completeExceptionally(new java.util.concurrent.TimeoutException("metadata verification")),
                    metadataVerificationTimeout.toNanos(), java.util.concurrent.TimeUnit.NANOSECONDS);
            bounded.whenComplete((identity, failure) -> {
                timeout.cancel(false);
                context.executor().execute(() -> {
                    if (!context.channel().isActive()) return;
                    if (failure != null || identity == null || identity.expired(java.time.Instant.now())) {
                        writeUnauthorized(context);
                    } else {
                        submitHandler(context, request, identity);
                    }
                });
            });
            try {
                CompletionStage<SecurityContext> stage = Objects.requireNonNull(
                        securityMetadataVerifier.verify(snapshot, java.time.Instant.now()), "verification stage");
                stage.whenComplete((identity, failure) -> {
                    if (failure == null) bounded.complete(identity);
                    else bounded.completeExceptionally(failure);
                });
            } catch (RuntimeException | Error failure) {
                bounded.completeExceptionally(failure);
            }
        }

        private void submitHandler(
                final ChannelHandlerContext context, final AdmittedRequest request, final SecurityContext securityContext) {
            try {
                handlerExecutor.execute(() -> invokeHandler(context, request, securityContext));
            } catch (RuntimeException | Error ex) {
                writeFailure(context, ZeroException.of(
                        NetErrorCode.HANDLER_FAILED,
                        "submit HTTP net handler failed",
                        ex));
            }
        }

        private void writeUnauthorized(final ChannelHandlerContext context) {
            context.executor().execute(() -> writeResponse(
                    context, HttpResponse.text(401, "unauthorized")));
        }

        private HttpRequest toZeroRequest(final FullHttpRequest request) {
            byte[] body = new byte[request.content().readableBytes()];
            request.content().getBytes(request.content().readerIndex(), body);
            Map<String, String> headers = new LinkedHashMap<>();
            HttpHeaders nettyHeaders = request.headers();
            nettyHeaders.forEach(entry -> headers.put(entry.getKey(), entry.getValue()));
            return new HttpRequest(request.method().name(), request.uri(), headers, body);
        }

        private boolean hasDuplicateHeaders(final HttpHeaders headers) {
            java.util.Set<String> names = new java.util.HashSet<>();
            for (Map.Entry<String, String> entry : headers) {
                String normalized = entry.getKey().toLowerCase(java.util.Locale.ROOT);
                if (!names.add(normalized)) {
                    return true;
                }
            }
            return false;
        }

        private void invokeHandler(
                final ChannelHandlerContext context, final AdmittedRequest request, final SecurityContext securityContext) {
            try {
                if (!context.channel().isActive()) return;
                if (securityContext != null && securityContext.expired(java.time.Instant.now())) {
                    writeUnauthorized(context);
                    return;
                }
                if (request.deadline() != null) request.deadline().requireRemaining();
                CompletionStage<HttpResponse> stage = securityContext == null
                        ? SecurityContextBridge.without(() -> handleRequest(context, request))
                        : SecurityContextBridge.with(securityContext,
                                () -> handleRequest(context, request));
                stage.whenComplete((response, cause) -> {
                    if (handler instanceof HttpRequestHandler.WithDisconnect && !context.channel().isActive()) return;
                    if (cause != null) {
                        writeFailure(context, cause);
                        return;
                    }
                    context.executor().execute(() -> writeResponseSafely(context, response));
                });
            } catch (RuntimeException | Error ex) {
                writeFailure(context, ZeroException.of(
                        NetErrorCode.HANDLER_FAILED,
                        "HTTP net handler failed",
                        ex));
            }
        }

        private CompletionStage<HttpResponse> handleRequest(
                final ChannelHandlerContext context, final AdmittedRequest request) {
            if (!(handler instanceof HttpRequestHandler.WithDisconnect aware)) {
                return Objects.requireNonNull(handler.handle(request.request()), "handlerStage");
            }
            var disconnected = new CompletableFuture<Void>();
            var close = context.channel().closeFuture();
            ChannelFutureListener listener = ignored -> disconnected.complete(null);
            close.addListener(listener);
            try {
                var signal = disconnected.minimalCompletionStage();
                var stage = Objects.requireNonNull(handler instanceof HttpRequestHandler.WithDeadline timed
                        ? timed.handle(request.request(), signal, Objects.requireNonNull(request.deadline(), "admissionDeadline"))
                        : aware.handle(request.request(), signal), "handlerStage");
                return stage.whenComplete((response, failure) -> close.removeListener(listener));
            } catch (RuntimeException | Error failure) {
                close.removeListener(listener);
                throw failure;
            }
        }

        private void writeResponseSafely(final ChannelHandlerContext context, final HttpResponse response) {
            try {
                writeResponse(context, response);
            } catch (RuntimeException | Error ex) {
                writeFailure(context, ZeroException.of(
                        NetErrorCode.HANDLER_FAILED,
                        "write HTTP response failed",
                        ex));
            }
        }

        private void writeFailure(final ChannelHandlerContext context, final Throwable cause) {
            context.executor().execute(() -> {
                writeResponse(context, HttpResponse.text(500, "internal server error"));
                context.fireExceptionCaught(cause);
            });
        }

        private void writeResponse(final ChannelHandlerContext context, final HttpResponse response) {
            HttpResponse current = Objects.requireNonNull(response, "response");
            FullHttpResponse nettyResponse = new DefaultFullHttpResponse(
                    HttpVersion.HTTP_1_1,
                    HttpResponseStatus.valueOf(current.status()),
                    Unpooled.wrappedBuffer(current.body()));
            current.headers().forEach((key, value) -> nettyResponse.headers().set(key, value));
            nettyResponse.headers().set(HttpHeaderNames.CONTENT_LENGTH, nettyResponse.content().readableBytes());
            context.writeAndFlush(nettyResponse).addListener(future -> {
                if (!future.isSuccess()) {
                    ZeroException failure = ZeroException.of(NetErrorCode.SEND_FAILED,
                            "write HTTP response failed", future.cause());
                    try {
                        // 先传播错误，让后继观察器仍能收到；无论观察器是否抛错都关闭连接。
                        context.fireExceptionCaught(failure);
                    } finally {
                        context.close();
                    }
                }
            });
        }
    }
}
