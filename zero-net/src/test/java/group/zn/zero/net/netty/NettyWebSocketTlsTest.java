package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.net.ConnectionInitialization;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.lifecycle.ProductionNetworkConnectionAttributes;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import io.netty.handler.ssl.SslContext;
import io.netty.handler.ssl.SslContextBuilder;
import io.netty.handler.ssl.SslProvider;
import io.netty.handler.ssl.util.SelfSignedCertificate;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.Socket;
import java.net.SocketException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.KeyStore;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLHandshakeException;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.TrustManagerFactory;
import org.junit.jupiter.api.Test;

/** 真实 WSS：信任及目标名、双握手顺序、初始化总预算和实际资源释放。 @author zn */
class NettyWebSocketTlsTest {
    private static final ServerOptions OPTIONS = ServerOptions.websocket("127.0.0.1", 0).withIoThreads(1, 1);

    @Test void clientContextIsRejectedBeforeAnyListenerRegistration() throws Exception {
        var budget = new NettyConnectionAdmission(1, 1);
        SslContext client = SslContextBuilder.forClient().sslProvider(SslProvider.JDK).build();
        assertThrows(IllegalArgumentException.class, () -> server(null, budget, client,
                new Observer(), NettyInitializationOptions.defaults()));
        assertEquals(0, budget.snapshot().listeners());
        assertEquals(0, budget.snapshot().admitted());
    }

    @Test void tlsAndUpgradeMustBothFinishBeforeBusinessAndOnOpen() throws Exception {
        try (var fixture = new Fixture(1000, NettyInitializationOptions.Completion.TRANSPORT_READY)) {
            try (var socket = fixture.connect(fixture.client, "localhost")) {
                NettyInitializationDeadlineTest.await(() -> fixture.budget.snapshot().admitted() == 1);
                assertEquals(0, fixture.observer.opens.get());
                socket.startHandshake();
                fixture.io.workers().submit(() -> { }).get(3, TimeUnit.SECONDS);
                assertEquals(0, fixture.observer.opens.get(), "TLS alone is not a WebSocket connection");
                upgrade(socket);
                IConnection connection = fixture.observer.connections.poll(3, TimeUnit.SECONDS);
                assertNotNull(connection);
                assertEquals(0, fixture.observer.unready.get());
                assertTrue(connection.attributes().get(ProductionNetworkConnectionAttributes.TLS_ESTABLISHED).orElse(false));
                fixture.io.boss().schedule(() -> { }, 1100, TimeUnit.MILLISECONDS).get(3, TimeUnit.SECONDS);
                assertTrue(((ConnectionInitialization) connection).completeInitialization());
                echo(socket);
                assertEquals(1, fixture.observer.business.get());
                connection.close().toCompletableFuture().get(3, TimeUnit.SECONDS);
                assertFalse(((ConnectionInitialization) connection).completeInitialization());
            }
            NettyInitializationDeadlineTest.await(() -> fixture.observer.closes.get() == 1);
            assertEquals(0, fixture.observer.errors.get());
        }
    }

    @Test void untrustedCertificateAndWrongTargetNameAreRejectedWithoutApplicationCallbacks() throws Exception {
        try (var fixture = new Fixture(1000, NettyInitializationOptions.Completion.TRANSPORT_READY)) {
            try (var socket = fixture.connect(SSLContext.getDefault(), "localhost")) {
                assertThrows(SSLHandshakeException.class, socket::startHandshake);
            }
            NettyInitializationDeadlineTest.await(() -> fixture.budget.snapshot().admitted() == 0);
            try (var socket = fixture.connect(fixture.client, "different.invalid")) {
                assertThrows(SSLHandshakeException.class, socket::startHandshake);
            }
            NettyInitializationDeadlineTest.await(() -> fixture.budget.snapshot().admitted() == 0);
            fixture.observer.assertUnopened();
        }
    }

    @Test void plaintextAndIdleTlsAreRejectedAndActuallyReturnAdmission() throws Exception {
        try (var fixture = new Fixture(300, NettyInitializationOptions.Completion.TRANSPORT_READY)) {
            for (byte[] attempt : List.of("GET /game HTTP/1.1\r\n\r\n".getBytes(StandardCharsets.US_ASCII),
                    new byte[0], new byte[]{0x16, 0x03, 0x03, 0, 0x10, 0x01})) {
                long started = System.nanoTime();
                try (var socket = NettyInitializationDeadlineTest.connect(fixture.server.boundPort())) {
                    socket.getOutputStream().write(attempt); socket.getOutputStream().flush();
                    closed(socket, fixture.budget);
                }
                if (attempt.length < 10) assertTrue(elapsedMillis(started) >= 200, "configured handshake timeout is observed");
                NettyInitializationDeadlineTest.await(() -> fixture.budget.snapshot().admitted() == 0);
                fixture.observer.assertUnopened();
            }
            assertTrue(fixture.observer.errors.get() > 0);
        }
    }

    @Test void tlsAndUpgradeDoNotRestartTheApplicationAuthenticationDeadline() throws Exception {
        try (var fixture = new Fixture(1000, NettyInitializationOptions.Completion.APPLICATION_AUTHENTICATED)) {
            long started = System.nanoTime();
            try (var socket = fixture.connect(fixture.client, "localhost")) {
                socket.startHandshake();
                fixture.io.boss().schedule(() -> { }, 600, TimeUnit.MILLISECONDS).get(3, TimeUnit.SECONDS);
                upgrade(socket);
                IConnection connection = fixture.observer.connections.poll(3, TimeUnit.SECONDS);
                assertNotNull(connection);
                long upgraded = System.nanoTime();
                closed(socket, fixture.budget);
                assertTrue(elapsedMillis(started) >= 850, "absolute initialization deadline is not an immediate close");
                assertTrue(elapsedMillis(upgraded) < 850, "upgrade must not start a fresh one-second authentication budget");
                assertFalse(((ConnectionInitialization) connection).completeInitialization());
            }
            NettyInitializationDeadlineTest.await(() -> fixture.observer.closes.get() == 1);
            assertEquals(0, fixture.observer.business.get());
        }
    }

    private static long elapsedMillis(final long started) {
        return TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - started);
    }

    private static NettyWebSocketServer server(final NettyIoResources io, final NettyConnectionAdmission budget,
            final SslContext tls, final Observer observer, final NettyInitializationOptions initialization) {
        return new NettyWebSocketServer(OPTIONS, "/game", new ZeroBinaryFrameCodec(), (connection, frame) -> {
            if (observer.opens.get() != 1 || !connection.attributes()
                    .get(ProductionNetworkConnectionAttributes.TLS_ESTABLISHED).orElse(false)) observer.unready.incrementAndGet();
            observer.business.incrementAndGet(); return CompletableFuture.completedFuture(List.of(frame));
        }, observer, Runnable::run, io, 1000, budget, initialization, NettyPartialReadOptions.defaults(),
                new NettyOutboundPolicy(Duration.ofSeconds(10), OPTIONS.tuning().maxPendingBytesTotal()), tls);
    }

    private static void upgrade(final Socket socket) throws Exception {
        String request = "GET /game HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                + "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n";
        socket.getOutputStream().write(request.getBytes(StandardCharsets.US_ASCII)); socket.getOutputStream().flush();
        var response = new ByteArrayOutputStream();
        while (!response.toString(StandardCharsets.US_ASCII).endsWith("\r\n\r\n")) {
            int value = socket.getInputStream().read();
            assertTrue(value >= 0 && response.size() < 8192, "bounded complete upgrade response"); response.write(value);
        }
        assertTrue(response.toString(StandardCharsets.US_ASCII).startsWith("HTTP/1.1 101"));
    }

    private static void echo(final Socket socket) throws Exception {
        var codec = new ZeroBinaryFrameCodec();
        var frame = new ProtocolFrame(1, 1, 0, new byte[0], new byte[]{7, 8, 9});
        byte[] wire = codec.encode(frame);
        assertTrue(wire.length < 126);
        var output = new DataOutputStream(socket.getOutputStream());
        byte[] mask = {1, 2, 3, 4};
        output.writeByte(0x82); output.writeByte(0x80 | wire.length); output.write(mask);
        for (int i = 0; i < wire.length; i++) output.writeByte(wire[i] ^ mask[i % 4]);
        output.flush();
        var input = new DataInputStream(socket.getInputStream());
        assertEquals(0x82, input.readUnsignedByte());
        int length = input.readUnsignedByte();
        assertTrue(length > 0 && length < 126);
        assertArrayEquals(frame.payload(), codec.decode(input.readNBytes(length)).payload());
    }

    private static void closed(final Socket socket, final NettyConnectionAdmission budget) throws Exception {
        try {
            int count = 0;
            while (socket.getInputStream().read() != -1) assertTrue(++count < 8192, "bounded alert/close response");
        } catch (SocketException reset) {
            // 畸形输入可以触发 reset；真实 closeFuture 必须随后归还名额。
            NettyInitializationDeadlineTest.await(() -> budget.snapshot().admitted() == 0);
        }
    }

    /** 本用例独占证书和 IO；不接触旧材料，不信任任意证书。 */
    private static final class Fixture implements AutoCloseable {
        private final SelfSignedCertificate certificate;
        private final NettyConnectionAdmission budget = new NettyConnectionAdmission(1, 1);
        private final Observer observer = new Observer();
        private final NettyIoResources io;
        private final NettyWebSocketServer server;
        private final SSLContext client;

        Fixture(final int millis, final NettyInitializationOptions.Completion completion) throws Exception {
            certificate = new SelfSignedCertificate("localhost");
            NettyIoResources opened = null;
            try {
                var store = KeyStore.getInstance("PKCS12"); store.load(null, null);
                store.setCertificateEntry("fixture", certificate.cert());
                var trust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()); trust.init(store);
                client = SSLContext.getInstance("TLS"); client.init(null, trust.getTrustManagers(), null);
                SslContext tls = SslContextBuilder.forServer(certificate.certificate(), certificate.privateKey())
                        .sslProvider(SslProvider.JDK).protocols("TLSv1.3", "TLSv1.2").build();
                opened = NettyIoResources.open(OPTIONS); io = opened;
                server = server(io, budget, tls, observer, new NettyInitializationOptions(Duration.ofMillis(millis), completion));
                server.start();
            } catch (Exception | Error failure) {
                try { if (opened != null) opened.close(); }
                catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
                finally { certificate.delete(); }
                throw failure;
            }
        }

        SSLSocket connect(final SSLContext context, final String peerName) throws Exception {
            Socket transport = NettyInitializationDeadlineTest.connect(server.boundPort());
            try {
                var socket = (SSLSocket) context.getSocketFactory().createSocket(transport, peerName, server.boundPort(), true);
                socket.setSoTimeout(3000);
                var parameters = socket.getSSLParameters(); parameters.setEndpointIdentificationAlgorithm("HTTPS");
                socket.setSSLParameters(parameters); return socket;
            } catch (Exception | Error failure) { transport.close(); throw failure; }
        }

        @Override public void close() throws Exception {
            try {
                var listener = NioListenerProbe.capture(io, server.boundPort());
                server.stop(); server.termination().toCompletableFuture().get(3, TimeUnit.SECONDS);
                assertEquals(0, budget.snapshot().admitted()); assertEquals(0, budget.snapshot().listeners());
                assertFalse(io.snapshot().closing(), "borrowed IO remains owned by the caller");
                NioListenerProbe.assertClosed(listener);
            } finally {
                try { io.close(); } finally {
                    certificate.delete();
                    assertFalse(Files.exists(certificate.certificate().toPath()));
                    assertFalse(Files.exists(certificate.privateKey().toPath()));
                }
            }
        }
    }

    /** 不在异步回调里用断言；失败由测试线程审查。 */
    private static final class Observer implements ConnectionListener {
        private final AtomicInteger opens = new AtomicInteger();
        private final AtomicInteger closes = new AtomicInteger();
        private final AtomicInteger unready = new AtomicInteger();
        private final AtomicInteger business = new AtomicInteger();
        private final AtomicInteger errors = new AtomicInteger();
        private final LinkedBlockingQueue<IConnection> connections = new LinkedBlockingQueue<>();
        @Override public void onOpen(final IConnection connection) {
            if (!connection.attributes().get(ProductionNetworkConnectionAttributes.TLS_ESTABLISHED).orElse(false)) unready.incrementAndGet();
            opens.incrementAndGet(); connections.add(connection);
        }
        @Override public void onClose(final IConnection connection) { closes.incrementAndGet(); }
        @Override public void onException(final IConnection connection, final Throwable cause) { errors.incrementAndGet(); }
        void assertUnopened() { assertEquals(0, opens.get()); assertEquals(0, closes.get()); assertEquals(0, business.get()); }
    }
}
