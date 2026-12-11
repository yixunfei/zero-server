package group.zn.zero.net.probe;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.core.lifecycle.AbstractLifecycle;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.NetworkTuning;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.net.kcp.KcpServer;
import group.zn.zero.net.kcp.KcpSnapshot;
import group.zn.zero.net.lifecycle.ConnectionLifecycleObserver;
import group.zn.zero.net.lifecycle.ConnectionRejectionReason;
import group.zn.zero.net.lifecycle.NetworkAdmissionDecision;
import group.zn.zero.net.lifecycle.NetworkRateLimiter;
import group.zn.zero.net.lifecycle.ProductionNetworkConfig;
import group.zn.zero.net.lifecycle.ProductionNetworkLifecycle;
import group.zn.zero.net.netty.NettyTcpServer;
import group.zn.zero.net.netty.TcpAdmissionOptions;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import group.zn.zero.security.ReplayProtection;
import group.zn.zero.security.SecurityChain;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;

/** TLS 服务身份控制面与加密 KCP 诊断组合；生命周期串行调用，执行器由调用方拥有。 @author zn */
public final class KcpProbeServer extends AbstractLifecycle {
    /** 控制帧禁止扩展。 */
    static final ZeroBinaryFrameCodec CONTROL_CODEC = new ZeroBinaryFrameCodec(0, KcpProbePolicy.CONTROL_BODY);
    /** 业务/认证任务共同准入。 */
    private final ProbeTaskAdmission admission;
    /** 数据面。 */
    private final KcpServer data;
    /** 已认证 TLS 控制面。 */
    private final NettyTcpServer control;
    /** 保留本轮实际数据端口，便于失败及停止后验证释放。 */
    private volatile int boundDataPort;

    /** 创建但不启动；先构建完整安全依赖，失败不降级。
     * @param controlPort 本机控制端口，0 为动态 @param settings 服务安全配置 @param executor 受管非内联执行器 */
    public KcpProbeServer(final int controlPort, final KcpProbeSettings.Server settings, final Executor executor) {
        admission = new ProbeTaskAdmission(executor, 64);
        data = new KcpServer(ServerOptions.kcp("127.0.0.1", 0).withIoThreads(1, 1).withMaxFrameLength(32768),
                KcpProbePolicy.OPTIONS, ProbeProtocol.FRAME_CODEC,
                (connection, frame) -> CompletableFuture.completedFuture(List.of(ProbeProtocol.respond(frame))),
                new ConnectionListener() { }, admission, null);
        var security = new SecurityChain(settings.identity(),
                request -> CompletableFuture.completedFuture(ReplayProtection.ReplayDecision.ACCEPTED), settings.materials(), true);
        var config = ProductionNetworkConfig.defaults("probe-kcp-control").withTlsRequired(true)
                .withAdmissionTimeouts(Duration.ofSeconds(3), Duration.ofSeconds(3));
        config = new ProductionNetworkConfig(config.listener(), config.handshakeTimeout(), config.authenticationTimeout(),
                config.heartbeatInterval(), config.allowedMissedHeartbeats(), config.reconnectWindow(), 4, true, false);
        var lifecycle = new ProductionNetworkLifecycle(config, (connection, frame) -> validLogin(frame)
                ? NetworkAdmissionDecision.allow() : NetworkAdmissionDecision.rejected(NetErrorCode.INVALID_MESSAGE,
                        ConnectionRejectionReason.HANDSHAKE_REJECTED), security, NetworkRateLimiter.permitAll(),
                ConnectionLifecycleObserver.noOp(), admission, executor);
        var options = ServerOptions.tcp("127.0.0.1", controlPort).withIoThreads(1, 1)
                .withMaxFrameLength(KcpProbePolicy.CONTROL_BODY + 4)
                .withTuning(NetworkTuning.defaults().withTcpFrameOrderPreserved(true).withInboundLimits(4, 16384));
        control = new NettyTcpServer(options, CONTROL_CODEC, this::handle, new ControlListener(), admission, lifecycle,
                settings.tls(), null, new TcpAdmissionOptions(64, Duration.ofSeconds(3)));
    }
    /** @return 实际 TLS 控制端口，线程安全；CLI 使用此端口申请票据。 */
    public int boundPort() { return control.boundPort(); }
    /** @return 实际 UDP 数据端口，线程安全；只由受信描述告知客户端。 */
    public int dataPort() { return boundDataPort; }
    /** @return 非敏感资源快照，线程安全。 */
    public KcpSnapshot snapshot() { return data.snapshot(); }

    @Override protected void doStart() {
        try { data.start(); boundDataPort = data.boundPort(); control.start(); }
        catch (RuntimeException | Error failure) {
            try { doStop(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }
    @Override protected void doStop() {
        Throwable failure = null;
        try { control.stop(); } catch (RuntimeException | Error cleanup) { failure = cleanup; }
        try { data.stop(); } catch (RuntimeException | Error cleanup) {
            if (failure == null) { failure = cleanup; } else { failure.addSuppressed(cleanup); }
        }
        admission.close();
        if (failure instanceof Error error) { throw error; }
        if (failure instanceof RuntimeException exception) { throw exception; }
    }
    private CompletionStage<List<ProtocolFrame>> handle(final IConnection connection, final ProtocolFrame frame) {
        if (!header(frame)) { return invalid(); }
        if (frame.protocolId() == KcpProbePolicy.ACQUIRE && frame.payload().length == 0) {
            return issue(connection).thenApply(List::of);
        }
        if (frame.protocolId() == KcpProbePolicy.REVOKE && frame.payload().length == 4) {
            return data.fallbackToTcp(connection, ByteBuffer.wrap(frame.payload()).getInt())
                    .thenApply(ignored -> List.of(new ProtocolFrame(KcpProbePolicy.REVOKE, 1, 0, null, new byte[0])));
        }
        return invalid();
    }
    private CompletionStage<ProtocolFrame> issue(final IConnection connection) {
        return data.issueConnectInfo(connection, "127.0.0.1", data.boundPort())
                .thenApply(info -> new ProtocolFrame(KcpProbePolicy.ACQUIRE, 1, 0, null, info.encode()));
    }
    private static boolean validLogin(final ProtocolFrame frame) {
        return header(frame) && frame.protocolId() == KcpProbePolicy.ACQUIRE && frame.payload().length <= 128
                && new String(frame.payload(), StandardCharsets.US_ASCII).matches("[A-Za-z0-9_-]{43,128}");
    }
    private static boolean header(final ProtocolFrame frame) {
        return frame.protocolVersion() == 1 && frame.flags() == 0 && frame.extensionLength() == 0;
    }
    private static CompletionStage<List<ProtocolFrame>> invalid() {
        return CompletableFuture.failedFuture(ZeroException.of(NetErrorCode.INVALID_MESSAGE, "invalid probe control frame", null));
    }
    /** 登录首帧由生命周期消费；认证后才下发票据，失败主动关闭。 */
    private final class ControlListener implements ConnectionListener {
        @Override public void onOpen(final IConnection connection) {
            issue(connection).thenCompose(connection::sendFrame).whenComplete((ignored, failure) -> {
                if (failure != null) { connection.close(); }
            });
        }
        @Override public void onException(final IConnection connection, final Throwable failure) {
            if (connection != null) { connection.close(); }
        }
    }
}
