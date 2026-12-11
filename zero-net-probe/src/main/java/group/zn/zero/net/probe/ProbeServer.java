package group.zn.zero.net.probe;

import group.zn.zero.core.lifecycle.Lifecycle;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.NetworkTuning;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.ServerFrameHandler;
import group.zn.zero.net.netty.NettyTcpServer;
import group.zn.zero.net.netty.NettyUdpServer;
import group.zn.zero.net.netty.NettyWebSocketServer;
import group.zn.zero.net.netty.UdpSessionOptions;
import java.time.Duration;
import java.util.EnumMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.Executor;
import java.util.function.IntSupplier;

/** 只监听 loopback 的诊断组合；借用执行器，生命周期方法串行调用。 @author zn */
public final class ProbeServer implements AutoCloseable {
    /** 已装配监听，按枚举顺序启动，反向关闭。构造后不修改集合。 */
    private final Map<ProbeTransport, Listener> listeners = new EnumMap<>(ProbeTransport.class);
    /** UDP 提交和运行共享预算。 */
    private final ProbeTaskAdmission udpAdmission;
    /** 幂等关闭标记，只在生命周期线程访问。 */
    private boolean closed;
    /** 可选 KCP 控制面材料。 */
    private final KcpProbeSettings.Server kcpSettings;
    /** 可选 KCP 组合，数据端口用于资源验收。 */
    private KcpProbeServer kcp;

    /** 按显式 transport/port 映射启动；构造失败回收已经创建的所有监听。
     * @param ports 至少一个 transport；端口 0 为动态，不修改输入
     * @param executor 借用受管执行器，不由本服务关闭
     * @throws RuntimeException 配置非法或启动失败；附带清理失败而不覆盖原异常 */
    public ProbeServer(final Map<ProbeTransport, Integer> ports, final Executor executor) {
        this(ports, executor, null);
    }

    /** 显式安全配置构造器；选择 KCP 必须提供配置，其他行为与两参数构造器一致。
     * @param ports 所选传输及端口，KCP 端口指 TLS 控制监听 @param executor 借用执行器
     * @param settings KCP 服务身份及 TLS，未选 KCP 时可为空 */
    public ProbeServer(final Map<ProbeTransport, Integer> ports, final Executor executor, final KcpProbeSettings.Server settings) {
        Map<ProbeTransport, Integer> selected = Map.copyOf(ports);
        if (selected.containsKey(ProbeTransport.KCP)) { Objects.requireNonNull(settings, "KCP security settings required"); }
        kcpSettings = settings;
        if (selected.isEmpty()) { throw new IllegalArgumentException("select a transport"); }
        Objects.requireNonNull(executor, "executor");
        selected.values().forEach(port -> {
            if (port < 0 || port > 65535) { throw new IllegalArgumentException("invalid port"); }
        });
        udpAdmission = new ProbeTaskAdmission(executor, 64);
        try {
            for (ProbeTransport transport : ProbeTransport.values()) {
                if (!selected.containsKey(transport)) { continue; }
                Listener listener = create(transport, selected.get(transport), executor);
                listeners.put(transport, listener);
                listener.lifecycle().start();
            }
        } catch (RuntimeException | Error failure) {
            try { close(); }
            catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    /** @param transport 已支持的传输 @return 实际端口，未选择为 -1；无变更，线程安全。 */
    public int port(final ProbeTransport transport) {
        Listener listener = listeners.get(Objects.requireNonNull(transport, "transport"));
        return listener == null ? -1 : listener.port().getAsInt();
    }

    /** @return KCP UDP 端口，未选为 -1；线程安全，控制端口通过 port(KCP) 查询。 */
    public int kcpDataPort() { return kcp == null ? -1 : kcp.dataPort(); }

    /** 停止 UDP 准入并反向关闭所有监听；幂等，串行调用；清理失败聚合后传播。 */
    @Override public void close() {
        if (closed) { return; }
        closed = true;
        udpAdmission.close();
        Throwable failure = null;
        for (ProbeTransport transport : List.of(ProbeTransport.values()).reversed()) {
            Listener listener = listeners.get(transport);
            if (listener == null) { continue; }
            try { listener.lifecycle().stop(); }
            catch (RuntimeException | Error cleanup) {
                if (failure == null) { failure = cleanup; }
                else { failure.addSuppressed(cleanup); }
            }
        }
        if (failure instanceof Error error) { throw error; }
        if (failure instanceof RuntimeException exception) { throw exception; }
    }

    private Listener create(final ProbeTransport transport, final int port, final Executor executor) {
        ServerFrameHandler handler = (connection, frame) ->
                CompletableFuture.completedFuture(List.of(ProbeProtocol.respond(frame)));
        ConnectionListener observer = new ConnectionListener() { };
        return switch (transport) {
            case KCP -> {
                kcp = new KcpProbeServer(port, kcpSettings, executor);
                yield new Listener(kcp, kcp::boundPort);
            }
            case TCP -> {
                var server = new NettyTcpServer(options(ServerOptions.tcp("127.0.0.1", port)),
                        ProbeProtocol.FRAME_CODEC, handler, observer, executor);
                yield new Listener(server, server::boundPort);
            }
            case WEBSOCKET -> {
                var server = new NettyWebSocketServer(options(ServerOptions.websocket("127.0.0.1", port))
                        .withMaxFrameLength(ProbeProtocol.MAX_BODY), "/probe", ProbeProtocol.FRAME_CODEC,
                        handler, observer, executor);
                yield new Listener(server, server::boundPort);
            }
            case UDP -> {
                var server = new NettyUdpServer(options(ServerOptions.udp("127.0.0.1", port))
                        .withMaxFrameLength(UdpProbeCodec.MAX_DATAGRAM), UdpProbeCodec.INSTANCE,
                        (connection, frame) -> CompletableFuture.completedFuture(UdpProbeCodec.responses(frame)),
                        observer, udpAdmission, null, new UdpSessionOptions(256, Duration.ofSeconds(30)));
                yield new Listener(server, server::boundPort);
            }
        };
    }

    private static ServerOptions options(final ServerOptions options) {
        return options.withIoThreads(1, 2).withMaxFrameLength(ProbeProtocol.MAX_FRAME)
                .withTuning(NetworkTuning.defaults().withTcpFrameOrderPreserved(true)
                        .withInboundLimits(16, ProbeProtocol.MAX_FRAME));
    }

    /** 统一生命周期与端口访问，不向调用方暴露底层可变服务器。 */
    private record Listener(Lifecycle lifecycle, IntSupplier port) { }
}
