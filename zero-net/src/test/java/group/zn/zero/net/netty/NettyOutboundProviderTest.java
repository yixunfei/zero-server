package group.zn.zero.net.netty;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.NetworkTransport;
import group.zn.zero.net.NetworkTuning;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ProtocolFrameCodec;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 真实TCP/WS listener接线、共享额度和慢读内核写；无游戏业务。 @author zn */
class NettyOutboundProviderTest {
    private static final ProtocolFrame SMALL = new ProtocolFrame(1, 1, 0, null, new byte[100]);

    @Test void inconsistentSharedPolicyIsRejectedBeforeListenerAcquiresResources() {
        var wrong = new NettyOutboundPolicy(Duration.ofMillis(200), 2000);
        var capture = new Capture();
        assertThrows(IllegalArgumentException.class, () -> tcp(options(false, 1000), new ZeroBinaryFrameCodec(), capture, wrong, null));
        assertThrows(IllegalArgumentException.class, () -> websocket(options(true, 1000), capture, wrong, null));
        assertFalse(capture.open.isDone());
        assertEquals(0, wrong.pendingBytes());
    }

    @Test void realListenersShareQuotaWhileIndependentServiceRemainsAvailable() throws Exception {
        var codec = new HeldCodec(); var left = new Capture(); var right = new Capture(); var separate = new Capture();
        var shared = new NettyOutboundPolicy(Duration.ofSeconds(5), 1000);
        var independent = new NettyOutboundPolicy(Duration.ofSeconds(5), 1000);
        var tcp = tcp(options(false, 1000), codec, left, shared, null);
        var ws = websocket(options(true, 1000), right, shared, null);
        var other = tcp(options(false, 1000), new ZeroBinaryFrameCodec(), separate, independent, null);
        try {
            tcp.start(); ws.start(); other.start();
            try (var first = connect(tcp.boundPort()); var second = connect(ws.boundPort()); var third = connect(other.boundPort())) {
                upgrade(second);
                var a = left.open.get(3, TimeUnit.SECONDS); var b = right.open.get(3, TimeUnit.SECONDS);
                var c = separate.open.get(3, TimeUnit.SECONDS);
                var held = ((NettyConnection) a).sendFrames(List.of(SMALL, SMALL)).toCompletableFuture();
                assertTrue(codec.entered.await(3, TimeUnit.SECONDS));
                assertTrue(shared.pendingBytes() > 0);
                assertCode(b.sendFrame(SMALL).toCompletableFuture(), NetErrorCode.OUTBOUND_OVERFLOW);
                c.sendFrame(SMALL).toCompletableFuture().get(3, TimeUnit.SECONDS);
                readFrame(third, false, SMALL);
                assertEquals(0, independent.pendingBytes());
                codec.resume.countDown(); held.get(3, TimeUnit.SECONDS);
                readFrame(first, false, SMALL); readFrame(first, false, SMALL);
                b.sendFrame(SMALL).toCompletableFuture().get(3, TimeUnit.SECONDS);
                readFrame(second, true, SMALL);
                assertEquals(0, shared.pendingBytes());
            }
        } finally { codec.resume.countDown(); other.stop(); ws.stop(); tcp.stop(); }
        assertTrue(tcp.termination().toCompletableFuture().isDone());
        assertTrue(ws.termination().toCompletableFuture().isDone());
        assertTrue(other.termination().toCompletableFuture().isDone());
    }

    @Test void actualTcpSlowReaderUsesSelectedWriteDeadline() throws Exception {
        assertDeadlineChange(false);
    }

    @Test void actualWebsocketSlowReaderUsesSelectedWriteDeadline() throws Exception {
        assertDeadlineChange(true);
    }

    private static void assertDeadlineChange(final boolean websocket) throws Exception {
        long shorter = slowReader(websocket, 200);
        long longer = slowReader(websocket, 700);
        assertTrue(shorter >= 150, "deadline is measured from send admission");
        assertTrue(longer >= 600 && longer > shorter + 200, "configured value must change real socket behavior");
    }

    private static long slowReader(final boolean websocket, final long millis) throws Exception {
        long bytes = 17L * 1024 * 1024;
        ServerOptions options = options(websocket, bytes);
        try (var io = NettyIoResources.open(options)) {
            return slowReader(websocket, millis, options, bytes, io);
        }
    }

    private static long slowReader(final boolean websocket, final long millis, final ServerOptions options,
            final long bytes, final NettyIoResources io) throws Exception {
        var capture = new Capture();
        var policy = new NettyOutboundPolicy(Duration.ofMillis(millis), bytes);
        var tcp = websocket ? null : tcp(options, new ZeroBinaryFrameCodec(), capture, policy, io);
        var ws = websocket ? websocket(options, capture, policy, io) : null;
        io.netty.channel.Channel listener;
        int port = 0; long elapsed;
        try {
            if (websocket) { ws.start(); port = ws.boundPort(); } else { tcp.start(); port = tcp.boundPort(); }
            listener = NioListenerProbe.capture(io, port);
            try (var socket = connect(port)) {
                if (websocket) upgrade(socket);
                var connection = capture.open.get(3, TimeUnit.SECONDS);
                connection.sendFrame(SMALL).toCompletableFuture().get(3, TimeUnit.SECONDS);
                readFrame(socket, websocket, SMALL);
                var large = new ProtocolFrame(1, 1, 0, null, new byte[128 * 1024]);
                long started = System.nanoTime();
                var batch = Collections.nCopies(64, large);
                var sent = (websocket ? ((NettyWebSocketConnection) connection).sendFrames(batch)
                        : ((NettyConnection) connection).sendFrames(batch)).toCompletableFuture();
                sent.handle((value, failure) -> null).get(5, TimeUnit.SECONDS);
                elapsed = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - started);
                assertCode(sent, NetErrorCode.WRITE_TIMEOUT);
                assertEquals(0, policy.pendingBytes());
                capture.closed.get(3, TimeUnit.SECONDS);
                assertCode(connection.sendFrame(SMALL).toCompletableFuture(), NetErrorCode.SEND_FAILED);
                System.out.println("write-deadline transport=" + (websocket ? "ws" : "tcp")
                        + " configuredMs=" + millis + " observedMs=" + elapsed);
            }
        } finally { if (websocket) ws.stop(); else tcp.stop(); }
        var terminated = websocket ? ws.termination() : tcp.termination();
        terminated.toCompletableFuture().get(3, TimeUnit.SECONDS);
        NioListenerProbe.assertClosed(listener);
        return elapsed;
    }

    private static ServerOptions options(final boolean websocket, final long bytes) {
        var options = websocket ? ServerOptions.websocket("127.0.0.1", 0) : ServerOptions.tcp("127.0.0.1", 0);
        return options.withIoThreads(1, 1).withMaxFrameLength(150000).withTuning(
                new NetworkTuning(NetworkTransport.NIO, 128, 32768, 65536, bytes, bytes, 0));
    }
    private static NettyTcpServer tcp(final ServerOptions options, final ProtocolFrameCodec codec,
            final Capture capture, final NettyOutboundPolicy policy, final NettyIoResources io) {
        return new NettyTcpServer(options, codec, (connection, frame) -> CompletableFuture.completedFuture(List.of()),
                capture, Runnable::run, null, null, io, new TcpAdmissionOptions(2, Duration.ofSeconds(5)), 1000, null,
                NettyInitializationOptions.defaults(), NettyPartialReadOptions.defaults(), policy);
    }
    private static NettyWebSocketServer websocket(final ServerOptions options, final Capture capture,
            final NettyOutboundPolicy policy, final NettyIoResources io) {
        return new NettyWebSocketServer(options, "/test", new ZeroBinaryFrameCodec(),
                (connection, frame) -> CompletableFuture.completedFuture(List.of()), capture, Runnable::run, io, 1000, null,
                NettyInitializationOptions.defaults(), NettyPartialReadOptions.defaults(), policy);
    }
    private static Socket connect(final int port) throws Exception {
        var socket = new Socket();
        try {
            socket.setReceiveBufferSize(1024); socket.setSoTimeout(3000);
            socket.connect(new InetSocketAddress("127.0.0.1", port), 3000);
            return socket;
        } catch (Exception failure) { socket.close(); throw failure; }
    }
    private static void upgrade(final Socket socket) throws Exception {
        socket.getOutputStream().write(("GET /test HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                + "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n")
                .getBytes(StandardCharsets.US_ASCII));
        socket.getOutputStream().flush(); var bytes = new ByteArrayOutputStream();
        while (!bytes.toString(StandardCharsets.US_ASCII).endsWith("\r\n\r\n")) {
            int next = socket.getInputStream().read(); assertTrue(next >= 0 && bytes.size() < 8192); bytes.write(next);
        }
        assertTrue(bytes.toString(StandardCharsets.US_ASCII).startsWith("HTTP/1.1 101"));
    }
    private static void readFrame(final Socket socket, final boolean websocket, final ProtocolFrame expected) throws Exception {
        var input = new DataInputStream(socket.getInputStream()); int length;
        if (websocket) {
            assertEquals(0x82, input.readUnsignedByte()); length = input.readUnsignedByte();
            assertTrue(length <= 126); if (length == 126) length = input.readUnsignedShort();
        } else length = input.readInt();
        assertTrue(length > 0 && length < 150000);
        assertArrayEquals(new ZeroBinaryFrameCodec().encode(expected), input.readNBytes(length));
    }
    private static void assertCode(final CompletableFuture<Void> stage, final NetErrorCode code) {
        var failure = assertThrows(CompletionException.class, stage::join);
        assertEquals(code, ((ZeroException) failure.getCause()).errorCode());
    }
    /** 只记录实际provider发布的连接。 */
    private static final class Capture implements ConnectionListener {
        private final CompletableFuture<IConnection> open = new CompletableFuture<>();
        private final CompletableFuture<Void> closed = new CompletableFuture<>();
        @Override public void onOpen(final IConnection connection) { open.complete(connection); }
        @Override public void onClose(final IConnection connection) { closed.complete(null); }
    }
    /** 有限阻塞仅用于精确排列共享额度争用；不放入产品或业务样本。 */
    private static final class HeldCodec implements ProtocolFrameCodec {
        private final CountDownLatch entered = new CountDownLatch(1);
        private final CountDownLatch resume = new CountDownLatch(1);
        private final ZeroBinaryFrameCodec delegate = new ZeroBinaryFrameCodec();
        @Override public int encodedLength(final ProtocolFrame frame) { return delegate.encodedLength(frame); }
        @Override public byte[] encode(final ProtocolFrame frame) {
            entered.countDown();
            try { if (!resume.await(3, TimeUnit.SECONDS)) throw new IllegalStateException("controlled codec was not released"); }
            catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException(failure); }
            return delegate.encode(frame);
        }
        @Override public ProtocolFrame decode(final byte[] bytes) { return delegate.decode(bytes); }
    }
}
