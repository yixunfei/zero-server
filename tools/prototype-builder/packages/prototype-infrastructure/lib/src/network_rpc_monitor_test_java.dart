/// 验证真实角色资源、认证监控、失败回滚与有序关闭。
const networkRpcMonitorTestJava = r'''package group.zn.zero.prototype;

import group.zn.zero.net.ServerType;
import group.zn.zero.prototype.handler.QueryHandlerServer;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.query.EchoResponse;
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
class NetworkRpcMonitorContractTest {
    private static final String TOKEN = "local-monitor-test-012345678901234567890";
    private final String file = System.getenv("ZERO_RPC_CONFIG_FILE");
    private final QuerySettings settings = QuerySettings.load(Path.of(file), "caller");
    @Test void factoryOnceCloseAndFailureRollback() throws Exception {
        var count = new AtomicInteger(); var ports = new java.util.ArrayList<Integer>();
        try (var app = NetworkRpcMonitorMain.caller(settings, QueryHandlerServer.SELECTED, borrowed -> {
            count.incrementAndGet(); return request -> CompletableFuture.completedFuture(RpcResult.success(new EchoResponse("user:" + request.text())));
        }, 0, TOKEN)) {
            ports.add(app.monitorPort());
            assertEquals(1, count.get()); assertEquals(0, app.pending());
            for (var type : QueryHandlerServer.SELECTED.keySet()) {
                ports.add(app.port(type)); assertEquals("OK\nuser:中文", NetworkRpcQueryContractTest.exchange(type, app.port(type), "中文"));
            }
            assertEquals(-1, app.port(ServerType.KCP)); app.close(); app.close();
        }
        for (int port : ports) NetworkRpcQueryContractTest.released(port);
        assertThrows(IllegalStateException.class, () -> NetworkRpcMonitorMain.caller(settings, QueryHandlerServer.SELECTED, borrowed -> { throw new IllegalStateException("factory failed"); }, 0, TOKEN));
        assertThrows(NullPointerException.class, () -> NetworkRpcMonitorMain.caller(settings, QueryHandlerServer.SELECTED, borrowed -> null, 0, TOKEN));
        try (var occupied = NetworkRpcQueryContractTest.socket()) {
            var selected = new java.util.EnumMap<ServerType, Integer>(ServerType.class); selected.putAll(QueryHandlerServer.SELECTED);
            selected.put(selected.keySet().iterator().next(), occupied.getLocalPort());
            assertThrows(RuntimeException.class, () -> NetworkRpcMonitorMain.caller(settings, selected, Function.identity(), 0, TOKEN));
        }
    }
    @Test void preflightAndCliRoles() throws Exception {
        assertThrows(NullPointerException.class, () -> NetworkRpcMonitorMain.caller(null, QueryHandlerServer.SELECTED, Function.identity(), 0, TOKEN));
        assertThrows(NullPointerException.class, () -> NetworkRpcMonitorMain.caller(settings, QueryHandlerServer.SELECTED, null, 0, TOKEN));
        assertThrows(IllegalArgumentException.class, () -> NetworkRpcMonitorMain.caller(settings, Map.of(), Function.identity(), 0, TOKEN));
        var invalid = new java.util.EnumMap<ServerType, Integer>(ServerType.class); invalid.putAll(QueryHandlerServer.SELECTED); invalid.replaceAll((type, port) -> -1);
        assertThrows(IllegalArgumentException.class, () -> NetworkRpcMonitorMain.caller(settings, invalid, Function.identity(), 0, TOKEN));
        String providerFile = System.getenv("ZERO_RPC_PROVIDER_CONFIG_FILE");
        var provider = QuerySettings.load(Path.of(providerFile), "provider");
        assertThrows(IllegalArgumentException.class, () -> NetworkRpcMonitorMain.caller(provider, QueryHandlerServer.SELECTED, Function.identity(), 0, TOKEN));
        assertEquals(1, NetworkRpcMonitorMain.execute(new String[0], file, TOKEN));
        assertEquals(1, NetworkRpcMonitorMain.execute(new String[] {"bad"}, file, TOKEN));
        assertEquals(1, NetworkRpcMonitorMain.execute(new String[] {"caller"}, null, TOKEN));
        assertEquals(1, NetworkRpcMonitorMain.execute(new String[] {"caller"}, "relative", TOKEN));
        var input = System.in;
        try {
            System.setIn(new java.io.ByteArrayInputStream(new byte[0]));
            assertEquals(0, NetworkRpcMonitorMain.execute(new String[] {"provider", "0"}, providerFile, TOKEN));
            assertEquals(0, NetworkRpcMonitorMain.execute(new String[] {"caller", "0"}, file, TOKEN));
        } finally { System.setIn(input); }
    }
    @Test void drainKeepsRpcUntilAsyncWorkCompletesAndInterruptStillCleans() throws Exception {
        for (boolean interrupt : new boolean[] {false, true}) {
            var entered = new CountDownLatch(1); var work = new CompletableFuture<RpcResult<EchoResponse>>();
            var app = NetworkRpcMonitorMain.caller(settings, QueryHandlerServer.SELECTED, borrowed -> request -> { entered.countDown(); return work; }, 0, TOKEN);
            var type = QueryHandlerServer.SELECTED.keySet().iterator().next(); int port = app.port(type); int monitoring = app.monitorPort();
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
                    try { Thread.sleep(100); assertFalse(closing.isDone()); assertEquals(200, health(monitoring)); }
                    finally { work.complete(RpcResult.success(new EchoResponse("done"))); }
                    closing.get(15, TimeUnit.SECONDS);
                }
                response.get(10, TimeUnit.SECONDS); assertEquals(0, app.pending()); assertFalse(app.ready()); NetworkRpcQueryContractTest.released(port); NetworkRpcQueryContractTest.released(monitoring);
            } finally { work.complete(RpcResult.success(new EchoResponse("done"))); app.close(); }
        }
    }
    private static int health(final int port) throws Exception {
        try (var http = java.net.http.HttpClient.newHttpClient()) {
            return http.send(java.net.http.HttpRequest.newBuilder(java.net.URI.create("http://127.0.0.1:" + port + "/health"))
                    .timeout(java.time.Duration.ofSeconds(2)).header("Authorization", "Bearer " + TOKEN).build(),
                    java.net.http.HttpResponse.BodyHandlers.discarding()).statusCode();
        }
    }
    @Test void providerHasOnlyAuthenticatedMonitorAndRejectsRoleMismatch() throws Exception {
        var provider = QuerySettings.load(Path.of(System.getenv("ZERO_RPC_PROVIDER_CONFIG_FILE")), "provider");
        var service = new EchoQueryService();
        int monitoring;
        try (var app = NetworkRpcMonitorMain.provider(provider, service, 0, TOKEN);
             var http = java.net.http.HttpClient.newHttpClient()) {
            monitoring = app.monitorPort();
            for (var type : ServerType.values()) assertEquals(-1, app.port(type));
            assertEquals(0, app.pending());
            long deadline = System.nanoTime() + java.time.Duration.ofSeconds(5).toNanos();
            while (!app.ready() && System.nanoTime() < deadline) Thread.sleep(20);
            assertTrue(app.ready());
            for (String path : new String[] {"metrics", "health", "ready"}) {
                var uri = java.net.URI.create("http://127.0.0.1:" + monitoring + "/" + path);
                assertEquals(401, http.send(java.net.http.HttpRequest.newBuilder(uri).build(), java.net.http.HttpResponse.BodyHandlers.discarding()).statusCode());
                assertEquals(200, http.send(java.net.http.HttpRequest.newBuilder(uri).header("Authorization", "Bearer " + TOKEN).build(), java.net.http.HttpResponse.BodyHandlers.discarding()).statusCode());
            }
            app.close(); app.close(); assertFalse(app.ready());
        }
        NetworkRpcQueryContractTest.released(monitoring);
        assertThrows(IllegalArgumentException.class, () -> NetworkRpcMonitorMain.provider(settings, service, 0, TOKEN));
        assertThrows(NullPointerException.class, () -> NetworkRpcMonitorMain.provider(null, service, 0, TOKEN));
        assertThrows(NullPointerException.class, () -> NetworkRpcMonitorMain.provider(provider, null, 0, TOKEN));
    }
    @Test void invalidMonitorAndBindingNeverCallsFactoryAndRollbackReleasesMonitor() throws Exception {
        for (String token : new String[] {null, "bad", "!".repeat(32)}) {
            assertThrows(IllegalArgumentException.class, () -> NetworkRpcMonitorMain.caller(settings, QueryHandlerServer.SELECTED, Function.identity(), 0, token));
        }
        for (int port : new int[] {-1, 65536}) {
            assertThrows(IllegalArgumentException.class, () -> NetworkRpcMonitorMain.caller(settings, QueryHandlerServer.SELECTED, Function.identity(), port, TOKEN));
        }
        var invalid = new java.util.EnumMap<ServerType, Integer>(ServerType.class); invalid.putAll(QueryHandlerServer.SELECTED); invalid.replaceAll((type, port) -> 65536);
        assertThrows(IllegalArgumentException.class, () -> NetworkRpcMonitorMain.caller(settings, invalid, Function.identity(), 0, TOKEN));
        try (var occupied = NetworkRpcQueryContractTest.socket()) {
            var calls = new AtomicInteger();
            assertThrows(RuntimeException.class, () -> NetworkRpcMonitorMain.caller(settings, QueryHandlerServer.SELECTED,
                    borrowed -> { calls.incrementAndGet(); return borrowed; }, occupied.getLocalPort(), TOKEN));
            assertEquals(0, calls.get()); assertFalse(occupied.isClosed());
        }
        try (var reserve = NetworkRpcQueryContractTest.socket()) {
            int monitor = reserve.getLocalPort(); reserve.close();
            assertThrows(IllegalStateException.class, () -> NetworkRpcMonitorMain.caller(settings, QueryHandlerServer.SELECTED,
                    borrowed -> { throw new IllegalStateException("factory failure"); }, monitor, TOKEN));
            NetworkRpcQueryContractTest.released(monitor);
            assertThrows(NullPointerException.class, () -> NetworkRpcMonitorMain.caller(settings, QueryHandlerServer.SELECTED,
                    borrowed -> null, monitor, TOKEN));
            NetworkRpcQueryContractTest.released(monitor);
        }
        try (var occupied = NetworkRpcQueryContractTest.socket(); var reserve = NetworkRpcQueryContractTest.socket()) {
            int monitor = reserve.getLocalPort(); reserve.close();
            var selected = new java.util.EnumMap<ServerType, Integer>(ServerType.class); selected.putAll(QueryHandlerServer.SELECTED);
            selected.put(selected.keySet().iterator().next(), occupied.getLocalPort());
            assertThrows(RuntimeException.class, () -> NetworkRpcMonitorMain.caller(settings, selected, Function.identity(), monitor, TOKEN));
            NetworkRpcQueryContractTest.released(monitor);
        }
        assertEquals(1, NetworkRpcMonitorMain.execute(new String[] {"caller", "not-a-port"}, file, TOKEN));
        assertEquals(1, NetworkRpcMonitorMain.execute(new String[] {"caller", "0"}, file, "bad"));
    }

}
''';
