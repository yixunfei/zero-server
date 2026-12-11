package group.zn.zero.net.netty;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.RequestDeadline;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInboundHandlerAdapter;
import io.netty.channel.embedded.EmbeddedChannel;
import io.netty.util.concurrent.EventExecutor;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 只替换EventLoop拒绝窗口，实际handler/owner仍运行；不冒充真实网络负载。 @author zn */
class NettyLateCompletionTest {
    @Test void terminatedRealTcpEventLoopDoesNotLoseLateBusinessResponsibility() throws Exception {
        for (boolean ordered : List.of(false, true)) {
            var actual = new CompletableFuture<List<ProtocolFrame>>();
            var started = new CompletableFuture<IConnection>();
            var error = new CompletableFuture<Throwable>();
            var configured = ServerOptions.tcp("127.0.0.1", 0).withIoThreads(1, 1);
            var codec = new ZeroBinaryFrameCodec();
            var server = new NettyTcpServer(configured.withTuning(configured.tuning().withTcpFrameOrderPreserved(ordered)),
                    codec, (connection, frame) -> { started.complete(connection); return actual; }, new ConnectionListener() {
                        @Override public void onException(final IConnection connection, final Throwable failure) { error.complete(failure); }
                    }, Runnable::run);
            int port = -1;
            try (var socket = new java.net.Socket()) {
                server.start(); port = server.boundPort();
                socket.connect(new java.net.InetSocketAddress("127.0.0.1", port), 1000);
                var frame = new ProtocolFrame(1, 1, 0, new byte[]{1}, new byte[]{2});
                var output = new java.io.DataOutputStream(socket.getOutputStream());
                var bytes = codec.encode(frame); output.writeInt(bytes.length); output.write(bytes); output.flush();
                var connection = started.get(3, java.util.concurrent.TimeUnit.SECONDS);
                var field = NettyConnection.class.getDeclaredField("channel"); field.setAccessible(true);
                var channel = (io.netty.channel.Channel) field.get(connection);
                var handler = channel.pipeline().get(NettyFrameChannelHandler.class);
                var ownerField = NettyFrameChannelHandler.class.getDeclaredField("requests"); ownerField.setAccessible(true);
                var owner = (NettyInboundRequests) ownerField.get(handler);
                server.stop(); server.termination().toCompletableFuture().get(3, java.util.concurrent.TimeUnit.SECONDS);
                assertTrue(channel.eventLoop().terminationFuture().await(3, java.util.concurrent.TimeUnit.SECONDS));
                assertEquals(130, owner.pendingBytes()); assertFalse(actual.isDone());
                actual.complete(List.of(frame));
                assertEquals(0, owner.pendingBytes());
                assertEquals(NetErrorCode.SEND_FAILED, ((ZeroException) error.get(1, java.util.concurrent.TimeUnit.SECONDS)).errorCode());
                try (var rebound = new java.net.ServerSocket()) {
                    rebound.bind(new java.net.InetSocketAddress("127.0.0.1", port));
                }
                System.out.println("REAL_LATE_TCP ordered=" + ordered + " ownerBytes=0 eventLoopTerminated=true portReleased=true");
            } finally { actual.complete(List.of()); server.stop(); }
        }
    }

    @Test void closedProductionAuthAndReplayDoNotRescheduleOnTerminatedEventLoop() {
        for (boolean replayPhase : List.of(false, true)) {
            var now = java.time.Instant.now();
            var identity = new group.zn.zero.security.SecurityContext("subject", now, now.plusSeconds(60),
                    "tcp", "peer", "trusted", "trace", "session", java.util.Set.of("network.request"), java.util.Map.of());
            var auth = new CompletableFuture<group.zn.zero.security.AuthenticationProvider.AuthenticationResult>();
            var replay = new CompletableFuture<group.zn.zero.security.ReplayProtection.ReplayDecision>();
            var chain = new group.zn.zero.security.SecurityChain(request -> auth, request -> replay, null, false);
            var policy = new group.zn.zero.net.lifecycle.SecurityNetworkPolicy(
                    (connection, frame) -> group.zn.zero.net.lifecycle.NetworkAdmissionDecision.allow(), chain);
            var lifecycle = new group.zn.zero.net.lifecycle.ProductionNetworkLifecycle(
                    group.zn.zero.net.lifecycle.ProductionNetworkConfig.defaults("late-completion").withHeartbeatEnabled(false), policy, Runnable::run);
            var bridge = new ChannelInboundHandlerAdapter();
            var channel = new EmbeddedChannel(bridge);
            var rejected = new AtomicBoolean();
            var attempts = new AtomicInteger();
            var ready = new AtomicInteger();
            var owner = new NettyInboundRequests(ServerOptions.tcp("localhost", 0));
            var session = new NettyProductionLifecycleSession(context(channel.pipeline().context(bridge), rejected, attempts),
                    new NettyConnection("test", channel), lifecycle, owner,
                    (frame, request) -> { ready.incrementAndGet(); request.complete(); }, () -> { }, failure -> { });
            try {
                session.start();
                var frame = new ProtocolFrame(1, 1, 0, new byte[]{1}, new byte[]{2});
                session.onFrame(frame, RequestDeadline.after(java.time.Duration.ofSeconds(1)));
                if (replayPhase) { auth.complete(group.zn.zero.security.AuthenticationProvider.AuthenticationResult.accepted(identity)); channel.runPendingTasks(); }
                session.onFrame(frame, RequestDeadline.after(java.time.Duration.ofSeconds(1))); channel.runPendingTasks();
                assertEquals(130, owner.pendingBytes());
                session.onChannelInactive(); owner.close(); channel.close(); rejected.set(true);
                assertEquals(replayPhase ? 130 : 0, owner.pendingBytes());
                auth.complete(group.zn.zero.security.AuthenticationProvider.AuthenticationResult.accepted(identity));
                replay.complete(group.zn.zero.security.ReplayProtection.ReplayDecision.ACCEPTED);
                assertEquals(0, owner.pendingBytes()); assertEquals(0, attempts.get()); assertEquals(0, ready.get());
            } finally { rejected.set(false); session.onChannelInactive(); owner.close(); channel.finishAndReleaseAll(); }
        }
    }

    @Test void lateBusinessCompletionReleasesActualOwnerAndReportsFailureWithoutEventLoop() throws Exception {
        for (boolean ordered : List.of(false, true)) {
            for (boolean businessFailure : List.of(false, true)) {
                verifyLateCompletion(ordered, businessFailure);
            }
        }
    }

    private static void verifyLateCompletion(final boolean ordered, final boolean businessFailure) throws Exception {
        var bridge = new ChannelInboundHandlerAdapter();
        var channel = new EmbeddedChannel(bridge);
        var rejected = new AtomicBoolean();
        var actual = new CompletableFuture<List<ProtocolFrame>>();
        var errors = new ArrayList<Throwable>();
        var options = ServerOptions.tcp("localhost", 0);
        var handler = new NettyFrameChannelHandler((connection, frame) -> actual, new ConnectionListener() {
            @Override public void onException(final IConnection connection, final Throwable cause) { errors.add(cause); }
        }, Runnable::run, null, options.withTuning(options.tuning().withTcpFrameOrderPreserved(ordered)),
                new ZeroBinaryFrameCodec(), new OutboundBudget(1024));
        var context = context(channel.pipeline().context(bridge), rejected);
        // 仅测试读取实际owner，不为验收增加公开可写API。
        var field = NettyFrameChannelHandler.class.getDeclaredField("requests");
        field.setAccessible(true);
        var owner = (NettyInboundRequests) field.get(handler);
        try {
            handler.channelActive(context);
            var frame = new ProtocolFrame(1, 1, 0, new byte[]{1}, new byte[]{2});
            handler.channelRead(context, frame);
            assertEquals(130, owner.pendingBytes());
            handler.channelInactive(context);
            channel.close();
            assertFalse(actual.isDone());
            assertEquals(130, owner.pendingBytes());
            rejected.set(true);
            var failure = ZeroException.of(NetErrorCode.HANDLER_FAILED, "controlled business failure", null);
            if (businessFailure) actual.completeExceptionally(failure);
            else actual.complete(List.of(frame));
            assertEquals(0, owner.pendingBytes(), "actual completion must release owner even if EventLoop rejects");
            assertEquals(1, errors.size(), "late failure must remain observable exactly once");
            if (businessFailure) assertTrue(errors.getFirst() == failure || errors.getFirst().getCause() == failure);
            assertEquals(-1, channel.runScheduledPendingTasks());
        } finally { rejected.set(false); actual.complete(List.of()); channel.finishAndReleaseAll(); }
    }

    private static ChannelHandlerContext context(final ChannelHandlerContext delegate, final AtomicBoolean rejected) {
        return context(delegate, rejected, new AtomicInteger());
    }

    private static ChannelHandlerContext context(final ChannelHandlerContext delegate, final AtomicBoolean rejected,
            final AtomicInteger rejectedAttempts) {
        EventExecutor executor = (EventExecutor) Proxy.newProxyInstance(EventExecutor.class.getClassLoader(),
                new Class<?>[]{EventExecutor.class}, (proxy, method, args) -> {
                    if (rejected.get() && method.getName().equals("inEventLoop")) return false;
                    if (rejected.get() && method.getName().equals("execute")) {
                        rejectedAttempts.incrementAndGet(); throw new RejectedExecutionException("controlled terminated EventLoop");
                    }
                    try { return method.invoke(delegate.executor(), args); }
                    catch (InvocationTargetException failure) { throw failure.getCause(); }
                });
        return (ChannelHandlerContext) Proxy.newProxyInstance(ChannelHandlerContext.class.getClassLoader(),
                new Class<?>[]{ChannelHandlerContext.class}, (proxy, method, args) -> {
                    if (method.getName().equals("executor")) return executor;
                    try { return method.invoke(delegate, args); }
                    catch (InvocationTargetException failure) { throw failure.getCause(); }
                });
    }
}
