/// 独立工程验证异步预算、错误语义和真实监听；外部RPC生命周期单独显式前置。
const networkRpcQueryTestJava = r'''package group.zn.zero.prototype;

import group.zn.zero.net.BoundedFrameHandler;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.ServerType;
import group.zn.zero.prototype.handler.GreetingProtocol;
import group.zn.zero.prototype.handler.NetworkQueryHandler;
import group.zn.zero.prototype.handler.QueryHandlerServer;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.query.EchoResponse;
import group.zn.zero.rpc.query.QueryService;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.util.EnumMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 不用broker替代验证异步接线本身；真实Kafka由外部专项执行。 @author zn */
class NetworkRpcQueryContractTest {
    @Test void asyncResultAndIndependentCorrelation() throws Exception {
        var pending = new CompletableFuture<RpcResult<EchoResponse>>();
        var handler = new NetworkQueryHandler(request -> pending);
        var first = handler.handle(null, GreetingProtocol.encode(1, "first")).toCompletableFuture();
        var second = handler.handle(null, GreetingProtocol.encode(2, "second")).toCompletableFuture();
        assertFalse(first.isDone()); assertFalse(second.isDone());
        pending.complete(RpcResult.success(new EchoResponse("中文😀\nOK")));
        assertEquals(1, GreetingProtocol.decode(first.get(2, TimeUnit.SECONDS).getFirst()).requestId());
        assertEquals(2, GreetingProtocol.decode(second.get(2, TimeUnit.SECONDS).getFirst()).requestId());
        assertEquals("OK\n中文😀\nOK", GreetingProtocol.decode(first.join().getFirst()).text());
        assertThrows(NullPointerException.class, () -> new NetworkQueryHandler(null));
    }
    private static String reply(final QueryService service) {
        var frames = new NetworkQueryHandler(service).handle(null, GreetingProtocol.encode(7, "input")).toCompletableFuture().join();
        return GreetingProtocol.decode(frames.getFirst()).text();
    }
    @Test void stableErrorsNullResultsAndExactResponseBudget() {
        assertEquals("OK\n" + "a".repeat(4093), reply(request -> CompletableFuture.completedFuture(RpcResult.success(new EchoResponse("a".repeat(4093))))));
        assertEquals("ERROR\nZERO-RPC-CODEC-FAILED", reply(request -> CompletableFuture.completedFuture(RpcResult.success(new EchoResponse("a".repeat(4094))))));
        assertEquals("ERROR\nZERO-RPC-REQUEST-TIMEOUT", reply(request -> CompletableFuture.completedFuture(RpcResult.failure(RpcErrorCode.REQUEST_TIMEOUT, "secret-canary"))));
        assertEquals("ERROR\nZERO-RPC-HANDLER-FAILED", reply(request -> CompletableFuture.completedFuture(null)));
        assertEquals("ERROR\nZERO-RPC-HANDLER-FAILED", reply(request -> CompletableFuture.completedFuture(RpcResult.success(null))));
        assertEquals("ERROR\nZERO-RPC-HANDLER-FAILED", reply(request -> null));
        assertEquals("ERROR\nZERO-RPC-HANDLER-FAILED", reply(request -> { throw new IllegalStateException("secret-canary"); }));
        assertEquals("ERROR\nZERO-RPC-TRANSPORT-UNAVAILABLE", reply(request -> CompletableFuture.failedFuture(
                new java.util.concurrent.CompletionException(group.zn.zero.core.error.ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE)))));
        assertEquals("ERROR\nZERO-RPC-HANDLER-FAILED", reply(request -> CompletableFuture.completedFuture(
                RpcResult.failure(group.zn.zero.core.error.SystemErrorCode.OK, "secret-canary"))));
    }
    @Test void cancelledObserversDoNotReleaseAsyncAdmission() throws Exception {
        var work = new CompletableFuture<RpcResult<EchoResponse>>(); var entered = new CountDownLatch(64);
        var connection = (IConnection) java.lang.reflect.Proxy.newProxyInstance(IConnection.class.getClassLoader(),
                new Class<?>[] {IConnection.class}, (proxy, method, args) -> null);
        try (var runtime = ZeroRuntimeExecutors.remoteIo("query-test")) {
            var gate = new BoundedFrameHandler(new NetworkQueryHandler(request -> { entered.countDown(); return work; }), runtime.remoteIoExecutor(), 64);
            var observers = new java.util.ArrayList<CompletableFuture<List<group.zn.zero.protocol.ProtocolFrame>>>();
            for (int i = 0; i < 64; i++) observers.add(gate.handle(connection, GreetingProtocol.encode(i, "hold")).toCompletableFuture());
            assertTrue(entered.await(5, TimeUnit.SECONDS)); assertEquals(64, gate.inFlight());
            assertThrows(RuntimeException.class, () -> gate.handle(connection, GreetingProtocol.encode(65, "overflow")));
            observers.forEach(result -> result.cancel(true)); gate.close();
            assertEquals(64, gate.inFlight()); assertFalse(work.isCancelled()); assertFalse(gate.drained().toCompletableFuture().isDone());
            work.complete(RpcResult.success(new EchoResponse("done")));
            gate.drained().toCompletableFuture().get(5, TimeUnit.SECONDS); assertEquals(0, gate.inFlight());
            assertThrows(RuntimeException.class, () -> gate.handle(connection, GreetingProtocol.encode(66, "closed")));
        }
    }
    @Test void selectedTransportsUseAsyncInterfaceAndReleasePorts() throws Exception {
        var ports = new EnumMap<ServerType, Integer>(ServerType.class);
        try (var app = new QueryHandlerServer(QueryHandlerServer.SELECTED, request -> {
            assertTrue(Thread.currentThread().isVirtual());
            return CompletableFuture.completedFuture(RpcResult.success(new EchoResponse(request.text())));
        })) {
            for (var type : QueryHandlerServer.SELECTED.keySet()) {
                ports.put(type, app.port(type));
                for (String text : new String[] {"", "中文😀\nERROR", "a".repeat(4093)}) assertEquals("OK\n" + text, exchange(type, app.port(type), text));
                assertEquals("ERROR\nZERO-RPC-CODEC-FAILED", exchange(type, app.port(type), "a".repeat(4096)));
            }
            assertEquals(-1, app.port(ServerType.KCP)); assertEquals(-1, app.port(ServerType.UDP));
            app.close(); app.close();
        }
        for (int port : ports.values()) released(port);
    }
    @Test void invalidOptionsAndPartialBindFailureRollback() throws Exception {
        QueryService echo = request -> CompletableFuture.completedFuture(RpcResult.success(new EchoResponse(request.text())));
        assertThrows(NullPointerException.class, () -> new QueryHandlerServer(QueryHandlerServer.SELECTED, null));
        assertThrows(IllegalArgumentException.class, () -> new QueryHandlerServer(Map.of(), echo));
        var invalid = new EnumMap<ServerType, Integer>(ServerType.class); invalid.putAll(QueryHandlerServer.SELECTED);
        invalid.replaceAll((type, port) -> -1); assertThrows(IllegalArgumentException.class, () -> new QueryHandlerServer(invalid, echo));
        invalid.replaceAll((type, port) -> 65536); assertThrows(IllegalArgumentException.class, () -> new QueryHandlerServer(invalid, echo));
        try (var occupied = socket(); var free = socket()) {
            int port = free.getLocalPort(); free.close();
            var ports = new EnumMap<ServerType, Integer>(ServerType.class); ports.putAll(QueryHandlerServer.SELECTED);
            ports.replaceAll((type, ignored) -> port);
            var last = ports.containsKey(ServerType.WEBSOCKET) ? ServerType.WEBSOCKET : ServerType.TCP;
            ports.put(last, occupied.getLocalPort());
            assertThrows(RuntimeException.class, () -> new QueryHandlerServer(ports, echo)); released(port); assertFalse(occupied.isClosed());
        }
    }
    static ServerSocket socket() throws Exception { return new ServerSocket(0, 1, InetAddress.getLoopbackAddress()); }
    static void released(final int port) throws Exception {
        try (var socket = new ServerSocket(port, 1, InetAddress.getLoopbackAddress())) { assertTrue(socket.isBound()); }
    }
    static String exchange(final ServerType type, final int port, final String text) throws Exception {
        var codec = new ZeroBinaryFrameCodec(0, 8192);
        byte[] request = codec.encode(GreetingProtocol.encode(41, text)); final byte[] response;
        if (type == ServerType.TCP) {
            try (var socket = new Socket("127.0.0.1", port)) {
                socket.setSoTimeout(6000);
                var output = new DataOutputStream(socket.getOutputStream()); output.writeInt(request.length); output.write(request); output.flush();
                var input = new DataInputStream(socket.getInputStream()); response = input.readNBytes(input.readInt());
            }
        } else {
            var received = new CompletableFuture<byte[]>(); var bytes = new java.io.ByteArrayOutputStream();
            try (var client = HttpClient.newHttpClient()) {
                var ws = client.newWebSocketBuilder().buildAsync(URI.create("ws://127.0.0.1:" + port + "/business"), new WebSocket.Listener() {
                    @Override public void onOpen(WebSocket socket) { socket.request(1); }
                    @Override public java.util.concurrent.CompletionStage<?> onBinary(WebSocket socket, ByteBuffer data, boolean last) {
                        byte[] part = new byte[data.remaining()]; data.get(part); bytes.writeBytes(part);
                        if (last) received.complete(bytes.toByteArray()); socket.request(1); return null;
                    }
                    @Override public void onError(WebSocket socket, Throwable failure) { received.completeExceptionally(failure); }
                }).get(5, TimeUnit.SECONDS);
                try { ws.sendBinary(ByteBuffer.wrap(request), true).get(5, TimeUnit.SECONDS); response = received.get(6, TimeUnit.SECONDS); }
                finally { ws.abort(); }
            }
        }
        var decoded = GreetingProtocol.decode(codec.decode(response)); assertEquals(41, decoded.requestId()); return decoded.text();
    }
}
''';

/// 真实Kafka仅验证资源owner/工厂/关闭；端到端查询由独立双进程专项验收。
const networkRpcLifecycleTestJava = r'''package group.zn.zero.prototype;

import group.zn.zero.net.ServerType;
import group.zn.zero.prototype.handler.QueryHandlerServer;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.query.EchoResponse;
import group.zn.zero.rpc.query.QueryService;
import group.zn.zero.rpc.query.QuerySettings;
import java.nio.file.Path;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.Function;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 外部身份和broker真实启动；缺配置明确跳过。 @author zn */
@EnabledIfEnvironmentVariable(named = "ZERO_RPC_CONFIG_FILE", matches = ".+")
class NetworkRpcLifecycleTest {
    private final String file = System.getenv("ZERO_RPC_CONFIG_FILE");
    private final QuerySettings settings = QuerySettings.load(Path.of(file), "caller");
    @Test void factoryOnceCloseAndFailureRollback() throws Exception {
        var count = new AtomicInteger(); var ports = new java.util.ArrayList<Integer>();
        try (var app = new NetworkRpcQueryMain(settings, QueryHandlerServer.SELECTED, borrowed -> {
            count.incrementAndGet(); return request -> CompletableFuture.completedFuture(RpcResult.success(new EchoResponse("user:" + request.text())));
        })) {
            assertEquals(1, count.get()); assertEquals(0, app.pending());
            for (var type : QueryHandlerServer.SELECTED.keySet()) {
                ports.add(app.port(type)); assertEquals("OK\nuser:中文", NetworkRpcQueryContractTest.exchange(type, app.port(type), "中文"));
            }
            assertEquals(-1, app.port(ServerType.KCP)); app.close(); app.close();
        }
        for (int port : ports) NetworkRpcQueryContractTest.released(port);
        assertThrows(IllegalStateException.class, () -> new NetworkRpcQueryMain(settings, QueryHandlerServer.SELECTED, borrowed -> { throw new IllegalStateException("factory failed"); }));
        assertThrows(NullPointerException.class, () -> new NetworkRpcQueryMain(settings, QueryHandlerServer.SELECTED, borrowed -> null));
        try (var occupied = NetworkRpcQueryContractTest.socket()) {
            var selected = new java.util.EnumMap<ServerType, Integer>(ServerType.class); selected.putAll(QueryHandlerServer.SELECTED);
            selected.put(selected.keySet().iterator().next(), occupied.getLocalPort());
            assertThrows(RuntimeException.class, () -> new NetworkRpcQueryMain(settings, selected, Function.identity()));
        }
    }
    @Test void preflightAndCliRoles() throws Exception {
        assertThrows(NullPointerException.class, () -> new NetworkRpcQueryMain(null, QueryHandlerServer.SELECTED, Function.identity()));
        assertThrows(NullPointerException.class, () -> new NetworkRpcQueryMain(settings, QueryHandlerServer.SELECTED, null));
        assertThrows(IllegalArgumentException.class, () -> new NetworkRpcQueryMain(settings, Map.of(), Function.identity()));
        var invalid = new java.util.EnumMap<ServerType, Integer>(ServerType.class); invalid.putAll(QueryHandlerServer.SELECTED); invalid.replaceAll((type, port) -> -1);
        assertThrows(IllegalArgumentException.class, () -> new NetworkRpcQueryMain(settings, invalid, Function.identity()));
        String providerFile = System.getenv("ZERO_RPC_PROVIDER_CONFIG_FILE");
        var provider = QuerySettings.load(Path.of(providerFile), "provider");
        assertThrows(IllegalArgumentException.class, () -> new NetworkRpcQueryMain(provider, QueryHandlerServer.SELECTED, Function.identity()));
        QueryService service = request -> CompletableFuture.completedFuture(RpcResult.success(new EchoResponse(request.text())));
        assertEquals(1, NetworkRpcQueryMain.execute(new String[0], file, service, Function.identity()));
        assertEquals(1, NetworkRpcQueryMain.execute(new String[] {"bad"}, file, service, Function.identity()));
        assertEquals(1, NetworkRpcQueryMain.execute(new String[] {"caller"}, null, service, Function.identity()));
        assertEquals(1, NetworkRpcQueryMain.execute(new String[] {"caller"}, "relative", service, Function.identity()));
        var input = System.in;
        try {
            System.setIn(new java.io.ByteArrayInputStream(new byte[0]));
            assertEquals(0, NetworkRpcQueryMain.execute(new String[] {"provider"}, providerFile, service, Function.identity()));
            assertEquals(0, NetworkRpcQueryMain.execute(new String[] {"caller"}, file, service, Function.identity()));
        } finally { System.setIn(input); }
    }
    @Test void drainKeepsRpcUntilAsyncWorkCompletesAndInterruptStillCleans() throws Exception {
        for (boolean interrupt : new boolean[] {false, true}) {
            var entered = new CountDownLatch(1); var work = new CompletableFuture<RpcResult<EchoResponse>>();
            var app = new NetworkRpcQueryMain(settings, QueryHandlerServer.SELECTED, borrowed -> request -> { entered.countDown(); return work; });
            var type = QueryHandlerServer.SELECTED.keySet().iterator().next(); int port = app.port(type);
            var response = CompletableFuture.runAsync(() -> {
                try { NetworkRpcQueryContractTest.exchange(type, port, "hold"); }
                catch (Exception stopped) { assertEquals(0, entered.getCount()); }
            });
            try {
                assertTrue(entered.await(5, TimeUnit.SECONDS));
                if (interrupt) {
                    Thread.currentThread().interrupt();
                    try { assertThrows(RuntimeException.class, app::close); assertTrue(Thread.currentThread().isInterrupted()); }
                    finally { Thread.interrupted(); work.complete(RpcResult.success(new EchoResponse("done"))); }
                } else {
                    var closing = CompletableFuture.runAsync(app::close);
                    try { Thread.sleep(100); assertFalse(closing.isDone()); }
                    finally { work.complete(RpcResult.success(new EchoResponse("done"))); }
                    closing.get(15, TimeUnit.SECONDS);
                }
                response.get(10, TimeUnit.SECONDS); assertEquals(0, app.pending()); NetworkRpcQueryContractTest.released(port);
            } finally { work.complete(RpcResult.success(new EchoResponse("done"))); app.close(); }
        }
    }
}
''';
