import 'package:prototype_application/prototype_application.dart';
import 'config_csv_java.dart';

/// 双角色真实会话、配置快照与工厂生命周期；复用原网络协议测试客户端。
String networkRpcConfigTestJava(ConfigCsvSchema schema) =>
    r'''package group.zn.zero.prototype;

import group.zn.zero.net.ServerType;
import group.zn.zero.prototype.config.GameConfig;
import group.zn.zero.prototype.handler.QueryHandlerServer;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.query.EchoResponse;
import group.zn.zero.rpc.query.QueryService;
import group.zn.zero.rpc.query.QuerySettings;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.EnumMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 临时CSV与真实Kafka；无外部材料明确跳过。 @author zn */
@EnabledIfEnvironmentVariable(named = "ZERO_RPC_CONFIG_FILE", matches = ".+")
class NetworkRpcConfigContractTest {
    @TempDir Path root;
    private final String file = System.getenv("ZERO_RPC_CONFIG_FILE");
    private final String providerFile = System.getenv("ZERO_RPC_PROVIDER_CONFIG_FILE");
    private final QuerySettings settings = QuerySettings.load(Path.of(file), "caller");
    private QuerySettings providerSettings() { return QuerySettings.load(Path.of(providerFile), "provider"); }
    private void samples() throws Exception {
@COPY@
    }
    @Test void dualFactoriesBorrowSameSnapshotAndRealRpcUsesBoth() throws Exception {
        samples();
        var callerConfig = new AtomicReference<GameConfig>(); var providerConfig = new AtomicReference<GameConfig>();
        var callers = new AtomicInteger(); var providers = new AtomicInteger();
        var ports = new java.util.ArrayList<Integer>();
        try (var provider = NetworkRpcConfigMain.provider(root, providerSettings(), config -> {
            providers.incrementAndGet(); providerConfig.set(config);
            return request -> CompletableFuture.completedFuture(RpcResult.success(new EchoResponse("provider-"
                    + config.tables().stream().mapToInt(t -> t.rowCount()).sum() + ":" + request.text())));
        }); var caller = NetworkRpcConfigMain.caller(root, settings, QueryHandlerServer.SELECTED, (config, borrowed) -> {
            callers.incrementAndGet(); callerConfig.set(config);
            return request -> borrowed.echo(request).thenApply(result -> result.success()
                    ? RpcResult.success(new EchoResponse("caller-" + config.tables().stream().mapToInt(t -> t.rowCount()).sum()
                            + ":" + result.result().text())) : result);
        })) {
            assertEquals(1, callers.get()); assertEquals(1, providers.get());
            assertSame(caller.config(), callerConfig.get()); assertSame(provider.config(), providerConfig.get());
            for (var type : ServerType.values()) assertEquals(-1, provider.port(type));
            assertEquals(0, provider.pending());
            var type = QueryHandlerServer.SELECTED.keySet().iterator().next();
            String expected = "OK\ncaller-@ROWS@:provider-@ROWS@:中文😀";
            String response = "";
            for (int attempt = 0; attempt < 10 && !expected.equals(response); attempt++) {
                response = NetworkRpcQueryContractTest.exchange(type, caller.port(type), "中文😀");
                if (!expected.equals(response)) Thread.sleep(200);
            }
            assertEquals(expected, response);
@EMPTY@
            assertEquals(0, GameConfig.load(root).tables().stream().mapToInt(t -> t.rowCount()).sum());
            for (var selected : QueryHandlerServer.SELECTED.keySet()) {
                ports.add(caller.port(selected));
                assertEquals(expected, NetworkRpcQueryContractTest.exchange(selected, caller.port(selected), "中文😀"));
            }
            assertEquals(0, caller.pending()); assertEquals(-1, caller.port(ServerType.KCP));
            caller.close(); caller.close(); provider.close(); provider.close();
            assertEquals(@ROWS@, caller.config().tables().stream().mapToInt(t -> t.rowCount()).sum());
        }
        for (int port : ports) NetworkRpcQueryContractTest.released(port);
        try (var provider = NetworkRpcConfigMain.provider(root, providerSettings(), config -> new EchoQueryService())) {
            assertEquals(0, provider.config().tables().stream().mapToInt(t -> t.rowCount()).sum());
        }
    }
    @Test void invalidConfigurationNeverCallsEitherFactory() throws Exception {
        samples(); var calls = new AtomicInteger();
        Files.writeString(root.resolve("@FIRST_FILE@"), "unexpected\nsecret-canary\n");
        assertThrows(RuntimeException.class, () -> NetworkRpcConfigMain.caller(root, settings, QueryHandlerServer.SELECTED,
                (config, borrowed) -> { calls.incrementAndGet(); return borrowed; }));
        assertThrows(RuntimeException.class, () -> NetworkRpcConfigMain.provider(root, providerSettings(),
                config -> { calls.incrementAndGet(); return new EchoQueryService(); }));
        assertEquals(0, calls.get());
    }
    @Test void factoryAndBindingFailuresRollbackOriginalOwners() throws Exception {
        samples();
        assertThrows(IllegalStateException.class, () -> NetworkRpcConfigMain.caller(root, settings, QueryHandlerServer.SELECTED,
                (config, borrowed) -> { throw new IllegalStateException("factory"); }));
        assertThrows(NullPointerException.class, () -> NetworkRpcConfigMain.caller(root, settings, QueryHandlerServer.SELECTED, (c, q) -> null));
        assertThrows(IllegalStateException.class, () -> NetworkRpcConfigMain.provider(root, providerSettings(),
                config -> { throw new IllegalStateException("factory"); }));
        assertThrows(NullPointerException.class, () -> NetworkRpcConfigMain.provider(root, providerSettings(), config -> null));
        try (var occupied = NetworkRpcQueryContractTest.socket(); var free = NetworkRpcQueryContractTest.socket()) {
            int port = free.getLocalPort(); free.close();
            var ports = new EnumMap<ServerType, Integer>(ServerType.class); ports.putAll(QueryHandlerServer.SELECTED);
            ports.replaceAll((type, ignored) -> port);
            ports.put(ports.containsKey(ServerType.WEBSOCKET) ? ServerType.WEBSOCKET : ServerType.TCP, occupied.getLocalPort());
            assertThrows(RuntimeException.class, () -> NetworkRpcConfigMain.caller(root, settings, ports, (c, q) -> q));
            NetworkRpcQueryContractTest.released(port); assertFalse(occupied.isClosed());
        }
    }
    @Test void optionsAndRolesRejectBeforeConfigurationRead() throws Exception {
        var absent = root.resolve("missing");
        assertThrows(NullPointerException.class, () -> NetworkRpcConfigMain.caller(null, settings, QueryHandlerServer.SELECTED, (c, q) -> q));
        assertThrows(NullPointerException.class, () -> NetworkRpcConfigMain.caller(absent, null, QueryHandlerServer.SELECTED, (c, q) -> q));
        assertThrows(NullPointerException.class, () -> NetworkRpcConfigMain.caller(absent, settings, QueryHandlerServer.SELECTED, null));
        assertThrows(IllegalArgumentException.class, () -> NetworkRpcConfigMain.caller(absent, settings, Map.of(), (c, q) -> q));
        var invalid = new EnumMap<ServerType, Integer>(ServerType.class); invalid.putAll(QueryHandlerServer.SELECTED);
        for (int port : new int[] {-1, 65536}) {
            invalid.replaceAll((type, ignored) -> port);
            assertThrows(IllegalArgumentException.class, () -> NetworkRpcConfigMain.caller(absent, settings, invalid, (c, q) -> q));
        }
        assertThrows(IllegalArgumentException.class, () -> NetworkRpcConfigMain.caller(absent, providerSettings(), QueryHandlerServer.SELECTED, (c, q) -> q));
        assertThrows(IllegalArgumentException.class, () -> NetworkRpcConfigMain.provider(absent, settings, c -> new EchoQueryService()));
        assertThrows(NullPointerException.class, () -> NetworkRpcConfigMain.provider(absent, providerSettings(), null));
    }
    @Test void cliRolesConfigurationErrorsAndNaturalClose() throws Exception {
        samples();
        assertEquals(1, NetworkRpcConfigMain.execute(new String[0], file));
        assertEquals(1, NetworkRpcConfigMain.execute(new String[] {"bad", root.toString()}, file));
        assertEquals(1, NetworkRpcConfigMain.execute(new String[] {"caller", root.toString()}, null));
        assertEquals(1, NetworkRpcConfigMain.execute(new String[] {"caller", root.toString()}, "relative"));
        assertEquals(1, NetworkRpcConfigMain.execute(new String[] {"caller", root.resolve("absent").toString()}, file));
        assertEquals(1, NetworkRpcConfigMain.execute(new String[] {"caller", root.toString()}, providerFile));
        var input = System.in;
        try {
            System.setIn(new java.io.ByteArrayInputStream(new byte[0]));
            assertEquals(0, NetworkRpcConfigMain.execute(new String[] {"provider", root.toString()}, providerFile));
            assertEquals(0, NetworkRpcConfigMain.execute(new String[] {"caller", root.toString()}, file));
        } finally { System.setIn(input); }
    }
}
'''
        .replaceAll('@FIRST_FILE@', schema.tables.first.file)
        .replaceAll(
            '@COPY@',
            schema.tables
                .map((t) =>
                    '        Files.copy(Path.of("config", "${t.file}"), root.resolve("${t.file}"));')
                .join('\n'))
        .replaceAll(
            '@EMPTY@',
            schema.tables
                .map((t) =>
                    '            Files.writeString(root.resolve("${t.file}"), ${configJavaString('${t.fields.map((f) => f.name).join(',')}\n')});')
                .join('\n'))
        .replaceAll('@ROWS@', schema.tables.length.toString());
