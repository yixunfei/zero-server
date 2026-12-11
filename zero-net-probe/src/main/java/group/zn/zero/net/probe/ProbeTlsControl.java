package group.zn.zero.net.probe;

import group.zn.zero.net.kcp.KcpConnectInfo;
import group.zn.zero.protocol.ProtocolFrame;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.SocketTimeoutException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.SSLSocket;

/** 单连接 TLS 控制客户端；单操作串行，close 可跨线程中断 IO；外层总期限负责关闭。 @author zn */
final class ProbeTlsControl implements AutoCloseable {
    /** 在异步任务开始前持有 socket，迟到任务不能泄漏新连接。 */
    private final SSLSocket socket;
    /** 只持有文件引用。 */
    private final KcpProbeSettings.Client settings;
    /** 借用受管 IO 执行器。 */
    private final Executor executor;

    ProbeTlsControl(final KcpProbeSettings.Client settings, final Executor executor) throws IOException {
        this.settings = settings; this.executor = executor;
        socket = (SSLSocket) settings.tls().getSocketFactory().createSocket();
        var parameters = socket.getSSLParameters();
        parameters.setEndpointIdentificationAlgorithm("HTTPS");
        parameters.setProtocols(new String[] {"TLSv1.3", "TLSv1.2"});
        socket.setSSLParameters(parameters);
    }
    CompletionStage<KcpConnectInfo> acquire(final int port, final long deadline) {
        return CompletableFuture.supplyAsync(() -> {
            try {
                byte[] token = KcpProbeSettings.read(settings.tokenFile(), 130);
                try {
                    String value = new String(token, StandardCharsets.US_ASCII).strip();
                    if (!value.matches("[A-Za-z0-9_-]{43,128}")) { throw new IOException("invalid probe token file"); }
                    socket.connect(new InetSocketAddress("127.0.0.1", port), millis(deadline));
                    socket.setSoTimeout(millis(deadline));
                    socket.startHandshake();
                    write(new ProtocolFrame(KcpProbePolicy.ACQUIRE, 1, 0, null, value.getBytes(StandardCharsets.US_ASCII)), deadline);
                    ProtocolFrame response = read(deadline);
                    require(response, KcpProbePolicy.ACQUIRE);
                    KcpConnectInfo info = KcpConnectInfo.decode(response.payload());
                    if (!info.host().equals("127.0.0.1") || !info.options().equals(KcpProbePolicy.OPTIONS)
                            || !info.ticket().expiresAt().isAfter(java.time.Instant.now())
                            || info.ticket().expiresAt().isAfter(java.time.Instant.now().plusSeconds(60))) {
                        throw new IOException("unexpected probe KCP authority");
                    }
                    return info;
                } finally { Arrays.fill(token, (byte) 0); }
            } catch (Exception failure) { throw new java.util.concurrent.CompletionException(failure); }
        }, executor);
    }
    CompletionStage<Void> revoke(final int conv, final long deadline) {
        return CompletableFuture.runAsync(() -> {
            try {
                write(new ProtocolFrame(KcpProbePolicy.REVOKE, 1, 0, null, ByteBuffer.allocate(4).putInt(conv).array()), deadline);
                ProtocolFrame response = read(deadline);
                require(response, KcpProbePolicy.REVOKE);
                if (response.payload().length != 0) { throw new IOException("invalid revoke response"); }
            } catch (IOException failure) { throw new java.util.concurrent.CompletionException(failure); }
        }, executor);
    }
    private void write(final ProtocolFrame frame, final long deadline) throws IOException {
        millis(deadline);
        byte[] bytes = KcpProbeServer.CONTROL_CODEC.encode(frame);
        var output = new DataOutputStream(socket.getOutputStream());
        output.writeInt(bytes.length); output.write(bytes); output.flush();
    }
    private ProtocolFrame read(final long deadline) throws IOException {
        var input = new DataInputStream(socket.getInputStream());
        byte[] prefix = readBytes(input, 4, deadline);
        int size = ByteBuffer.wrap(prefix).getInt();
        if (size < 1 || size > KcpProbePolicy.CONTROL_BODY) { throw new IOException("invalid control frame size"); }
        try { return KcpProbeServer.CONTROL_CODEC.decode(readBytes(input, size, deadline)); }
        catch (RuntimeException failure) { throw new IOException("invalid control frame"); }
    }
    private byte[] readBytes(final DataInputStream input, final int size, final long deadline) throws IOException {
        byte[] bytes = new byte[size];
        int offset = 0;
        while (offset < size) {
            socket.setSoTimeout(millis(deadline));
            int count = input.read(bytes, offset, size - offset);
            if (count < 0) { throw new IOException("control closed before response"); }
            offset += count;
        }
        return bytes;
    }
    private static void require(final ProtocolFrame frame, final int id) throws IOException {
        if (frame.protocolId() != id || frame.protocolVersion() != 1 || frame.flags() != 0 || frame.extensionLength() != 0) {
            throw new IOException("invalid control response");
        }
    }
    private static int millis(final long deadline) throws SocketTimeoutException {
        long left = deadline - System.nanoTime();
        if (left <= 0) { throw new SocketTimeoutException("probe deadline exceeded"); }
        return (int) Math.max(1, TimeUnit.NANOSECONDS.toMillis(left));
    }
    @Override public void close() throws IOException { socket.close(); }
}
