package group.zn.zero.net.probe;

import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.kcp.KcpClient;
import group.zn.zero.net.netty.NettyIoResources;
import group.zn.zero.protocol.ProtocolFrame;
import java.io.IOException;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

/** TLS 认证后执行一次 KCP 诊断；无应用重试/自动回退，每次独占资源。 @author zn */
public final class KcpProbeClient {
    private KcpProbeClient() { }

    /** 3 秒覆盖网络连接、TLS、票据及业务应答；清理另有界，线程安全。
     * @param controlPort 本机 TLS 控制端口 @param request 合法 ping/echo @param settings 信任与 token 引用
     * @param executor 受管非内联执行器 @return 严格匹配的响应 @throws Exception 认证、网络、超时或清理失败 */
    public static ProbeProtocol.Message exchange(final int controlPort, final ProtocolFrame request,
            final KcpProbeSettings.Client settings, final Executor executor) throws Exception {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
        if (ProbeProtocol.FRAME_CODEC.encodedLength(request) > 32768
                || ProbeProtocol.FRAME_CODEC.encodedLength(ProbeProtocol.respond(request)) > 32768) {
            throw new IOException("KCP probe frame budget");
        }
        try (var control = new ProbeTlsControl(settings, executor)) {
            var info = await(control.acquire(controlPort, deadline), deadline);
            try (var io = NettyIoResources.open(ServerOptions.kcp("127.0.0.1", 0).withIoThreads(1, 1))) {
                var response = new CompletableFuture<ProtocolFrame>();
                var client = new KcpClient(info, executor, (connection, frame) -> {
                    response.complete(frame); return CompletableFuture.completedFuture(List.of());
                }, new ConnectionListener() {
                    @Override public void onClose(final IConnection connection) {
                        response.completeExceptionally(new IOException("KCP closed before response"));
                    }
                    @Override public void onException(final IConnection connection, final Throwable failure) {
                        response.completeExceptionally(failure);
                    }
                }, io);
                try {
                    await(client.connect(), deadline);
                    await(client.sendFrame(request), deadline);
                    var result = ProbeProtocol.verify(request, await(response, deadline));
                    // 撤销属于清理，不延长业务应答期限。
                    long cleanup = System.nanoTime() + TimeUnit.SECONDS.toNanos(1);
                    await(control.revoke(info.ticket().conv(), cleanup), cleanup);
                    return result;
                } finally { await(client.close(), System.nanoTime() + TimeUnit.SECONDS.toNanos(5)); }
            }
        }
    }
    static <T> T await(final CompletionStage<T> stage, final long deadline) throws Exception {
        long remaining = deadline - System.nanoTime();
        if (remaining <= 0) { throw new TimeoutException("probe deadline exceeded"); }
        return stage.toCompletableFuture().get(remaining, TimeUnit.NANOSECONDS);
    }
}
