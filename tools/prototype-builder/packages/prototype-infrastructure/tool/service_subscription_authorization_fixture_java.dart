/// 受控资源/监听外壳；真实Network/Protocol/Hub/BoundedFrameHandler/runtime由准备工具复制。
const subscriptionAuthorizationFixtureJava = <String, String>{
  'group/zn/zero/net/netty/NettyIoResources.java':
      r'''package group.zn.zero.net.netty;
import group.zn.zero.net.ServerOptions;
public final class NettyIoResources implements AutoCloseable {
    public static int opened; public static int closed;
    private boolean done;
    public static NettyIoResources open(ServerOptions options, long millis) { opened++; return new NettyIoResources(); }
    public void close() { if (!done) { done = true; closed++; } }
}
''',
  'group/zn/zero/net/netty/NettyTcpServer.java':
      r'''package group.zn.zero.net.netty;
import group.zn.zero.net.*;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.util.concurrent.Executor;
public final class NettyTcpServer implements IServer {
    public static boolean failStart;
    private group.zn.zero.core.lifecycle.LifecycleState phase = group.zn.zero.core.lifecycle.LifecycleState.NEW;
    public NettyTcpServer(ServerOptions options, ZeroBinaryFrameCodec codec, ServerFrameHandler handler,
            ConnectionListener listener, Executor executor, Object unused1, Object unused2,
            NettyIoResources io, TcpAdmissionOptions admission, long closeMillis,
            NettyConnectionAdmission budget, NettyInitializationOptions initialization,
            NettyPartialReadOptions partialRead, NettyOutboundPolicy outbound) { }
    public java.util.concurrent.CompletionStage<Void> drainRequests() { return java.util.concurrent.CompletableFuture.completedFuture(null); }
    public void start() { if (failStart) throw new IllegalStateException("CONTROLLED_START_FAILURE"); phase = group.zn.zero.core.lifecycle.LifecycleState.RUNNING; }
    public void stop() { phase = group.zn.zero.core.lifecycle.LifecycleState.STOPPED; }
    public group.zn.zero.core.lifecycle.LifecycleState state() { return phase; }
    public String bindAddress() { return "controlled-no-port"; }
    public ServerType serverType() { return ServerType.TCP; }
    public int boundPort() { return -1; }
}
''',
  'group/zn/zero/net/netty/NettyWebSocketServer.java':
      r'''package group.zn.zero.net.netty;
import group.zn.zero.net.*;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.util.concurrent.Executor;
public final class NettyWebSocketServer implements IServer {
    private group.zn.zero.core.lifecycle.LifecycleState phase = group.zn.zero.core.lifecycle.LifecycleState.NEW;
    public NettyWebSocketServer(ServerOptions options, String path, ZeroBinaryFrameCodec codec,
            ServerFrameHandler handler, ConnectionListener listener, Executor executor,
            NettyIoResources io, long closeMillis, NettyConnectionAdmission budget,
            NettyInitializationOptions initialization, NettyPartialReadOptions partialRead, NettyOutboundPolicy outbound,
            io.netty.handler.ssl.SslContext tls) { }
    public java.util.concurrent.CompletionStage<Void> drainRequests() { return java.util.concurrent.CompletableFuture.completedFuture(null); }
    public void start() { phase = group.zn.zero.core.lifecycle.LifecycleState.RUNNING; }
    public void stop() { phase = group.zn.zero.core.lifecycle.LifecycleState.STOPPED; }
    public group.zn.zero.core.lifecycle.LifecycleState state() { return phase; }
    public String bindAddress() { return "controlled-no-port"; }
    public ServerType serverType() { return ServerType.WEBSOCKET; }
    public int boundPort() { return -1; }
}
''',
  'group/zn/zero/prototype/ServiceSettings.java':
      r'''package group.zn.zero.prototype;
public final class ServiceSettings {
    public int drainMillis = 50; public int closeMillis = 50;
    public int number(String key) {
        if (key.endsWith(".drainMillis")) return drainMillis;
        if (key.endsWith(".closeMillis")) return closeMillis;
        if (key.endsWith(".maxSubscriptions")) return 1;
        if (key.endsWith(".maxConnections")) return 4;
        if (key.endsWith(".maxInflight")) return 4;
        if (key.endsWith(".requestTimeoutMillis")) return 1000;
        if (key.endsWith(".initializationTimeoutMillis")) return 10000;
        if (key.endsWith(".partialReadTimeoutMillis")) return 10000;
        if (key.endsWith(".writeTimeoutMillis")) return 10000;
        if (key.endsWith(".totalRequestTimeoutMillis")) return 10000;
        if (key.endsWith(".maxInboundFramesPerConnection")) return 16;
        if (key.endsWith(".maxInboundBytesPerConnection")) return 262208;
        if (key.endsWith(".maxPendingBytesPerConnection")) return 524416;
        if (key.endsWith(".maxPendingBytesTotal")) return 8390656;
        if (key.endsWith(".idleTimeoutMillis")) return 60000;
        if (key.endsWith(".port")) return 1;
        throw new IllegalArgumentException("UNKNOWN_SETTING");
    }
    public boolean has(String key) { return key.endsWith(".tcp.port"); }
    public String text(String key) { return "127.0.0.1"; }
}
''',
  'group/zn/zero/prototype/ServiceCredentials.java':
      r'''package group.zn.zero.prototype;
public final class ServiceCredentials {
    public String authenticate(String token) {
        if (!"fixture-token".equals(token)) throw new IllegalArgumentException("UNAUTHORIZED");
        return "alice";
    }
}
''',
  'group/zn/zero/prototype/ServiceBusiness.java':
      r'''package group.zn.zero.prototype;
import com.google.gson.JsonObject;
public interface ServiceBusiness {
    JsonObject execute(String subject, JsonObject request);
    default java.util.concurrent.CompletionStage<JsonObject> executeAsync(
            String subject, JsonObject request, ServiceCallContext context) {
        return java.util.concurrent.CompletableFuture.completedFuture(execute(subject, request));
    }
}
''',
  'group/zn/zero/prototype/ServiceEndpoints.java':
      r'''package group.zn.zero.prototype;
import java.util.List;
public final class ServiceEndpoints {
    private ServiceEndpoints() { }
    public static List<String> forService(String id) { return List.of(id + ".tcp"); }
    public static boolean tls(String prefix) { return false; }
}
''',
  'group/zn/zero/prototype/ServiceResources.java':
      r'''package group.zn.zero.prototype;
import group.zn.zero.statesync.BoundedTopicSnapshots;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;
public final class ServiceResources implements AutoCloseable {
    public final AtomicInteger grants = new AtomicInteger();
    public final AtomicInteger authorizations = new AtomicInteger();
    public volatile Runnable authorize = () -> { };
    public volatile boolean virtualAuthorization;
    public final BoundedTopicSnapshots hub = new BoundedTopicSnapshots(new BoundedTopicSnapshots.Config(3, 1, 1, 3, 1024),
        Map.of("private.alice", new byte[]{0}, "chat.test", new byte[]{0}, "boss.test", new byte[]{0}));
    public record Spec(boolean topicSnapshots) { }
    public Spec spec() { return new Spec(true); }
    public BoundedTopicSnapshots topics() { return hub; }
    public void close() { hub.close(); }
}
''',
  'group/zn/zero/prototype/ServiceSubscriptions.java':
      r'''package group.zn.zero.prototype;
import com.google.gson.JsonObject;
import java.util.Set;
public final class ServiceSubscriptions {
    public record Grant(String topic, Runnable authorize) { }
    public static Grant resolve(ServiceResources resources, String subject, JsonObject body) {
        if (!subject.equals("alice")) throw new IllegalArgumentException("UNAUTHORIZED");
        String topic;
        if (!body.has("kind")) {
            ServiceJson.keys(body, Set.of("operation")); topic = "private.alice";
        } else if ("chat".equals(ServiceJson.string(body, "kind"))) {
            ServiceJson.keys(body, Set.of("operation", "kind", "channel"));
            if (!"general".equals(ServiceJson.string(body, "channel"))) throw new IllegalArgumentException("UNAUTHORIZED_CHANNEL");
            topic = "chat.test";
        } else if ("boss".equals(ServiceJson.string(body, "kind"))) {
            ServiceJson.keys(body, Set.of("operation", "kind", "bossId"));
            if (!"world".equals(ServiceJson.string(body, "bossId"))) throw new IllegalArgumentException("UNAUTHORIZED_BOSS");
            topic = "boss.test";
        } else throw new IllegalArgumentException("UNKNOWN_SUBSCRIPTION");
        resources.grants.incrementAndGet(); resources.topics().snapshot(topic);
        return new Grant(topic, () -> {
            resources.authorizations.incrementAndGet(); resources.virtualAuthorization = Thread.currentThread().isVirtual();
            resources.authorize.run();
        });
    }
}
''',
  'group/zn/zero/prototype/SubscriptionAuthorizationFixture.java':
      subscriptionAuthorizationFixtureMain,
};

const subscriptionAuthorizationFixtureMain =
    r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.net.ConnectionAttributes;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.netty.NettyIoResources;
import group.zn.zero.net.netty.NettyTcpServer;
import group.zn.zero.protocol.ProtocolFrame;
import java.net.SocketAddress;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.BooleanSupplier;
import java.util.function.Supplier;

/** Controlled transport shells: real generated network, actual runtime/handler/hub, no port. */
public final class SubscriptionAuthorizationFixture {
    private static int checks;
    private SubscriptionAuthorizationFixture() { }
    public static void main(String[] args) throws Exception {
        privateAndRevoked(); selectedKinds(); capacityRefusalIsCertain(); blockedAclCannotExpand(); sendOutcomes();
        idleUsesSubmissionAndRetainsPendingTransport(); closeDrainsAcceptedPushBeforeClosingTransport();
        failedCloseIsNotLaterSuccess(); startupRollback(); initializationRefusalCannotDispatch();
        System.out.println("SUBSCRIPTION_AUTHORIZATION_FIXTURE_PASSED checks=" + checks
            + " actualNetworkRuntimeHub=true transport=controlled-shell ports=none");
    }
    private static void privateAndRevoked() throws Exception {
        try (var resources = new ServiceResources(); var network = network(resources, new ServiceSettings())) {
            var connection = new Connection("private", network);
            network.onOpen(connection);
            check(ok(request(network, connection, "{\"operation\":\"subscribe\"}")), "private subscribe retained");
            await(() -> connection.frames.size() == 1);
            check(resources.virtualAuthorization, "ACL uses managed virtual worker");
            check(payload(connection.frames.getFirst()).get("event").getAsString().equals("snapshot"), "private snapshot frame");
            resources.authorize = () -> { throw new IllegalStateException("permission-revoked-private-detail"); };
            resources.hub.publish("private.alice", 0, new byte[]{1});
            await(() -> connection.actualClosed.isDone());
            await(() -> network.activePushDeliveries() == 0);
            check(connection.frames.size() == 1, "revoked ACL cannot send new payload");
            check(resources.authorizations.get() == 2, "authorization repeated per delivery");
        }
    }
    private static void initializationRefusalCannotDispatch() throws Exception {
        try (var resources = new ServiceResources(); var network = network(resources, new ServiceSettings())) {
            var connection = new Connection("expired", network); connection.initializationAllowed = false;
            network.onOpen(connection);
            check(!ok(request(network, connection, "{\"operation\":\"ordinary\"}")), "expired initialization cannot dispatch business");
            check(!ok(request(network, connection, "{\"operation\":\"subscribe\"}")), "expired initialization cannot subscribe");
            check(resources.grants.get() == 0 && connection.frames.isEmpty(), "no grant or push after denied initialization");
        }
    }
    private static void selectedKinds() throws Exception {
        for (String body : List.of("{\"operation\":\"subscribe\",\"kind\":\"chat\",\"channel\":\"general\"}",
                "{\"operation\":\"subscribe\",\"kind\":\"boss\",\"bossId\":\"world\"}")) {
            try (var resources = new ServiceResources(); var network = network(resources, new ServiceSettings())) {
                var connection = new Connection("kind", network); network.onOpen(connection);
                check(ok(request(network, connection, body)), "selected topic subscription");
                await(() -> connection.frames.size() == 1);
                check(resources.authorizations.get() == 1, "first selected delivery authorization");
            }
        }
        try (var resources = new ServiceResources(); var network = network(resources, new ServiceSettings())) {
            var connection = new Connection("invalid", network); network.onOpen(connection);
            check(!ok(request(network, connection, "{\"operation\":\"subscribe\",\"subject\":\"victim\"}")), "extra identity rejected");
            check(connection.frames.isEmpty() && resources.grants.get() == 0, "invalid subscribe has no delivery");
            check(ok(request(network, connection, "{\"operation\":\"ordinary\"}")), "ordinary business still dispatched");
        }
    }
    private static void capacityRefusalIsCertain() throws Exception {
        try (var resources = new ServiceResources(); var network = network(resources, new ServiceSettings())) {
            var first = new Connection("capacity-owner", network); network.onOpen(first);
            var next = new Connection("capacity-contender", network); network.onOpen(next);
            String subscribe = "{\"operation\":\"subscribe\"}";
            check(ok(request(network, first, subscribe)), "initial subscription uses the single slot");
            await(() -> first.frames.size() == 1);
            JsonObject refusal = request(network, next, subscribe);
            check(!ok(refusal) && "SUBSCRIPTION_LIMIT".equals(refusal.get("errorCode").getAsString()),
                "known capacity rejection retains its stable wire code");
            check(next.frames.isEmpty() && !next.actualClosed.isDone() && resources.hub.retainedSubscriptions() == 1,
                "refusal acquires no slot and leaves connection open");
            first.finishClose();
            check(ok(request(network, next, subscribe)), "explicit subscribe after real slot release succeeds");
            await(() -> next.frames.size() == 1);
        }
    }
    private static void blockedAclCannotExpand() throws Exception {
        CountDownLatch entered = new CountDownLatch(1), release = new CountDownLatch(1);
        try (var resources = new ServiceResources(); var network = network(resources, new ServiceSettings())) {
            resources.authorize = () -> { entered.countDown(); blocking(release); };
            var first = new Connection("first", network); network.onOpen(first);
            request(network, first, "{\"operation\":\"subscribe\"}");
            check(entered.await(2, TimeUnit.SECONDS), "ACL is actually blocked");
            first.finishClose();
            check(resources.hub.retainedSubscriptions() == 0, "actual transport can release hub slot");
            check(network.activePushDeliveries() == 1, "blocked worker retains independent task budget");
            for (int i = 0; i < 8; i++) {
                var reconnect = new Connection("reconnect" + i, network); network.onOpen(reconnect);
                JsonObject result = request(network, reconnect, "{\"operation\":\"subscribe\"}");
                check(!ok(result), "budget rejection does not report subscribed success");
                check(network.activePushDeliveries() == 1 && reconnect.frames.isEmpty(), "reconnect cannot inflate blocked tasks");
            }
            check(resources.authorizations.get() == 1, "reconnect does not start another ACL");
            release.countDown();
            await(() -> network.activePushDeliveries() == 0);
            check(first.frames.isEmpty(), "late allowed ACL cannot send after actual connection close");
            resources.authorize = () -> { };
            var recovered = new Connection("recovered", network); network.onOpen(recovered);
            check(ok(request(network, recovered, "{\"operation\":\"subscribe\"}")), "budget recovers after actual worker exit");
            await(() -> recovered.frames.size() == 1);
        } finally { release.countDown(); }
    }
    private static void sendOutcomes() throws Exception {
        for (String mode : List.of("success", "error", "cancel", "throw", "null")) {
            var actual = new CompletableFuture<Void>();
            try (var resources = new ServiceResources(); var network = network(resources, new ServiceSettings())) {
                var connection = new Connection(mode, network); connection.autoClose = false;
                connection.send = switch (mode) {
                    case "throw" -> () -> { throw new IllegalStateException("controlled send throw"); };
                    case "null" -> () -> null;
                    default -> () -> actual;
                };
                network.onOpen(connection); request(network, connection, "{\"operation\":\"subscribe\"}");
                await(() -> connection.attempts.get() == 1);
                if (mode.equals("success")) actual.complete(null);
                if (mode.equals("error")) actual.completeExceptionally(new IllegalStateException("controlled async failure"));
                if (mode.equals("cancel")) actual.cancel(false);
                if (mode.equals("success") || mode.equals("error")) {
                    await(() -> network.activePushDeliveries() == 0);
                    check(!connection.actualClosed.isDone(), "actual send end is independent of connection close");
                } else {
                    await(() -> connection.closeRequests.get() == 1);
                    check(network.activePushDeliveries() == 1, "unknown send outcome retains task until true close: " + mode);
                }
                connection.finishClose();
                await(() -> network.activePushDeliveries() == 0);
                check(resources.hub.retainedSubscriptions() == 0, "send and transport release once: " + mode);
            } finally { actual.complete(null); }
        }
    }
    private static void failedCloseIsNotLaterSuccess() throws Exception {
        CountDownLatch entered = new CountDownLatch(1), release = new CountDownLatch(1);
        var closer = Executors.newSingleThreadExecutor();
        var resources = new ServiceResources();
        var network = network(resources, new ServiceSettings());
        try {
            resources.authorize = () -> { entered.countDown(); blocking(release); };
            var connection = new Connection("shutdown", network); network.onOpen(connection);
            request(network, connection, "{\"operation\":\"subscribe\"}");
            check(entered.await(2, TimeUnit.SECONDS), "close test real blocked ACL");
            long began = System.nanoTime();
            var closing = closer.submit(() -> { try { network.close(); return null; } catch (RuntimeException failure) { return failure; } });
            await(() -> connection.actualClosed.isDone());
            RuntimeException concurrent = failure(network::close);
            check(concurrent.getMessage().contains("in progress"), "concurrent close rejects without false success");
            RuntimeException first = closing.get(2, TimeUnit.SECONDS);
            check(first != null && TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - began) < 1000, "close has bounded failure");
            check(network.activePushDeliveries() == 1 && !network.pushDeliveriesDrained().toCompletableFuture().isDone(), "close failure is not actual task termination");
            network.pushDeliveriesDrained().toCompletableFuture().cancel(false);
            check(network.activePushDeliveries() == 1, "cancelled observer cannot free permit");
            RuntimeException repeated = failure(network::close);
            check(repeated != first && repeated.getCause() == first.getCause(), "failed close replay keeps cause in fresh exception");
            try (network) { network.close(); throw new AssertionError("expected close failure"); }
            catch (RuntimeException expected) {
                check(expected.getSuppressed().length == 1 && !(expected instanceof IllegalArgumentException), "TWR has no self suppression");
            }
            release.countDown();
            network.pushDeliveriesDrained().toCompletableFuture().get(2, TimeUnit.SECONDS);
            check(network.activePushDeliveries() == 0 && connection.frames.isEmpty(), "actual late worker ends without sending");
        } finally {
            release.countDown(); resources.close(); closer.shutdownNow();
            check(closer.awaitTermination(2, TimeUnit.SECONDS), "fixture closer ended");
        }
    }
    private static void startupRollback() {
        int before = NettyIoResources.closed;
        try (var resources = new ServiceResources()) {
            NettyTcpServer.failStart = true;
            RuntimeException failed = failure(() -> network(resources, new ServiceSettings()));
            check(failed.getMessage().equals("CONTROLLED_START_FAILURE"), "constructor reports startup failure");
            check(NettyIoResources.closed == before + 1, "constructor rolls back acquired IO shell");
        } finally { NettyTcpServer.failStart = false; }
    }
    private static void idleUsesSubmissionAndRetainsPendingTransport() throws Exception {
        var initial = new CompletableFuture<Void>();
        var pending = new CompletableFuture<Void>();
        try (var resources = new ServiceResources(); var network = network(resources, new ServiceSettings())) {
            var connection = new Connection("idle-submission", network); connection.autoClose = false;
            connection.send = () -> initial;
            network.onOpen(connection);
            check(ok(request(network, connection, "{\"operation\":\"subscribe\"}")), "authenticated subscription");
            await(() -> connection.attempts.get() == 1);
            var connections = ServiceNetwork.class.getDeclaredField("connections"); connections.setAccessible(true);
            Object state = ((java.util.Map<?, ?>) connections.get(network)).get(connection.connectionId());
            var activity = state.getClass().getDeclaredField("lastActivity"); activity.setAccessible(true);
            long submitted = activity.getLong(state);
            check(!initial.isDone() && network.activePushDeliveries() == 1, "activity already recorded before actual push completes");
            var unauthorized = network.handle(connection, ServiceProtocol.encode(2,
                    "{\"token\":\"wrong\",\"request\":{\"operation\":\"ordinary\"}}"))
                    .toCompletableFuture().get(2, TimeUnit.SECONDS);
            check(!ok(payload(unauthorized.getFirst())), "invalid token rejected");
            check(activity.getLong(state) == submitted, "invalid token cannot extend activity");
            initial.complete(null); await(() -> network.activePushDeliveries() == 0);
            check(activity.getLong(state) == submitted, "write completion does not silently redefine submission activity");
            connection.send = () -> pending;
            resources.hub.publish("private.alice", 0, new byte[]{1});
            await(() -> connection.attempts.get() == 2);
            check(activity.getLong(state) > submitted, "new push submission refreshes activity");
            // 确定性推进连接活动时刻；真实计时与TCP关闭由ServiceIdleLifecycleTest单独验证。
            activity.setLong(state, System.nanoTime() - TimeUnit.SECONDS.toNanos(61));
            var expire = ServiceNetwork.class.getDeclaredMethod("expireIdle"); expire.setAccessible(true); expire.invoke(network);
            check(connection.closeRequests.get() == 1 && !connection.actualClosed.isDone(), "idle requests transport close once");
            check(network.activePushDeliveries() == 1 && !pending.isDone(), "idle request is not actual transport or send completion");
            connection.finishClose(); await(() -> network.activePushDeliveries() == 0);
            check(!pending.isDone(), "no implicit cancellation of actual send stage");
            var reconnect = new Connection("idle-reconnect", network); network.onOpen(reconnect);
            check(ok(request(network, reconnect, "{\"operation\":\"subscribe\"}")), "reconnect reauthenticates and resubscribes");
            await(() -> reconnect.frames.size() == 1);
            check(payload(reconnect.frames.getFirst()).get("version").getAsString().equals("1"), "reconnect receives current snapshot");
            pending.complete(null); check(network.activePushDeliveries() == 0, "late send cannot create new delivery");
        } finally { initial.complete(null); pending.complete(null); }
    }

    private static void closeDrainsAcceptedPushBeforeClosingTransport() throws Exception {
        var actual = new CompletableFuture<Void>();
        var closer = Executors.newSingleThreadExecutor();
        var settings = new ServiceSettings(); settings.drainMillis = 1000; settings.closeMillis = 100;
        try (var resources = new ServiceResources(); var network = network(resources, settings)) {
            var connection = new Connection("drain-accepted-push", network); connection.send = () -> actual;
            network.onOpen(connection); request(network, connection, "{\"operation\":\"subscribe\"}");
            await(() -> connection.attempts.get() == 1);
            var closing = closer.submit(network::close);
            try {
                var closed = ServiceNetwork.class.getDeclaredField("closed"); closed.setAccessible(true);
                long end = System.nanoTime() + TimeUnit.SECONDS.toNanos(1);
                while (!closed.getBoolean(network) && System.nanoTime() < end) Thread.sleep(1);
                check(closed.getBoolean(network), "close admission sealed");
                Thread.sleep(20);
                check(!connection.actualClosed.isDone(), "accepted push must get drain window before transport close");
                check(!closing.isDone() && network.activePushDeliveries() == 1, "close waits for actual accepted push");
            } finally { actual.complete(null); closing.get(2, TimeUnit.SECONDS); }
            check(connection.actualClosed.isDone() && network.activePushDeliveries() == 0, "send then transport close finished");
        } finally { actual.complete(null); closer.shutdownNow(); check(closer.awaitTermination(2, TimeUnit.SECONDS), "push closer ended"); }
    }

    private static ServiceNetwork network(ServiceResources resources, ServiceSettings settings) {
        return new ServiceNetwork("test", settings, new ServiceCredentials(), resources,
            (subject, request) -> { var result = new JsonObject(); result.addProperty("subject", subject); return ServiceJson.success(result); });
    }
    private static JsonObject request(ServiceNetwork network, Connection connection, String json) throws Exception {
        String envelope = "{\"token\":\"fixture-token\",\"request\":" + json + "}";
        var frames = network.handle(connection, ServiceProtocol.encode(1, envelope)).toCompletableFuture().get(2, TimeUnit.SECONDS);
        return payload(frames.getFirst());
    }
    private static JsonObject payload(ProtocolFrame frame) {
        var buffer = ByteBuffer.wrap(frame.payload()); buffer.getLong(); byte[] json = new byte[buffer.remaining()]; buffer.get(json);
        return ServiceJson.parse(new String(json, StandardCharsets.UTF_8));
    }
    private static boolean ok(JsonObject value) { return value.get("ok").getAsBoolean(); }
    private static void blocking(CountDownLatch latch) {
        boolean interrupted = false;
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(2);
        try {
            while (true) {
                try { if (!latch.await(Math.max(0, deadline - System.nanoTime()), TimeUnit.NANOSECONDS)) throw new AssertionError("bounded ACL probe timeout"); return; }
                catch (InterruptedException ignored) { interrupted = true; }
            }
        } finally { if (interrupted) Thread.currentThread().interrupt(); }
    }
    private static void await(BooleanSupplier condition) throws Exception {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(2);
        while (!condition.getAsBoolean() && System.nanoTime() < deadline) Thread.sleep(1);
        check(condition.getAsBoolean(), "bounded condition");
    }
    private static RuntimeException failure(Runnable action) {
        try { action.run(); throw new AssertionError("expected failure"); }
        catch (RuntimeException expected) { return expected; }
    }
    private static void check(boolean value, String detail) { if (!value) throw new AssertionError(detail); checks++; }
    private static final class Connection implements IConnection, group.zn.zero.net.ConnectionInitialization {
        private final String id; private final ServiceNetwork network;
        private final List<ProtocolFrame> frames = new CopyOnWriteArrayList<>();
        private final AtomicInteger attempts = new AtomicInteger();
        private final AtomicInteger closeRequests = new AtomicInteger();
        private final CompletableFuture<Void> actualClosed = new CompletableFuture<>();
        private volatile Supplier<CompletionStage<Void>> send = () -> CompletableFuture.completedFuture(null);
        private volatile boolean autoClose = true;
        private volatile boolean initializationAllowed = true;
        public boolean completeInitialization() { return initializationAllowed && !actualClosed.isDone(); }
        private Connection(String id, ServiceNetwork network) { this.id = id; this.network = network; }
        public String connectionId() { return id; } public ServerType serverType() { return ServerType.TCP; }
        public SocketAddress remoteAddress() { return null; } public SocketAddress localAddress() { return null; }
        public ConnectionAttributes attributes() { return null; }
        public CompletionStage<Void> send(Object message) {
            attempts.incrementAndGet(); frames.add((ProtocolFrame) message); return send.get();
        }
        public CompletionStage<Void> close() { closeRequests.incrementAndGet(); if (autoClose) finishClose(); return actualClosed; }
        private void finishClose() { network.onClose(this); actualClosed.complete(null); }
    }
}
''';
