package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.net.http.HttpRequestHandler;
import group.zn.zero.net.http.HttpResponse;
import group.zn.zero.security.SecurityMetadataVerifier;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInboundHandlerAdapter;
import io.netty.channel.ChannelOutboundHandlerAdapter;
import io.netty.channel.ChannelPromise;
import io.netty.channel.embedded.EmbeddedChannel;
import io.netty.handler.codec.http.DefaultFullHttpRequest;
import io.netty.handler.codec.http.DefaultFullHttpResponse;
import io.netty.handler.codec.http.HttpMethod;
import io.netty.handler.codec.http.HttpResponseStatus;
import io.netty.handler.codec.http.HttpVersion;
import io.netty.util.ReferenceCountUtil;
import java.util.ArrayList;
import java.util.List;
import java.time.Duration;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;

/** HTTP 顺序、绝对期限和队列引用释放回归。 @author zn */
class NettyHttpRequestGuardTest {
    @Test void disconnectSignalsOnlyTheOutstandingResponse() {
        var finished = new CompletableFuture<Void>();
        var interrupted = new CompletableFuture<Void>();
        var held = new CompletableFuture<HttpResponse>();
        HttpRequestHandler.WithDisconnect handler = (request, disconnected) -> {
            if (request.uri().equals("/finished")) {
                disconnected.thenRun(() -> finished.complete(null));
                return CompletableFuture.completedStage(HttpResponse.text(200, "done"));
            }
            disconnected.thenRun(() -> interrupted.complete(null));
            return held;
        };
        var channel = new EmbeddedChannel(new NettyHttpServer.NettyHttpChannelHandler(
                handler, Runnable::run, SecurityMetadataVerifier.failClosed()));
        try {
            channel.writeInbound(request("/finished"));
            var reply = (DefaultFullHttpResponse) channel.readOutbound();
            assertEquals(HttpResponseStatus.OK, reply.status());
            reply.release();
            channel.writeInbound(request("/held"));
            assertFalse(interrupted.isDone());
            channel.close().syncUninterruptibly();
            assertTrue(interrupted.isDone());
            assertFalse(finished.isDone());
            assertFalse(held.isDone());
            held.complete(HttpResponse.text(200, "late"));
            assertFalse(channel.finish());
        } finally {
            channel.finishAndReleaseAll();
        }
    }

    @Test void configuredResponseDeadlineClosesAStalledBusinessRequest() {
        var guard = new NettyHttpRequestGuard(1024, Duration.ofMillis(20));
        var channel = new EmbeddedChannel(guard.inputDeadline(), guard, new ChannelInboundHandlerAdapter() {
            @Override public void channelRead(final ChannelHandlerContext context, final Object message) {
                ReferenceCountUtil.release(message);
            }
            @Override public void exceptionCaught(final ChannelHandlerContext context, final Throwable failure) { }
        });
        channel.writeInbound(request("/slow"));
        channel.advanceTimeBy(21, TimeUnit.MILLISECONDS);
        channel.runScheduledPendingTasks();
        assertFalse(channel.isActive());
        channel.finishAndReleaseAll();
    }

    @Test void pipelinedRequestsWaitForPreviousResponseAndCloseReleasesQueue() {
        var guard = new NettyHttpRequestGuard(1024);
        List<String> calls = new ArrayList<>();
        var application = new ChannelInboundHandlerAdapter() {
            @Override public void channelRead(final ChannelHandlerContext context, final Object message) {
                calls.add(((DefaultFullHttpRequest) message).uri());
                ReferenceCountUtil.release(message);
            }
        };
        var channel = new EmbeddedChannel(guard.inputDeadline(), guard, application);
        var first = request("/first");
        var second = request("/second");
        var third = request("/third");
        channel.writeInbound(first, second, third);
        assertEquals(List.of("/first"), calls);
        channel.writeOutbound(new DefaultFullHttpResponse(HttpVersion.HTTP_1_1, HttpResponseStatus.OK));
        channel.runPendingTasks();
        assertEquals(List.of("/first", "/second"), calls);
        channel.finishAndReleaseAll();
        assertEquals(0, third.refCnt());
    }

    @Test void incompleteRequestExpiresDespiteIncomingBytes() {
        var guard = new NettyHttpRequestGuard(1024);
        var channel = new EmbeddedChannel(guard.inputDeadline(), new ChannelInboundHandlerAdapter() {
            @Override public void channelRead(final ChannelHandlerContext context, final Object message) {
                ReferenceCountUtil.release(message);
            }
            @Override public void exceptionCaught(final ChannelHandlerContext context, final Throwable failure) { }
        });
        for (int second = 0; second < 31; second++) {
            channel.advanceTimeBy(1, TimeUnit.SECONDS);
            channel.writeInbound(io.netty.buffer.Unpooled.wrappedBuffer(new byte[] {1}));
            channel.runScheduledPendingTasks();
            if (!channel.isActive()) break;
        }
        assertFalse(channel.isActive());
        channel.finishAndReleaseAll();
    }

    /** 写完成与下次派发之间进入的请求也排在已有等待者之后。 */
    @Test void newArrivalCannotOvertakeAlreadyQueuedRequest() {
        var guard = new NettyHttpRequestGuard(1024);
        var calls = new ArrayList<String>();
        var channel = new EmbeddedChannel(new ChannelOutboundHandlerAdapter() {
            @Override public void write(final ChannelHandlerContext context, final Object message,
                    final ChannelPromise promise) {
                promise.addListener(done -> context.fireChannelRead(request("/new")));
                context.write(message, promise);
            }
        }, guard.inputDeadline(), guard, new ChannelInboundHandlerAdapter() {
            @Override public void channelRead(final ChannelHandlerContext context, final Object message) {
                calls.add(((DefaultFullHttpRequest) message).uri());
                ReferenceCountUtil.release(message);
            }
        });
        try {
            channel.writeInbound(request("/first"), request("/queued"));
            channel.writeOutbound(new DefaultFullHttpResponse(HttpVersion.HTTP_1_1, HttpResponseStatus.OK));
            channel.runPendingTasks();
            assertEquals(List.of("/first", "/queued"), calls);
        } finally { channel.finishAndReleaseAll(); }
    }

    @Test void drainDiscardsQueuedRequestsAndWaitsForTheDispatchedResponse() {
        var guard = new NettyHttpRequestGuard(1024);
        var delivered = new ArrayList<String>();
        var channel = new EmbeddedChannel(guard.inputDeadline(), guard, new ChannelInboundHandlerAdapter() {
            @Override public void channelRead(final ChannelHandlerContext context, final Object message) {
                delivered.add(((DefaultFullHttpRequest) message).uri());
                ReferenceCountUtil.release(message);
            }
        });
        try {
            var queued = request("/queued");
            channel.writeInbound(request("/active"), queued);
            var drain = guard.drain(channel);
            assertFalse(drain.isDone());
            assertEquals(0, queued.refCnt());
            var refused = request("/after");
            channel.writeInbound(refused);
            assertEquals(0, refused.refCnt());
            channel.writeOutbound(new DefaultFullHttpResponse(HttpVersion.HTTP_1_1, HttpResponseStatus.OK));
            assertTrue(drain.isDone());
            assertEquals(List.of("/active"), delivered);
        } finally {
            channel.finishAndReleaseAll();
        }
    }

    private static DefaultFullHttpRequest request(final String path) {
        return new DefaultFullHttpRequest(HttpVersion.HTTP_1_1, HttpMethod.GET, path);
    }
}
