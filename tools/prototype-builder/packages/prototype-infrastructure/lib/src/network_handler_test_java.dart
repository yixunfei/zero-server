/// 独立工程的真实传输、业务扩展、失败/关闭与协议边界测试。
String networkHandlerTestJava({required bool diagnosticSelfTest}) =>
    _networkHandlerTestJava.replaceAll(
        '@DIAGNOSTIC_TEST@',
        diagnosticSelfTest
            ? '    @Test void diagnosticProfileStillRuns() throws Exception { group.zn.zero.prototype.NetworkProbeMain.main(new String[] {"self-test"}); }'
            : '');
const _networkHandlerTestJava = r'''package group.zn.zero.prototype.handler;

import group.zn.zero.net.ServerType;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.EnumMap;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 实际回环网络与业务域隔离；测试线程池仅用于制造受控在途负载。 @author zn */
class HandlerContractTest {
    /** 输入输出共用帧codec，文本限制由协议单独严格校验。 */
    private final ZeroBinaryFrameCodec codec = new ZeroBinaryFrameCodec(0, GreetingProtocol.TEXT_BYTES + Long.BYTES);

    @Test void sameServiceRunsOnManagedDomainForEverySelectedTransport() throws Exception {
        var calls = new AtomicInteger();
        var ports = new EnumMap<ServerType, Integer>(ServerType.class);
        try (var app = new HandlerServer(HandlerServer.SELECTED, name -> {
            assertTrue(Thread.currentThread().isVirtual());
            assertTrue(Thread.currentThread().getName().startsWith("business-handler-remote-io-"));
            calls.incrementAndGet(); return "Welcome " + name;
        })) {
            for (var type : HandlerServer.SELECTED.keySet()) {
                int port = app.port(type); ports.put(type, port);
                var reply = GreetingProtocol.decode(exchange(type, port, GreetingProtocol.encode(42, "中文😀")));
                assertEquals(42, reply.requestId()); assertEquals("Welcome 中文😀", reply.text());
            }
            assertEquals(HandlerServer.SELECTED.size(), calls.get());
            assertEquals(-1, app.port(ServerType.UDP));
            assertEquals(-1, app.port(ServerType.KCP));
            app.close(); app.close();
        }
        for (int port : ports.values()) released(port);
    }

    @Test void failedSecondBindRollsBackFirstAndDoesNotOwnOccupiedSocket() throws Exception {
        var first = HandlerServer.SELECTED.containsKey(ServerType.TCP) ? ServerType.TCP : ServerType.WEBSOCKET;
        try (var occupied = new ServerSocket(0, 1, InetAddress.getLoopbackAddress());
             var reserve = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
            int free = reserve.getLocalPort(); reserve.close();
            var ports = new EnumMap<ServerType, Integer>(ServerType.class);
            ports.putAll(HandlerServer.SELECTED);
            ports.put(first, free);
            var last = HandlerServer.SELECTED.containsKey(ServerType.WEBSOCKET) ? ServerType.WEBSOCKET : first;
            ports.put(last, occupied.getLocalPort());
            assertThrows(RuntimeException.class, () -> new HandlerServer(ports, value -> value));
            if (last != first) released(free);
            assertFalse(occupied.isClosed());
        }
    }

    @Test void malformedFramesAndServiceFailuresCloseOnlyTheirConnections() throws Exception {
        try (var app = new HandlerServer(HandlerServer.SELECTED, name -> {
            if (name.equals("fail")) throw new IllegalArgumentException("business failure");
            return name;
        })) {
            for (var type : HandlerServer.SELECTED.keySet()) {
                assertThrows(Exception.class, () -> exchange(type, app.port(type), new ProtocolFrame(910002, 1, 0, new byte[0], new byte[8])));
                assertThrows(Exception.class, () -> exchange(type, app.port(type), GreetingProtocol.encode(1, "fail")));
                assertEquals("ok", GreetingProtocol.decode(exchange(type, app.port(type), GreetingProtocol.encode(2, "ok"))).text());
            }
        }
    }

    @Test void sharedGlobalBudgetRejectsSixtyFifthRequestAndShutdownDrains() throws Exception {
        var entered = new CountDownLatch(64); var release = new CountDownLatch(1);
        var count = new AtomicInteger();
        var app = new HandlerServer(HandlerServer.SELECTED, value -> {
            count.incrementAndGet(); entered.countDown();
            try { if (!release.await(10, TimeUnit.SECONDS)) throw new IllegalStateException("test release timeout"); }
            catch (InterruptedException interrupted) { Thread.currentThread().interrupt(); throw new IllegalStateException(interrupted); }
            return value;
        });
        try (var clients = java.util.concurrent.Executors.newVirtualThreadPerTaskExecutor()) {
            var types = new ArrayList<>(HandlerServer.SELECTED.keySet());
            var requests = new ArrayList<CompletableFuture<ProtocolFrame>>();
            for (int i = 0; i < 64; i++) {
                var type = types.get(i % types.size());
                requests.add(CompletableFuture.supplyAsync(() -> {
                    try { return exchange(type, app.port(type), GreetingProtocol.encode(7, "bounded")); }
                    catch (Exception failure) { throw new java.util.concurrent.CompletionException(failure); }
                }, clients));
            }
            assertTrue(entered.await(5, TimeUnit.SECONDS));
            var type = types.getFirst();
            assertThrows(Exception.class, () -> exchange(type, app.port(type), GreetingProtocol.encode(8, "rejected")));
            assertEquals(64, count.get());
            var closing = CompletableFuture.runAsync(app::close, clients);
            Thread.sleep(30); assertFalse(closing.isDone());
            release.countDown(); closing.get(10, TimeUnit.SECONDS);
            // 关闭可以丢弃尚未写出的响应；已接受业务必须完成，业务无自动重试。
            for (var request : requests) request.handle((value, failure) -> null).get(10, TimeUnit.SECONDS);
        } finally { release.countDown(); app.close(); }
    }

    @Test void interruptedDrainStillCleansListenersAndPreservesInterrupt() throws Exception {
        var entered = new CountDownLatch(1); var release = new CountDownLatch(1);
        var type = HandlerServer.SELECTED.containsKey(ServerType.TCP) ? ServerType.TCP : ServerType.WEBSOCKET;
        var app = new HandlerServer(HandlerServer.SELECTED, value -> {
            entered.countDown();
            try { release.await(); }
            catch (InterruptedException interrupted) { Thread.currentThread().interrupt(); }
            return value;
        });
        int port = app.port(type);
        try (var clients = java.util.concurrent.Executors.newVirtualThreadPerTaskExecutor()) {
            var request = CompletableFuture.runAsync(() -> {
                try { exchange(type, port, GreetingProtocol.encode(1, "waiting")); }
                catch (Exception expectedClose) { assertTrue(entered.getCount() == 0); }
            }, clients);
            assertTrue(entered.await(5, TimeUnit.SECONDS));
            // 已有中断使排空明确失败；仍执行其余清理，且不会清除调用者中断。
            Thread.currentThread().interrupt();
            try {
                assertThrows(RuntimeException.class, app::close);
                assertTrue(Thread.currentThread().isInterrupted());
            } finally { Thread.interrupted(); release.countDown(); }
            request.get(10, TimeUnit.SECONDS); released(port);
        } finally { release.countDown(); app.close(); }
    }

    @Test void strictProtocolBoundariesAndInvalidSelection() {
        for (var frame : List.of(new ProtocolFrame(910001, 2, 0, new byte[0], new byte[8]),
                new ProtocolFrame(910001, 1, 1, new byte[0], new byte[8]),
                new ProtocolFrame(910001, 1, 0, new byte[] {1}, new byte[8]),
                new ProtocolFrame(910001, 1, 0, new byte[0], new byte[7]),
                new ProtocolFrame(910001, 1, 0, new byte[0], new byte[4105]),
                new ProtocolFrame(910001, 1, 0, new byte[0], ByteBuffer.allocate(9).putLong(1).put((byte) 0xff).array()))) {
            assertThrows(RuntimeException.class, () -> GreetingProtocol.decode(frame));
        }
        for (var text : List.of("a".repeat(4097), "中".repeat(1366), "\uD800")) {
            assertThrows(RuntimeException.class, () -> GreetingProtocol.encode(0, text));
        }
        assertThrows(RuntimeException.class, () -> GreetingProtocol.encode(0, null));
        assertEquals("a".repeat(4096), GreetingProtocol.decode(GreetingProtocol.encode(0, "a".repeat(4096))).text());
        assertThrows(IllegalArgumentException.class, () -> new HandlerServer(java.util.Map.of(ServerType.UDP, 0), value -> value));
        var ports = new EnumMap<ServerType, Integer>(ServerType.class); ports.putAll(HandlerServer.SELECTED);
        ports.put(ports.keySet().iterator().next(), -1);
        assertThrows(IllegalArgumentException.class, () -> new HandlerServer(ports, value -> value));
    }
@DIAGNOSTIC_TEST@
    private ProtocolFrame exchange(final ServerType type, final int port, final ProtocolFrame frame) throws Exception {
        byte[] payload = codec.encode(frame);
        if (type == ServerType.TCP) {
            try (var socket = new Socket("127.0.0.1", port)) {
                socket.setSoTimeout(3000);
                var output = new DataOutputStream(socket.getOutputStream()); output.writeInt(payload.length); output.write(payload); output.flush();
                var input = new DataInputStream(socket.getInputStream()); int size = input.readInt();
                if (size < 1 || size > GreetingProtocol.FRAME_BYTES) throw new IllegalStateException("response budget");
                return codec.decode(input.readNBytes(size));
            }
        }
        try (var client = HttpClient.newHttpClient()) {
            var response = new CompletableFuture<byte[]>();
            var socket = client.newWebSocketBuilder().buildAsync(URI.create("ws://127.0.0.1:" + port + "/business"),
                    new WebSocket.Listener() {
                        /** 一次响应的有界碎片集合。 */
                        private final ByteArrayOutputStream bytes = new ByteArrayOutputStream();
                        @Override public java.util.concurrent.CompletionStage<?> onBinary(final WebSocket ws, final ByteBuffer data, final boolean last) {
                            if (bytes.size() + data.remaining() > GreetingProtocol.FRAME_BYTES) {
                                response.completeExceptionally(new IllegalStateException("response budget")); ws.abort(); return null;
                            }
                            byte[] chunk = new byte[data.remaining()]; data.get(chunk); bytes.writeBytes(chunk);
                            if (last) response.complete(bytes.toByteArray()); else ws.request(1);
                            return null;
                        }
                        @Override public java.util.concurrent.CompletionStage<?> onClose(final WebSocket ws, final int code, final String reason) {
                            response.completeExceptionally(new IllegalStateException("connection closed")); return null;
                        }
                        @Override public void onError(final WebSocket ws, final Throwable failure) { response.completeExceptionally(failure); }
                    }).get(3, TimeUnit.SECONDS);
            try { socket.sendBinary(ByteBuffer.wrap(payload), true).get(3, TimeUnit.SECONDS); return codec.decode(response.get(3, TimeUnit.SECONDS)); }
            finally { socket.abort(); }
        }
    }
    private static void released(final int port) throws Exception {
        try (var socket = new ServerSocket(port, 1, InetAddress.getLoopbackAddress())) { assertEquals(port, socket.getLocalPort()); }
    }
}
''';
