package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.NetworkTransport;
import group.zn.zero.net.NetworkTuning;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ProtocolFrameCodec;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import io.netty.buffer.Unpooled;
import io.netty.channel.Channel;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelPromise;
import io.netty.channel.DefaultChannelPromise;
import io.netty.channel.EventLoop;
import io.netty.channel.embedded.EmbeddedChannel;
import io.netty.handler.codec.http.DefaultHttpHeaders;
import io.netty.handler.codec.http.websocketx.BinaryWebSocketFrame;
import io.netty.handler.codec.http.websocketx.WebSocketServerProtocolHandler;
import io.netty.util.concurrent.ImmediateEventExecutor;
import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.RejectedExecutionException;
import org.junit.jupiter.api.Test;

/** WS 准入发生在复制/编码/排队之前，预算由实际全部写和 flush 持有。 @author zn */
class WebSocketOutboundBudgetTest {
    /** 测试帧；输入和输出存储都计入保守预算。 */
    private static final ProtocolFrame FRAME = new ProtocolFrame(1, 1, 0, null, new byte[64]);

    @Test void stalledLoopReservesBeforeEncodingAndSharesGlobalBudgetAcrossConnections() {
        OutboundBudget global = new OutboundBudget(600);
        try (Fixture first = new Fixture(global, 600); Fixture second = new Fixture(global, 600)) {
            first.outside = true;
            second.outside = true;
            var a = first.connection.sendFrame(FRAME).toCompletableFuture();
            var b = second.connection.sendFrame(FRAME).toCompletableFuture();
            long reserved = global.used();
            assertTrue(reserved > 0 && reserved <= 600);
            assertFailed(first.connection.sendFrame(FRAME).toCompletableFuture(), NetErrorCode.OUTBOUND_OVERFLOW);
            assertEquals(1, first.queued.size());
            assertEquals(1, second.queued.size());
            assertEquals(0, first.encodes + second.encodes);
            assertTrue(a.cancel(false));
            assertEquals(reserved, global.used());
            first.runQueued();
            assertTrue(a.isCancelled());
            second.runQueued();
            b.join();
            assertEquals(0, global.used());
        }
    }

    @Test void localAndStaticLimitsRejectWithoutAllocatingOrScheduling() {
        try (Fixture fixture = new Fixture(new OutboundBudget(10000), 300)) {
            fixture.outside = true;
            var admitted = fixture.connection.sendFrame(FRAME).toCompletableFuture();
            assertFailed(fixture.connection.sendFrame(FRAME).toCompletableFuture(), NetErrorCode.OUTBOUND_OVERFLOW);
            assertFailed(fixture.connection.sendFrames(List.of(FRAME, FRAME)).toCompletableFuture(),
                    NetErrorCode.OUTBOUND_OVERFLOW);
            assertFailed(fixture.connection.sendFrames(java.util.Collections.nCopies(10, FRAME)).toCompletableFuture(),
                    NetErrorCode.OUTBOUND_OVERFLOW);
            assertEquals(1, fixture.queued.size());
            assertEquals(0, fixture.encodes);
            fixture.runQueued();
            admitted.join();
            fixture.assertReleased();
        }
    }

    @Test void earlyWriteFailureAndLaterSuccessMustFailOnlyAfterEveryWrite() {
        try (Fixture fixture = new Fixture()) {
            fixture.immediate = false;
            var result = fixture.connection.sendFrames(List.of(FRAME, FRAME)).toCompletableFuture();
            fixture.promises.getFirst().setFailure(new IllegalStateException("early failure"));
            assertFalse(result.isDone());
            assertTrue(fixture.global.used() > 0);
            fixture.promises.getLast().setSuccess();
            assertFailed(result, NetErrorCode.SEND_FAILED);
            fixture.assertReleased();
        }
    }

    @Test void partialWriteThrowKeepsEarlierAndLaterWritesOwnedUntilComplete() {
        try (Fixture fixture = new Fixture()) {
            fixture.immediate = false;
            fixture.throwWrite = 2;
            var result = fixture.connection.sendFrames(List.of(FRAME, FRAME, FRAME)).toCompletableFuture();
            assertEquals(2, fixture.promises.size());
            assertEquals(0, fixture.thrownMessage.refCnt());
            fixture.promises.getLast().setSuccess();
            assertFalse(result.isDone());
            assertTrue(fixture.global.used() > 0);
            fixture.promises.getFirst().setSuccess();
            assertFailed(result, NetErrorCode.SEND_FAILED);
            fixture.assertReleased();
        }
    }

    @Test void flushFailureWaitsForWritesAndCancelledCallerDoesNotReleasePermits() {
        try (Fixture fixture = new Fixture()) {
            fixture.immediate = false;
            fixture.flushFailure = true;
            var result = fixture.connection.sendFrames(List.of(FRAME, FRAME)).toCompletableFuture();
            assertEquals(1, fixture.closes);
            assertTrue(result.cancel(false));
            fixture.promises.getFirst().setSuccess();
            assertTrue(fixture.global.used() > 0);
            fixture.promises.getLast().setSuccess();
            assertTrue(result.isCancelled());
            fixture.assertReleased();
        }
        try (Fixture fixture = new Fixture()) {
            fixture.flushFailure = true;
            var result = fixture.connection.sendFrame(FRAME).toCompletableFuture();
            assertTrue(fixture.reservedAtFlush > 0);
            assertFailed(result, NetErrorCode.SEND_FAILED);
            fixture.assertReleased();
        }
    }

    @Test void scheduledBatchIsFrozenAndExecutorRejectionReturnsBudget() {
        try (Fixture fixture = new Fixture()) {
            fixture.outside = true;
            fixture.reject = true;
            assertFailed(fixture.connection.sendFrame(FRAME).toCompletableFuture(), NetErrorCode.SEND_FAILED);
            fixture.assertReleased();
            fixture.reject = false;
            var input = new ArrayList<>(List.of(FRAME, FRAME));
            var result = fixture.connection.sendFrames(input).toCompletableFuture();
            input.clear();
            fixture.runQueued();
            result.join();
            assertEquals(2, fixture.encodes);
            fixture.assertReleased();
        }
    }

    @Test void unknownCodecBoundUsesConfiguredMaximumAndRejectsDishonestCodec() {
        try (Fixture fixture = new Fixture()) {
            fixture.reportedBound = -1;
            fixture.immediate = false;
            var result = fixture.connection.sendFrame(FRAME).toCompletableFuture();
            assertEquals(128 + 64 + 1024, fixture.connection.pendingOutboundBytes());
            fixture.promises.getFirst().setSuccess();
            result.join();
            fixture.assertReleased();
        }
        try (Fixture fixture = new Fixture()) {
            fixture.reportedBound = 1;
            assertFailed(fixture.connection.sendFrame(FRAME).toCompletableFuture(), NetErrorCode.SEND_FAILED);
            assertEquals(0, fixture.writes);
            fixture.assertReleased();
        }
    }

    @Test void completedBusinessResponsesCannotQueueBeforeAdmissionAndErrorsQueueOnlyOnce() {
        try (Fixture fixture = new Fixture(new OutboundBudget(600), 600)) {
            var pending = new ArrayList<CompletableFuture<List<ProtocolFrame>>>();
            var handler = fixture.handler(pending, new ConnectionListener() {
                @Override public void onException(final IConnection connection, final Throwable cause) {
                    fixture.notifications++;
                }
            });
            for (int i = 0; i < 100; i++) fixture.receive(handler);
            fixture.outside = true;
            for (var response : pending) response.complete(List.of(FRAME));
            // 两个已准入写任务和最多一个失败关闭任务，无业务响应转发任务。
            assertEquals(3, fixture.queued.size());
            assertEquals(0, fixture.encodes);
            assertEquals(0, fixture.notifications);
            fixture.runQueued();
            assertEquals(2, fixture.writes);
            assertEquals(1, fixture.notifications);
            assertEquals(1, fixture.closes);
            assertEquals(0, fixture.global.used());
        }
    }

    @Test void rejectedFailureNotificationStillClosesAndObserverFailureIsPropagated() {
        try (Fixture fixture = new Fixture()) {
            var pending = new ArrayList<CompletableFuture<List<ProtocolFrame>>>();
            var handler = fixture.handler(pending, new ConnectionListener() {
                @Override public void onException(final IConnection connection, final Throwable cause) {
                    fixture.notifications++;
                    throw new IllegalStateException("observer failed");
                }
            });
            fixture.receive(handler);
            fixture.receive(handler);
            fixture.outside = true;
            fixture.reject = true;
            fixture.closeFailure = true;
            for (var response : pending) response.completeExceptionally(new IllegalStateException("business failed"));
            assertEquals(1, fixture.notifications);
            assertEquals(1, fixture.closes);
            assertEquals(2, fixture.forwardedFailures);
            assertEquals(0, fixture.queued.size());
            fixture.assertReleased();
        }
    }

    private static void assertFailed(final CompletableFuture<Void> result, final NetErrorCode code) {
        var failure = assertThrows(CompletionException.class, result::join);
        assertEquals(code, ((ZeroException) failure.getCause()).errorCode());
    }

    /** 真实 Netty promise + 可控 Channel/EventLoop，用于精确排列异步完成。 @author zn */
    private static final class Fixture implements AutoCloseable {
        /** 不启动线程的 promise 关联通道。 */
        private final EmbeddedChannel embedded = new EmbeddedChannel();
        /** 跨连接全局额度。 */
        private final OutboundBudget global;
        /** 完成中的写和待运行 IO 任务。 */
        private final List<ChannelPromise> promises = new ArrayList<>();
        private final List<Runnable> queued = new ArrayList<>();
        /** 被测传输和业务适配所需配置/上下文。 */
        private final NettyWebSocketConnection connection;
        private final ServerOptions options;
        private final ChannelHandlerContext context;
        private final ProtocolFrameCodec codec;
        /** 确定性故障/调度注入。 */
        private boolean immediate = true;
        private boolean outside;
        private boolean reject;
        private boolean flushFailure;
        private boolean closeFailure;
        private int throwWrite;
        private int writes;
        private int closes;
        private int encodes;
        private int notifications;
        private int forwardedFailures;
        private int reportedBound = -2;
        private long reservedAtFlush;
        private BinaryWebSocketFrame thrownMessage;

        private Fixture() { this(new OutboundBudget(10000), 10000); }

        private Fixture(final OutboundBudget global, final long local) {
            this.global = global;
            options = ServerOptions.websocket("localhost", 0).withMaxFrameLength(1024).withTuning(
                    new NetworkTuning(NetworkTransport.NIO, 128, 1024, 2048, local, global.maximum(), 0));
            var delegate = new ZeroBinaryFrameCodec();
            codec = new ProtocolFrameCodec() {
                @Override public int encodedLength(final ProtocolFrame frame) {
                    return reportedBound == -2 ? delegate.encodedLength(frame) : reportedBound;
                }
                @Override public byte[] encode(final ProtocolFrame frame) { encodes++; return delegate.encode(frame); }
                @Override public ProtocolFrame decode(final byte[] bytes) { return delegate.decode(bytes); }
            };
            EventLoop loop = (EventLoop) Proxy.newProxyInstance(EventLoop.class.getClassLoader(),
                    new Class<?>[]{EventLoop.class}, (proxy, method, arguments) -> switch (method.getName()) {
                        case "inEventLoop" -> !outside;
                        case "schedule" -> method.invoke(embedded.eventLoop(), arguments);
                        case "execute" -> {
                            if (reject) throw new RejectedExecutionException("test rejection");
                            queued.add((Runnable) arguments[0]);
                            yield null;
                        }
                        default -> throw new UnsupportedOperationException(method.getName());
                    });
            Channel channel = (Channel) Proxy.newProxyInstance(Channel.class.getClassLoader(),
                    new Class<?>[]{Channel.class}, (proxy, method, arguments) -> switch (method.getName()) {
                        case "isActive", "isWritable" -> true;
                        case "id" -> embedded.id();
                        case "attr" -> embedded.attr((io.netty.util.AttributeKey<?>) arguments[0]);
                        case "eventLoop" -> loop;
                        case "write" -> write((BinaryWebSocketFrame) arguments[0]);
                        case "flush" -> {
                            reservedAtFlush = global.used();
                            if (flushFailure) throw new IllegalStateException("flush failed");
                            yield proxy;
                        }
                        case "close" -> closeFuture();
                        default -> throw new UnsupportedOperationException(method.getName());
                    });
            context = (ChannelHandlerContext) Proxy.newProxyInstance(ChannelHandlerContext.class.getClassLoader(),
                    new Class<?>[]{ChannelHandlerContext.class}, (proxy, method, arguments) -> switch (method.getName()) {
                        case "channel" -> channel;
                        case "pipeline" -> embedded.pipeline();
                        case "executor" -> loop;
                        case "close" -> closeFuture();
                        case "fireExceptionCaught" -> { forwardedFailures++; yield proxy; }
                        case "fireUserEventTriggered" -> proxy;
                        default -> throw new UnsupportedOperationException(method.getName());
                    });
            connection = new NettyWebSocketConnection("test", channel, codec, options, global);
        }

        private ChannelPromise closeFuture() {
            closes++;
            ChannelPromise promise = new DefaultChannelPromise(embedded, ImmediateEventExecutor.INSTANCE);
            if (closeFailure) promise.setFailure(new IllegalStateException("close failed"));
            else promise.setSuccess();
            return promise;
        }

        private ChannelPromise write(final BinaryWebSocketFrame message) {
            if (++writes == throwWrite) {
                thrownMessage = message;
                throw new IllegalStateException("write threw");
            }
            ChannelPromise promise = new DefaultChannelPromise(embedded, ImmediateEventExecutor.INSTANCE);
            promise.addListener(ignored -> message.release());
            promises.add(promise);
            if (immediate) promise.setSuccess();
            return promise;
        }

        private NettyWebSocketServer.WebSocketFrameHandler handler(
                final List<CompletableFuture<List<ProtocolFrame>>> pending, final ConnectionListener listener) {
            var handler = new NettyWebSocketServer.WebSocketFrameHandler(codec, (current, frame) -> {
                var result = new CompletableFuture<List<ProtocolFrame>>();
                pending.add(result);
                return result;
            }, listener, Runnable::run, options, global);
            handler.userEventTriggered(context, new WebSocketServerProtocolHandler.HandshakeComplete(
                    "/game", new DefaultHttpHeaders(), null));
            return handler;
        }

        private void receive(final NettyWebSocketServer.WebSocketFrameHandler handler) {
            var message = new BinaryWebSocketFrame(Unpooled.wrappedBuffer(new ZeroBinaryFrameCodec().encode(FRAME)));
            try { handler.channelRead0(context, message); }
            finally { message.release(); }
        }

        private void runQueued() {
            outside = false;
            for (Runnable task : List.copyOf(queued)) task.run();
            queued.clear();
        }

        private void assertReleased() {
            assertEquals(0, global.used());
            assertEquals(0, connection.pendingOutboundBytes());
        }

        @Override public void close() { embedded.finishAndReleaseAll(); }
    }
}
