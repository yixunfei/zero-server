const serviceKcpControlJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.net.kcp.KcpConnectInfo;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.util.Objects;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocket;

/** 客户端持有认证 TLS 控制连接；关闭后对应 KCP 会话失去授权。 @author zn */
public final class ServiceKcpControl implements AutoCloseable {
    private static final int CONTROL_BYTES = 4096;
    private final SSLSocket control;
    private final KcpConnectInfo info;

    private ServiceKcpControl(final SSLSocket control, final KcpConnectInfo info) {
        this.control = control;
        this.info = info;
    }

    /**
     * 使用调用者的信任库并校验证书目标，申请一份受保护的 KCP 连接描述。
     * TCP 连接、TLS 握手和读取受同一截止时间约束。实例不保存令牌。
     */
    public static ServiceKcpControl open(final String host, final int port, final SSLContext trust,
            final String token, final Duration timeout) throws IOException {
        Objects.requireNonNull(trust, "trust");
        if (token == null || !token.matches("[A-Za-z0-9_-]{43,128}") || port < 1 || port > 65535
                || timeout.isZero() || timeout.isNegative() || timeout.compareTo(Duration.ofMinutes(1)) > 0) {
            throw new IllegalArgumentException("invalid KCP control input");
        }
        long deadline = System.nanoTime() + timeout.toNanos();
        var socket = new Socket();
        try {
            socket.connect(new InetSocketAddress(host, port), remainingMillis(deadline));
            var secure = (SSLSocket) trust.getSocketFactory().createSocket(socket, host, port, true);
            var ssl = secure.getSSLParameters();
            ssl.setEndpointIdentificationAlgorithm("HTTPS");
            secure.setSSLParameters(ssl);
            secure.setSoTimeout(remainingMillis(deadline));
            secure.startHandshake();
            var info = authenticate(secure, token, deadline);
            return new ServiceKcpControl(secure, info);
        } catch (IOException | RuntimeException | Error failure) {
            try { socket.close(); } catch (IOException cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    private static KcpConnectInfo authenticate(final SSLSocket socket, final String token, final long deadline)
            throws IOException {
        int protocol = ServiceKcpEndpoint.CONTROL_PROTOCOL;
        var codec = new ZeroBinaryFrameCodec(0, CONTROL_BYTES);
        var login = codec.encode(new ProtocolFrame(protocol, 1, 0, null, token.getBytes(StandardCharsets.US_ASCII)));
        var output = new DataOutputStream(socket.getOutputStream());
        output.writeInt(login.length);
        output.write(login);
        output.flush();
        var input = new DataInputStream(socket.getInputStream());
        var header = read(socket, input, 4, deadline);
        int length = java.nio.ByteBuffer.wrap(header).getInt();
        if (length < 1 || length > CONTROL_BYTES) throw new IOException("invalid KCP control frame length");
        var reply = codec.decode(read(socket, input, length, deadline));
        if (reply.protocolId() != protocol || reply.protocolVersion() != 1 || reply.flags() != 0
                || reply.extensionLength() != 0) throw new IOException("invalid KCP control frame");
        var info = KcpConnectInfo.decode(reply.payload());
        if (!info.options().requireControlTls() || info.options().transport().protectionId() != 2
                || !info.ticket().expiresAt().isAfter(Instant.now())) throw new IOException("invalid KCP protection or ticket");
        return info;
    }

    private static byte[] read(final SSLSocket socket, final DataInputStream input,
            final int size, final long deadline) throws IOException {
        var bytes = new byte[size];
        int offset = 0;
        while (offset < size) {
            socket.setSoTimeout(remainingMillis(deadline));
            int count = input.read(bytes, offset, size - offset);
            if (count < 0) throw new IOException("KCP control closed before authentication");
            offset += count;
        }
        return bytes;
    }

    private static int remainingMillis(final long deadline) throws SocketTimeoutException {
        long remaining = deadline - System.nanoTime();
        if (remaining <= 0) throw new SocketTimeoutException("KCP control deadline expired");
        return (int) Math.max(1, TimeUnit.NANOSECONDS.toMillis(remaining));
    }

    /** 返回包含密钥的连接描述，只用于构造受管 KCP 客户端。 */
    public KcpConnectInfo connectInfo() { return info; }

    /** 包装选中操作的类型化请求。身份已由控制连接绑定。 */
    public static ProtocolFrame request(final long id, final JsonObject body) {
        if (id <= 0) throw new IllegalArgumentException("request id must be positive");
        var envelope = new JsonObject();
        envelope.add("request", Objects.requireNonNull(body, "request"));
        return ServiceProtocol.encode(id, envelope.toString());
    }

    @Override public void close() throws IOException { control.close(); }
}
''';
