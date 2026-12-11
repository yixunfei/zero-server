package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.Socket;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.function.BooleanSupplier;
import org.junit.jupiter.api.Test;

/** 真实 TCP/WS 共用准入和停止接入；所有资源只属于本测试。 @author zn */
class NettyConnectionAdmissionTest {
    /** 每个测试只有一个 acceptor/worker，不依赖外部环境。 */
    private static final ServerOptions TCP = ServerOptions.tcp("127.0.0.1", 0).withIoThreads(1, 1);

    @Test void invalidAndMismatchedLimitsFailBeforeResourceAcquisition() {
        assertThrows(IllegalArgumentException.class, () -> new NettyConnectionAdmission(0, 1));
        assertThrows(IllegalArgumentException.class, () -> new NettyConnectionAdmission(1, 0));
        var budget = new NettyConnectionAdmission(1, 1);
        assertThrows(IllegalArgumentException.class, () -> new NettyTcpServer(TCP, new ZeroBinaryFrameCodec(),
                (connection, frame) -> CompletableFuture.completedFuture(List.of(frame)), new ConnectionListener() { },
                Runnable::run, null, null, null, TcpAdmissionOptions.defaults(), 1000, budget));
        assertEquals(0, budget.snapshot().listeners());
        assertEquals(256, TcpAdmissionOptions.defaults().maxConnections());
        assertEquals(4294967294L, new NettyConnectionAdmission(Integer.MAX_VALUE, Integer.MAX_VALUE).snapshot().physicalLimit());
    }

    @Test void idleTcpDoesNotReserveCapacityAndWebSocketPreHandshakeSharesTheSameLease() throws Exception {
        var budget = new NettyConnectionAdmission(1, 2);
        try (var io = NettyIoResources.open(TCP)) {
            var tcp = tcp(io, budget);
            var websocket = websocket(io, budget);
            try {
                tcp.start(); websocket.start();
                assertEquals(2, budget.snapshot().listeners());
                assertEquals(0, budget.snapshot().admitted());
                // 只建 TCP socket，不发送 HTTP Upgrade；必须已占准入槽。
                try (var halfHandshake = connect(websocket.boundPort())) {
                    await(() -> budget.snapshot().admitted() == 1);
                    try (var rejected = connect(tcp.boundPort())) { assertEquals(-1, rejected.getInputStream().read()); }
                    await(() -> budget.snapshot().temporary() == 0);
                    assertEquals(1, budget.snapshot().admitted());
                    assertEquals(3L, budget.snapshot().physicalLimit());
                }
                await(() -> budget.snapshot().admitted() == 0);
                // 反向验证：真实 TCP 准入后，WS 不能再获得独立的一份额度。
                try (var admitted = connect(tcp.boundPort())) {
                    await(() -> budget.snapshot().admitted() == 1);
                    try (var rejected = connect(websocket.boundPort())) { assertEquals(-1, rejected.getInputStream().read()); }
                    assertEquals(1, budget.snapshot().admitted());
                    assertTrue(admitted.isConnected());
                }
                await(() -> budget.snapshot().admitted() == 0);
            } finally { tcp.stop(); websocket.stop(); }
            assertEquals(0, budget.snapshot().listeners());
            assertFalse(io.snapshot().closing());
        }
    }

    @Test void stopAcceptingKeepsAnExistingConnectionUsableAndDoesNotSealItsSibling() throws Exception {
        var budget = new NettyConnectionAdmission(2, 2);
        try (var io = NettyIoResources.open(TCP)) {
            var tcp = tcp(io, budget);
            var websocket = websocket(io, budget);
            try {
                tcp.start(); websocket.start();
                try (var socket = connect(tcp.boundPort())) {
                    await(() -> budget.snapshot().admitted() == 1);
                    // 父级计数早于子连接初始化；先用实际响应确认连接已经可用。
                    assertEcho(socket, new byte[] {1, 2, 3});
                    tcp.stopAccepting().toCompletableFuture().get(3, TimeUnit.SECONDS);
                    assertFalse(tcp.termination().toCompletableFuture().isDone());
                    assertEcho(socket, new byte[] {4, 5, 6});
                    try (var sibling = connect(websocket.boundPort())) {
                        await(() -> budget.snapshot().admitted() == 2);
                        assertTrue(sibling.isConnected());
                    }
                    assertFalse(budget.snapshot().sealed());
                }
            } finally { tcp.stop(); websocket.stop(); }
            assertFalse(io.snapshot().closing());
        }
    }

    @Test void listenerCapacityIsCheckedBeforeBindingAndSuccessfulEpochCanRestart() {
        var budget = new NettyConnectionAdmission(1, 1);
        var first = tcp(null, budget);
        var second = tcp(null, budget);
        try {
            first.start();
            first.start(); // 原重复 start 幂等语义保留。
            assertThrows(ZeroException.class, second::start);
            assertEquals(1, budget.snapshot().listeners());
            first.stop();
            assertEquals(0, budget.snapshot().listeners());
            first.start();
            assertEquals(1, budget.snapshot().listeners());
            first.stop();
            budget.seal();
            assertThrows(ZeroException.class, first::start);
            assertEquals(0, budget.snapshot().listeners());
        } finally { first.stop(); second.stop(); }
    }

    /** 真实连接，读超时是测试观察上限，非服务运行参数。 */
    private static Socket connect(final int port) throws Exception {
        var socket = new Socket("127.0.0.1", port);
        socket.setSoTimeout(3000);
        return socket;
    }
    private static void assertEcho(final Socket socket, final byte[] payload) throws Exception {
        var codec = new ZeroBinaryFrameCodec();
        byte[] wire = codec.encode(new ProtocolFrame(1, 1, 0, new byte[0], payload));
        var output = new DataOutputStream(socket.getOutputStream());
        output.writeInt(wire.length);
        output.write(wire);
        output.flush();
        var input = new DataInputStream(socket.getInputStream());
        assertArrayEquals(payload, codec.decode(input.readNBytes(input.readInt())).payload());
    }
    private static NettyTcpServer tcp(final NettyIoResources io, final NettyConnectionAdmission budget) {
        return new NettyTcpServer(TCP, new ZeroBinaryFrameCodec(),
                (connection, frame) -> CompletableFuture.completedFuture(List.of(frame)), new ConnectionListener() { },
                Runnable::run, null, null, io, new TcpAdmissionOptions(budget.maxConnections(), Duration.ofSeconds(10)),
                1000, budget);
    }
    private static NettyWebSocketServer websocket(final NettyIoResources io, final NettyConnectionAdmission budget) {
        return new NettyWebSocketServer(ServerOptions.websocket("127.0.0.1", 0).withIoThreads(1, 1), "/state",
                new ZeroBinaryFrameCodec(), (connection, frame) -> CompletableFuture.completedFuture(List.of(frame)),
                new ConnectionListener() { }, Runnable::run, io, 1000, budget);
    }
    private static void await(final BooleanSupplier condition) throws Exception {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
        while (!condition.getAsBoolean() && System.nanoTime() < deadline) Thread.sleep(5);
        assertTrue(condition.getAsBoolean(), "condition must complete within the unchanged three-second test budget");
    }
}
