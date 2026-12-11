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
import group.zn.zero.net.ServerFrameHandler;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import io.netty.channel.Channel;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelOutboundHandlerAdapter;
import io.netty.channel.ChannelPromise;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.Executor;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.BooleanSupplier;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

/** 本机随机端口上的初始化合同；无客户端、外部服务或隐含认证胶水。 @author zn */
class NettyInitializationDeadlineTest {
    /** 单 worker 便于准确控制排队，服务参数不借用测试等待时限。 */
    static final ServerOptions TCP = ServerOptions.tcp("127.0.0.1", 0).withIoThreads(1, 1);
    /** 请求包含一个明确的参考身份决定，不使用秘密或伪造真实认证能力。 */
    private static final ProtocolFrame AUTH = new ProtocolFrame(1, 1, 0, new byte[0], new byte[]{1});

    @ParameterizedTest
    @ValueSource(booleans = {false, true})
    void drainWaitsForAcceptedResponseWriteAndIgnoresNewFrames(final boolean websocket) throws Exception {
        var budget = new NettyConnectionAdmission(2, 1);
        var opened = new Capture();
        var started = new CompletableFuture<Void>();
        var work = new CompletableFuture<List<ProtocolFrame>>();
        var writing = new CompletableFuture<Void>();
        var permitWrite = new CompletableFuture<Void>();
        var calls = new AtomicInteger();
        ServerFrameHandler handler = (connection, frame) -> {
            calls.incrementAndGet(); started.complete(null); return work;
        };
        var initialization = NettyInitializationOptions.defaults();
        var server = websocket ? websocket(null, budget, initialization, handler, opened, Runnable::run)
                : tcp(null, budget, initialization, handler, opened, Runnable::run);
        try {
            server.start();
            int port = websocket ? ((NettyWebSocketServer) server).boundPort() : ((NettyTcpServer) server).boundPort();
            try (var socket = connect(port)) {
                if (websocket) upgrade(socket);
                var connection = opened.take();
                var field = connection.getClass().getDeclaredField("channel");
                field.setAccessible(true);
                var channel = (Channel) field.get(connection);
                channel.eventLoop().submit(() -> channel.pipeline().addLast(new ChannelOutboundHandlerAdapter() {
                    @Override public void write(final ChannelHandlerContext context, final Object message, final ChannelPromise promise) {
                        writing.complete(null);
                        permitWrite.thenRun(() -> context.executor().execute(() -> {
                            context.write(message, promise);
                            context.flush();
                        }));
                    }
                })).sync();
                send(socket, AUTH, websocket);
                started.get(3, TimeUnit.SECONDS);
                var cancelled = websocket ? ((NettyWebSocketServer) server).drainRequests() : ((NettyTcpServer) server).drainRequests();
                assertTrue(cancelled.toCompletableFuture().cancel(false));
                var drain = (websocket ? ((NettyWebSocketServer) server).drainRequests()
                        : ((NettyTcpServer) server).drainRequests()).toCompletableFuture();
                assertFalse(drain.isDone());
                send(socket, AUTH, websocket);
                work.complete(List.of(AUTH));
                writing.get(3, TimeUnit.SECONDS);
                assertFalse(drain.isDone(), "business finished while the transport still owns the write");
                permitWrite.complete(null);
                drain.get(3, TimeUnit.SECONDS);
                assertArrayEquals(AUTH.payload(), response(socket, websocket).payload());
                socket.setSoTimeout(200);
                assertThrows(SocketTimeoutException.class, () -> socket.getInputStream().read());
                assertEquals(1, calls.get());
            }
        } finally {
            permitWrite.complete(null); work.complete(List.of()); server.stop();
        }
    }

    @Test void defaultsAndInvalidValuesAreExplicitBeforeResourceAcquisition() {
        assertEquals(Duration.ofSeconds(10), NettyInitializationOptions.defaults().timeout());
        assertEquals(NettyInitializationOptions.Completion.TRANSPORT_READY, NettyInitializationOptions.defaults().completion());
        for (var invalid : List.of(Duration.ZERO, Duration.ofMillis(-1), Duration.ofMillis(300001), Duration.ofNanos(1000001))) {
            assertThrows(IllegalArgumentException.class, () -> new NettyInitializationOptions(invalid,
                    NettyInitializationOptions.Completion.TRANSPORT_READY));
        }
        assertThrows(NullPointerException.class, () -> new NettyInitializationOptions(Duration.ofSeconds(1), null));
        var budget = new NettyConnectionAdmission(1, 1);
        assertThrows(NullPointerException.class, () -> tcp(null, budget, null, echo(), new Capture(), Runnable::run));
        assertThrows(NullPointerException.class, () -> websocket(null, budget, null, echo(), new Capture(), Runnable::run));
        assertEquals(0, budget.snapshot().listeners());
    }

    @Test void tcpWithoutFirstAuthenticationUsesConfiguredAbsoluteTimeout() throws Exception {
        long shortElapsed = idleTcpElapsed(100);
        long longElapsed = idleTcpElapsed(400);
        assertTrue(shortElapsed >= 70, "100 ms setting must not behave as immediate rejection");
        assertTrue(longElapsed >= 300, "400 ms setting must be used by the actual connection");
        assertTrue(longElapsed > shortElapsed + 100, "parameter changes the real deadline, not just a model field");
    }

    @Test void websocketCoversMissingHeadersAndUpgradeWithoutAuthentication() throws Exception {
        var budget = new NettyConnectionAdmission(1, 1);
        var opened = new Capture();
        var calls = new AtomicInteger();
        var server = websocket(null, budget, application(200), (connection, frame) -> {
            calls.incrementAndGet(); return CompletableFuture.completedFuture(List.of());
        }, opened, Runnable::run);
        try {
            server.start();
            try (var socket = connect(server.boundPort())) { eof(socket); }
            await(() -> budget.snapshot().admitted() == 0);
            assertTrue(opened.connections.isEmpty());
            try (var socket = connect(server.boundPort())) {
                socket.getOutputStream().write("GET /game HTTP/1.1\r\nHost: local\r\n".getBytes(StandardCharsets.US_ASCII));
                socket.getOutputStream().flush();
                eof(socket);
            }
            await(() -> budget.snapshot().admitted() == 0);
            assertTrue(opened.connections.isEmpty());
            try (var socket = connect(server.boundPort())) {
                upgrade(socket);
                IConnection connection = opened.take();
                eof(socket);
                assertFalse(((ConnectionInitialization) connection).completeInitialization());
            }
            await(() -> budget.snapshot().admitted() == 0);
            assertEquals(0, calls.get());
        } finally { server.stop(); }
        assertTrue(server.termination().toCompletableFuture().isDone());
        assertEquals(0, budget.snapshot().listeners());
    }

    @Test void trustedAuthenticationCancelsTheDeadlineForBothTransportsAndInvalidIdentityDoesNot() throws Exception {
        var budget = new NettyConnectionAdmission(2, 2);
        var calls = new AtomicInteger();
        var tcpOpened = new Capture();
        var wsOpened = new Capture();
        ServerFrameHandler authenticated = (connection, frame) -> {
            // 参考认证规则；真实组合根须在此位置前验证自己的可信身份与主体一致性。
            if (frame.payload()[0] != 1 || !((ConnectionInitialization) connection).completeInitialization()) {
                return CompletableFuture.completedFuture(List.of());
            }
            calls.incrementAndGet();
            return CompletableFuture.completedFuture(List.of(frame));
        };
        try (var io = NettyIoResources.open(TCP)) {
            var tcp = tcp(io, budget, application(400), authenticated, tcpOpened, Runnable::run);
            var ws = websocket(io, budget, application(400), authenticated, wsOpened, Runnable::run);
            try {
                tcp.start(); ws.start();
                try (var first = connect(tcp.boundPort()); var second = connect(ws.boundPort())) {
                    upgrade(second);
                    send(first, AUTH, false); send(second, AUTH, true);
                    assertArrayEquals(AUTH.payload(), response(first, false).payload());
                    assertArrayEquals(AUTH.payload(), response(second, true).payload());
                    var tcpConnection = tcpOpened.take(); var wsConnection = wsOpened.take();
                    io.boss().schedule(() -> { }, 500, TimeUnit.MILLISECONDS).get(3, TimeUnit.SECONDS);
                    assertTrue(((ConnectionInitialization) tcpConnection).completeInitialization());
                    assertTrue(((ConnectionInitialization) wsConnection).completeInitialization());
                    send(first, AUTH, false); send(second, AUTH, true);
                    assertArrayEquals(AUTH.payload(), response(first, false).payload());
                    assertArrayEquals(AUTH.payload(), response(second, true).payload());
                    assertEquals(4, calls.get());
                    tcpConnection.close().toCompletableFuture().get(3, TimeUnit.SECONDS);
                    wsConnection.close().toCompletableFuture().get(3, TimeUnit.SECONDS);
                    assertFalse(((ConnectionInitialization) tcpConnection).completeInitialization());
                    assertFalse(((ConnectionInitialization) wsConnection).completeInitialization());
                }
                await(() -> budget.snapshot().admitted() == 0);
                try (var invalid = connect(tcp.boundPort())) {
                    send(invalid, new ProtocolFrame(1, 1, 0, new byte[0], new byte[]{0}), false);
                    eof(invalid);
                    assertEquals(4, calls.get());
                }
            } finally { tcp.stop(); ws.stop(); }
            assertFalse(io.snapshot().closing());
        }
    }

    @Test void transportCompletionDoesNotRequireAnApplicationPacket() throws Exception {
        var budget = new NettyConnectionAdmission(2, 2);
        var transport = new NettyInitializationOptions(Duration.ofMillis(200),
                NettyInitializationOptions.Completion.TRANSPORT_READY);
        try (var io = NettyIoResources.open(TCP)) {
            var tcp = tcp(io, budget, transport, echo(), new Capture(), Runnable::run);
            var ws = websocket(io, budget, transport, echo(), new Capture(), Runnable::run);
            try {
                tcp.start(); ws.start();
                try (var first = connect(tcp.boundPort()); var second = connect(ws.boundPort())) {
                    upgrade(second);
                    io.boss().schedule(() -> { }, 300, TimeUnit.MILLISECONDS).get(3, TimeUnit.SECONDS);
                    send(first, AUTH, false); send(second, AUTH, true);
                    assertArrayEquals(AUTH.payload(), response(first, false).payload());
                    assertArrayEquals(AUTH.payload(), response(second, true).payload());
                }
            } finally { tcp.stop(); ws.stop(); }
        }
    }

    @Test void queuedAuthenticationCannotExecuteAfterExpiryOnEitherTransport() throws Exception {
        for (boolean websocket : List.of(false, true)) {
            var budget = new NettyConnectionAdmission(1, 1);
            var queue = new LinkedBlockingQueue<Runnable>();
            var calls = new AtomicInteger();
            var opened = new Capture();
            ServerFrameHandler handler = (connection, frame) -> {
                calls.incrementAndGet(); return CompletableFuture.completedFuture(List.of(frame));
            };
            var tcp = tcp(null, budget, application(150), handler, opened, queue::add);
            var ws = websocket(null, budget, application(150), handler, opened, queue::add);
            try {
                if (websocket) ws.start(); else tcp.start();
                try (var socket = connect(websocket ? ws.boundPort() : tcp.boundPort())) {
                    if (websocket) upgrade(socket);
                    IConnection connection = opened.take();
                    send(socket, AUTH, websocket);
                    Runnable task = queue.poll(3, TimeUnit.SECONDS);
                    assertNotNull(task);
                    eof(socket);
                    task.run();
                    assertEquals(0, calls.get());
                    assertFalse(((ConnectionInitialization) connection).completeInitialization());
                }
            } finally { if (websocket) ws.stop(); else tcp.stop(); }
            assertEquals(0, budget.snapshot().admitted());
        }
    }

    private static long idleTcpElapsed(final int millis) throws Exception {
        var budget = new NettyConnectionAdmission(1, 1);
        var opened = new Capture();
        var server = tcp(null, budget, application(millis), echo(), opened, Runnable::run);
        try {
            server.start();
            long start = System.nanoTime();
            try (var socket = connect(server.boundPort())) {
                var connection = opened.take();
                eof(socket);
                assertFalse(((ConnectionInitialization) connection).completeInitialization());
            }
            long elapsed = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start);
            await(() -> budget.snapshot().admitted() == 0);
            return elapsed;
        } finally { server.stop(); }
    }

    static NettyInitializationOptions application(final int millis) {
        return new NettyInitializationOptions(Duration.ofMillis(millis), NettyInitializationOptions.Completion.APPLICATION_AUTHENTICATED);
    }
    static ServerFrameHandler echo() { return (connection, frame) -> CompletableFuture.completedFuture(List.of(frame)); }
    static NettyTcpServer tcp(final NettyIoResources io, final NettyConnectionAdmission budget,
            final NettyInitializationOptions initialization, final ServerFrameHandler handler,
            final ConnectionListener listener, final Executor executor) {
        return new NettyTcpServer(TCP, new ZeroBinaryFrameCodec(), handler, listener, executor, null, null, io,
                new TcpAdmissionOptions(budget.maxConnections(), Duration.ofSeconds(10)), 1000, budget, initialization);
    }
    static NettyWebSocketServer websocket(final NettyIoResources io, final NettyConnectionAdmission budget,
            final NettyInitializationOptions initialization, final ServerFrameHandler handler,
            final ConnectionListener listener, final Executor executor) {
        return new NettyWebSocketServer(ServerOptions.websocket("127.0.0.1", 0).withIoThreads(1, 1), "/game",
                new ZeroBinaryFrameCodec(), handler, listener, executor, io, 1000, budget, initialization);
    }
    static Socket connect(final int port) throws Exception {
        var socket = new Socket("127.0.0.1", port); socket.setSoTimeout(3000); return socket;
    }
    static void eof(final Socket socket) throws Exception {
        int count = 0;
        while (socket.getInputStream().read() != -1) assertTrue(++count < 256, "only a bounded WS close reply is expected");
    }
    static void await(final BooleanSupplier condition) throws Exception {
        long end = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
        while (!condition.getAsBoolean() && System.nanoTime() < end) Thread.sleep(5);
        assertTrue(condition.getAsBoolean(), "three-second observation budget");
    }

    private static void upgrade(final Socket socket) throws Exception {
        String request = "GET /game HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                + "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n";
        socket.getOutputStream().write(request.getBytes(StandardCharsets.US_ASCII)); socket.getOutputStream().flush();
        var bytes = new java.io.ByteArrayOutputStream();
        while (!bytes.toString(StandardCharsets.US_ASCII).endsWith("\r\n\r\n")) {
            int value = socket.getInputStream().read();
            assertTrue(value >= 0 && bytes.size() < 8192, "bounded complete upgrade response");
            bytes.write(value);
        }
        assertTrue(bytes.toString(StandardCharsets.US_ASCII).startsWith("HTTP/1.1 101"));
    }
    private static void send(final Socket socket, final ProtocolFrame frame, final boolean websocket) throws Exception {
        byte[] wire = new ZeroBinaryFrameCodec().encode(frame);
        var output = new DataOutputStream(socket.getOutputStream());
        if (websocket) {
            assertTrue(wire.length < 126);
            byte[] mask = {1, 2, 3, 4};
            output.writeByte(0x82); output.writeByte(0x80 | wire.length); output.write(mask);
            for (int i = 0; i < wire.length; i++) output.writeByte(wire[i] ^ mask[i % 4]);
        } else { output.writeInt(wire.length); output.write(wire); }
        output.flush();
    }
    private static ProtocolFrame response(final Socket socket, final boolean websocket) throws Exception {
        var input = new DataInputStream(socket.getInputStream());
        if (websocket) assertEquals(0x82, input.readUnsignedByte());
        int length = websocket ? input.readUnsignedByte() : input.readInt();
        assertTrue(length > 0 && length < 126);
        return new ZeroBinaryFrameCodec().decode(input.readNBytes(length));
    }
    /** 只保存实际 onOpen，不把 TCP 握手完成当成应用认证。 */
    static final class Capture implements ConnectionListener {
        private final LinkedBlockingQueue<IConnection> connections = new LinkedBlockingQueue<>();
        @Override public void onOpen(final IConnection connection) { connections.add(connection); }
        IConnection take() throws InterruptedException {
            var connection = connections.poll(3, TimeUnit.SECONDS); assertNotNull(connection); return connection;
        }
    }
}
