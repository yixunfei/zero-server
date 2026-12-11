package group.zn.zero.rpc.query;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.client.RpcClientFactory;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.local.InMemoryRpcTransport;
import group.zn.zero.rpc.server.RpcServiceBinder;
import group.zn.zero.rpc.spi.RpcHandler;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityContextBridge;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/** 查询契约、身份门和资源额度的确定性边界测试；不替代 broker 验收。 @author zn */
class QueryBoundaryTest {
    /** 严格处理完整 Unicode、超限、非法字节和尾随数据。 */
    @Test void strictTextAndPayload() {
        var codec = QueryCodecs.create().require(EchoRequest.class);
        for (String text : new String[]{"", "中文😀", "a".repeat(4096)}) {
            assertEquals(text, codec.decode(codec.encode(new EchoRequest(text))).text());
        }
        assertThrows(RuntimeException.class, () -> new EchoRequest(null));
        assertThrows(RuntimeException.class, () -> new EchoRequest("\uD800"));
        assertThrows(RuntimeException.class, () -> new EchoRequest("中".repeat(1366)));
        assertThrows(RuntimeException.class, () -> codec.decode(new byte[]{1, (byte) 0xff}));
        assertThrows(RuntimeException.class, () -> codec.decode(new byte[]{0, 1}));
        assertThrows(RuntimeException.class, () -> codec.decode(new byte[]{4, 1}));
    }

    /** common 代理与绑定使用真实 codec；重复读取允许独立执行。 */
    @Test void commonInterfaceRoundTripAndNullRejection() {
        var transport = new InMemoryRpcTransport();
        var registry = QueryCodecs.create();
        try (var binding = new RpcServiceBinder(transport, registry).bind(QueryService.class,
                request -> CompletableFuture.completedFuture(RpcResult.success(new EchoResponse(request.text()))))) {
            QueryService client = new RpcClientFactory(transport, registry).create(QueryService.class);
            for (int i = 0; i < 2; i++) {
                assertEquals("中文😀", client.echo(new EchoRequest("中文😀")).toCompletableFuture().join().orThrow().text());
            }
            assertFalse(client.echo(null).toCompletableFuture().join().success());
            assertTrue(binding.bound());
        }
    }

    /** 缺失身份、权限、主体或非法 reply 均不能执行 delegate。 */
    @Test void exactIdentityAndReplyAuthorization() {
        QueryGuard guard = new QueryGuard("zero.rpc.query.test", "caller");
        AtomicInteger calls = new AtomicInteger();
        RpcHandler handler = guard.protect(request -> {
            calls.incrementAndGet();
            return CompletableFuture.completedFuture(success(request));
        });
        assertEquals(RpcErrorCode.INVALID_REQUEST, handler.handle(request()).toCompletableFuture().join().errorCode());
        for (SecurityContext context : new SecurityContext[]{context("other", Set.of(QueryGuard.PERMISSION)),
                context("caller", Set.of("other"))}) {
            assertEquals(RpcErrorCode.INVALID_REQUEST, SecurityContextBridge.with(context,
                    () -> handler.handle(request())).toCompletableFuture().join().errorCode());
        }
        RpcRequest source = request();
        RpcRequest wrongReply = new RpcRequest(source.correlationId(), "other.topic", source.serviceName(),
                source.methodName(), source.traceId(), source.timeoutAt(), source.mode(), new byte[0]);
        assertEquals(RpcErrorCode.INVALID_REQUEST, authorized(() -> handler.handle(wrongReply))
                .toCompletableFuture().join().errorCode());
        assertEquals(0, calls.get());
        assertEquals(SystemErrorCode.OK, authorized(() -> handler.handle(source)).toCompletableFuture().join().errorCode());
        assertEquals(1, calls.get());
    }

    /** 额度满时拒绝；完成/失败释放，排空后不能重新进入。 */
    @Test void inflightCapacityFailureReleaseAndDrain() {
        QueryGuard guard = new QueryGuard("zero.rpc.query.test", "caller");
        var pending = new ArrayList<CompletableFuture<RpcResponse>>();
        RpcHandler handler = guard.protect(request -> {
            var result = new CompletableFuture<RpcResponse>();
            pending.add(result);
            return result;
        });
        for (int i = 0; i < 64; i++) authorized(() -> handler.handle(request()));
        assertEquals(RpcErrorCode.TRANSPORT_UNAVAILABLE, authorized(() -> handler.handle(request()))
                .toCompletableFuture().join().errorCode());
        pending.getFirst().completeExceptionally(new IllegalStateException("fixture"));
        authorized(() -> handler.handle(request()));
        assertEquals(65, pending.size());
        guard.stop();
        pending.forEach(future -> future.complete(success(request())));
        assertEquals(RpcErrorCode.TRANSPORT_UNAVAILABLE, authorized(() -> handler.handle(request()))
                .toCompletableFuture().join().errorCode());
    }

    /** 同步 handler 抛错也回收配额，不能累积到永久拒绝。 */
    @Test void synchronousFailureReleasesAdmission() {
        QueryGuard guard = new QueryGuard("zero.rpc.query.test", "caller");
        RpcHandler handler = guard.protect(request -> { throw QueryText.invalid(); });
        for (int i = 0; i < 70; i++) {
            assertThrows(RuntimeException.class, () -> authorized(() -> handler.handle(request())));
        }
    }

    /** 观察 future 取消不能跳过真实完成回调，也不能提前释放容量或排空。 */
    @Test void cancellationDoesNotLeakOrReleaseRealWork() {
        QueryGuard guard = new QueryGuard("zero.rpc.query.test", "caller");
        var real = new CompletableFuture<RpcResponse>();
        RpcHandler handler = guard.protect(request -> real);
        for (int i = 0; i < 64; i++) {
            assertTrue(authorized(() -> handler.handle(request())).toCompletableFuture().cancel(true));
        }
        assertEquals(64, guard.inFlight());
        assertFalse(real.isCancelled());
        assertEquals(RpcErrorCode.TRANSPORT_UNAVAILABLE, authorized(() -> handler.handle(request()))
                .toCompletableFuture().join().errorCode());
        guard.stop();
        var observer = guard.drained().toCompletableFuture();
        assertTrue(observer.cancel(true));
        assertFalse(guard.drained().toCompletableFuture().isDone());
        real.complete(success(request()));
        assertEquals(0, guard.inFlight());
        assertTrue(guard.drained().toCompletableFuture().isDone());
        guard.stop();
    }

    /** 空阶段或空响应明确失败且不遗留容量；无在途关闭立即排空。 */
    @Test void invalidAsyncResultReleasesAndEmptyDrainCompletes() {
        QueryGuard guard = new QueryGuard("zero.rpc.query.test", "caller");
        RpcHandler noStage = guard.protect(request -> null);
        assertThrows(NullPointerException.class, () -> authorized(() -> noStage.handle(request())));
        RpcHandler noResponse = guard.protect(request -> CompletableFuture.completedFuture(null));
        assertThrows(java.util.concurrent.CompletionException.class,
                () -> authorized(() -> noResponse.handle(request())).toCompletableFuture().join());
        assertEquals(0, guard.inFlight());
        guard.stop();
        assertTrue(guard.drained().toCompletableFuture().isDone());
    }

    private <T> T authorized(final java.util.function.Supplier<T> call) {
        return SecurityContextBridge.with(context("caller", Set.of(QueryGuard.PERMISSION)), call);
    }

    /** 改变预算后第三个实际业务即拒绝；取消观察不提前归还两个真实名额。 */
    @Test void configuredCapacityControlsActualAdmission() {
        var guard = new QueryGuard("zero.rpc.query.test", "caller", 2);
        var actual = new CompletableFuture<RpcResponse>();
        var handler = guard.protect(request -> actual);
        var first = authorized(() -> handler.handle(request())).toCompletableFuture();
        authorized(() -> handler.handle(request()));
        first.cancel(false);
        assertEquals(2, guard.inFlight());
        assertEquals(RpcErrorCode.TRANSPORT_UNAVAILABLE, authorized(() -> handler.handle(request())).toCompletableFuture().join().errorCode());
        actual.complete(success(request()));
        assertEquals(0, guard.inFlight());
        guard.stop();
        assertTrue(guard.drained().toCompletableFuture().isDone());
    }
    private SecurityContext context(final String subject, final Set<String> permissions) {
        return new SecurityContext(subject, Instant.now(), Instant.now().plusSeconds(60), "kafka", "peer", "trusted",
                "trace", "correlation", permissions, Map.of());
    }
    private RpcRequest request() {
        return new RpcRequest("correlation", "zero.rpc.query.test.reply.caller." + "a".repeat(32),
                "prototype.query:v1", "1", "trace", Instant.now().plusSeconds(3), RpcMode.REQUEST_RESPONSE, new byte[0]);
    }
    private RpcResponse success(final RpcRequest request) {
        return new RpcResponse(request.correlationId(), request.traceId(), SystemErrorCode.OK, "ok", new byte[0]);
    }
}
