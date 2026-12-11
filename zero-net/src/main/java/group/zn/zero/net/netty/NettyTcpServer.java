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
import group.zn.zero.net.lifecycle.ProductionNetworkLifecycle;
import group.zn.zero.protocol.codec.ProtocolFrameCodec;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import io.netty.bootstrap.ServerBootstrap;
import io.netty.channel.Channel;
import io.netty.channel.ChannelInitializer;
import io.netty.channel.ChannelOption;
import io.netty.channel.socket.SocketChannel;
import io.netty.handler.codec.LengthFieldPrepender;
import io.netty.handler.ssl.SslContext;
import java.net.InetSocketAddress;
import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicReference;

/**
 * Netty TCP 网络服务器。
 *
 * <p>当前实现用于阶段 2B 本地最小闭环。IO 资源由 NettyIoResources 统一创建和释放，可由 runtime 显式提供。
 * 每个服务器拥有自己的连接；业务处理通过受管 handler executor 执行。
 *
 * @author zn
 */
public final class NettyTcpServer extends AbstractLifecycle implements IServer {

    /**
     * 服务器配置。
     */
    private final ServerOptions options;

    /**
     * 协议帧编解码器。
     */
    private final ProtocolFrameCodec frameCodec;

    /**
     * 协议帧处理器。
     */
    private final ServerFrameHandler frameHandler;

    /**
     * 连接监听器。
     */
    private final ConnectionListener connectionListener;

    /** 业务执行器。 */
    private final Executor handlerExecutor;

    /** 显式注入的 TLS 上下文；为空表示不由该服务器装配 TLS。 */
    private final SslContext tlsContext;

    /** 可选 production lifecycle。 */
    private final ProductionNetworkLifecycle productionLifecycle;

    /**
     * 实际绑定地址。
     */
    private final AtomicReference<InetSocketAddress> boundAddress = new AtomicReference<>();

    /** 组合根借用的 IO 资源；为空时每次启动创建独占组。 */
    private final NettyIoResources borrowedResources;
    /** 本次启动独占的监听与连接生命周期。 */
    private volatile NettyServerResources resources;
    /** 握手前 socket 上限与 TLS 期限。 */
    private final TcpAdmissionOptions admission;
    /** 本服务停止的总等待期限，毫秒。 */
    private final long closeMillis;
    /** 最近一次启动取得的资源实际终止信号；stop 返回不替代该信号。 */
    private volatile java.util.concurrent.CompletableFuture<Void> termination =
            java.util.concurrent.CompletableFuture.completedFuture(null);
    /** 可选共享准入预算；为空时每次启动创建私有预算。 */
    private final NettyConnectionAdmission admissionBudget;
    /** 从 parent 接收到指定终点的绝对初始化期限。 */
    private final NettyInitializationOptions initialization;
    /** 首字节起算的部分应用读取期限。 */
    private final NettyPartialReadOptions partialRead;
    /** 服务明确共享的写期限/额度，不由listener关闭或重启重置。 */
    private final NettyOutboundPolicy outboundPolicy;

    /**
     * 创建 Netty TCP 服务端。
     *
     * @param options 服务器配置；不可为空。
     * @param frameHandler 协议帧处理器；不可为空。
     * @param handlerExecutor 业务执行器；不可为空；调用方负责生命周期。
     */
    public NettyTcpServer(
            final ServerOptions options,
            final ServerFrameHandler frameHandler,
            final Executor handlerExecutor) {
        this(options, new ZeroBinaryFrameCodec(), frameHandler, new ConnectionListener() {
        }, handlerExecutor, null);
    }

    /**
     * 创建 Netty TCP 服务端。
     *
     * @param options 服务器配置；不可为空。
     * @param frameCodec 协议帧编解码器；不可为空。
     * @param frameHandler 协议帧处理器；不可为空。
     * @param handlerExecutor 业务执行器；不可为空；调用方负责生命周期。
     */
    public NettyTcpServer(
            final ServerOptions options,
            final ProtocolFrameCodec frameCodec,
            final ServerFrameHandler frameHandler,
            final ConnectionListener connectionListener,
            final Executor handlerExecutor) {
        this(options, frameCodec, frameHandler, connectionListener, handlerExecutor, null);
    }

    /**
     * 创建显式启用 production lifecycle 的 Netty TCP 服务端。
     *
     * @param options 服务器配置；不可为空。
     * @param frameCodec 协议帧编解码器；不可为空。
     * @param frameHandler 协议帧处理器；不可为空。
     * @param connectionListener 连接监听器；不可为空；仅在 ESTABLISHED 后收到 onOpen。
     * @param handlerExecutor 业务执行器；不可为空；调用方负责生命周期。
     * @param productionLifecycle production lifecycle；不可为空；鉴权和观测执行器由调用方管理。
     */
    public NettyTcpServer(
            final ServerOptions options,
            final ProtocolFrameCodec frameCodec,
            final ServerFrameHandler frameHandler,
            final ConnectionListener connectionListener,
            final Executor handlerExecutor,
            final ProductionNetworkLifecycle productionLifecycle) {
        this(options, frameCodec, frameHandler, connectionListener, handlerExecutor, productionLifecycle, null, null);
    }

    /** 创建显式 TLS 服务；证书由组合根管理，构造不启动线程。 */
    public NettyTcpServer(final ServerOptions options, final ProtocolFrameCodec frameCodec,
            final ServerFrameHandler frameHandler, final ConnectionListener connectionListener,
            final Executor handlerExecutor, final ProductionNetworkLifecycle productionLifecycle,
            final SslContext tlsContext) {
        this(options, frameCodec, frameHandler, connectionListener, handlerExecutor, productionLifecycle,
                Objects.requireNonNull(tlsContext, "tlsContext"), null);
    }

    /**
     * 创建可借用 IO 组的服务；构造不启动线程，组的拥有者负责最终关闭。
     * @param options 服务配置，transport 必须匹配借用组。
     * @param frameCodec 编解码器，不可为空。
     * @param frameHandler 业务处理器，不可为空。
     * @param connectionListener 连接监听器，不可为空。
     * @param handlerExecutor 受管业务执行器，不可为空。
     * @param productionLifecycle 可选连接生命周期。
     * @param tlsContext 可选 TLS 上下文。
     * @param ioResources 借用组；为空时创建独占组。stop 只关闭本服务连接，不关闭借用组。
     * @throws NullPointerException 必填参数为空。
     * @throws IllegalArgumentException 配置类型不是 TCP。
     */
    public NettyTcpServer(final ServerOptions options, final ProtocolFrameCodec frameCodec,
            final ServerFrameHandler frameHandler, final ConnectionListener connectionListener,
            final Executor handlerExecutor, final ProductionNetworkLifecycle productionLifecycle,
            final SslContext tlsContext, final NettyIoResources ioResources) {
        this(options, frameCodec, frameHandler, connectionListener, handlerExecutor, productionLifecycle,
                tlsContext, ioResources, TcpAdmissionOptions.defaults());
    }

    /** 显式握手前准入；其他参数与借用 IO 构造器一致。无启动副作用，线程安全。
     * @param admission socket 容量和 TLS 握手期限；不可为空 */
    public NettyTcpServer(final ServerOptions options, final ProtocolFrameCodec frameCodec,
            final ServerFrameHandler frameHandler, final ConnectionListener connectionListener,
            final Executor handlerExecutor, final ProductionNetworkLifecycle productionLifecycle,
            final SslContext tlsContext, final NettyIoResources ioResources, final TcpAdmissionOptions admission) {
        this(options, frameCodec, frameHandler, connectionListener, handlerExecutor, productionLifecycle,
                tlsContext, ioResources, admission, NettyIoResources.DEFAULT_CLOSE_MILLIS);
    }

    /**
     * 显式配置服务关闭期限；其余参数契约与握手准入构造器一致，构造不取得资源。
     * @param closeMillis 监听、子连接和自有 IO 组的单次停止总等待期限，1..300000 毫秒。
     *        借用组仍由调用方关闭，其期限由 NettyIoResources.open 配置。
     * @throws IllegalArgumentException 期限越界或配置类型不是 TCP。
     * @throws NullPointerException 必填参数为空。
     */
    public NettyTcpServer(final ServerOptions options, final ProtocolFrameCodec frameCodec,
            final ServerFrameHandler frameHandler, final ConnectionListener connectionListener,
            final Executor handlerExecutor, final ProductionNetworkLifecycle productionLifecycle,
            final SslContext tlsContext, final NettyIoResources ioResources, final TcpAdmissionOptions admission,
            final long closeMillis) {
        this(options, frameCodec, frameHandler, connectionListener, handlerExecutor, productionLifecycle,
                tlsContext, ioResources, admission, closeMillis, null);
    }

    /**
     * 借用同一服务的共享流连接预算；构造不取得资源，其他参数同关闭期限构造器。
     * @param admissionBudget 可选共享预算；容量必须等于 admission.maxConnections，null 使用私有预算。
     * @throws IllegalArgumentException 两处容量不一致或其他配置非法；在取得资源前拒绝。
     */
    public NettyTcpServer(final ServerOptions options, final ProtocolFrameCodec frameCodec,
            final ServerFrameHandler frameHandler, final ConnectionListener connectionListener,
            final Executor handlerExecutor, final ProductionNetworkLifecycle productionLifecycle,
            final SslContext tlsContext, final NettyIoResources ioResources, final TcpAdmissionOptions admission,
            final long closeMillis, final NettyConnectionAdmission admissionBudget) {
        this(options, frameCodec, frameHandler, connectionListener, handlerExecutor, productionLifecycle,
                tlsContext, ioResources, admission, closeMillis, admissionBudget, NettyInitializationOptions.defaults());
    }

    /**
     * 配置 accept 起的初始化期限；其他参数与共享准入构造器一致，构造不取得资源。
     * @param initialization 绝对期限与终点；应用认证模式必须由可信层显式确认后才能派发业务。
     * @throws NullPointerException 必填参数为空。
     * @throws IllegalArgumentException 配置非法；在取得 IO/端口之前拒绝。
     */
    public NettyTcpServer(final ServerOptions options, final ProtocolFrameCodec frameCodec,
            final ServerFrameHandler frameHandler, final ConnectionListener connectionListener,
            final Executor handlerExecutor, final ProductionNetworkLifecycle productionLifecycle,
            final SslContext tlsContext, final NettyIoResources ioResources, final TcpAdmissionOptions admission,
            final long closeMillis, final NettyConnectionAdmission admissionBudget,
            final NettyInitializationOptions initialization) {
        this(options, frameCodec, frameHandler, connectionListener, handlerExecutor, productionLifecycle,
                tlsContext, ioResources, admission, closeMillis, admissionBudget, initialization, NettyPartialReadOptions.defaults());
    }

    /**
     * 显式配置部分应用帧读取期限；其余契约与初始化构造器相同，构造不取得资源。
     * @param partialRead 从首字节起算；后续进展不续期，完整帧后的业务/写出不计入。
     * @throws NullPointerException 必填参数为空。
     * @throws IllegalArgumentException 配置非法，在取得资源前拒绝。
     */
    public NettyTcpServer(final ServerOptions options, final ProtocolFrameCodec frameCodec,
            final ServerFrameHandler frameHandler, final ConnectionListener connectionListener,
            final Executor handlerExecutor, final ProductionNetworkLifecycle productionLifecycle,
            final SslContext tlsContext, final NettyIoResources ioResources, final TcpAdmissionOptions admission,
            final long closeMillis, final NettyConnectionAdmission admissionBudget,
            final NettyInitializationOptions initialization, final NettyPartialReadOptions partialRead) {
        this(options, frameCodec, frameHandler, connectionListener, handlerExecutor, productionLifecycle,
                tlsContext, ioResources, admission, closeMillis, admissionBudget, initialization, partialRead,
                new NettyOutboundPolicy(java.time.Duration.ofSeconds(10), options.tuning().maxPendingBytesTotal()));
    }

    /**
     * 显式借用服务出站额度，允许TCP/WS共用；其余契约与部分读取构造器相同。
     * @param outboundPolicy 写期限及总额度；不取得线程，关闭listener不重置计数，未结束写继续占额。
     * @throws NullPointerException 必填参数为空。
     * @throws IllegalArgumentException 策略与options总额度不一致或其他配置非法；取得IO前拒绝。
     */
    public NettyTcpServer(final ServerOptions options, final ProtocolFrameCodec frameCodec,
            final ServerFrameHandler frameHandler, final ConnectionListener connectionListener,
            final Executor handlerExecutor, final ProductionNetworkLifecycle productionLifecycle,
            final SslContext tlsContext, final NettyIoResources ioResources, final TcpAdmissionOptions admission,
            final long closeMillis, final NettyConnectionAdmission admissionBudget,
            final NettyInitializationOptions initialization, final NettyPartialReadOptions partialRead,
            final NettyOutboundPolicy outboundPolicy) {
        NettyIoResources.validateCloseMillis(closeMillis);
        this.outboundPolicy = Objects.requireNonNull(outboundPolicy, "outboundPolicy");
        outboundPolicy.validate(Objects.requireNonNull(options, "options"));
        this.initialization = Objects.requireNonNull(initialization, "initialization");
        this.partialRead = Objects.requireNonNull(partialRead, "partialRead");
        this.closeMillis = closeMillis;
        this.options = Objects.requireNonNull(options, "options");
        if (options.serverType() != ServerType.TCP) throw new IllegalArgumentException("TCP options required");
        this.frameCodec = Objects.requireNonNull(frameCodec, "frameCodec");
        this.frameHandler = Objects.requireNonNull(frameHandler, "frameHandler");
        this.connectionListener = Objects.requireNonNull(connectionListener, "connectionListener");
        this.handlerExecutor = Objects.requireNonNull(handlerExecutor, "handlerExecutor");
        this.productionLifecycle = productionLifecycle;
        this.tlsContext = tlsContext;
        this.borrowedResources = ioResources;
        this.admission = Objects.requireNonNull(admission, "admission");
        if (admissionBudget != null && admissionBudget.maxConnections() != admission.maxConnections()) {
            throw new IllegalArgumentException("shared connection capacity must match TCP admission options");
        }
        this.admissionBudget = admissionBudget;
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
     * @return TCP；不可为空；线程安全。
     */
    @Override
    public ServerType serverType() {
        return ServerType.TCP;
    }

    /**
     * 返回服务器配置。
     *
     * @return 配置；不可为空；线程安全。
     */
    public ServerOptions options() {
        return options;
    }

    /**
     * 返回可选 production lifecycle。
     *
     * @return lifecycle；不可为空；为空表示 local 兼容路径；线程安全。
     */
    public Optional<ProductionNetworkLifecycle> productionLifecycle() {
        return Optional.ofNullable(productionLifecycle);
    }

    /** @return 不可变有效关闭期限，毫秒；线程安全。 */
    public long closeMillis() { return closeMillis; }

    /**
     * 最近一次启动取得的连接和自有组实际终止信号；未启动时已完成，借用组不在其中。
     * IO 线程调用 stop 仅发起关闭，应观察该信号；取消返回的副本不取消实际清理。
     * @return 独立完成信号，线程安全；关闭失败保留异常。
     */
    public java.util.concurrent.CompletionStage<Void> termination() { return termination.copy(); }

    /**
     * 非阻塞停止本监听器接入，保留已有连接供业务排空；不关闭借用 IO 或其他 listener。
     * @return parent 真关闭并越过 accept 屏障的独立信号；不代表 children 已终止，取消副本不取消清理。
     */
    public java.util.concurrent.CompletionStage<Void> stopAccepting() {
        NettyServerResources current = resources;
        return current == null ? java.util.concurrent.CompletableFuture.completedFuture(null) : current.stopAccepting();
    }

    /** 停止接入和新应用帧，等待已接纳帧处理及响应写入结束；不关闭已有连接。
     * @return 独立排空信号，取消不影响实际请求。线程安全，重复调用不重开准入。
     */
    public java.util.concurrent.CompletionStage<Void> drainRequests() {
        NettyServerResources current = resources;
        return current == null ? java.util.concurrent.CompletableFuture.completedFuture(null) : current.drainRequests();
    }

    /** 旧资源未收敛不能覆盖 owner；正常 RUNNING/STARTING 重复启动仍幂等。 */
    @Override protected void beforeStartRequest() {
        if (state() != group.zn.zero.core.lifecycle.LifecycleState.RUNNING
                && state() != group.zn.zero.core.lifecycle.LifecycleState.STARTING && resources != null) {
            var previous = resources.termination();
            if (!previous.isDone() || previous.isCompletedExceptionally()) {
                throw ZeroException.of(NetErrorCode.INVALID_LIFECYCLE_STATE, "previous network resources have not terminated successfully", null);
            }
        }
    }

    /**
     * 启动 Netty TCP 服务。
     *
     * @throws ZeroException 启动失败时抛出，必须绑定 ErrorCode。
     */
    @Override
    protected void doStart() {
        try {
            var budget = admissionBudget == null ? new NettyConnectionAdmission(admission.maxConnections(), 1) : admissionBudget;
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
                    .childOption(ChannelOption.TCP_NODELAY, true)
                    .childOption(ChannelOption.SO_KEEPALIVE, true)
                    .childHandler(new ChannelInitializer<SocketChannel>() {
                        @Override
                        protected void initChannel(final SocketChannel channel) {
                            if (!NettyAcceptedChannel.initialize(channel)) return;
                            if (tlsContext != null) {
                                var ssl = tlsContext.newHandler(channel.alloc());
                                ssl.setHandshakeTimeoutMillis(admission.tlsHandshakeTimeout().toMillis());
                                channel.pipeline().addLast("ssl", ssl);
                            }
                            if (options.tuning().flushConsolidationLimit() > 0) {
                                channel.pipeline().addLast("flushConsolidation", new io.netty.handler.flush.FlushConsolidationHandler(
                                        options.tuning().flushConsolidationLimit(), true));
                            }
                            channel.pipeline()
                                    .addLast("lengthDecoder", new NettyLengthFrameDecoder(options.maxFrameLength(), partialRead))
                                    .addLast("frameDecoder", new NettyProtocolFrameDecoder(frameCodec))
                                    .addLast("lengthEncoder", new LengthFieldPrepender(4))
                                    .addLast("frameEncoder", new NettyProtocolFrameEncoder(frameCodec, options.maxFrameLength() - 4))
                                    .addLast("frameHandler", new NettyFrameChannelHandler(
                                            frameHandler,
                                            connectionListener,
                                            handlerExecutor,
                                            productionLifecycle, options, frameCodec, outboundPolicy));
                        }
                    });
            Channel serverChannel = current.bind(bootstrap.bind(options.host(), options.port()));
            boundAddress.set((InetSocketAddress) serverChannel.localAddress());
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
            cleanupAfterFailure(ex);
            throw ZeroException.of(NetErrorCode.START_FAILED, "start netty tcp server interrupted", ex);
        } catch (Exception ex) {
            cleanupAfterFailure(ex);
            throw ZeroException.of(NetErrorCode.START_FAILED, "start netty tcp server failed", ex);
        } catch (Error failure) {
            cleanupAfterFailure(failure);
            throw failure;
        }
    }

    /**
     * 停止 Netty TCP 服务。
     *
     * @throws ZeroException 停止失败时抛出，必须绑定 ErrorCode。
     */
    @Override
    protected void doStop() {
        try { shutdownGroups(); }
        finally { boundAddress.set(null); }
    }

    private void shutdownGroups() {
        if (resources != null) {
            NettyServerResources current = resources;
            current.close();
            if (current.termination().isDone() && !current.termination().isCompletedExceptionally()) resources = null;
        }
    }

    private void cleanupAfterFailure(final Throwable failure) {
        try { shutdownGroups(); }
        catch (RuntimeException | Error cleanup) {
            if (cleanup != failure) failure.addSuppressed(cleanup);
        }
    }

}
