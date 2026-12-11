package group.zn.zero.rpc.local;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.spi.RpcHandler;
import java.time.Instant;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;

/**
 * 本地 RPC 传输测试。
 *
 * @author zn
 */
class InMemoryRpcTransportTest {

    /**
     * 验证 request / oneway 均可按本地路由工作。
     */
    @Test
    void transportShouldHandleRequestAndOneway() {
        InMemoryRpcTransport transport = new InMemoryRpcTransport();
        transport.register("demo", "echo", sync(request -> new RpcResponse(
                request.correlationId(),
                request.traceId(),
                SystemErrorCode.OK,
                request.payload())));

        RpcRequest request = new RpcRequest(
                "corr-1",
                "demo-topic",
                "demo",
                "echo",
                "trace-1",
                Instant.now().plusSeconds(60),
                RpcMode.REQUEST_RESPONSE,
                "ping".getBytes());

        RpcResponse response = transport.request(request).toCompletableFuture().join();
        transport.oneway(new RpcRequest(
                "corr-2",
                "demo-topic",
                "demo",
                "echo",
                "trace-2",
                Instant.now().plusSeconds(60),
                RpcMode.ONEWAY,
                "pong".getBytes())).toCompletableFuture().join();

        assertEquals("ping", new String(response.payload(), StandardCharsets.UTF_8));
    }

    /**
     * 验证过期请求会被拒绝。
     */
    @Test
    void transportShouldRejectExpiredRequest() {
        InMemoryRpcTransport transport = new InMemoryRpcTransport();

        ZeroException exception = assertThrows(ZeroException.class, () -> transport.request(new RpcRequest(
                "corr-expired",
                "demo-topic",
                "demo",
                "echo",
                "trace-expired",
                Instant.now().minusSeconds(1),
                RpcMode.REQUEST_RESPONSE,
                "ping".getBytes())));

        assertEquals(RpcErrorCode.REQUEST_TIMEOUT, exception.errorCode());
    }

    /**
     * 验证传输不可用时会快速失败。
     */
    @Test
    void transportShouldFailWhenUnavailable() {
        InMemoryRpcTransport transport = new InMemoryRpcTransport();
        transport.available(false);

        ZeroException exception = assertThrows(ZeroException.class, () -> transport.request(new RpcRequest(
                "corr-off",
                "demo-topic",
                "demo",
                "echo",
                "trace-off",
                Instant.now().plusSeconds(60),
                RpcMode.REQUEST_RESPONSE,
                "ping".getBytes())));

        assertEquals(RpcErrorCode.TRANSPORT_UNAVAILABLE, exception.errorCode());
    }

    private RpcHandler sync(final java.util.function.Function<RpcRequest, RpcResponse> handler) {
        return RpcHandler.sync(handler);
    }

    /** 观察期限结束不会取消真实业务，迟到响应也不能改写结果。 */
    @Test void stalledAsyncHandlerExpiresForBothCallModes() throws Exception {
        try (var transport = new InMemoryRpcTransport()) {
            for (RpcMode mode : RpcMode.values()) {
                var actual = new CompletableFuture<RpcResponse>();
                transport.register("demo", "echo", ignored -> actual);
                var request = new RpcRequest("id", "reply", "demo", "echo", "trace",
                        Instant.now().plusMillis(200), mode, new byte[0]);
                var observed = mode == RpcMode.ONEWAY ? transport.oneway(request) : transport.request(request);
                var failure = assertThrows(ExecutionException.class, () -> observed.toCompletableFuture().get(3, TimeUnit.SECONDS));
                assertEquals(RpcErrorCode.REQUEST_TIMEOUT, ((ZeroException) failure.getCause()).errorCode());
                assertFalse(actual.isDone());
                actual.complete(new RpcResponse("id", "trace", SystemErrorCode.OK, new byte[0]));
            }
        }
    }

    /** 模式不匹配时不得进入业务。 */
    @Test void mismatchingModesAreRejectedBeforeDispatch() {
        try (var transport = new InMemoryRpcTransport()) {
            for (RpcMode mode : RpcMode.values()) {
                var request = new RpcRequest("id", "reply", "demo", "echo", "trace",
                        Instant.now().plusSeconds(5), mode, new byte[0]);
                var failure = assertThrows(ZeroException.class, () -> {
                    if (mode == RpcMode.ONEWAY) transport.request(request);
                    else transport.oneway(request);
                });
                assertEquals(RpcErrorCode.INVALID_REQUEST, failure.errorCode());
            }
        }
    }
}
