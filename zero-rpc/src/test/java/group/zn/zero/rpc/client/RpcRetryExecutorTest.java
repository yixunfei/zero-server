package group.zn.zero.rpc.client;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.protocol.ProtocolDefinition;
import group.zn.zero.protocol.ProtocolDirection;
import group.zn.zero.protocol.codec.ProtocolCodec;
import group.zn.zero.rpc.RpcCallContext;
import group.zn.zero.rpc.RpcCallOptions;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.codec.RpcCodecRegistry;
import group.zn.zero.rpc.common.RpcAttemptSummary;
import group.zn.zero.rpc.common.RpcCallMode;
import group.zn.zero.rpc.common.RpcMethod;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.common.RpcService;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.spi.RpcTransport;
import java.time.Instant;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.BooleanSupplier;
import java.util.function.Function;
import org.junit.jupiter.api.Test;

/** 通过真实 common 代理验证重试准入、未知结果、资源预算和异步生命周期交汇。 @author zn */
class RpcRetryExecutorTest {
    /** 默认工厂、不安全写及oneway不会因为owner存在或技术失败而重发。 */
    @Test void defaultAndUnsafeOperationsRemainSingleAttempt() throws Exception {
        try (Fixture fixture = new Fixture(3, 10, 1000)) {
            fixture.response = request -> completed(request, RpcErrorCode.TRANSPORT_UNAVAILABLE);
            Client defaults = new RpcClientFactory(fixture, fixture.codecs()).create(Client.class);
            assertFalse(defaults.read(new Value(new byte[]{1})).toCompletableFuture().get(2, TimeUnit.SECONDS).success());
            assertFalse(fixture.client.write().toCompletableFuture().get(2, TimeUnit.SECONDS).success());
            assertTrue(fixture.client.notifyOnce().toCompletableFuture().get(2, TimeUnit.SECONDS).success());
            assertEquals(3, fixture.requests.size());
            assertEquals(0, fixture.owner.inFlight());
        }
    }

    /** 一次未知结果后成功仍可审查，载荷和父上下文不随业务对象或调度线程变化。 */
    @Test void retryKeepsImmutableInputParentAndUnknownOutcome() throws Exception {
        try (Fixture fixture = new Fixture(3, 20, 1000)) {
            var first = new CompletableFuture<RpcResponse>();
            fixture.response = request -> fixture.requests.size() == 1 ? first : completed(request, SystemErrorCode.OK);
            byte[] input = {1, 2, 3};
            String parent = "00-0123456789abcdef0123456789abcdef-0123456789abcdef-01";
            var context = RpcCallContext.empty().withTraceId("stable-trace").withTraceParent(parent);
            var future = RpcCallContext.with(context, () -> fixture.client.read(new Value(input))).toCompletableFuture();
            await(() -> fixture.requests.size() == 1);
            input[0] = 9;
            first.complete(response(fixture.requests.getFirst(), RpcErrorCode.REQUEST_TIMEOUT));
            var result = future.get(2, TimeUnit.SECONDS);
            assertTrue(result.success());
            assertEquals(new RpcAttemptSummary(2, 1), result.attempts());
            assertEquals("stable-trace", result.traceId());
            assertEquals(1, fixture.encodings.get(), "input must be encoded once per logical call, not per retry");
            assertArrayEquals(fixture.requests.get(0).payload(), fixture.requests.get(1).payload());
            assertFalse(fixture.requests.get(0).correlationId().equals(fixture.requests.get(1).correlationId()));
            for (RpcRequest request : fixture.requests) {
                assertEquals(parent, request.traceParent());
                assertEquals("stable-trace", request.traceId());
                assertTrue(request.timeoutAt().isBefore(Instant.now().plusMillis(200)));
            }
            assertEquals(result.attempts(), result.withExceptionClass("local").withRemoteContext("a", "b", "c", "d").attempts());
            await(() -> fixture.owner.inFlight() == 0 && fixture.timer.getQueue().isEmpty());
        }
    }

    /** 连续瞬时失败严格限次，业务/授权/解码类失败不加入重试白名单。 */
    @Test void boundsAmplificationAndDoesNotRetryBusinessFailure() throws Exception {
        try (Fixture fixture = new Fixture(3, 10, 1000)) {
            fixture.response = request -> completed(request, RpcErrorCode.TRANSIENT_TRANSPORT_FAILURE);
            var exhausted = fixture.client.read(new Value(new byte[0])).toCompletableFuture().get(2, TimeUnit.SECONDS);
            assertEquals(new RpcAttemptSummary(3, 3), exhausted.attempts());
            assertEquals(3, fixture.requests.size());
            fixture.response = request -> completed(request, RpcErrorCode.HANDLER_FAILED);
            var rejected = fixture.client.read(new Value(new byte[0])).toCompletableFuture().get(2, TimeUnit.SECONDS);
            assertEquals(RpcErrorCode.HANDLER_FAILED, rejected.errorCode());
            assertEquals(new RpcAttemptSummary(1, 0), rejected.attempts());
            assertEquals(4, fixture.requests.size());
            fixture.response = request -> completed(request, RpcErrorCode.CODEC_FAILED);
            var undecodable = fixture.client.read(new Value(new byte[0])).toCompletableFuture().get(2, TimeUnit.SECONDS);
            assertEquals(new RpcAttemptSummary(1, 1), undecodable.attempts());
            assertEquals(5, fixture.requests.size());
            fixture.response = request -> completed(request, RpcErrorCode.TRANSPORT_UNAVAILABLE);
            var unavailable = fixture.client.read(new Value(new byte[0])).toCompletableFuture().get(2, TimeUnit.SECONDS);
            assertEquals(new RpcAttemptSummary(1, 1), unavailable.attempts());
            assertEquals(6, fixture.requests.size(), "overload, close or unclassified unavailability must not be retried");
        }
    }

    /** 运输已结束后，同一完成回调发起的新调用可以使用刚归还的名额。 */
    @Test void releasesSettledCallBeforeNotifyingContinuation() throws Exception {
        try (Fixture fixture = new Fixture(3, 10, 1000)) {
            var held = new CompletableFuture<RpcResponse>();
            fixture.response = request -> fixture.requests.size() == 1 ? held : completed(request, SystemErrorCode.OK);
            var input = new Value(new byte[0]);
            var first = fixture.client.read(input);
            assertEquals(1, fixture.io.submit(() -> fixture.requests.size()).get(2, TimeUnit.SECONDS).intValue());

            var previousInFlight = new AtomicInteger(-1);
            var previousTimers = new AtomicInteger(-1);
            var next = first.thenCompose(value -> {
                assertTrue(value.success());
                previousInFlight.set(fixture.owner.inFlight());
                previousTimers.set(fixture.timer.getQueue().size());
                return fixture.client.read(input);
            }).toCompletableFuture();
            held.complete(response(fixture.requests.getFirst(), SystemErrorCode.OK));

            var result = next.get(2, TimeUnit.SECONDS);
            assertEquals(new RpcAttemptSummary(1, 0), result.attempts());
            assertTrue(result.success());
            assertEquals(0, previousInFlight.get());
            assertEquals(0, previousTimers.get());
            assertEquals(2, fixture.requests.size());
        }
    }

    /** 身份只在逻辑调用入口捕获/签名，调度线程恢复原scope，匿名后续调用不继承它。 */
    @Test void capturesIdentityAndRestoresThreadScopes() throws Exception {
        try (Fixture fixture = new Fixture(3, 10, 1000)) {
            byte[] key = new byte[32];
            new java.security.SecureRandom().nextBytes(key);
            var assertion = group.zn.zero.security.SecurityMetadataAssertion.digest(key);
            Client client = new RpcClientFactory(fixture, fixture.codecs(), RpcCallOptions.defaults().withTimeoutMillis(1000),
                    () -> "signed-" + fixture.ids.incrementAndGet(), assertion, fixture.owner).create(Client.class);
            var identity = new group.zn.zero.security.SecurityContext("fixture-user", Instant.now(), Instant.now().plusSeconds(60),
                    "local", "loopback", "loopback", "identity-trace", "identity-call", java.util.Set.of("read"), java.util.Map.of());
            fixture.response = request -> {
                assertEquals("fixture-user", group.zn.zero.security.SecurityContextBridge.current().orElseThrow().subject());
                assertEquals("propagated", RpcCallContext.current().resolveTraceId(RpcCallOptions.defaults()));
                assertTrue(assertion.verify(request.securityMetadata()));
                return completed(request, fixture.requests.size() == 1 ? RpcErrorCode.REQUEST_TIMEOUT : SystemErrorCode.OK);
            };
            var context = RpcCallContext.empty().withTraceId("propagated");
            var result = group.zn.zero.security.SecurityContextBridge.with(identity,
                    () -> RpcCallContext.with(context, () -> client.read(new Value(new byte[0])))).toCompletableFuture();
            assertTrue(result.get(2, TimeUnit.SECONDS).success());
            assertEquals(fixture.requests.get(0).securityMetadata(), fixture.requests.get(1).securityMetadata());
            assertTrue(fixture.io.submit(() -> group.zn.zero.security.SecurityContextBridge.current().isEmpty()).get(2, TimeUnit.SECONDS));
            assertEquals("local-trace", fixture.io.submit(() -> RpcCallContext.current().resolveTraceId(RpcCallOptions.defaults()))
                    .get(2, TimeUnit.SECONDS));
            fixture.response = request -> {
                assertTrue(group.zn.zero.security.SecurityContextBridge.current().isEmpty());
                assertEquals(null, request.securityMetadata());
                return completed(request, SystemErrorCode.OK);
            };
            assertTrue(client.read(new Value(new byte[0])).toCompletableFuture().get(2, TimeUnit.SECONDS).success());
        }
    }

    /** 即使自定义transport不执行单次期限，总期限仍退出，且不会并行重发未结束的尝试。 */
    @Test void totalDeadlineCancelsObserverWithoutParallelRetry() throws Exception {
        try (Fixture fixture = new Fixture(3, 10, 100)) {
            var held = new CompletableFuture<RpcResponse>();
            fixture.response = request -> held;
            var result = fixture.client.read(new Value(new byte[0])).toCompletableFuture().get(2, TimeUnit.SECONDS);
            assertEquals(RpcErrorCode.REQUEST_TIMEOUT, result.errorCode());
            assertEquals(new RpcAttemptSummary(1, 1), result.attempts());
            await(held::isCancelled);
            assertEquals(1, fixture.requests.size());
            await(() -> fixture.owner.inFlight() == 0 && fixture.timer.getQueue().isEmpty());
        }
    }

    /** 等待退避仍占逻辑名额；取消立即移除计时任务，不产生下一次发送。 */
    @Test void backoffBudgetAndCancellationDoNotLeakTimers() throws Exception {
        try (Fixture fixture = new Fixture(3, 500, 2000)) {
            fixture.response = request -> completed(request, RpcErrorCode.REQUEST_TIMEOUT);
            var first = fixture.client.read(new Value(new byte[0])).toCompletableFuture();
            await(() -> fixture.requests.size() == 1 && fixture.timer.getQueue().size() == 2);
            var rejected = fixture.client.read(new Value(new byte[0])).toCompletableFuture().get(2, TimeUnit.SECONDS);
            assertEquals(0, rejected.attempts().attempts());
            assertTrue(rejected.errorMsg().contains("budget exhausted"));
            assertTrue(first.cancel(false));
            await(() -> fixture.owner.inFlight() == 0 && fixture.timer.getQueue().isEmpty());
            assertEquals(1, fixture.requests.size());
            assertFalse(fixture.timer.isShutdown());
        }
    }

    /** 同步卡住的transport提交不能通过总期限/取消提前释放真实IO占用名额。 */
    @Test void blockedSubmissionRetainsBudgetUntilItActuallyReturns() throws Exception {
        try (Fixture fixture = new Fixture(3, 10, 100)) {
            var entered = new CountDownLatch(1);
            var release = new CountDownLatch(1);
            fixture.response = request -> {
                entered.countDown();
                try { assertTrue(release.await(2, TimeUnit.SECONDS)); }
                catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new AssertionError(failure); }
                return completed(request, SystemErrorCode.OK);
            };
            var first = fixture.client.read(new Value(new byte[0])).toCompletableFuture();
            try {
                assertTrue(entered.await(2, TimeUnit.SECONDS));
                assertEquals(RpcErrorCode.REQUEST_TIMEOUT, first.get(2, TimeUnit.SECONDS).errorCode());
                assertEquals(1, fixture.owner.inFlight());
                assertTrue(fixture.client.read(new Value(new byte[0])).toCompletableFuture().join().errorMsg().contains("budget exhausted"));
                fixture.owner.close();
                assertEquals(1, fixture.owner.inFlight());
            } finally { release.countDown(); }
            await(() -> fixture.owner.inFlight() == 0);
            assertEquals(1, fixture.requests.size());
        }
    }

    /** 组合根观察只读实际提交，关闭与取消不会提前释放其上层名额。 */
    @Test void directReadStageWaitsForSubmissionAfterClose() throws Exception {
        try (Fixture fixture = new Fixture(3, 10, 2000)) {
            var entered = new CountDownLatch(1);
            var release = new CountDownLatch(1);
            var request = new RpcRequest("call", "reply", "fixture", "read", "trace",
                    Instant.now().plusSeconds(5), RpcMode.REQUEST_RESPONSE, new byte[0]);
            var stage = fixture.owner.executeReadOnly(request, TimeUnit.SECONDS.toNanos(2), until -> {
                entered.countDown();
                try { assertTrue(release.await(2, TimeUnit.SECONDS)); }
                catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new AssertionError(failure); }
                return CompletableFuture.completedFuture(RpcResult.success("unused"));
            });
            var result = stage.toCompletableFuture();
            try {
                assertTrue(entered.await(2, TimeUnit.SECONDS));
                assertTrue(stage.toCompletableFuture().cancel(false));
                fixture.owner.close();
                assertFalse(result.isDone());
                assertEquals(1, fixture.owner.inFlight());
            } finally { release.countDown(); }
            var stopped = result.get(2, TimeUnit.SECONDS);
            assertEquals(RpcErrorCode.TRANSPORT_UNAVAILABLE, stopped.errorCode());
            assertEquals(new RpcAttemptSummary(1, 1), stopped.attempts());
            assertEquals(0, fixture.owner.inFlight());
            assertTrue(fixture.timer.getQueue().isEmpty());
        }
    }

    /** 即使计时线程被其他任务占用，迟到的正常结果也受原总期限约束。 */
    @Test void lateCompletionCannotWinAgainstDelayedTimer() throws Exception {
        try (Fixture fixture = new Fixture(3, 10, 2000)) {
            var release = new CountDownLatch(1);
            var entered = new CountDownLatch(1);
            var actual = new CompletableFuture<RpcResult<String>>();
            fixture.timer.execute(() -> {
                try { release.await(); }
                catch (InterruptedException interrupted) { Thread.currentThread().interrupt(); }
            });
            try {
                Instant deadline = Instant.now().plusMillis(300);
                var request = new RpcRequest("call", "reply", "fixture", "read", "trace", deadline,
                        RpcMode.REQUEST_RESPONSE, new byte[0]);
                var observed = fixture.owner.executeReadOnly(request, TimeUnit.SECONDS.toNanos(2), until -> {
                    entered.countDown();
                    return actual;
                });
                assertTrue(entered.await(2, TimeUnit.SECONDS));
                await(() -> !Instant.now().isBefore(deadline));
                actual.complete(RpcResult.success("late"));
                assertEquals(RpcErrorCode.REQUEST_TIMEOUT, observed.toCompletableFuture().get(2, TimeUnit.SECONDS).errorCode());
            } finally { release.countDown(); }
        }
    }

    /** 关闭阻止后续准入和重试，明确保留未知结果，借用资源不归owner关闭。 */
    @Test void closeAndSchedulerRejectionLeaveNoAutomaticResend() throws Exception {
        try (Fixture fixture = new Fixture(3, 500, 2000)) {
            fixture.response = request -> completed(request, RpcErrorCode.REQUEST_TIMEOUT);
            var first = fixture.client.read(new Value(new byte[0])).toCompletableFuture();
            await(() -> fixture.timer.getQueue().size() == 2);
            fixture.owner.close();
            assertEquals(new RpcAttemptSummary(1, 1), first.get(2, TimeUnit.SECONDS).attempts());
            assertTrue(fixture.client.read(new Value(new byte[0])).toCompletableFuture().join().errorMsg().contains("closed"));
            assertTrue(fixture.timer.getQueue().isEmpty());
            assertFalse(fixture.io.isShutdown());
        }
        try (Fixture fixture = new Fixture(3, 10, 1000)) {
            fixture.timer.shutdown();
            var result = fixture.client.read(new Value(new byte[0])).toCompletableFuture().join();
            assertEquals(RpcErrorCode.TRANSPORT_UNAVAILABLE, result.errorCode());
            assertEquals(0, fixture.requests.size());
            assertEquals(0, fixture.owner.inFlight());
        }
    }

    /** 预算先校验，退避始终落在指数上限与抖动区间；结果摘要不能出现伪计数。 */
    @Test void validatesBudgetsAndJitter() {
        assertThrows(IllegalArgumentException.class, () -> new RpcRetryPolicy(1, 100, 10, 50, 0));
        assertThrows(IllegalArgumentException.class, () -> new RpcRetryPolicy(9, 100, 10, 50, 0));
        assertThrows(IllegalArgumentException.class, () -> new RpcRetryPolicy(3, 0, 10, 50, 0));
        assertThrows(IllegalArgumentException.class, () -> new RpcRetryPolicy(3, 100, 50, 10, 0));
        assertThrows(IllegalArgumentException.class, () -> new RpcRetryPolicy(3, 100, 10, 50, 101));
        assertThrows(IllegalArgumentException.class, () -> new RpcAttemptSummary(1, 2));
        var policy = new RpcRetryPolicy(8, 100, 10, 50, 50);
        for (int count = 1; count <= 8; count++) {
            long maximum = Math.min(50, 10L << (count - 1));
            long delay = policy.delayMillis(count);
            assertTrue(delay >= maximum / 2 && delay <= maximum);
        }
    }

    private static void await(final BooleanSupplier condition) throws InterruptedException {
        long end = System.nanoTime() + TimeUnit.SECONDS.toNanos(2);
        while (!condition.getAsBoolean() && System.nanoTime() < end) Thread.sleep(2);
        assertTrue(condition.getAsBoolean(), "condition not reached within original two-second test bound");
    }

    private static CompletableFuture<RpcResponse> completed(final RpcRequest request,
            final group.zn.zero.core.error.ErrorCode code) { return CompletableFuture.completedFuture(response(request, code)); }
    private static RpcResponse response(final RpcRequest request, final group.zn.zero.core.error.ErrorCode code) {
        return new RpcResponse(request.correlationId(), request.traceId(), code, new byte[0]);
    }

    /** 有意可变的业务输入，用于检查编码快照。 @author zn */
    record Value(byte[] bytes) { }

    /** 同一个代理包含三种重发语义，不按服务名猜测。 @author zn */
    @RpcService(name = "retry-contract")
    interface Client {
        /** @param value 输入。 @return 只读异步结果。 */
        @RpcMethod(id = 1, idempotent = true) CompletionStage<RpcResult<Void>> read(Value value);
        /** @return 非幂等写结果。 */
        @RpcMethod(id = 2) CompletionStage<RpcResult<Void>> write();
        /** @return 单向完成，不具备确认语义。 */
        @RpcMethod(id = 3, idempotent = true, mode = RpcCallMode.ONEWAY) CompletionStage<RpcResult<Void>> notifyOnce();
    }

    /** 每个测试独占有限执行器/transport；关闭时强制验证无后台残留。 @author zn */
    private static final class Fixture implements RpcTransport, AutoCloseable {
        private final ScheduledThreadPoolExecutor timer = new ScheduledThreadPoolExecutor(1);
        private final ExecutorService io = Executors.newSingleThreadExecutor();
        private final List<RpcRequest> requests = new CopyOnWriteArrayList<>();
        private final AtomicInteger ids = new AtomicInteger();
        private final AtomicInteger encodings = new AtomicInteger();
        private final RpcRetryExecutor owner;
        private final Client client;
        private volatile Function<RpcRequest, CompletionStage<RpcResponse>> response = request -> completed(request, SystemErrorCode.OK);

        private Fixture(final int attempts, final int backoff, final int total) {
            timer.setRemoveOnCancelPolicy(true);
            owner = new RpcRetryExecutor(new RpcRetryPolicy(attempts, 100, backoff, backoff, 0), 1, io, timer);
            client = new RpcClientFactory(this, codecs(), RpcCallOptions.defaults().withTimeoutMillis(total),
                    () -> "attempt-" + ids.incrementAndGet(), null, owner).create(Client.class);
        }

        private RpcCodecRegistry codecs() {
            var codecs = new RpcCodecRegistry();
            codecs.register(Value.class, new ProtocolDefinition(1, "value", ProtocolDirection.CLIENT_TO_SERVER, 1), new ProtocolCodec<>() {
                @Override public String name() { return "mutable-input"; }
                @Override public byte[] encode(final ProtocolDefinition definition, final Value value) {
                    encodings.incrementAndGet(); return value.bytes().clone();
                }
                @Override public Value decode(final ProtocolDefinition definition, final byte[] payload, final Class<Value> type) {
                    return new Value(payload.clone());
                }
            });
            return codecs;
        }

        @Override public String name() { return "controlled-retry"; }
        @Override public CompletionStage<RpcResponse> request(final RpcRequest request) {
            requests.add(request); return response.apply(request);
        }
        @Override public CompletionStage<Void> oneway(final RpcRequest request) {
            requests.add(request); return CompletableFuture.completedFuture(null);
        }
        @Override public void close() throws InterruptedException {
            owner.close(); io.close(); timer.shutdownNow();
            assertTrue(timer.awaitTermination(2, TimeUnit.SECONDS));
            assertEquals(0, owner.inFlight());
        }
    }
}
