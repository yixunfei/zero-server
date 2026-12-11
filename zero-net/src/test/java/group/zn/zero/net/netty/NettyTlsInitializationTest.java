package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.net.ConnectionInitialization;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.ServerFrameHandler;
import group.zn.zero.net.lifecycle.ProductionNetworkConnectionAttributes;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import io.netty.handler.ssl.SslContext;
import io.netty.handler.ssl.SslContextBuilder;
import io.netty.handler.ssl.util.SelfSignedCertificate;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.SocketException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.KeyStore;
import java.security.cert.CertificateFactory;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.TrustManagerFactory;
import org.junit.jupiter.api.Test;

/** 真实 TLS 初始化与 onOpen 时序；证书仅本用例使用，私钥不输出。 @author zn */
class NettyTlsInitializationTest {
    @Test void missingMalformedAndTimedOutHandshakesNeverPublishOnOpen() throws Exception {
        var certificate = new SelfSignedCertificate();
        try {
            SslContext tls = SslContextBuilder.forServer(certificate.certificate(), certificate.privateKey()).build();
            var budget = new NettyConnectionAdmission(1, 1);
            var observer = new Observer();
            var businessCalls = new AtomicInteger();
            try (var io = NettyIoResources.open(NettyInitializationDeadlineTest.TCP)) {
                var server = server(io, budget, tls, 300, observer, (connection, frame) -> {
                    businessCalls.incrementAndGet(); return CompletableFuture.completedFuture(List.of(frame));
                });
                try {
                    server.start();
                    List<byte[]> attempts = List.of(new byte[0], "not a TLS record\r\n".getBytes(StandardCharsets.US_ASCII),
                            new byte[]{0x16, 0x03, 0x03, 0x00, 0x10, 0x01});
                    for (int i = 0; i < attempts.size(); i++) {
                        long start = System.nanoTime();
                        try (var socket = NettyInitializationDeadlineTest.connect(server.boundPort())) {
                            socket.getOutputStream().write(attempts.get(i)); socket.getOutputStream().flush();
                            readClosed(socket, budget);
                        }
                        long elapsed = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start);
                        if (i != 1) assertTrue(elapsed >= 200, "missing/partial handshake waits for the configured deadline");
                        NettyInitializationDeadlineTest.await(() -> budget.snapshot().admitted() == 0);
                        assertEquals(0, observer.opens.get(), "no transport-ready callback before a successful TLS handshake");
                        assertEquals(0, observer.closes.get(), "no onClose for a connection never published to the listener");
                        assertEquals(0, businessCalls.get());
                    }
                    assertTrue(observer.errors.get() > 0, "malformed TLS is rejected through the existing failure path");
                } finally { stopAndVerify(server, budget, io); }
            }
        } finally { deleteCertificate(certificate); }
    }

    @Test void successfulOnOpenObservesEstablishedTlsAndCancelsTheTransportDeadline() throws Exception {
        var certificate = new SelfSignedCertificate();
        try {
            SslContext tls = SslContextBuilder.forServer(certificate.certificate(), certificate.privateKey()).build();
            SSLContext client = trustedClient(certificate);
            var budget = new NettyConnectionAdmission(1, 1);
            var observer = new Observer();
            var businessCalls = new AtomicInteger();
            var prematureBusiness = new AtomicInteger();
            try (var io = NettyIoResources.open(NettyInitializationDeadlineTest.TCP)) {
                var server = server(io, budget, tls, 1000, observer, (connection, frame) -> {
                    if (observer.opens.get() != 1 || !connection.attributes()
                            .get(ProductionNetworkConnectionAttributes.TLS_ESTABLISHED).orElse(false)) prematureBusiness.incrementAndGet();
                    businessCalls.incrementAndGet(); return CompletableFuture.completedFuture(List.of(frame));
                });
                try {
                    server.start();
                    try (var socket = (SSLSocket) client.getSocketFactory().createSocket("127.0.0.1", server.boundPort())) {
                        socket.setSoTimeout(3000);
                        NettyInitializationDeadlineTest.await(() -> budget.snapshot().admitted() == 1);
                        io.workers().submit(() -> { }).get(3, TimeUnit.SECONDS);
                        assertEquals(0, observer.opens.get(), "TCP connection alone must not publish TLS onOpen");
                        socket.startHandshake();
                        IConnection connection = observer.connections.poll(3, TimeUnit.SECONDS);
                        assertNotNull(connection);
                        assertEquals(1, observer.opens.get());
                        assertEquals(0, observer.unreadyOpens.get());
                        assertTrue(connection.attributes().get(ProductionNetworkConnectionAttributes.TLS_ESTABLISHED).orElse(false));
                        io.boss().schedule(() -> { }, 1100, TimeUnit.MILLISECONDS).get(3, TimeUnit.SECONDS);
                        assertTrue(((ConnectionInitialization) connection).completeInitialization());
                        var codec = new ZeroBinaryFrameCodec();
                        var frame = new ProtocolFrame(1, 1, 0, new byte[0], new byte[]{7, 8, 9});
                        byte[] wire = codec.encode(frame);
                        var output = new DataOutputStream(socket.getOutputStream());
                        output.writeInt(wire.length); output.write(wire); output.flush();
                        var input = new DataInputStream(socket.getInputStream());
                        int length = input.readInt();
                        assertTrue(length > 0 && length < 128);
                        assertArrayEquals(frame.payload(), codec.decode(input.readNBytes(length)).payload());
                        assertEquals(1, businessCalls.get());
                        assertEquals(0, prematureBusiness.get());
                        connection.close().toCompletableFuture().get(3, TimeUnit.SECONDS);
                        assertFalse(((ConnectionInitialization) connection).completeInitialization());
                    }
                    NettyInitializationDeadlineTest.await(() -> observer.closes.get() == 1);
                    assertEquals(0, observer.errors.get());
                } finally { stopAndVerify(server, budget, io); }
            }
        } finally { deleteCertificate(certificate); }
    }

    private static NettyTcpServer server(final NettyIoResources io, final NettyConnectionAdmission budget,
            final SslContext tls, final int millis, final Observer observer, final ServerFrameHandler handler) {
        return new NettyTcpServer(NettyInitializationDeadlineTest.TCP, new ZeroBinaryFrameCodec(), handler, observer,
                Runnable::run, null, tls, io, new TcpAdmissionOptions(1, Duration.ofSeconds(10)), 1000, budget,
                new NettyInitializationOptions(Duration.ofMillis(millis), NettyInitializationOptions.Completion.TRANSPORT_READY));
    }

    /** 仅信任这次生成的自签证书；不使用无条件接受所有服务端证书的 TrustManager。 */
    private static SSLContext trustedClient(final SelfSignedCertificate certificate) throws Exception {
        var store = KeyStore.getInstance(KeyStore.getDefaultType());
        store.load(null, null);
        try (var input = Files.newInputStream(certificate.certificate().toPath())) {
            store.setCertificateEntry("fixture", CertificateFactory.getInstance("X.509").generateCertificate(input));
        }
        var trust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        trust.init(store);
        var client = SSLContext.getInstance("TLS");
        client.init(null, trust.getTrustManagers(), null);
        return client;
    }

    private static void readClosed(final java.net.Socket socket, final NettyConnectionAdmission budget) throws Exception {
        int received = 0;
        try {
            while (socket.getInputStream().read() != -1) assertTrue(++received < 8192, "bounded TLS alert/close output");
        } catch (SocketException reset) {
            // 畸形 TLS 可以由真实 socket reset 结束；随后还核对 server 的真实 closeFuture 归还。
            NettyInitializationDeadlineTest.await(() -> budget.snapshot().admitted() == 0);
        }
    }

    private static void stopAndVerify(final NettyTcpServer server, final NettyConnectionAdmission budget,
            final NettyIoResources io) throws Exception {
        var listener = server.boundPort() == 0 ? null : NioListenerProbe.capture(io, server.boundPort());
        server.stop();
        server.termination().toCompletableFuture().get(3, TimeUnit.SECONDS);
        assertEquals(0, budget.snapshot().admitted());
        assertEquals(0, budget.snapshot().listeners());
        assertFalse(io.snapshot().closing(), "server borrows IO; its caller still owns the group");
        if (listener != null) NioListenerProbe.assertClosed(listener);
    }

    private static void deleteCertificate(final SelfSignedCertificate certificate) {
        var publicFile = certificate.certificate().toPath();
        var privateFile = certificate.privateKey().toPath();
        certificate.delete();
        assertFalse(Files.exists(publicFile)); assertFalse(Files.exists(privateFile));
    }

    /** 记录真实回调次序，不在 Netty 回调中用可能被拦截的断言伪造测试成功。 */
    private static final class Observer implements ConnectionListener {
        private final AtomicInteger opens = new AtomicInteger();
        private final AtomicInteger unreadyOpens = new AtomicInteger();
        private final AtomicInteger closes = new AtomicInteger();
        private final AtomicInteger errors = new AtomicInteger();
        private final LinkedBlockingQueue<IConnection> connections = new LinkedBlockingQueue<>();
        @Override public void onOpen(final IConnection connection) {
            if (!connection.attributes().get(ProductionNetworkConnectionAttributes.TLS_ESTABLISHED).orElse(false)) {
                unreadyOpens.incrementAndGet();
            }
            opens.incrementAndGet(); connections.add(connection);
        }
        @Override public void onClose(final IConnection connection) { closes.incrementAndGet(); }
        @Override public void onException(final IConnection connection, final Throwable cause) { errors.incrementAndGet(); }
    }
}
