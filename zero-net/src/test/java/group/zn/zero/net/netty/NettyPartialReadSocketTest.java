package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ConnectionInitialization;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.ServerFrameHandler;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/** 原生 loopback TCP/WS，验收半 wire 和分片的绝对期限；业务仅最小协议 echo。 @author zn */
class NettyPartialReadSocketTest {
    /** 固定公开测试载荷，无业务语义或秘密。 */
    private static final ProtocolFrame FRAME = new ProtocolFrame(1, 1, 0, new byte[0], new byte[]{7});

    @Test void tcpAuthenticatedHalfHeadersAndPayloadUseActualConfiguredDeadline() throws Exception {
        long shortTime = tcpPartialElapsed(100);
        long longTime = tcpPartialElapsed(350);
        assertTrue(shortTime >= 70);
        assertTrue(longTime >= 270 && longTime > shortTime + 100, "actual runtime uses the selected value");
    }

    private static long tcpPartialElapsed(final long millis) throws Exception {
        var listener = new Capture(); var calls = new AtomicInteger(); var budget = new NettyConnectionAdmission(1, 1);
        var server = tcp(millis, budget, listener, echo(calls));
        long observed = 0;
        try {
            server.start();
            for (int length : List.of(1, 2, 3, 5)) {
                try (var socket = NettyInitializationDeadlineTest.connect(server.boundPort())) {
                    assertTrue(((ConnectionInitialization) listener.opened()).completeInitialization());
                    byte[] wire = tcpWire();
                    socket.getOutputStream().write(wire, 0, length); socket.getOutputStream().flush();
                    long start = System.nanoTime(); NettyInitializationDeadlineTest.eof(socket);
                    observed = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start);
                    assertReadFailure(listener);
                }
                NettyInitializationDeadlineTest.await(() -> budget.snapshot().admitted() == 0);
            }
            assertEquals(0, calls.get());
        } finally { server.stop(); }
        assertTrue(server.termination().toCompletableFuture().isDone()); assertEquals(0, budget.snapshot().listeners());
        return observed;
    }

    @Test void progressDoesNotRenewTcpDeadlineAndPriorCompletedFrameIsNotRolledBack() throws Exception {
        var listener = new Capture(); var calls = new AtomicInteger(); var budget = new NettyConnectionAdmission(1, 1);
        var server = tcp(180, budget, listener, echo(calls));
        try {
            server.start();
            try (var socket = NettyInitializationDeadlineTest.connect(server.boundPort())) {
                assertTrue(((ConnectionInitialization) listener.opened()).completeInitialization());
                socket.getOutputStream().write(tcpWire()); socket.getOutputStream().flush();
                var input = new DataInputStream(socket.getInputStream());
                assertArrayEquals(new ZeroBinaryFrameCodec().encode(FRAME), input.readNBytes(input.readInt()));
                socket.getOutputStream().write(0); socket.getOutputStream().flush();
                Thread.sleep(100); socket.getOutputStream().write(0); socket.getOutputStream().flush();
                long start = System.nanoTime(); NettyInitializationDeadlineTest.eof(socket);
                assertTrue(TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start) < 160, "progress cannot grant a new 180 ms");
                assertReadFailure(listener); assertEquals(1, calls.get(), "previous completed command is not claimed unexecuted");
            }
        } finally { server.stop(); }
        assertEquals(0, budget.snapshot().admitted());
    }

    @Test void completeFrameThenSlowBusinessDoesNotRemainOnReadTimer() throws Exception {
        var listener = new Capture(); var budget = new NettyConnectionAdmission(1, 1);
        var response = new CompletableFuture<List<ProtocolFrame>>(); var called = new CompletableFuture<Void>();
        var server = tcp(50, budget, listener, (connection, frame) -> { called.complete(null); return response; });
        try {
            server.start();
            try (var socket = NettyInitializationDeadlineTest.connect(server.boundPort())) {
                assertTrue(((ConnectionInitialization) listener.opened()).completeInitialization());
                socket.getOutputStream().write(tcpWire()); socket.getOutputStream().flush();
                called.get(3, TimeUnit.SECONDS); Thread.sleep(100); response.complete(List.of(FRAME));
                var input = new DataInputStream(socket.getInputStream());
                assertArrayEquals(new ZeroBinaryFrameCodec().encode(FRAME), input.readNBytes(input.readInt()));
                assertTrue(listener.failures.isEmpty());
            }
        } finally { response.complete(List.of()); server.stop(); }
    }

    @Test void websocketRealHalfHeaderMaskAndPayloadAreBoundedAfterAuthentication() throws Exception {
        var listener = new Capture(); var calls = new AtomicInteger(); var budget = new NettyConnectionAdmission(1, 1);
        var server = websocket(100, budget, listener, echo(calls));
        try {
            server.start();
            for (int length : List.of(1, 2, 4, 7)) {
                try (var socket = NettyInitializationDeadlineTest.connect(server.boundPort())) {
                    upgrade(socket, "13"); assertTrue(((ConnectionInitialization) listener.opened()).completeInitialization());
                    byte[] wire = wsWire(0x82, new ZeroBinaryFrameCodec().encode(FRAME));
                    socket.getOutputStream().write(wire, 0, length); socket.getOutputStream().flush();
                    NettyInitializationDeadlineTest.eof(socket); assertReadFailure(listener);
                }
                NettyInitializationDeadlineTest.await(() -> budget.snapshot().admitted() == 0);
            }
            assertEquals(0, calls.get());
        } finally { server.stop(); }
        assertTrue(server.termination().toCompletableFuture().isDone()); assertEquals(0, budget.snapshot().listeners());
    }

    @Test void websocketContinuationAndControlFramesDoNotRenewMessageDeadline() throws Exception {
        var listener = new Capture(); var calls = new AtomicInteger(); var budget = new NettyConnectionAdmission(1, 1);
        var server = websocket(180, budget, listener, echo(calls));
        try {
            server.start();
            try (var socket = NettyInitializationDeadlineTest.connect(server.boundPort())) {
                upgrade(socket, "13"); assertTrue(((ConnectionInitialization) listener.opened()).completeInitialization());
                send(socket, wsWire(0x02, new byte[]{1}));
                Thread.sleep(70); send(socket, wsWire(0x00, new byte[]{2})); send(socket, wsWire(0x89, new byte[]{3}));
                Thread.sleep(60); send(socket, wsWire(0x8a, new byte[]{4}));
                long start = System.nanoTime(); NettyInitializationDeadlineTest.eof(socket);
                assertTrue(TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start) < 150);
                assertReadFailure(listener); assertEquals(0, calls.get());
            }
        } finally { server.stop(); }
        assertEquals(0, budget.snapshot().admitted());
    }

    @Test void everySupportedUpgradeVersionKeepsNormalBinaryAndPartialWireBehavior() throws Exception {
        var listener = new Capture(); var calls = new AtomicInteger(); var budget = new NettyConnectionAdmission(1, 1);
        var server = websocket(120, budget, listener, echo(calls));
        try {
            server.start();
            for (String version : List.of("13", "8", "7", "00")) {
                try (var socket = NettyInitializationDeadlineTest.connect(server.boundPort())) {
                    upgrade(socket, version); assertTrue(((ConnectionInitialization) listener.opened()).completeInitialization());
                    byte[] payload = new ZeroBinaryFrameCodec().encode(FRAME);
                    if (version.equals("00")) {
                        var wire = new ByteArrayOutputStream(); wire.write(0x80); wire.write(payload.length); wire.write(payload);
                        send(socket, wire.toByteArray());
                    } else {
                        send(socket, wsWire(0x02, Arrays.copyOfRange(payload, 0, 4)));
                        send(socket, wsWire(0x80, Arrays.copyOfRange(payload, 4, payload.length)));
                    }
                    var input = new DataInputStream(socket.getInputStream());
                    assertEquals(version.equals("00") ? 0x80 : 0x82, input.readUnsignedByte());
                    assertArrayEquals(new ZeroBinaryFrameCodec().encode(FRAME), input.readNBytes(input.readUnsignedByte()));
                    send(socket, new byte[]{(byte) (version.equals("00") ? 0x80 : 0x82)});
                    NettyInitializationDeadlineTest.eof(socket); assertReadFailure(listener);
                }
                NettyInitializationDeadlineTest.await(() -> budget.snapshot().admitted() == 0);
            }
            assertEquals(4, calls.get());
        } finally { server.stop(); }
    }

    private static ServerFrameHandler echo(final AtomicInteger calls) {
        return (connection, frame) -> { calls.incrementAndGet(); return CompletableFuture.completedFuture(List.of(frame)); };
    }
    private static NettyTcpServer tcp(final long millis, final NettyConnectionAdmission budget,
            final Capture listener, final ServerFrameHandler handler) {
        return new NettyTcpServer(NettyInitializationDeadlineTest.TCP, new ZeroBinaryFrameCodec(), handler, listener,
                Runnable::run, null, null, null, new TcpAdmissionOptions(1, Duration.ofSeconds(10)), 1000, budget,
                NettyInitializationDeadlineTest.application(2000), new NettyPartialReadOptions(Duration.ofMillis(millis)));
    }
    private static NettyWebSocketServer websocket(final long millis, final NettyConnectionAdmission budget,
            final Capture listener, final ServerFrameHandler handler) {
        return new NettyWebSocketServer(ServerOptions.websocket("127.0.0.1", 0).withIoThreads(1, 1), "/game",
                new ZeroBinaryFrameCodec(), handler, listener, Runnable::run, null, 1000, budget,
                NettyInitializationDeadlineTest.application(2000), new NettyPartialReadOptions(Duration.ofMillis(millis)));
    }
    private static void send(final Socket socket, final byte[] bytes) throws Exception {
        socket.getOutputStream().write(bytes); socket.getOutputStream().flush();
    }
    private static byte[] tcpWire() throws Exception {
        byte[] wire = new ZeroBinaryFrameCodec().encode(FRAME); var bytes = new ByteArrayOutputStream();
        var output = new DataOutputStream(bytes); output.writeInt(wire.length); output.write(wire); return bytes.toByteArray();
    }
    private static byte[] wsWire(final int firstByte, final byte[] payload) throws Exception {
        var bytes = new ByteArrayOutputStream(); var output = new DataOutputStream(bytes);
        assertTrue(payload.length < 126); output.writeByte(firstByte); output.writeByte(0x80 | payload.length);
        output.writeInt(0); output.write(payload); return bytes.toByteArray();
    }
    private static void upgrade(final Socket socket, final String version) throws Exception {
        String request = "GET /game HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                + (version.equals("00") ? "Origin: http://localhost\r\n" :
                    "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: " + version + "\r\n") + "\r\n";
        send(socket, request.getBytes(StandardCharsets.US_ASCII)); var bytes = new ByteArrayOutputStream();
        while (!bytes.toString(StandardCharsets.US_ASCII).endsWith("\r\n\r\n")) {
            int next = socket.getInputStream().read(); assertTrue(next >= 0 && bytes.size() < 8192); bytes.write(next);
        }
        assertTrue(bytes.toString(StandardCharsets.US_ASCII).startsWith("HTTP/1.1 101"));
    }
    private static void assertReadFailure(final Capture listener) throws Exception {
        Throwable error = listener.failures.poll(3, TimeUnit.SECONDS); assertNotNull(error);
        while (error.getCause() != null && !(error instanceof ZeroException)) error = error.getCause();
        assertTrue(error instanceof ZeroException, String.valueOf(error));
        assertEquals(NetErrorCode.PARTIAL_READ_TIMEOUT, ((ZeroException) error).errorCode());
    }

    /** 回调按实际连接与失败观察，不以 TCP 建连冒充认证。 */
    private static final class Capture implements ConnectionListener {
        /** 有限测试连接。 */
        private final LinkedBlockingQueue<IConnection> connections = new LinkedBlockingQueue<>();
        /** 真实失败。 */
        private final LinkedBlockingQueue<Throwable> failures = new LinkedBlockingQueue<>();
        @Override public void onOpen(final IConnection connection) { connections.add(connection); }
        @Override public void onException(final IConnection connection, final Throwable cause) { failures.add(cause); }
        IConnection opened() throws Exception { var connection = connections.poll(3, TimeUnit.SECONDS); assertNotNull(connection); return connection; }
    }
}
