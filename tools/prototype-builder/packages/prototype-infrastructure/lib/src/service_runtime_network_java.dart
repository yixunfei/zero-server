const serviceProtocolJava = r'''package group.zn.zero.prototype;

import group.zn.zero.protocol.ProtocolFrame;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.CharacterCodingException;

/** v2认证JSON协议：910001/version2，8字节正关联号；推送关联号0，严格有界UTF8。 @author zn */
public final class ServiceProtocol {
    public static final int TEXT_BYTES = ServiceJson.TEXT_BYTES;
    public static final int FRAME_BYTES = 131104;
    private ServiceProtocol() { }
    /** 关联号+JSON，不包含线程本地上下文。 */
    public record Request(long id, String json) { }
    /** 拒绝旧版本/扩展/无效UTF8，不能将错误编码当成用户身份。 */
    public static Request decode(final ProtocolFrame frame) {
        if (frame.protocolId() != 910001 || frame.protocolVersion() != 2 || frame.flags() != 0 || frame.extensionLength() != 0
                || frame.payloadLength() <= 8 || frame.payloadLength() > TEXT_BYTES + 8) throw new IllegalArgumentException("INVALID_FRAME");
        var buffer = ByteBuffer.wrap(frame.payload()); long id = buffer.getLong();
        if (id <= 0) throw new IllegalArgumentException("INVALID_REQUEST_ID");
        try {
            return new Request(id, StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT).decode(buffer).toString());
        } catch (CharacterCodingException failure) { throw new IllegalArgumentException("INVALID_UTF8"); }
    }
    /** 有界不可变响应，0号仅供推送；输出超限明确失败。 */
    public static ProtocolFrame encode(final long id, final String json) {
        if (id < 0 || json == null || json.length() > TEXT_BYTES) throw new IllegalArgumentException("RESPONSE_TOO_LARGE");
        try {
            var bytes = StandardCharsets.UTF_8.newEncoder().encode(java.nio.CharBuffer.wrap(json));
            if (bytes.remaining() > TEXT_BYTES) throw new IllegalArgumentException("RESPONSE_TOO_LARGE");
            return new ProtocolFrame(910001, 2, 0, new byte[0], ByteBuffer.allocate(8 + bytes.remaining()).putLong(id).put(bytes).array());
        } catch (CharacterCodingException failure) { throw new IllegalArgumentException("INVALID_OUTPUT"); }
    }
}
''';

String serviceNetworkJava(bool push,
        {bool discovery = false, bool ingress = false, bool moduleIngress = false,
        bool kcp = false, bool logQuery = false, bool webIngress = false}) =>
    _network
        .replaceAll('@WEB_IMPORT@', webIngress ? 'import group.zn.zero.net.netty.NettyHttpServer;\n' : '')
        .replaceAll('@WEB_ADMISSION@', webIngress ? ' + (settings.has(id + ".http.port") ? 1 : 0)' : '')
        .replaceAll('@WEB_CREATE@', webIngress ? _webCreate : '')
        .replaceAll('@WEB_PORT_ARGUMENT@', moduleIngress ? ', this.modulePorts' : '')
        .replaceAll('@WEB_PORT@', webIngress ? '        if (server instanceof NettyHttpServer http) return http.boundPort();\n' : '')
        .replaceAll('@WEB_DRAIN@', webIngress ? '                else if (listener instanceof NettyHttpServer http) draining.add(http.drainRequests());\n' : '')
        .replaceAll('@LOG_QUERY_FIELD@', logQuery ? '    private final ServiceLogQueryRuntime logQueries;\n' : '')
        .replaceAll('@LOG_QUERY_PARAMETER@', logQuery ? ', final ServiceLogQueryRuntime logQueries' : '')
        .replaceAll('@LOG_QUERY_DEFAULT@', logQuery ? ', null' : '')
        .replaceAll('@LOG_QUERY_ASSIGNMENT@', logQuery ? ' this.logQueries = logQueries;' : '')
        .replaceAll('@LOG_QUERY_DISPATCH@', logQuery ? _logQueryDispatch : '')
        .replaceAll('@KCP_TLS_FIELD@', kcp ? _kcpTlsField : '')
        .replaceAll('@KCP_TLS_PARAMETER@', kcp ? ', final NettyTlsIdentity kcpTls' : '')
        .replaceAll('@KCP_TLS_ASSIGNMENT@', kcp ? ' this.kcpTls = kcpTls;' : '')
        .replaceAll('@KCP_TLS_LOCAL@', kcp ? '        NettyTlsIdentity kcpTls = null;\n' : '')
        .replaceAll('@KCP_TLS_CAPTURE@', kcp ? '\n            if (prefix.endsWith(".kcp")) kcpTls = material;' : '')
        .replaceAll('@KCP_TLS_ARGUMENT@', kcp ? ', kcpTls' : '')
        .replaceAll('@KCP_SETTINGS_VALIDATE@', kcp ? _kcpSettingsValidate : '')
        .replaceAll('@KCP_ADMISSION@', kcp ? ' + (prepared.kcpTls == null ? 0 : 1)' : '')
        .replaceAll('@KCP_CREATE@', kcp ? _kcpCreate : '')
        .replaceAll('@KCP_PROTOCOL@', kcp ? _kcpProtocol : '')
        .replaceAll('@KCP_KEYS@', kcp ? 'datagram ? Set.of("request") : ' : '')
        .replaceAll('@KCP_SUBJECT@', kcp ? 'datagram ? ServiceKcpEndpoint.subject(connection) : ' : '')
        .replaceAll('@KCP_INITIALIZATION@', kcp ? '!datagram && (' : '')
        .replaceAll('@KCP_INITIALIZATION_END@', kcp ? ')' : '')
        .replaceAll('@KCP_TYPED_ONLY@', kcp ? _kcpTypedOnly : '')
        .replaceAll('@KCP_PORT@', kcp ? _kcpPort : '')
        .replaceAll('@KCP_DRAIN@', kcp ? _kcpDrain : '')
        .replaceAll(
            '@PUSH_IMPORT@',
            push
                ? 'import group.zn.zero.statesync.BoundedTopicSnapshots;\n'
                    'import group.zn.zero.statesync.TopicSnapshotException;'
                : '')
        .replaceAll('@PUSH_FIELDS@', push ? _pushFields : '')
        .replaceAll(
            '@PUSH_INIT@',
            push
                ? '''maxPushDeliveries = resources.spec().topicSnapshots()
            ? settings.number(id + ".runtime.topics.maxSubscriptions") : 0;'''
                : '')
        .replaceAll('@PUSH_METHODS@', push ? _pushMethods : '')
        .replaceAll('@PUSH_SEAL@', push ? 'sealPushes();' : '')
        .replaceAll(
            '@DISCOVERY_DRAIN@',
            discovery
                ? '''/** 保留停止接入的同一时刻作为网络排空起点。 */
    long drainDeadline(final long started) {
        return started + TimeUnit.MILLISECONDS.toNanos(number("drainMillis"));
    }
    '''
                : '')
        .replaceAll(
            '@PUSH_AWAIT@',
            push
                ? 'failure = await(pushDeliveriesDrained(), drainDeadline, failure);'
                : '')
        .replaceAll(
            '@PUSH_TRANSPORT@', push ? 'transportClosedDeliveries(state);' : '')
        .replaceAll(
            '@SUB_FIELD@',
            push
                ? 'private volatile BoundedTopicSnapshots.Subscription subscription;'
                : '')
        .replaceAll(
            '@SUB_CLOSE@',
            push
                ? '''var subscription = state.subscription;
        if (subscription == null || !state.transportClosed.get()
                || !state.subscriptionReleaseClaim.compareAndSet(false, true)) return;
        try {
            subscription.close();
            subscription.releaseAfterTransportClosed(CompletableFuture.completedFuture(null));
        } catch (RuntimeException | Error failure) { recordConnectionCloseFailure(failure); }'''
                : '')
        .replaceAll('@TYPED_INGRESS@', ingress ? _typedIngress : '')
        .replaceAll('@PORT_FIELD@', moduleIngress
            ? '    private final ServiceOperationDispatch.ModuleIngressHandler modulePorts;\n'
            : '')
        .replaceAll('@PORT_PARAMETER@', moduleIngress
            ? ', final ServiceOperationDispatch.ModuleIngressHandler modulePorts'
            : '')
        .replaceAll('@PORT_DEFAULT@', moduleIngress ? ', null' : '')
        .replaceAll('@PORT_INIT@', moduleIngress ? _modulePortsInit : '')
        .replaceAll('@PORT_ARGUMENT@', moduleIngress ? ', modulePorts' : '')
        .replaceAll(
            '@SUBSCRIBE@',
            push
                ? '''if ("subscribe".equals(operation) && resources.spec().topicSnapshots()) {
                if (state.subscription != null) return CompletableFuture.completedFuture(ServiceJson.error("ALREADY_SUBSCRIBED"));
                var grant = ServiceSubscriptions.resolve(resources, subject, body.deepCopy());
                try {
                    state.subscription = resources.topics().subscribe(grant.topic(),
                        snapshot -> deliverAuthorized(state, grant.authorize(), snapshot));
                } catch (TopicSnapshotException failure) {
                    if (failure.code() != TopicSnapshotException.Code.SUBSCRIPTION_LIMIT) throw failure;
                    return CompletableFuture.completedFuture(ServiceJson.error(failure.code().name()));
                }
                state.subscription.closed().whenComplete((reason, failure) -> closeConnection(state));
                // 首次同步投递可能已触发onClose；赋值与onClose至少一方看到另一方的volatile/atomic写入。
                releaseSubscription(state);
                if (state.transportClosed.get() || state.subscription.closeReason() != null) return CompletableFuture.completedFuture(ServiceJson.error("SUBSCRIPTION_REJECTED"));
                var accepted = new com.google.gson.JsonObject(); accepted.addProperty("subscribed", true);
                return CompletableFuture.completedFuture(ServiceJson.success(accepted));
            }'''
                : '');

const _typedIngress =
    r'''if (ServiceOperationDispatch.isProtocolSelector(operation)) {
            return ServiceOperationDispatch.receive(id, state.connection.serverType(), operation,
                    subject, body, context, business@PORT_ARGUMENT@);
        }
        ''';

const _logQueryDispatch = r'''if (ServiceLogQueryRuntime.OPERATION.equals(operation)) {
            if (logQueries == null || state.connection.serverType() != ServerType.TCP) {
                return CompletableFuture.completedFuture(ServiceJson.error("LOG_QUERY_NOT_SELECTED"));
            }
            return logQueries.read(id, subject, body, context);
        }
        ''';

const _pushFields = r'''/** 同一配置同时限制订阅槽与真实授权/发送任务，两者独立计数。 */
    private final int maxPushDeliveries;
    private final Object pushLock = new Object();
    private final Set<PushDelivery> pushDeliveries = new java.util.HashSet<>();
    private final CompletableFuture<Void> pushesDrained = new CompletableFuture<>();
    private boolean pushesSealed;''';

const _pushMethods = r'''/** Hub回调只取得有界任务预算；ACL/编码/发送均由现有受管remoteIO域执行。 */
    private CompletionStage<Void> deliverAuthorized(final ConnectionState state, final Runnable authorize,
            final group.zn.zero.statesync.TopicSnapshot snapshot) {
        PushDelivery delivery;
        synchronized (pushLock) {
            if (closed || pushesSealed || state.transportClosed.get() || state.closeRequested.get()
                    || pushDeliveries.size() >= maxPushDeliveries) {
                return CompletableFuture.<Void>failedFuture(new IllegalStateException("SUBSCRIPTION_DELIVERY_REJECTED")).minimalCompletionStage();
            }
            delivery = new PushDelivery(state, authorize, snapshot);
            pushDeliveries.add(delivery);
        }
        try { runtime.remoteIoExecutor().execute(delivery::run); }
        catch (RuntimeException | Error failure) { delivery.rejected(failure); }
        return delivery.completion.minimalCompletionStage();
    }
    /** 实际传输关闭不会结束仍在阻塞ACL/发送调用中的worker；先通知有界任务再让它们自行判断。 */
    private void transportClosedDeliveries(final ConnectionState state) {
        List<PushDelivery> snapshot;
        synchronized (pushLock) { snapshot = pushDeliveries.stream().filter(task -> task.state == state).toList(); }
        snapshot.forEach(PushDelivery::finishIfReady);
    }
    private void sealPushes() {
        synchronized (pushLock) { pushesSealed = true; }
        signalPushesDrained();
    }
    private void signalPushesDrained() {
        boolean ready;
        synchronized (pushLock) { ready = pushesSealed && pushDeliveries.isEmpty(); }
        if (ready) pushesDrained.complete(null);
    }
    /** @return 实际授权/发送任务数，与连接/Hub订阅槽不同，取消或重连不提前释放。 */
    public int activePushDeliveries() { synchronized (pushLock) { return pushDeliveries.size(); } }
    /** @return seal后所有真实任务结束的只读stage；不是仅取消观察或连接断开的证明。 */
    public CompletionStage<Void> pushDeliveriesDrained() { return pushesDrained.minimalCompletionStage(); }

    /** 一个独立预算槽；worker退出和真实IO结束必须同时满足，不持锁运行外部代码。 */
    private final class PushDelivery {
        private final ConnectionState state;
        private final Runnable authorize;
        private final group.zn.zero.statesync.TopicSnapshot snapshot;
        private final CompletableFuture<Void> completion = new CompletableFuture<>();
        private boolean workerExited;
        private boolean sendStarted;
        private boolean ioEnded;
        private boolean finished;
        private Throwable failure;
        private PushDelivery(final ConnectionState state, final Runnable authorize,
                final group.zn.zero.statesync.TopicSnapshot snapshot) {
            this.state = state; this.authorize = authorize; this.snapshot = snapshot;
        }
        private void run() {
            try {
                requireLive();
                authorize.run();
                requireLive();
                var event = new com.google.gson.JsonObject(); event.addProperty("event", "snapshot");
                event.addProperty("version", Long.toString(snapshot.version()));
                event.addProperty("payloadBase64", java.util.Base64.getEncoder().encodeToString(snapshot.payload()));
                var frame = ServiceProtocol.encode(0, event.toString());
                synchronized (pushLock) { requireLive(); sendStarted = true; }
                state.lastActivity = System.nanoTime();
                var actual = java.util.Objects.requireNonNull(state.connection.sendFrame(frame), "actual send stage");
                java.util.Objects.requireNonNull(actual.whenComplete((ignored, error) -> sent(error)), "send observation stage");
            } catch (RuntimeException | Error error) { failed(error); }
            finally {
                synchronized (pushLock) { workerExited = true; }
                finishIfReady();
            }
        }
        private void requireLive() {
            if (closed || state.transportClosed.get() || state.closeRequested.get()) {
                throw new IllegalStateException("SUBSCRIPTION_CLOSED");
            }
        }
        private void rejected(final Throwable error) {
            synchronized (pushLock) { workerExited = true; }
            failed(error); finishIfReady();
        }
        private void failed(final Throwable error) {
            synchronized (pushLock) { if (failure == null) failure = error; }
            closeConnection(state);
        }
        private void sent(final Throwable error) {
            Throwable cause = error;
            while (cause instanceof java.util.concurrent.CompletionException && cause.getCause() != null) cause = cause.getCause();
            synchronized (pushLock) {
                if (!(cause instanceof java.util.concurrent.CancellationException)) ioEnded = true;
                if (error != null && failure == null) failure = error;
            }
            if (error != null) closeConnection(state);
            finishIfReady();
        }
        private void finishIfReady() {
            Throwable result;
            synchronized (pushLock) {
                if (finished || !workerExited || sendStarted && !ioEnded && !state.transportClosed.get()) return;
                finished = true; result = failure;
                if (result == null && state.transportClosed.get() && sendStarted && !ioEnded) {
                    result = new IllegalStateException("SUBSCRIPTION_TRANSPORT_CLOSED");
                }
                pushDeliveries.remove(this);
            }
            if (result == null) completion.complete(null); else completion.completeExceptionally(result);
            signalPushesDrained();
        }
    }
''';

const _network = r'''package group.zn.zero.prototype;

import group.zn.zero.net.BoundedFrameHandler;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.ConnectionInitialization;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.IServer;
import group.zn.zero.net.NetworkTuning;
import group.zn.zero.net.NetworkTransport;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.ServerFrameHandler;
import group.zn.zero.net.RequestDeadline;
import group.zn.zero.net.netty.NettyIoResources;
import group.zn.zero.net.netty.NettyConnectionAdmission;
import group.zn.zero.net.netty.NettyInitializationOptions;
import group.zn.zero.net.netty.NettyPartialReadOptions;
import group.zn.zero.net.netty.NettyOutboundPolicy;
@WEB_IMPORT@import group.zn.zero.net.netty.NettyTcpServer;
import group.zn.zero.net.netty.NettyWebSocketServer;
import group.zn.zero.net.netty.NettyTlsIdentity;
import group.zn.zero.net.netty.TcpAdmissionOptions;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
@PUSH_IMPORT@
import java.time.Duration;
import java.util.EnumMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;

/** 每个服务的有界接入组合；资源/连接只有本对象拥有，用户业务仅借用身份和业务资源。 @author zn */
public final class ServiceNetwork implements AutoCloseable, ConnectionListener, ServerFrameHandler {
    /** 只由prepare建立的无线程材料快照，与本次不可变配置及服务绑定。 */
    public static final class Prepared {
        private final String id;
        private final ServiceSettings settings;
        private final Map<String, io.netty.handler.ssl.SslContext> tls;
@KCP_TLS_FIELD@        private Prepared(final String id, final ServiceSettings settings, final Map<String, io.netty.handler.ssl.SslContext> tls@KCP_TLS_PARAMETER@) {
            this.id = id; this.settings = settings; this.tls = Map.copyOf(tls);@KCP_TLS_ASSIGNMENT@
        }
    }
    /** 全部所选材料先于线程/监听/业务工厂读取；未选或明文入口不读材料，不降级。 */
    public static Prepared prepare(final String id, final ServiceSettings settings) {
        validate(id, settings);
        var contexts = new LinkedHashMap<String, io.netty.handler.ssl.SslContext>();
@KCP_TLS_LOCAL@        var loaded = new LinkedHashMap<List<java.nio.file.Path>, NettyTlsIdentity>();
        for (String prefix : ServiceEndpoints.forService(id)) if (ServiceEndpoints.tls(prefix)) {
            String store = settings.text(prefix + ".tls.keyStoreFile"), password = settings.text(prefix + ".tls.passwordFile");
            if (store.isBlank() || password.isBlank()) throw new IllegalArgumentException("external TLS material files required");
            var paths = List.of(java.nio.file.Path.of(store).toAbsolutePath().normalize(),
                    java.nio.file.Path.of(password).toAbsolutePath().normalize());
            NettyTlsIdentity material = loaded.get(paths);
            if (material == null) {
                try { material = NettyTlsIdentity.loadPkcs12(paths.get(0), paths.get(1)); }
                catch (java.io.IOException failure) { throw new java.io.UncheckedIOException("TLS material preflight failed", failure); }
                catch (java.security.GeneralSecurityException failure) { throw new IllegalArgumentException("invalid TLS material", failure); }
                loaded.put(paths, material);
            }
            contexts.put(prefix, material.context());@KCP_TLS_CAPTURE@
        }
        return new Prepared(id, settings, contexts@KCP_TLS_ARGUMENT@);
    }
    private final String id;
    private final ServiceSettings settings;
    private final ServiceCredentials credentials;
    private final ServiceResources resources;
    private final ServiceBusiness business;
@PORT_FIELD@@LOG_QUERY_FIELD@    private final NettyConnectionAdmission admission;
    private final Map<ServerType, IServer> listeners = new EnumMap<>(ServerType.class);
    private final Map<String, ConnectionState> connections = new LinkedHashMap<>();
    private final ZeroRuntimeExecutors runtime;
    private final boolean ownsRuntime;
    private final BoundedFrameHandler handler;
    private final java.util.concurrent.ScheduledExecutorService timer;
    private java.util.concurrent.ScheduledFuture<?> idleTask;
    private NettyIoResources io;
    private volatile boolean closed;
    private List<CompletionStage<Void>> requestDrains;
    private boolean closeCompleted;
    private Throwable closeFailure;
    private final java.util.concurrent.atomic.AtomicReference<Throwable> firstConnectionCloseFailure = new java.util.concurrent.atomic.AtomicReference<>();
    private final java.util.concurrent.atomic.AtomicLong connectionCloseFailures = new java.util.concurrent.atomic.AtomicLong();
    private final CompletableFuture<Void> connectionCloseFailure = new CompletableFuture<>();
    private final java.util.concurrent.atomic.AtomicInteger pendingCloseAttempts = new java.util.concurrent.atomic.AtomicInteger();
    private final CompletableFuture<Void> closeAttemptsDrained = new CompletableFuture<>();
    private volatile boolean closeAttemptsSealed;
    @PUSH_FIELDS@

    /** 全量检查端口、地址、参数；不取得线程或监听。 */
    public static void validate(final String id, final ServiceSettings settings) {
        for (String parameter : List.of("maxConnections", "maxInflight", "initializationTimeoutMillis", "partialReadTimeoutMillis",
                "writeTimeoutMillis", "maxPendingBytesPerConnection", "maxPendingBytesTotal",
                "totalRequestTimeoutMillis", "maxInboundFramesPerConnection", "maxInboundBytesPerConnection",
                "requestTimeoutMillis", "idleTimeoutMillis", "drainMillis", "closeMillis")) {
            settings.number(id + ".runtime.network." + parameter);
        }
        var endpoints = ServiceEndpoints.forService(id);
        for (String prefix : endpoints) {
            settings.text(prefix + ".host"); settings.number(prefix + ".port");
@KCP_SETTINGS_VALIDATE@            if (ServiceEndpoints.tls(prefix)) {
                settings.text(prefix + ".tls.keyStoreFile"); settings.text(prefix + ".tls.passwordFile");
            }
        }
        if (endpoints.isEmpty()) throw new IllegalArgumentException("remote service requires a selected endpoint");
    }
    /** 身份材料必须已验证；构造失败反向回滚，不保留监听或执行器。 */
    public ServiceNetwork(final String id, final ServiceSettings settings, final ServiceCredentials credentials,
            final ServiceResources resources, final ServiceBusiness business) {
        this(id, settings, credentials, resources, business, prepare(id, settings));
    }
    /** 复用同一配置的预检材料；不能借用其他服务或旧配置的预检结果。 */
    public ServiceNetwork(final String id, final ServiceSettings settings, final ServiceCredentials credentials,
            final ServiceResources resources, final ServiceBusiness business, final Prepared prepared) {
        this(id, settings, credentials, resources, business, prepared, null@PORT_DEFAULT@@LOG_QUERY_DEFAULT@);
    }
    /** 组合根显式借用服务执行域；网络只关闭自己的监听、IO和定时任务。 */
    ServiceNetwork(final String id, final ServiceSettings settings, final ServiceCredentials credentials,
            final ServiceResources resources, final ServiceBusiness business, final Prepared prepared,
            final ZeroRuntimeExecutors borrowedRuntime@PORT_PARAMETER@@LOG_QUERY_PARAMETER@) {
        if (prepared == null || !prepared.id.equals(id) || prepared.settings != settings) {
            throw new IllegalArgumentException("network preflight does not match service settings");
        }
        validate(id, settings); this.id = id; this.settings = settings; this.credentials = credentials;
        this.resources = resources; this.business = business;@LOG_QUERY_ASSIGNMENT@
@PORT_INIT@        var initialization = new NettyInitializationOptions(Duration.ofMillis(number("initializationTimeoutMillis")),
            NettyInitializationOptions.Completion.APPLICATION_AUTHENTICATED);
        var partialRead = new NettyPartialReadOptions(Duration.ofMillis(number("partialReadTimeoutMillis")));
        var outbound = new NettyOutboundPolicy(Duration.ofMillis(number("writeTimeoutMillis")), number("maxPendingBytesTotal"));
        admission = new NettyConnectionAdmission(number("maxConnections"),
            (settings.has(id + ".tcp.port") ? 1 : 0) + (settings.has(id + ".websocket.port") ? 1 : 0)@KCP_ADMISSION@@WEB_ADMISSION@);
        @PUSH_INIT@
        ownsRuntime = borrowedRuntime == null;
        runtime = ownsRuntime ? ZeroRuntimeExecutors.remoteIo("service-" + id, Duration.ofMillis(number("closeMillis"))) : borrowedRuntime;
        try {
            handler = new BoundedFrameHandler(new ServerFrameHandler() {
                @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection, final ProtocolFrame frame) {
                    return execute(connection, frame, RequestDeadline.after(Duration.ofMillis(number("totalRequestTimeoutMillis"))));
                }
                @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection,
                        final ProtocolFrame frame, final RequestDeadline deadline) {
                    return execute(connection, frame, deadline);
                }
            }, runtime.remoteIoExecutor(), number("maxInflight"));
            timer = runtime.scheduledExecutor("network-lifetime");
            io = NettyIoResources.open(options(ServerType.TCP, "127.0.0.1", 0), number("closeMillis"));
            for (var type : List.of(ServerType.TCP, ServerType.WEBSOCKET)) {
                String transport = type == ServerType.TCP ? "tcp" : "websocket";
                String prefix = id + "." + transport;
                if (!settings.has(prefix + ".port")) continue;
                var options = options(type, settings.text(prefix + ".host"), settings.number(prefix + ".port"));
                var codec = new ZeroBinaryFrameCodec(0, ServiceProtocol.TEXT_BYTES + 8);
                IServer server = type == ServerType.TCP
                    ? new NettyTcpServer(options, codec, this, this, Runnable::run, null, prepared.tls.get(prefix), io,
                        new TcpAdmissionOptions(number("maxConnections"), initialization.timeout()), number("closeMillis"), admission, initialization, partialRead, outbound)
                    : new NettyWebSocketServer(options, "/services", codec, this, this, Runnable::run, io, number("closeMillis"), admission, initialization, partialRead, outbound, prepared.tls.get(prefix));
                listeners.put(type, server);
                ServiceEndpoints.startNettyListener(server, options, prefix, ".host");
            }
@KCP_CREATE@@WEB_CREATE@            long cadence = Math.min(number("idleTimeoutMillis"), 1000);
            idleTask = timer.scheduleWithFixedDelay(this::expireIdle, cadence, cadence, TimeUnit.MILLISECONDS);
        } catch (RuntimeException | Error failure) {
            try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }
    private int number(final String name) { return settings.number(id + ".runtime.network." + name); }
    private ServerOptions options(final ServerType type, final String host, final int port) {
        var tuning = new NetworkTuning(NetworkTransport.NIO, 128, 32768, 65536,
            number("maxPendingBytesPerConnection"), number("maxPendingBytesTotal"), 0)
            .withTcpFrameOrderPreserved(true).withInboundLimits(number("maxInboundFramesPerConnection"), number("maxInboundBytesPerConnection"));
        return (type == ServerType.TCP ? ServerOptions.tcp(host, port) : ServerOptions.websocket(host, port))
            .withIoThreads(1, 2).withMaxFrameLength(ServiceProtocol.FRAME_BYTES).withTuning(tuning)
            .withFrameRequestTimeout(Duration.ofMillis(number("totalRequestTimeoutMillis")));
    }
    /** 无上游准入时刻的直接适配入口从此处起算；真实provider始终传入原期限。 */
    @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection, final ProtocolFrame frame) {
        return handle(connection, frame, RequestDeadline.after(Duration.ofMillis(number("totalRequestTimeoutMillis"))));
    }
    /** 只处理已登记连接，沿原期限观察，不取消或提前释放实际业务。 */
    @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection,
            final ProtocolFrame frame, final RequestDeadline requestDeadline) {
        requestDeadline.requireRemaining();
        var request = ServiceProtocol.decode(frame);
        var actual = handler.handle(connection, frame, requestDeadline);
        var observation = new CompletableFuture<List<ProtocolFrame>>();
        var deadline = timer.schedule(() -> {
            if (requestDeadline.expired()) observation.completeExceptionally(
                group.zn.zero.core.error.ZeroException.of(group.zn.zero.net.error.NetErrorCode.REQUEST_TIMEOUT));
            else observation.complete(List.of(ServiceProtocol.encode(request.id(),
                ServiceJson.error("REQUEST_DEADLINE_RESULT_UNKNOWN").toString())));
        }, Math.min(TimeUnit.MILLISECONDS.toNanos(number("requestTimeoutMillis")), requestDeadline.remainingNanos()), TimeUnit.NANOSECONDS);
        actual.whenComplete((value, failure) -> {
            deadline.cancel(false);
            if (failure == null) observation.complete(value); else observation.completeExceptionally(failure);
        });
        return observation.minimalCompletionStage();
    }
    private CompletionStage<List<ProtocolFrame>> execute(final IConnection connection, final ProtocolFrame frame,
            final RequestDeadline requestDeadline) {
        requestDeadline.requireRemaining();
        var request = ServiceProtocol.decode(frame);
        CompletionStage<com.google.gson.JsonObject> response;
        try {
            var envelope = ServiceJson.parse(request.json());
@KCP_PROTOCOL@            if (!envelope.keySet().equals(@KCP_KEYS@Set.of("token", "request")) || !envelope.get("request").isJsonObject()) {
                throw new IllegalArgumentException("INVALID_REQUEST");
            }
            String subject = @KCP_SUBJECT@credentials.authenticate(ServiceJson.string(envelope, "token"));
            ConnectionState state;
            synchronized (connections) { state = connections.get(connection.connectionId()); }
            if (state == null || closed) throw new IllegalStateException("connection closed");
            synchronized (state) {
                requestDeadline.requireRemaining();
                if (state.transportClosed.get()) throw new IllegalStateException("connection closed");
                if (state.subject != null && !state.subject.equals(subject)) throw new IllegalArgumentException("IDENTITY_CHANGE_REJECTED");
                if (@KCP_INITIALIZATION@!(connection instanceof ConnectionInitialization initialization) || !initialization.completeInitialization()@KCP_INITIALIZATION_END@) {
                    throw new IllegalStateException("connection initialization expired or closed");
                }
                state.subject = subject; state.lastActivity = System.nanoTime();
                requestDeadline.requireRemaining();
                response = dispatch(state, subject, envelope.getAsJsonObject("request"),
                    new ServiceCallContext(requestDeadline::remainingNanos, null));
            }
        } catch (group.zn.zero.core.error.ZeroException failure) { response = CompletableFuture.completedFuture(ServiceJson.error(failure.code())); }
        catch (IllegalArgumentException failure) { response = CompletableFuture.completedFuture(ServiceJson.error("INVALID_OR_UNAUTHORIZED_REQUEST")); }
        catch (IllegalStateException failure) { response = CompletableFuture.completedFuture(ServiceJson.error("SERVICE_UNAVAILABLE_RESULT_UNKNOWN")); }
        return response.handle((value, failure) -> {
            if (failure == null) return List.of(responseFrame(request.id(), value));
            // 异步技术失败/取消不能证明业务没有写入，不能回退或把异常消息当成响应。
            var unknown = ServiceJson.error("SERVICE_UNAVAILABLE_RESULT_UNKNOWN");
            unknown.addProperty("stage", "business-completion");
            unknown.addProperty("recovery", "query-original-operation-before-new-intent");
            return List.of(responseFrame(request.id(), unknown));
        });
    }
    /** 业务可能已经提交；响应无法表示不等于未执行，固定错误仍保留原关联号且不重发。 */
    private static ProtocolFrame responseFrame(final long requestId, final com.google.gson.JsonObject response) {
        try { return ServiceProtocol.encode(requestId, response.toString()); }
        catch (IllegalArgumentException | NullPointerException failure) {
            var error = ServiceJson.error("RESPONSE_NOT_REPRESENTABLE_RESULT_UNKNOWN");
            error.addProperty("stage", "response-encoding");
            error.addProperty("recovery", "query-original-operation-before-new-intent");
            return ServiceProtocol.encode(requestId, error.toString());
        }
    }
    private CompletionStage<com.google.gson.JsonObject> dispatch(final ConnectionState state, final String subject,
            final com.google.gson.JsonObject body, final ServiceCallContext context) {
        String operation = ServiceJson.string(body, "operation");
        @KCP_TYPED_ONLY@@LOG_QUERY_DISPATCH@@TYPED_INGRESS@@SUBSCRIBE@
        return java.util.Objects.requireNonNull(business.executeAsync(subject, body, context), "actual business stage");
    }
    /** 传输准入后登记业务连接；物理容量由共享admission在握手前持有至实际关闭。 */
    @Override public void onOpen(final IConnection connection) {
        boolean rejected;
        synchronized (connections) {
            rejected = closed || connections.size() >= number("maxConnections");
            if (!rejected) connections.put(connection.connectionId(), new ConnectionState(connection));
        }
        if (rejected) closeConnection(new ConnectionState(connection));
    }
    /** 真实传输关闭后释放订阅及其取消隔离名额。 */
    @Override public void onClose(final IConnection connection) {
        ConnectionState state;
        synchronized (connections) { state = connections.remove(connection.connectionId()); }
        if (state != null) transportClosed(state);
    }
    private void transportClosed(final ConnectionState state) {
        state.transportClosed.set(true);
        synchronized (connections) { connections.remove(state.connection.connectionId(), state); }
        releaseSubscription(state);
        @PUSH_TRANSPORT@
    }
    private void releaseSubscription(final ConnectionState state) {
        @SUB_CLOSE@
    }
    @PUSH_METHODS@
    private void closeConnection(final ConnectionState state) {
        if (state.transportClosed.get() || !state.closeRequested.compareAndSet(false, true)) return;
        pendingCloseAttempts.incrementAndGet();
        try {
            java.util.Objects.requireNonNull(state.connection.close(), "transport close stage").whenComplete((ignored, failure) -> {
                try {
                    if (failure == null) transportClosed(state);
                    else recordConnectionCloseFailure(failure);
                } finally { closeAttemptFinished(state); }
            });
        } catch (RuntimeException | Error failure) {
            recordConnectionCloseFailure(failure); closeAttemptFinished(state);
        }
    }
    private void closeAttemptFinished(final ConnectionState state) {
        if (state.closeAttemptDone.compareAndSet(false, true)
                && pendingCloseAttempts.decrementAndGet() == 0 && closeAttemptsSealed) closeAttemptsDrained.complete(null);
    }
    private void recordConnectionCloseFailure(final Throwable failure) {
        connectionCloseFailures.updateAndGet(count -> count == Long.MAX_VALUE ? count : count + 1);
        if (firstConnectionCloseFailure.compareAndSet(null, failure)) connectionCloseFailure.completeExceptionally(failure);
    }
    /** 首次连接关闭失败立即可观测；正常服务关闭后成功完成，取消观察不影响真实关闭。 */
    public CompletionStage<Void> connectionCloseFailure() { return connectionCloseFailure.minimalCompletionStage(); }
    /** @return 饱和计数；只保留首个原因，避免累计异常列表无界增长。 */
    public long connectionCloseFailureCount() { return connectionCloseFailures.get(); }
    private void expireIdle() {
        List<ConnectionState> snapshot;
        synchronized (connections) { snapshot = List.copyOf(connections.values()); }
        long deadline = System.nanoTime() - TimeUnit.MILLISECONDS.toNanos(number("idleTimeoutMillis"));
        for (var state : snapshot) if (state.lastActivity <= deadline) closeConnection(state);
    }
    /** @return 实际绑定端口，未选择为-1。 */
    public int port(final ServerType type) {
        var server = listeners.get(type);
        if (server instanceof NettyTcpServer tcp) return tcp.boundPort();
        if (server instanceof NettyWebSocketServer ws) return ws.boundPort();
@KCP_PORT@@WEB_PORT@        return -1;
    }
    /** @return 实际未完成业务数量；响应超时/观察取消不提前归还名额，线程安全。 */
    public int activeRequests() { return handler.inFlight(); }
    /** 所有服务先停止准入，排空仍使用各自同一原期限。 */
    synchronized void quiesce() {
        if (requestDrains != null) return;
        if (idleTask != null) idleTask.cancel(false);
        admission.seal();
        var draining = new java.util.ArrayList<CompletionStage<Void>>();
        for (var listener : listeners.values()) {
            try {
                if (listener instanceof NettyTcpServer tcp) draining.add(tcp.drainRequests());
                else if (listener instanceof NettyWebSocketServer ws) draining.add(ws.drainRequests());
@KCP_DRAIN@@WEB_DRAIN@                else throw new IllegalStateException("unknown service listener");
            } catch (RuntimeException | Error cause) { draining.add(CompletableFuture.failedFuture(cause)); }
        }
        @PUSH_SEAL@
        requestDrains = List.copyOf(draining);
    }
    /** 停止准入、等实际业务及响应写结束、关连接/监听、IO和执行域。 */
    @Override public void close() {
        closeUntil(System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(number("drainMillis")));
    }
    @DISCOVERY_DRAIN@/** 组合根提供已开始的共同排空期限；不能为内部调用和网络各续一次期。 */
    void closeUntil(final long drainDeadline) {
        synchronized (this) {
            if (closed) {
                if (!closeCompleted) throw new IllegalStateException("service network close in progress");
                if (closeFailure != null) throw new IllegalStateException("service network previous close failed", closeFailure);
                return;
            }
            closed = true;
        }
        quiesce();
        Throwable failure = null;
        for (var actual : requestDrains) failure = await(actual, drainDeadline, failure);
        if (handler != null) {
            failure = cleanup(handler::close, failure);
            failure = await(handler.drained(), drainDeadline, failure);
        }
        @PUSH_AWAIT@
        List<ConnectionState> snapshot;
        synchronized (connections) { snapshot = List.copyOf(connections.values()); }
        snapshot.forEach(this::closeConnection);
        for (var server : new java.util.ArrayList<>(listeners.values()).reversed()) failure = cleanup(server::stop, failure);
        closeAttemptsSealed = true;
        if (pendingCloseAttempts.get() == 0) closeAttemptsDrained.complete(null);
        try { closeAttemptsDrained.get(number("closeMillis"), TimeUnit.MILLISECONDS); }
        catch (InterruptedException cause) { Thread.currentThread().interrupt(); failure = combine(failure, cause); }
        catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException cause) { failure = combine(failure, cause); }
        if (io != null) failure = cleanup(io::close, failure);
        if (ownsRuntime) failure = cleanup(runtime::close, failure);
        failure = combine(failure, firstConnectionCloseFailure.get());
        if (failure == null) connectionCloseFailure.complete(null);
        synchronized (this) { closeFailure = failure; closeCompleted = true; }
        if (failure instanceof Error error) throw error;
        if (failure != null) throw new IllegalStateException("service network close failed", failure);
    }
    private static Throwable await(final CompletionStage<Void> actual, final long deadline, final Throwable previous) {
        try { actual.toCompletableFuture().get(Math.max(0, deadline - System.nanoTime()), TimeUnit.NANOSECONDS); return previous; }
        catch (InterruptedException cause) { Thread.currentThread().interrupt(); return combine(previous, cause); }
        catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException cause) { return combine(previous, cause); }
    }
    private static Throwable cleanup(final Runnable action, final Throwable previous) {
        try { action.run(); return previous; }
        catch (RuntimeException | Error failure) {
            if (previous == null) return failure;
            if (previous != failure) previous.addSuppressed(failure);
            return previous;
        }
    }
    private static Throwable combine(final Throwable previous, final Throwable failure) {
        if (previous == null) return failure;
        if (failure != null && previous != failure) previous.addSuppressed(failure);
        return previous;
    }
    private static final class ConnectionState {
        private final IConnection connection;
        private volatile long lastActivity = System.nanoTime();
        private String subject;
        private final java.util.concurrent.atomic.AtomicBoolean transportClosed = new java.util.concurrent.atomic.AtomicBoolean();
        private final java.util.concurrent.atomic.AtomicBoolean closeRequested = new java.util.concurrent.atomic.AtomicBoolean();
        private final java.util.concurrent.atomic.AtomicBoolean closeAttemptDone = new java.util.concurrent.atomic.AtomicBoolean();
        private final java.util.concurrent.atomic.AtomicBoolean subscriptionReleaseClaim = new java.util.concurrent.atomic.AtomicBoolean();
        @SUB_FIELD@
        private ConnectionState(final IConnection connection) { this.connection = connection; }
    }
}
''';

const _modulePortsInit = r'''        if (modulePorts == null) {
            var registered = resources.sealRequestPorts();
            this.modulePorts = (port, subject, request, context) ->
                    ServiceOperationDispatch.portHandler(registered, port).executeAsync(subject, request, context);
        } else {
            this.modulePorts = modulePorts;
        }
''';

const _webCreate = r'''            var webPrefix = id + ".http";
            if (settings.has(webPrefix + ".port")) {
                var webOptions = ServerOptions.http(settings.text(webPrefix + ".host"), settings.number(webPrefix + ".port"))
                        .withIoThreads(1, 2).withMaxFrameLength(ServiceJson.TEXT_BYTES)
                        .withHttpRequestTimeout(Duration.ofMillis(number("totalRequestTimeoutMillis")));
                var webHandler = new ServiceWebIngress(id, credentials, handler, timer, number("requestTimeoutMillis"),
                        (operation, subject, body, deadline) -> ServiceOperationDispatch.receive(id, ServerType.HTTP,
                                operation, subject, body, new ServiceCallContext(deadline::remainingNanos, null), business@WEB_PORT_ARGUMENT@));
                var tls = prepared.tls.get(webPrefix);
                var server = new NettyHttpServer(webOptions, webHandler, Runnable::run,
                        group.zn.zero.security.SecurityMetadataVerifier.failClosed(), io, initialization.timeout(),
                        number("maxConnections"), number("closeMillis"), tls,
                        tls == null ? 0 : number("initializationTimeoutMillis"), admission);
                listeners.put(ServerType.HTTP, server);
                ServiceEndpoints.startNettyListener(server, webOptions, webPrefix, ".host");
            }
''';

const _kcpTlsField = '        private final NettyTlsIdentity kcpTls;\n';
const _kcpSettingsValidate = r'''            if (prefix.endsWith(".kcp")) {
                settings.number(prefix + ".dataPort");
                if (settings.number(id + ".runtime.network.maxConnections") > 65536) {
                    throw new IllegalArgumentException("KCP maxConnections must be at most 65536");
                }
            }
''';
const _kcpCreate = r'''            if (prepared.kcpTls != null) {
                String prefix = id + ".kcp";
                var control = options(ServerType.TCP, settings.text(prefix + ".host"), settings.number(prefix + ".port"));
                var endpoint = new ServiceKcpEndpoint(control, settings.number(prefix + ".dataPort"),
                        prepared.kcpTls, credentials, this, this, runtime.remoteIoExecutor(), io, admission,
                        number("maxConnections"), initialization.timeout(), number("closeMillis"));
                listeners.put(ServerType.KCP, endpoint);
                endpoint.start();
            }
''';
const _kcpProtocol = '            boolean datagram = connection.serverType() == ServerType.KCP;\n';
const _kcpTypedOnly = r'''if (state.connection.serverType() == ServerType.KCP && !ServiceOperationDispatch.isProtocolSelector(operation)) {
            throw new IllegalArgumentException("OPERATION_NOT_SELECTED_FOR_LISTENER");
        }
        ''';
const _kcpPort = '        if (server instanceof ServiceKcpEndpoint kcp) return kcp.controlPort();\n';
const _kcpDrain = '                else if (listener instanceof ServiceKcpEndpoint kcp) draining.add(kcp.drainRequests());\n';
