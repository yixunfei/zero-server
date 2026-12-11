const serviceKcpEndpointJava = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.core.lifecycle.AbstractLifecycle;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.IServer;
import group.zn.zero.net.ServerFrameHandler;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.net.kcp.KcpFecOptions;
import group.zn.zero.net.kcp.KcpLimits;
import group.zn.zero.net.kcp.KcpOptions;
import group.zn.zero.net.kcp.KcpPathOptions;
import group.zn.zero.net.kcp.KcpServer;
import group.zn.zero.net.kcp.KcpTransportOptions;
import group.zn.zero.net.lifecycle.ConnectionLifecycleObserver;
import group.zn.zero.net.lifecycle.ConnectionRejectionReason;
import group.zn.zero.net.lifecycle.NetworkAdmissionDecision;
import group.zn.zero.net.lifecycle.NetworkRateLimiter;
import group.zn.zero.net.lifecycle.ProductionNetworkConfig;
import group.zn.zero.net.lifecycle.ProductionNetworkConnectionAttributes;
import group.zn.zero.net.lifecycle.ProductionNetworkLifecycle;
import group.zn.zero.net.netty.NettyConnectionAdmission;
import group.zn.zero.net.netty.NettyIoResources;
import group.zn.zero.net.netty.NettyTcpServer;
import group.zn.zero.net.netty.NettyTlsIdentity;
import group.zn.zero.net.netty.TcpAdmissionOptions;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import group.zn.zero.security.AuthenticationProvider.AuthenticationResult;
import group.zn.zero.security.ReplayProtection;
import group.zn.zero.security.SecurityChain;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.TlsMaterialProvider.TlsMaterialSnapshot;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.regex.Pattern;

/** TLS 控制端签发 KCP 会话，数据端向已选模块提供类型化请求。 @author zn */
final class ServiceKcpEndpoint extends AbstractLifecycle implements IServer {
    static final int CONTROL_PROTOCOL = 910002;
    private static final int CONTROL_BYTES = 4096;
    private static final Pattern TOKEN = Pattern.compile("[A-Za-z0-9_-]{43,128}");
    private final String host;
    private final NettyTcpServer control;
    private final KcpServer data;
    private volatile boolean accepting = true;

    ServiceKcpEndpoint(final ServerOptions controlOptions, final int dataPort,
            final NettyTlsIdentity tls, final ServiceCredentials credentials, final ServerFrameHandler handler,
            final ConnectionListener listener, final Executor executor, final NettyIoResources io,
            final NettyConnectionAdmission admission, final int maxConnections, final Duration initialization,
            final long closeMillis) {
        host = controlOptions.host();
        var defaults = KcpOptions.builder().build();
        var policy = defaults.toBuilder()
                .requireControlTls(true)
                .transport(KcpTransportOptions.of(2, KcpFecOptions.none(), KcpPathOptions.fixed()))
                .limits(new KcpLimits(maxConnections, defaults.maxQueuedFrames(), defaults.maxPendingSegments(),
                        ServiceProtocol.FRAME_BYTES, defaults.limits().maxInboundBytesTotal()))
                .build();
        var options = ServerOptions.kcp(host, dataPort).withMaxFrameLength(ServiceProtocol.FRAME_BYTES)
                .withTuning(controlOptions.tuning());
        data = new KcpServer(options, policy, new ZeroBinaryFrameCodec(0, ServiceProtocol.TEXT_BYTES + 8),
                (connection, frame) -> accepting ? handler.handle(connection, frame) : rejected(NetErrorCode.HANDLER_CLOSED),
                listener, executor, io);
        var lifecycle = lifecycle(tls, credentials, initialization, policy.timeouts().ticketLifetime(), executor);
        control = new NettyTcpServer(controlOptions.withMaxFrameLength(CONTROL_BYTES + 4),
                new ZeroBinaryFrameCodec(0, CONTROL_BYTES),
                (connection, frame) -> rejected(NetErrorCode.INVALID_MESSAGE),
                new ControlConnection(), executor, lifecycle, tls.context(), io,
                new TcpAdmissionOptions(maxConnections, initialization), closeMillis, admission);
    }

    private static ProductionNetworkLifecycle lifecycle(final NettyTlsIdentity tls,
            final ServiceCredentials credentials, final Duration timeout, final Duration lifetime, final Executor executor) {
        var material = new TlsMaterialSnapshot("service-kcp", Instant.now(), tls.expiresAt(), "external-pkcs12");
        var security = new SecurityChain(request -> {
            var now = Instant.now();
            var subject = credentials.subjectForDigest(request.credentialReference());
            if (subject == null) return CompletableFuture.completedStage(AuthenticationResult.rejected());
            if (!tls.expiresAt().isAfter(now)) return CompletableFuture.completedStage(AuthenticationResult.expired());
            var expiration = now.plus(lifetime);
            if (expiration.isAfter(tls.expiresAt())) expiration = tls.expiresAt();
            return CompletableFuture.completedStage(AuthenticationResult.accepted(new SecurityContext(
                    subject, now, expiration, request.transport(), request.peerAddress(), request.peerAddress(),
                    request.traceId(), request.traceId(), Set.of("network.request"), Map.of())));
        }, request -> CompletableFuture.completedStage(ReplayProtection.ReplayDecision.ACCEPTED), () -> material, true);
        var config = ProductionNetworkConfig.defaults("service-kcp").withTlsRequired(true)
                .withAdmissionTimeouts(timeout, timeout);
        return new ProductionNetworkLifecycle(config, (connection, frame) -> validLogin(frame)
                ? NetworkAdmissionDecision.allow() : NetworkAdmissionDecision.rejected(
                        NetErrorCode.INVALID_MESSAGE, ConnectionRejectionReason.HANDSHAKE_REJECTED),
                security, NetworkRateLimiter.permitAll(), ConnectionLifecycleObserver.noOp(), executor, executor);
    }

    private static boolean validLogin(final ProtocolFrame frame) {
        return frame.protocolId() == CONTROL_PROTOCOL && frame.protocolVersion() == 1
                && frame.flags() == 0 && frame.extensionLength() == 0 && frame.payloadLength() <= 128
                && TOKEN.matcher(new String(frame.payload(), StandardCharsets.US_ASCII)).matches();
    }

    private static CompletionStage<List<ProtocolFrame>> rejected(final NetErrorCode code) {
        return CompletableFuture.failedStage(ZeroException.of(code));
    }

    /** 从已建立的 KCP 会话读取 TLS 控制面绑定的有效主体。 */
    static String subject(final IConnection connection) {
        return connection.attributes().get(ProductionNetworkConnectionAttributes.SECURITY_CONTEXT)
                .filter(context -> !context.expired(Instant.now())).map(SecurityContext::subject)
                .orElseThrow(() -> new IllegalArgumentException("AUTHENTICATION_FAILED"));
    }

    int controlPort() { return control.boundPort(); }
    @Override public String bindAddress() { return control.bindAddress(); }
    @Override public ServerType serverType() { return ServerType.KCP; }

    CompletionStage<Void> drainRequests() {
        accepting = false;
        return control.drainRequests();
    }

    @Override protected void doStart() {
        try {
            data.start();
            control.start();
        } catch (RuntimeException | Error failure) {
            try { doStop(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    @Override protected void doStop() {
        accepting = false;
        Throwable failure = null;
        try { control.stop(); } catch (RuntimeException | Error cleanup) { failure = cleanup; }
        try { data.stop(); } catch (RuntimeException | Error cleanup) {
            if (failure == null) failure = cleanup; else failure.addSuppressed(cleanup);
        }
        if (failure instanceof Error error) throw error;
        if (failure instanceof RuntimeException exception) throw exception;
    }

    private final class ControlConnection implements ConnectionListener {
        @Override public void onOpen(final IConnection connection) {
            if (!accepting) { connection.close(); return; }
            data.issueConnectInfo(connection, host, data.boundPort())
                    .thenCompose(info -> connection.sendFrame(new ProtocolFrame(CONTROL_PROTOCOL, 1, 0, null, info.encode())))
                    .whenComplete((ignored, failure) -> {
                        if (failure != null) connection.close();
                    });
        }
    }
}
''';
