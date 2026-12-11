package group.zn.zero.net.netty;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.RequestDeadline;
import group.zn.zero.net.ServerFrameHandler;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInboundHandlerAdapter;
import io.netty.channel.ChannelOutboundHandlerAdapter;
import io.netty.channel.ChannelPromise;
import io.netty.channel.embedded.EmbeddedChannel;
import java.io.DataOutputStream;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 总请求期限、入站持有与TCP/WS实际关闭；不把受控队列冒充真实负载。 @author zn */
class NettyRequestDeadlineTest {
    private static ProtocolFrame frame() { return new ProtocolFrame(1, 1, 0, new byte[]{1}, new byte[]{2}); }
    private static ServerOptions options() {
        var options = ServerOptions.tcp("localhost", 0).withFrameRequestTimeout(Duration.ofMillis(100));
        return options.withTuning(options.tuning().withInboundLimits(2, 260).withTcpFrameOrderPreserved(true));
    }

    @Test void queuedTcpRequestsExpireWithoutInvokingBusinessOrRenewingDeadline() throws Exception {
        var queue = new ArrayList<Runnable>();
        var calls = new AtomicInteger();
        var error = new CompletableFuture<Throwable>();
        var channel = new EmbeddedChannel(new NettyFrameChannelHandler((connection, value) -> {
            calls.incrementAndGet(); return CompletableFuture.completedFuture(List.of(value));
        }, new ConnectionListener() {
            @Override public void onException(final IConnection connection, final Throwable failure) { error.complete(failure); }
        }, queue::add, null, options(), new ZeroBinaryFrameCodec(), new OutboundBudget(1024)));
        try {
            channel.writeInbound(frame()); channel.writeInbound(frame());
            assertEquals(1, queue.size());
            Thread.sleep(120);
            channel.runScheduledPendingTasks(); channel.runPendingTasks();
            assertFalse(channel.isActive());
            assertEquals(NetErrorCode.REQUEST_TIMEOUT, ((ZeroException) error.join()).errorCode());
            assertTrue(error.join().getMessage().contains("queued"));
            queue.removeFirst().run(); channel.runPendingTasks();
            assertEquals(0, calls.get());
            assertTrue(queue.isEmpty());
            assertEquals(-1, channel.runScheduledPendingTasks());
        } finally { channel.finishAndReleaseAll(); }
    }

    @Test void ownerRetainsActualPendingResponsibilityAfterCloseAndBudgetsExtensions() {
        var bridge = new ChannelInboundHandlerAdapter();
        var channel = new EmbeddedChannel(bridge);
        var owner = new NettyInboundRequests(options());
        var context = channel.pipeline().context(bridge);
        try {
            var one = owner.admit(context, frame(), RequestDeadline.after(Duration.ofSeconds(1)), failure -> { });
            var two = owner.admit(context, frame(), RequestDeadline.after(Duration.ofSeconds(1)), failure -> { });
            assertEquals(260, owner.pendingBytes());
            assertEquals(NetErrorCode.INBOUND_OVERFLOW, assertThrows(ZeroException.class,
                    () -> owner.admit(context, frame(), RequestDeadline.after(Duration.ofSeconds(1)), failure -> { })).errorCode());
            one.complete(); one.complete();
            assertEquals(1, owner.pendingCount());
            owner.close();
            assertEquals(130, owner.pendingBytes());
            assertEquals(-1, channel.runScheduledPendingTasks());
            assertThrows(ZeroException.class, () -> two.enter("handler"));
            assertEquals(NetErrorCode.HANDLER_CLOSED, assertThrows(ZeroException.class,
                    () -> owner.admit(context, frame(), RequestDeadline.after(Duration.ofSeconds(1)), failure -> { })).errorCode());
            two.complete();
            assertEquals(0, owner.pendingBytes());
        } finally { owner.close(); channel.finishAndReleaseAll(); }
    }

    @Test void observedFlowCompletionCannotReleaseAnOutstandingActualSecurityStage() {
        var bridge = new ChannelInboundHandlerAdapter();
        var channel = new EmbeddedChannel(bridge);
        var configured = options().withTuning(options().tuning().withInboundLimits(1, 130));
        var owner = new NettyInboundRequests(configured);
        var actual = new CompletableFuture<Void>();
        try {
            var request = owner.admit(channel.pipeline().context(bridge), frame(), RequestDeadline.after(Duration.ofSeconds(1)), failure -> { });
            request.trackActual(actual); request.complete();
            assertFalse(actual.isDone());
            assertEquals(130, owner.pendingBytes());
            assertEquals(NetErrorCode.INBOUND_OVERFLOW, assertThrows(ZeroException.class, () -> owner.admit(
                    channel.pipeline().context(bridge), frame(), RequestDeadline.after(Duration.ofSeconds(1)), failure -> { })).errorCode());
            actual.complete(null);
            assertEquals(0, owner.pendingCount());
            var recovered = owner.admit(channel.pipeline().context(bridge), frame(), RequestDeadline.after(Duration.ofSeconds(1)), failure -> { });
            recovered.complete(); assertEquals(0, owner.pendingBytes());
            assertThrows(IllegalStateException.class, () -> recovered.trackActual(new CompletableFuture<>()));
        } finally { actual.complete(null); owner.close(); channel.finishAndReleaseAll(); }
    }

    @Test void productionAuthenticationQueueUsesSameFrameAndByteLimits() {
        for (boolean byteLimit : List.of(false, true)) {
            var auth = new CompletableFuture<group.zn.zero.net.lifecycle.NetworkAdmissionDecision>();
            var error = new CompletableFuture<Throwable>();
            var calls = new AtomicInteger();
            var policy = new group.zn.zero.net.lifecycle.ProductionNetworkPolicy() {
                @Override public group.zn.zero.net.lifecycle.NetworkAdmissionDecision validateHandshake(
                        final IConnection connection, final ProtocolFrame value) {
                    return group.zn.zero.net.lifecycle.NetworkAdmissionDecision.allow();
                }
                @Override public CompletionStage<group.zn.zero.net.lifecycle.NetworkAdmissionDecision> authenticate(
                        final IConnection connection, final ProtocolFrame value) { return auth; }
            };
            var configured = options().withTuning(options().tuning().withInboundLimits(byteLimit ? 10 : 1, byteLimit ? 130 : 4096));
            var lifecycle = new group.zn.zero.net.lifecycle.ProductionNetworkLifecycle(
                    group.zn.zero.net.lifecycle.ProductionNetworkConfig.defaults("shared-budget").withHeartbeatEnabled(false), policy, Runnable::run);
            var channel = new EmbeddedChannel(new NettyFrameChannelHandler((connection, value) -> {
                calls.incrementAndGet(); return CompletableFuture.completedFuture(List.of());
            }, new ConnectionListener() {
                @Override public void onException(final IConnection connection, final Throwable failure) { error.complete(failure); }
            }, Runnable::run, lifecycle, configured, new ZeroBinaryFrameCodec(), new OutboundBudget(1024)));
            try {
                channel.writeInbound(frame()); channel.runPendingTasks();
                channel.writeInbound(frame()); assertTrue(channel.isActive());
                channel.writeInbound(frame()); channel.runPendingTasks();
                assertFalse(channel.isActive());
                assertEquals(NetErrorCode.INBOUND_OVERFLOW, ((ZeroException) error.join()).errorCode());
                auth.complete(group.zn.zero.net.lifecycle.NetworkAdmissionDecision.allow()); channel.runPendingTasks();
                assertEquals(0, calls.get());
            } finally { auth.complete(group.zn.zero.net.lifecycle.NetworkAdmissionDecision.allow()); channel.finishAndReleaseAll(); }
        }
    }

    @Test void productionCloseKeepsReplayReservationUntilActualProviderCompletes() {
        var now = java.time.Instant.now();
        var identity = new group.zn.zero.security.SecurityContext("subject", now, now.plusSeconds(60),
                "tcp", "peer", "trusted", "trace", "session", java.util.Set.of("network.request"), java.util.Map.of());
        var replay = new CompletableFuture<group.zn.zero.security.ReplayProtection.ReplayDecision>();
        var chain = new group.zn.zero.security.SecurityChain(request -> CompletableFuture.completedFuture(
                group.zn.zero.security.AuthenticationProvider.AuthenticationResult.accepted(identity)), request -> replay, null, false);
        var policy = new group.zn.zero.net.lifecycle.SecurityNetworkPolicy(
                (connection, value) -> group.zn.zero.net.lifecycle.NetworkAdmissionDecision.allow(), chain);
        var lifecycle = new group.zn.zero.net.lifecycle.ProductionNetworkLifecycle(
                group.zn.zero.net.lifecycle.ProductionNetworkConfig.defaults("actual-replay").withHeartbeatEnabled(false), policy, Runnable::run);
        var bridge = new ChannelInboundHandlerAdapter();
        var channel = new EmbeddedChannel(bridge);
        var owner = new NettyInboundRequests(options());
        var ready = new AtomicInteger();
        var session = new NettyProductionLifecycleSession(channel.pipeline().context(bridge), new NettyConnection("test", channel),
                lifecycle, owner, (frame, request) -> { ready.incrementAndGet(); request.complete(); }, () -> { }, failure -> { });
        try {
            session.start(); session.onFrame(frame(), RequestDeadline.after(Duration.ofSeconds(1))); channel.runPendingTasks();
            session.onFrame(frame(), RequestDeadline.after(Duration.ofSeconds(1))); channel.runPendingTasks();
            assertEquals(1, owner.pendingCount());
            owner.close(); session.onChannelInactive();
            assertEquals(130, owner.pendingBytes());
            assertFalse(replay.isDone());
            assertEquals(-1, channel.runScheduledPendingTasks());
            replay.complete(group.zn.zero.security.ReplayProtection.ReplayDecision.ACCEPTED); channel.runPendingTasks();
            assertEquals(0, owner.pendingBytes());
            assertEquals(0, ready.get());
        } finally {
            owner.close(); session.onChannelInactive(); replay.complete(group.zn.zero.security.ReplayProtection.ReplayDecision.ACCEPTED);
            channel.runPendingTasks(); channel.finishAndReleaseAll();
        }
    }

    @Test void responseWriteUsesEarlierRequestDeadlineAndHoldsBudgetUntilPromiseEnds() throws Exception {
        var promises = new ArrayList<ChannelPromise>();
        var channel = new EmbeddedChannel(new ChannelOutboundHandlerAdapter() {
            @Override public void write(final ChannelHandlerContext context, final Object message, final ChannelPromise promise) {
                promises.add(promise);
            }
        });
        var policy = new NettyOutboundPolicy(Duration.ofSeconds(10), 1024);
        try {
            var outbound = new NettyOutbound(channel, new ZeroBinaryFrameCodec(), options(), policy);
            var result = outbound.send(List.of(frame()), RequestDeadline.after(Duration.ofMillis(100))).toCompletableFuture();
            long held = policy.pendingBytes();
            assertTrue(held > 0);
            Thread.sleep(120); channel.runScheduledPendingTasks();
            assertFalse(channel.isActive());
            assertFalse(result.isDone());
            assertEquals(held, policy.pendingBytes());
            promises.getFirst().setSuccess();
            var failure = assertThrows(java.util.concurrent.CompletionException.class, result::join);
            assertEquals(NetErrorCode.REQUEST_TIMEOUT, ((ZeroException) failure.getCause()).errorCode());
            assertEquals(0, policy.pendingBytes());
            assertEquals(-1, channel.runScheduledPendingTasks());
        } finally { channel.finishAndReleaseAll(); }
    }

    @Test void settingsPreserveExplicitDeadlineAndRejectUnsupportedTransports() {
        var expected = Duration.ofMillis(701);
        var options = options().withFrameRequestTimeout(expected).withMaxFrameLength(1024).withIoThreads(1, 2)
                .withHttpRequestTimeout(Duration.ofSeconds(3)).withTuning(options().tuning());
        assertEquals(expected, options.frameRequestTimeout());
        assertEquals(Duration.ofSeconds(3), options.httpRequestTimeout());
        for (var invalid : List.of(Duration.ZERO, Duration.ofNanos(1000001), Duration.ofMillis(300001))) {
            assertThrows(IllegalArgumentException.class, () -> options.withFrameRequestTimeout(invalid));
        }
        assertThrows(NullPointerException.class, () -> options.withFrameRequestTimeout(null));
        assertThrows(IllegalArgumentException.class, () -> ServerOptions.udp("localhost", 0).withFrameRequestTimeout(expected));
        assertThrows(IllegalArgumentException.class, () -> new ServerOptions(group.zn.zero.net.ServerType.KCP, "localhost", 0,
                1, 1, 1024, group.zn.zero.net.ServerCodecType.ZERO_BINARY, options.tuning(), Duration.ofSeconds(1), expected));
    }

    @Test void actualTcpDeadlineChangesCloseTimeWithoutCancellingActualHandler() throws Exception { verifyActual(false); }
    @Test void actualWebSocketDeadlineChangesCloseTimeWithoutCancellingActualHandler() throws Exception { verifyActual(true); }

    @Test void authenticationQueueExpiresAndLateAuthenticationDoesNotRunBusiness() throws Exception {
        var auth = new CompletableFuture<group.zn.zero.net.lifecycle.NetworkAdmissionDecision>();
        var calls = new AtomicInteger();
        var error = new CompletableFuture<Throwable>();
        var policy = new group.zn.zero.net.lifecycle.ProductionNetworkPolicy() {
            @Override public group.zn.zero.net.lifecycle.NetworkAdmissionDecision validateHandshake(
                    final IConnection connection, final ProtocolFrame value) {
                return group.zn.zero.net.lifecycle.NetworkAdmissionDecision.allow();
            }
            @Override public CompletionStage<group.zn.zero.net.lifecycle.NetworkAdmissionDecision> authenticate(
                    final IConnection connection, final ProtocolFrame value) { return auth; }
        };
        var channel = productionChannel(policy, (connection, value) -> {
            calls.incrementAndGet(); return CompletableFuture.completedFuture(List.of(value));
        }, error);
        try {
            channel.writeInbound(frame()); channel.runPendingTasks();
            channel.writeInbound(frame());
            Thread.sleep(120); channel.runScheduledPendingTasks(); channel.runPendingTasks();
            assertFalse(channel.isActive());
            assertFalse(auth.isDone());
            assertEquals(NetErrorCode.REQUEST_TIMEOUT, ((ZeroException) error.join()).errorCode());
            assertTrue(error.join().getMessage().contains("authentication-queue"));
            auth.complete(group.zn.zero.net.lifecycle.NetworkAdmissionDecision.allow());
            channel.runPendingTasks();
            assertEquals(0, calls.get());
            assertEquals(-1, channel.runScheduledPendingTasks());
        } finally { auth.complete(group.zn.zero.net.lifecycle.NetworkAdmissionDecision.allow()); channel.finishAndReleaseAll(); }
    }

    @Test void replayCompletionCannotRenewOriginalRequestOrStartExpiredBusiness() throws Exception {
        for (boolean completeBeforeExpiry : List.of(false, true)) {
            var now = java.time.Instant.now();
            var identity = new group.zn.zero.security.SecurityContext("subject", now, now.plusSeconds(60),
                    "tcp", "peer", "trusted", "trace", "session", java.util.Set.of("network.request"), java.util.Map.of());
            var replay = new CompletableFuture<group.zn.zero.security.ReplayProtection.ReplayDecision>();
            var chain = new group.zn.zero.security.SecurityChain(request -> CompletableFuture.completedFuture(
                    group.zn.zero.security.AuthenticationProvider.AuthenticationResult.accepted(identity)), request -> replay, null, false);
            var policy = new group.zn.zero.net.lifecycle.SecurityNetworkPolicy(
                    (connection, value) -> group.zn.zero.net.lifecycle.NetworkAdmissionDecision.allow(), chain);
            var work = new CompletableFuture<List<ProtocolFrame>>();
            var calls = new AtomicInteger();
            var error = new CompletableFuture<Throwable>();
            var remaining = new CompletableFuture<Long>();
            ServerFrameHandler handler = new ServerFrameHandler() {
                @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection, final ProtocolFrame value) {
                    throw new AssertionError("deadline lost after security queue");
                }
                @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection,
                        final ProtocolFrame value, final RequestDeadline deadline) {
                    calls.incrementAndGet(); remaining.complete(deadline.remainingNanos()); return work;
                }
            };
            var channel = productionChannel(policy, handler, error);
            try {
                channel.writeInbound(frame()); channel.runPendingTasks();
                channel.writeInbound(frame()); channel.runPendingTasks();
                if (completeBeforeExpiry) {
                    Thread.sleep(50);
                    replay.complete(group.zn.zero.security.ReplayProtection.ReplayDecision.ACCEPTED);
                    channel.runPendingTasks();
                    assertTrue(remaining.join() < TimeUnit.MILLISECONDS.toNanos(70));
                    Thread.sleep(70);
                } else Thread.sleep(120);
                channel.runScheduledPendingTasks(); channel.runPendingTasks();
                assertFalse(channel.isActive());
                assertEquals(NetErrorCode.REQUEST_TIMEOUT, ((ZeroException) error.join()).errorCode());
                replay.complete(group.zn.zero.security.ReplayProtection.ReplayDecision.ACCEPTED);
                channel.runPendingTasks();
                assertEquals(completeBeforeExpiry ? 1 : 0, calls.get());
                assertFalse(work.isDone());
                work.complete(List.of(frame())); channel.runPendingTasks();
                assertEquals(-1, channel.runScheduledPendingTasks());
            } finally { work.complete(List.of()); channel.finishAndReleaseAll(); }
        }
    }

    private static EmbeddedChannel productionChannel(final group.zn.zero.net.lifecycle.ProductionNetworkPolicy policy,
            final ServerFrameHandler handler, final CompletableFuture<Throwable> error) {
        var config = group.zn.zero.net.lifecycle.ProductionNetworkConfig.defaults("deadline")
                .withAdmissionTimeouts(Duration.ofSeconds(2), Duration.ofSeconds(2)).withHeartbeatEnabled(false);
        var lifecycle = new group.zn.zero.net.lifecycle.ProductionNetworkLifecycle(config, policy, Runnable::run);
        return new EmbeddedChannel(new NettyFrameChannelHandler(handler, new ConnectionListener() {
            @Override public void onException(final IConnection connection, final Throwable failure) { error.complete(failure); }
        }, Runnable::run, lifecycle, options(), new ZeroBinaryFrameCodec(), new OutboundBudget(1024)));
    }

    private static void verifyActual(final boolean websocket) throws Exception {
        long previous = 0;
        for (int timeout : new int[]{200, 700}) {
            var work = new CompletableFuture<List<ProtocolFrame>>();
            var started = new CompletableFuture<Long>();
            var closed = new CompletableFuture<Long>();
            var error = new CompletableFuture<Throwable>();
            var calls = new AtomicInteger();
            var errors = new AtomicInteger();
            ServerFrameHandler handler = new ServerFrameHandler() {
                @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection, final ProtocolFrame value) {
                    throw new AssertionError("original deadline not propagated");
                }
                @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection,
                        final ProtocolFrame value, final RequestDeadline deadline) {
                    assertTrue(deadline.remainingNanos() <= TimeUnit.MILLISECONDS.toNanos(timeout));
                    calls.incrementAndGet(); started.complete(System.nanoTime()); return work;
                }
            };
            var listener = new ConnectionListener() {
                @Override public void onException(final IConnection connection, final Throwable failure) {
                    errors.incrementAndGet(); error.complete(failure);
                }
                @Override public void onClose(final IConnection connection) { closed.complete(System.nanoTime()); }
            };
            var options = (websocket ? ServerOptions.websocket("127.0.0.1", 0) : ServerOptions.tcp("127.0.0.1", 0))
                    .withIoThreads(1, 1).withFrameRequestTimeout(Duration.ofMillis(timeout));
            var codec = new ZeroBinaryFrameCodec();
            var server = websocket ? new NettyWebSocketServer(options, "/test", codec, handler, listener, Runnable::run)
                    : new NettyTcpServer(options, codec, handler, listener, Runnable::run);
            int port = -1;
            try (var client = HttpClient.newHttpClient()) {
                server.start();
                port = websocket ? ((NettyWebSocketServer) server).boundPort() : ((NettyTcpServer) server).boundPort();
                try (var socket = new Socket()) {
                    WebSocket ws = null;
                    if (websocket) {
                        ws = client.newWebSocketBuilder().buildAsync(URI.create("ws://127.0.0.1:" + port + "/test"),
                                new WebSocket.Listener() { }).get(3, TimeUnit.SECONDS);
                        ws.sendBinary(ByteBuffer.wrap(codec.encode(frame())), true).get(3, TimeUnit.SECONDS);
                    } else {
                        socket.connect(new InetSocketAddress("127.0.0.1", port), 1000);
                        var output = new DataOutputStream(socket.getOutputStream());
                        var encoded = codec.encode(frame()); output.writeInt(encoded.length); output.write(encoded); output.flush();
                    }
                    try {
                        long elapsed = TimeUnit.NANOSECONDS.toMillis(closed.get(3, TimeUnit.SECONDS) - started.get(3, TimeUnit.SECONDS));
                        assertTrue(elapsed >= timeout - 100 && elapsed < timeout + 1000, "actual close millis=" + elapsed);
                        if (previous > 0) assertTrue(elapsed - previous >= 300, "configuration must change real timing");
                        previous = elapsed;
                        assertEquals(NetErrorCode.REQUEST_TIMEOUT, ((ZeroException) error.get(1, TimeUnit.SECONDS)).errorCode());
                        assertFalse(work.isDone());
                        work.complete(List.of(frame()));
                        assertEquals(1, calls.get()); assertEquals(1, errors.get());
                        System.out.println("REQUEST_DEADLINE transport=" + (websocket ? "WS" : "TCP")
                                + " configured=" + timeout + " observed=" + elapsed + " handlerCalls=" + calls.get());
                    } finally { if (ws != null) ws.abort(); }
                }
            } finally { work.complete(List.of()); server.stop(); }
            assertTrue(port > 0);
            try (var rebound = new ServerSocket()) { rebound.bind(new InetSocketAddress("127.0.0.1", port)); }
        }
    }
}
