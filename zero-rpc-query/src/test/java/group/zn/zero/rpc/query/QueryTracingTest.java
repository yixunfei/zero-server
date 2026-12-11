package group.zn.zero.rpc.query;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.log.InMemoryTraceExporter;
import group.zn.zero.log.TraceContext;
import group.zn.zero.log.TraceContextPropagator;
import group.zn.zero.log.TraceFailure;
import group.zn.zero.log.TraceRuntime;
import group.zn.zero.log.TraceSampler;
import group.zn.zero.log.TraceExporter;
import group.zn.zero.log.SpanData;
import group.zn.zero.log.TraceSpanKind;
import group.zn.zero.rpc.RpcCallContext;
import group.zn.zero.rpc.RpcCallOptions;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.common.RpcResult;
import java.time.Duration;
import java.time.Instant;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/** 真实上下文路径与受控异步完成；wire由Kafka模块验证，不替代双进程验收。 @author zn */
class QueryTracingTest {
    /** 真实代理的两次尝试对应同一逻辑父span，成功仍保留未知结果次数；没有Kafka替代声明。 */
    @Test void safeRetryRetainsAttemptEvidenceAndServerParents() throws Exception {
        var callerExport = new InMemoryTraceExporter(8);
        var serverExport = new InMemoryTraceExporter(8);
        var timer = new java.util.concurrent.ScheduledThreadPoolExecutor(1);
        timer.setRemoveOnCancelPolicy(true);
        var count = new AtomicInteger();
        var codecs = QueryCodecs.create();
        var method = group.zn.zero.rpc.descriptor.RpcServiceIntrospector.describe(QueryService.class, codecs).methods().getFirst();
        try (var caller = tracing(callerExport); var server = tracing(serverExport);
                var worker = Executors.newSingleThreadExecutor();
                var retries = new group.zn.zero.rpc.client.RpcRetryExecutor(
                        new group.zn.zero.rpc.client.RpcRetryPolicy(2, 300, 10, 20, 20), 1, worker, timer)) {
            var handler = server.protect(request -> {
                var code = count.incrementAndGet() == 1 ? group.zn.zero.rpc.error.RpcErrorCode.REQUEST_TIMEOUT : SystemErrorCode.OK;
                return CompletableFuture.completedFuture(new RpcResponse(request.correlationId(), request.traceId(), code,
                        group.zn.zero.rpc.codec.RpcPayloadCodec.encodeResult(method, new EchoResponse("sample-response"))));
            });
            group.zn.zero.rpc.spi.RpcTransport transport = new group.zn.zero.rpc.spi.RpcTransport() {
                @Override public String name() { return "retry-trace-fixture"; }
                @Override public java.util.concurrent.CompletionStage<RpcResponse> request(final RpcRequest request) {
                    return handler.handle(request);
                }
                @Override public java.util.concurrent.CompletionStage<Void> oneway(final RpcRequest request) {
                    throw new AssertionError("not selected");
                }
            };
            var client = new group.zn.zero.rpc.client.RpcClientFactory(transport, codecs,
                    RpcCallOptions.defaults().withTimeoutMillis(1000),
                    new group.zn.zero.rpc.DefaultRpcCorrelationIdGenerator("retry-fixture"), null, retries).create(QueryService.class);
            var observed = new CompletableFuture<RpcResult<EchoResponse>>();
            caller.call(() -> client.echo(new EchoRequest("private-input")))
                    .whenComplete((value, failure) -> { if (failure == null) observed.complete(value); else observed.completeExceptionally(failure); });
            assertTrue(observed.get(3, TimeUnit.SECONDS).success());
            // 由独占worker串行屏障保证原stage的观测回调已结束。
            worker.submit(() -> { }).get(3, TimeUnit.SECONDS);
            assertEquals(2, count.get());
            var logical = callerExport.spans().getFirst();
            assertEquals("2", logical.attributes().get("rpc.attempts"));
            assertEquals("1", logical.attributes().get("rpc.unknown_outcomes"));
            assertEquals(2, serverExport.spans().size());
            for (var child : serverExport.spans()) {
                assertEquals(logical.context().spanId(), child.context().parentSpanId());
                assertEquals(logical.context().traceId(), child.context().traceId());
                assertFalse(child.toString().contains("private-input"));
            }
            assertEquals(TraceFailure.TIMEOUT, serverExport.spans().getFirst().error());
            assertNull(worker.submit(TraceRuntime::currentContext).get(3, TimeUnit.SECONDS));
            assertEquals(0, retries.inFlight());
        } finally {
            timer.shutdownNow();
            assertTrue(timer.awaitTermination(3, TimeUnit.SECONDS));
        }
    }

    /** 传输字段的父子关系、用户异步续段、复用线程原scope及失败完成一起验。 */
    @Test void parentAndAsyncBusinessRestoreEveryThread() throws Exception {
        var callerExport = new InMemoryTraceExporter(8);
        var serverExport = new InMemoryTraceExporter(8);
        var business = new CompletableFuture<RpcResponse>();
        var continuation = new AtomicReference<Runnable>();
        var seen = new AtomicReference<TraceContext>();
        try (var caller = tracing(callerExport); var server = tracing(serverExport);
                var worker = Executors.newSingleThreadExecutor()) {
            var handler = server.protect(request -> {
                seen.set(TraceRuntime.currentContext());
                continuation.set(TraceRuntime.capture(() -> {
                    assertSame(seen.get(), TraceRuntime.currentContext());
                    business.completeExceptionally(new java.util.concurrent.TimeoutException("private payload"));
                }));
                return business;
            });
            var result = caller.<String>call(() -> {
                RpcRequest request = request();
                return handler.handle(request)
                        .thenApply(response -> RpcResult.success("ok"));
            });
            assertNull(TraceRuntime.currentContext());
            assertEquals("", RpcCallContext.current().traceParent());
            assertTrue(callerExport.spans().isEmpty());
            worker.submit(() -> {
                var unrelated = new TraceRuntime(TraceSampler.never(), span -> CompletableFuture.completedFuture(null));
                try (var scope = unrelated.startSpan("other", TraceSpanKind.INTERNAL)) {
                    continuation.get().run();
                    assertSame(scope.context(), TraceRuntime.currentContext());
                }
                assertNull(TraceRuntime.currentContext());
            }).get(3, TimeUnit.SECONDS);
            assertThrows(java.util.concurrent.CompletionException.class, () -> result.toCompletableFuture().join());
            var client = callerExport.spans().getFirst();
            var provider = serverExport.spans().getFirst();
            assertEquals(client.context().traceId(), provider.context().traceId());
            assertEquals(client.context().spanId(), provider.context().parentSpanId());
            assertEquals(TraceSpanKind.CLIENT, client.kind());
            assertEquals(TraceSpanKind.SERVER, provider.kind());
            assertEquals(TraceFailure.TIMEOUT, client.error());
            assertEquals(TraceFailure.TIMEOUT, provider.error());
            assertFalse(provider.toString().contains("private payload"));
            assertEquals(0, server.snapshot().exportFailures());
        }
    }

    /** 原stage取消不被观测吞掉；导出拒绝不篡改正常业务结果。 */
    @Test void cancellationAndExportPressureStaySeparate() {
        var heldExport = new CompletableFuture<Void>();
        try (var tracing = new QueryTracing(span -> heldExport, 1000, 1, Duration.ofSeconds(1))) {
            var cancelled = new CompletableFuture<RpcResult<String>>();
            assertSame(cancelled, tracing.call(() -> cancelled));
            assertTrue(cancelled.cancel(false));
            var success = CompletableFuture.completedFuture(RpcResult.success("ok"));
            assertSame(success, tracing.call(() -> success));
            assertEquals("ok", success.join().orThrow());
            assertEquals(1, tracing.snapshot().export().inFlight());
            assertEquals(1, tracing.snapshot().exportFailures());
            heldExport.complete(null);
            assertEquals(0, tracing.snapshot().export().inFlight());
        }
        assertNull(TraceRuntime.currentContext());
    }

    /** 外来父不能改变身份，也不能提升远端未采样；错误父只产生固定诊断。 */
    @Test void invalidParentAndUnsampledParentHaveExplicitBehavior() {
        var output = new InMemoryTraceExporter(8);
        try (var tracing = tracing(output)) {
            var handler = tracing.protect(request -> CompletableFuture.completedFuture(
                    new RpcResponse(request.correlationId(), request.traceId(), SystemErrorCode.OK, new byte[0])));
            var parent = new TraceContext("1".repeat(32), "2".repeat(16), null, false);
            var request = new RpcRequest("c", "reply", "s", "m", parent.traceId(), Instant.now().plusSeconds(1),
                    RpcMode.REQUEST_RESPONSE, new byte[0]).withTraceParent(TraceContextPropagator.inject(parent));
            handler.handle(request).toCompletableFuture().join();
            assertTrue(output.spans().isEmpty());
            handler.handle(request.withTraceParent("x".repeat(55))).toCompletableFuture().join();
            assertEquals(1, tracing.snapshot().invalidParents());
            assertNull(output.spans().getFirst().context().parentSpanId());
            assertNotEquals(parent.traceId(), output.spans().getFirst().context().traceId());
        }
    }

    /** 同步异常与失败结果保持原契约，且不会遗留调用线程scope。 */
    @Test void synchronousFailureAndRejectedResultAreObserved() {
        var output = new InMemoryTraceExporter(8);
        try (var tracing = tracing(output)) {
            var failure = new IllegalStateException("secret detail");
            assertSame(failure, assertThrows(IllegalStateException.class, () -> tracing.call(() -> { throw failure; })));
            var rejected = CompletableFuture.completedFuture(RpcResult.failure(SystemErrorCode.SYSTEM_ERROR, "private"));
            assertSame(rejected, tracing.call(() -> rejected));
            assertEquals(2, output.spans().size());
            assertTrue(output.spans().stream().allMatch(span -> span.error() == TraceFailure.FAILURE));
            assertFalse(output.spans().toString().contains("private"));
            assertFalse(output.spans().toString().contains("secret detail"));
        }
        assertNull(TraceRuntime.currentContext());
    }

    /** 组合关闭顺序继续委托晚完成owner，不把历史排空失败清除为成功。 */
    @Test void composedOwnerKeepsLateTraceCleanupReachable() {
        var closed = new AtomicInteger();
        TraceExporter output = new TraceExporter() {
            @Override public java.util.concurrent.CompletionStage<Void> export(final SpanData span) {
                assertEquals(0, closed.get());
                return CompletableFuture.completedFuture(null);
            }
            @Override public void close() { closed.incrementAndGet(); }
        };
        var tracing = new QueryTracing(output, 1000, 1, Duration.ofMillis(10));
        var actual = new CompletableFuture<RpcResult<String>>();
        tracing.call(() -> actual);
        var other = new AtomicInteger();
        var owner = new group.zn.zero.runtime.bootstrap.CloseSequence(
                group.zn.zero.runtime.bootstrap.CloseSequence.repeatable(tracing),
                group.zn.zero.runtime.bootstrap.CloseSequence.once(() -> other.incrementAndGet()));
        var first = assertThrows(group.zn.zero.core.error.ZeroException.class, owner::close);
        assertEquals(1, other.get()); assertEquals(0, closed.get());
        actual.complete(RpcResult.success("late"));
        var second = assertThrows(group.zn.zero.core.error.ZeroException.class, owner::close);
        assertSame(first.getCause(), second.getCause());
        assertEquals(1, other.get()); assertEquals(1, closed.get());
        assertTrue(tracing.snapshot().export().delegateClosed());
        assertThrows(group.zn.zero.core.error.ZeroException.class, owner::close);
        assertEquals(1, closed.get());
    }

    private static QueryTracing tracing(final InMemoryTraceExporter exporter) {
        return new QueryTracing(exporter, 1000, 4, Duration.ofSeconds(1));
    }

    /** 实际代理把期限映射成RpcResult时仍保留超时分类，不误报普通业务失败。 */
    @Test void timeoutResultUsesFixedTimeoutClassification() {
        var output = new InMemoryTraceExporter(2);
        try (var tracing = tracing(output)) {
            var result = CompletableFuture.completedFuture(RpcResult.failure(
                    group.zn.zero.rpc.error.RpcErrorCode.REQUEST_TIMEOUT, "private timeout details"));
            assertSame(result, tracing.call(() -> result));
            assertEquals(TraceFailure.TIMEOUT, output.spans().getFirst().error());
        }
    }

    /** 先排空超时、后出口关闭失败时，两项因果均保留且重复close不无限追加。 */
    @Test void lateExporterFailureIsPreservedOnce() {
        var closes = new AtomicInteger();
        TraceExporter exporter = new TraceExporter() {
            @Override public java.util.concurrent.CompletionStage<Void> export(final SpanData span) {
                return CompletableFuture.completedFuture(null);
            }
            @Override public void close() { closes.incrementAndGet(); throw new IllegalStateException("fixture cleanup"); }
        };
        var tracing = new QueryTracing(exporter, 1000, 1, Duration.ofMillis(10));
        var actual = new CompletableFuture<RpcResult<String>>();
        tracing.call(() -> actual);
        var initial = assertThrows(RuntimeException.class, tracing::close).getCause();
        actual.complete(RpcResult.success("late"));
        assertSame(initial, assertThrows(RuntimeException.class, tracing::close).getCause());
        assertEquals(1, initial.getSuppressed().length);
        assertThrows(RuntimeException.class, tracing::close);
        assertEquals(1, initial.getSuppressed().length);
        assertEquals(1, closes.get());
    }

    /** 业务仍运行时关闭不得成功；容量受限且不改变业务，晚完成后才能关出口。 */
    @Test void activeSpanOwnsExporterUntilActualBusinessCompletion() {
        var closes = new AtomicInteger();
        var exported = new AtomicInteger();
        TraceExporter output = new TraceExporter() {
            @Override public java.util.concurrent.CompletionStage<Void> export(final SpanData span) {
                assertEquals(0, closes.get());
                exported.incrementAndGet();
                return CompletableFuture.completedFuture(null);
            }
            @Override public void close() { closes.incrementAndGet(); }
        };
        var tracing = new QueryTracing(output, 1000, 1, Duration.ofMillis(20));
        var actual = new CompletableFuture<RpcResult<String>>();
        assertSame(actual, tracing.call(() -> actual));
        var omitted = CompletableFuture.completedFuture(RpcResult.success("still executes"));
        assertSame(omitted, tracing.call(() -> omitted));
        assertEquals(1, tracing.snapshot().active());
        assertEquals(1, tracing.snapshot().omitted());
        var first = assertThrows(RuntimeException.class, tracing::close);
        assertEquals(0, closes.get());
        assertEquals(0, exported.get());
        actual.complete(RpcResult.success("late"));
        assertEquals(1, exported.get());
        assertEquals(0, tracing.snapshot().active());
        var repeated = assertThrows(RuntimeException.class, tracing::close);
        assertSame(first.getCause(), repeated.getCause());
        assertEquals(1, closes.get());
        assertThrows(RuntimeException.class, tracing::close);
        assertEquals(1, closes.get());
    }

    /** 非法阶段无法观察时不伪造完成；不能借取消观察绕过资源责任。 */
    @Test void unobservableStageRetainsResponsibility() {
        var tracing = new QueryTracing(span -> CompletableFuture.completedFuture(null), 1000, 1, Duration.ofMillis(10));
        var stage = new CompletableFuture<RpcResult<String>>() {
            @Override public CompletableFuture<RpcResult<String>> whenComplete(
                    final java.util.function.BiConsumer<? super RpcResult<String>, ? super Throwable> action) {
                throw new IllegalStateException("cannot observe provider stage");
            }
        };
        assertSame(stage, tracing.call(() -> stage));
        assertEquals(1, tracing.snapshot().observationFailures());
        assertEquals(1, tracing.snapshot().active());
        assertThrows(RuntimeException.class, tracing::close);
        assertFalse(tracing.snapshot().export().delegateClosed());
    }

    private static RpcRequest request() {
        var context = RpcCallContext.current();
        return new RpcRequest("c", "reply", "s", "m", context.resolveTraceId(RpcCallOptions.defaults()),
                Instant.now().plusSeconds(1), RpcMode.REQUEST_RESPONSE, new byte[0]).withTraceParent(context.traceParent());
    }
}
