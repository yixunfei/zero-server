package group.zn.zero.rpc.kafka;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.observer.RpcTransportEvent;
import group.zn.zero.rpc.observer.RpcTransportEventType;
import java.time.Duration;
import java.time.Instant;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.function.BooleanSupplier;
import org.junit.jupiter.api.Test;

/**
 * Kafka RPC pending 请求表测试。
 *
 * @author zn
 */
class KafkaRpcPendingRequestsTest {
    /** 测试拥有计时器，Adapter 仅拥有任务。 */
    @org.junit.jupiter.api.extension.RegisterExtension
    private final KafkaTestTimer timer = new KafkaTestTimer();

    /** 旧请求的迟到响应不应占用另一条调用链复用的关联 ID。 */
    @Test void responseMustMatchTheNewTraceAfterCorrelationIdReuse() {
        try (var pending = new KafkaRpcPendingRequests(1, timer.executor())) {
            var previous = new RpcRequest("same", "reply", "service", "method", "previous",
                    Instant.now().plusSeconds(30), RpcMode.REQUEST_RESPONSE, new byte[0]);
            pending.register(previous).cancel(false);
            var current = pending.register(request("same", 30_000));

            assertFalse(pending.complete(new RpcResponse("same", "previous", SystemErrorCode.OK, new byte[0])));
            assertFalse(current.isDone());
            assertEquals(1, pending.size());
            assertTrue(pending.complete(response("same")));
            assertEquals("trace", current.join().traceId());
            assertEquals(1, pending.completedCount());
        }
    }

    /** 时间轮尚未扫描时，回包路径也要遵守原截止时间，且只结算一次。 */
    @Test void lateResponseCannotWinBeforeTheNextWheelTick() {
        var events = new CopyOnWriteArrayList<RpcTransportEvent>();
        try (var pending = new KafkaRpcPendingRequests(1, Duration.ofHours(1), 8, events::add, "kafka", timer.executor())) {
            var request = request("late", 100);
            var future = pending.register(request);
            assertFalse(future.isDone());
            waitUntil(() -> !request.timeoutAt().isAfter(Instant.now()));

            assertFalse(pending.complete(response("late")));
            assertTrue(future.isCompletedExceptionally());
            var failure = assertThrows(CompletionException.class, future::join);
            assertEquals(RpcErrorCode.REQUEST_TIMEOUT, assertInstanceOf(ZeroException.class, failure.getCause()).errorCode());
            assertEquals(RpcTransportEventType.PENDING_TIMED_OUT, events.getLast().type());
            assertEquals(1, pending.timeoutCount());
            assertEquals(0, pending.completedCount());
            assertFalse(pending.register(request("next", 30_000)).isDone());
        }
    }

    /** 线格式使用 epoch 毫秒，超出范围的截止时间不能占住唯一的许可。 */
    @Test void unrepresentableDeadlineCannotLeakPermit() {
        try (var pending = new KafkaRpcPendingRequests(1, timer.executor())) {
            var future = pending.register(request("overflow", Long.MAX_VALUE));
            assertTrue(future.isCompletedExceptionally());
            var failure = assertThrows(CompletionException.class, future::join);
            assertEquals(RpcErrorCode.INVALID_REQUEST, assertInstanceOf(ZeroException.class, failure.getCause()).errorCode());
            assertEquals(0, pending.size());
            assertFalse(pending.register(request("next", 30_000)).isDone());
        }
    }

    /** 取消立即释放容量，迟到发送失败不能删除复用 ID 的新登记。 */
    @Test void cancellationAndSendFailureAreRegistrationScoped() {
        try (KafkaRpcPendingRequests pending = new KafkaRpcPendingRequests(1, Duration.ofMillis(5), 8, timer.executor())) {
            var old = pending.register(request("same", 30_000));
            old.cancel(false);
            assertEquals(0, pending.size());
            var current = pending.register(request("same", 30_000));
            assertFalse(current.isDone());
            assertFalse(pending.fail("same", old, RpcErrorCode.TRANSPORT_UNAVAILABLE, "old send failed", null));
            assertFalse(current.isDone());
            assertTrue(pending.complete(response("same")));
            current.join();
        }
    }

    /**
     * 验证时间轮超时会失败 pending 请求并释放容量。
     */
    @Test
    void timeWheelShouldTimeoutPendingRequestAndReleaseCapacity() {
        try (KafkaRpcPendingRequests pending = new KafkaRpcPendingRequests(1, Duration.ofMillis(5), 8, timer.executor())) {
            CompletableFuture<RpcResponse> first = pending.register(request("corr-timeout", 30));

            waitUntil(first::isDone);

            CompletionException exception = assertThrows(CompletionException.class, first::join);
            ZeroException cause = assertInstanceOf(ZeroException.class, exception.getCause());
            assertEquals(RpcErrorCode.REQUEST_TIMEOUT.code(), cause.errorCode().code());
            assertEquals(0, pending.size());

            CompletableFuture<RpcResponse> second = pending.register(request("corr-after-timeout", 200));
            assertFalse(second.isDone());
            assertTrue(pending.complete(response("corr-after-timeout")));
            assertEquals(SystemErrorCode.OK.code(), second.join().errorCode().code());
        }
    }

    /**
     * 验证 pending 超时观测事件保留 traceId 和路由信息，便于生产排障。
     */
    @Test
    void pendingTimeoutEventShouldKeepTraceAndRoute() {
        CopyOnWriteArrayList<RpcTransportEvent> events = new CopyOnWriteArrayList<>();
        try (KafkaRpcPendingRequests pending = new KafkaRpcPendingRequests(
                1,
                Duration.ofMillis(5),
                8,
                events::add,
                "kafka", timer.executor())) {
            CompletableFuture<RpcResponse> first = pending.register(request("corr-observed-timeout", 30));

            waitUntil(first::isDone);

            CompletionException exception = assertThrows(CompletionException.class, first::join);
            ZeroException cause = assertInstanceOf(ZeroException.class, exception.getCause());
            assertEquals(RpcErrorCode.REQUEST_TIMEOUT.code(), cause.errorCode().code());
        }

        RpcTransportEvent timeout = events.stream()
                .filter(event -> event.type() == RpcTransportEventType.PENDING_TIMED_OUT)
                .findFirst()
                .orElseThrow();
        assertEquals("corr-observed-timeout", timeout.correlationId());
        assertEquals("trace", timeout.traceId());
        assertEquals("service", timeout.serviceName());
        assertEquals("method", timeout.methodName());
    }

    /**
     * 验证请求在超时前完成后，旧时间轮任务不会误伤已完成 future。
     */
    @Test
    void completionBeforeTimeoutShouldIgnoreStaleWheelTask() {
        try (KafkaRpcPendingRequests pending = new KafkaRpcPendingRequests(1, Duration.ofMillis(5), 8, timer.executor())) {
            CompletableFuture<RpcResponse> first = pending.register(request("corr-complete", 40));

            assertTrue(pending.complete(response("corr-complete")));
            assertEquals(SystemErrorCode.OK.code(), first.join().errorCode().code());
            assertEquals(0, pending.size());

            sleep(90);

            assertTrue(first.isDone());
            assertEquals(SystemErrorCode.OK.code(), first.join().errorCode().code());
            CompletableFuture<RpcResponse> second = pending.register(request("corr-after-complete", 200));
            assertFalse(second.isDone());
            assertTrue(pending.complete(response("corr-after-complete")));
        }
    }

    /**
     * 验证复用 correlationId 时，旧时间轮任务不会误超时后一个 pending 请求。
     */
    @Test
    void staleWheelTaskShouldNotTimeoutReusedCorrelationId() {
        try (KafkaRpcPendingRequests pending = new KafkaRpcPendingRequests(1, Duration.ofMillis(5), 8, timer.executor())) {
            CompletableFuture<RpcResponse> first = pending.register(request("corr-reuse", 35));

            assertTrue(pending.complete(response("corr-reuse")));
            assertEquals(SystemErrorCode.OK.code(), first.join().errorCode().code());

            CompletableFuture<RpcResponse> second = pending.register(request("corr-reuse", 250));
            sleep(90);

            assertFalse(second.isDone());
            assertTrue(pending.complete(response("corr-reuse")));
            assertEquals(SystemErrorCode.OK.code(), second.join().errorCode().code());
        }
    }

    /**
     * 验证关闭 pending 表会失败所有未完成请求，并拒绝新注册。
     */
    @Test
    void closeShouldFailPendingAndRejectNewRegistration() {
        KafkaRpcPendingRequests pending = new KafkaRpcPendingRequests(1, Duration.ofMillis(5), 8, timer.executor());
        CompletableFuture<RpcResponse> first = pending.register(request("corr-close", 500));

        pending.close();

        CompletionException firstException = assertThrows(CompletionException.class, first::join);
        ZeroException firstCause = assertInstanceOf(ZeroException.class, firstException.getCause());
        assertEquals(RpcErrorCode.TRANSPORT_UNAVAILABLE.code(), firstCause.errorCode().code());
        assertEquals(0, pending.size());

        CompletableFuture<RpcResponse> second = pending.register(request("corr-after-close", 500));
        CompletionException secondException = assertThrows(CompletionException.class, second::join);
        ZeroException secondCause = assertInstanceOf(ZeroException.class, secondException.getCause());
        assertEquals(RpcErrorCode.TRANSPORT_UNAVAILABLE.code(), secondCause.errorCode().code());

        pending.close();
    }

    private RpcRequest request(final String correlationId, final long timeoutMillis) {
        return new RpcRequest(
                correlationId,
                "reply",
                "service",
                "method",
                "trace",
                Instant.now().plusMillis(timeoutMillis),
                RpcMode.REQUEST_RESPONSE,
                new byte[0]);
    }

    private RpcResponse response(final String correlationId) {
        return new RpcResponse(correlationId, "trace", SystemErrorCode.OK, new byte[0]);
    }

    private void waitUntil(final BooleanSupplier condition) {
        long deadline = System.nanoTime() + Duration.ofSeconds(1).toNanos();
        while (!condition.getAsBoolean() && System.nanoTime() < deadline) {
            sleep(5);
        }
        assertTrue(condition.getAsBoolean());
    }

    private void sleep(final long millis) {
        try {
            Thread.sleep(millis);
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
        }
    }
}
