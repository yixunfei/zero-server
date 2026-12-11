package group.zn.zero.log;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotSame;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.BiConsumer;
import org.junit.jupiter.api.Test;

/** 有界导出真实责任、取消观察与排空失败恢复。 @author zn */
class BoundedTraceExporterTest {
    /** 已成功的 JDK 阶段立即归还名额，返回的观察与实际阶段独立。 */
    @Test void alreadyCompletedExportReturnsIndependentObservation() {
        var actual = CompletableFuture.<Void>completedFuture(null);
        try (var exporter = new BoundedTraceExporter(ignored -> actual, 1, Duration.ofSeconds(1))) {
            var first = exporter.export(span());
            var second = exporter.export(span());
            assertNotSame(first, second);
            assertEquals(0, exporter.snapshot().inFlight());
            assertEquals(2, exporter.snapshot().accepted());
            assertEquals(0, exporter.snapshot().rejected());
            first.toCompletableFuture().obtrudeException(new IllegalStateException("observer change"));
            assertNull(first.toCompletableFuture().join());
            assertNull(actual.join());
            actual.obtrudeException(new IllegalStateException("delegate change"));
            assertNull(second.toCompletableFuture().join());
        }
    }

    /** 第三方阶段的完成仍通过其回调契约观察。 */
    @Test void completedSubclassUsesCompletionCallback() {
        var actual = new CallbackCompletion();
        actual.complete(null);
        try (var exporter = new BoundedTraceExporter(ignored -> actual, 1, Duration.ofSeconds(1))) {
            assertNull(exporter.export(span()).toCompletableFuture().join());
            assertEquals(1, actual.observations);
            assertEquals(0, exporter.snapshot().inFlight());
        }
    }

    /** 容量只随真实完成归还；观察副本取消不能提前取得新槽位。 */
    @Test void capacityTracksActualCompletionNotCallerCancellation() {
        var actual = new ControlledExporter();
        try (var exporter = new BoundedTraceExporter(actual, 1, Duration.ofSeconds(1))) {
            var observation = exporter.export(span()).toCompletableFuture();
            observation.cancel(false);
            assertFalse(actual.work.getFirst().isCancelled());
            assertThrows(CompletionException.class, () -> exporter.export(span()).toCompletableFuture().join());
            assertEquals(1, exporter.snapshot().inFlight());
            actual.work.getFirst().complete(null);
            assertEquals(0, exporter.snapshot().inFlight());
            var second = exporter.export(span());
            var failure = new IllegalStateException("controlled export failure");
            actual.work.getLast().completeExceptionally(failure);
            assertSame(failure, assertThrows(CompletionException.class, () -> second.toCompletableFuture().join()).getCause());
            assertEquals(0, exporter.snapshot().inFlight());
            assertEquals(2, exporter.snapshot().accepted());
            assertEquals(1, exporter.snapshot().rejected());
        }
        assertEquals(1, actual.closes.get());
    }

    /** 首个关闭超时不能释放仍被使用的出口，之后补清理也不能掩盖原失败。 */
    @Test void closeTimeoutRetainsOwnerAndLaterCleanupPreservesFailure() {
        var actual = new ControlledExporter();
        var exporter = new BoundedTraceExporter(actual, 1, Duration.ofMillis(20));
        exporter.export(span());
        var first = assertThrows(ZeroException.class, exporter::close);
        assertEquals(0, actual.closes.get());
        assertTrue(exporter.snapshot().closing());
        assertEquals(1, exporter.snapshot().inFlight());
        assertThrows(CompletionException.class, () -> exporter.export(span()).toCompletableFuture().join());
        actual.work.getFirst().complete(null);
        var second = assertThrows(ZeroException.class, exporter::close);
        assertNotSame(first, second);
        assertSame(first.getCause(), second.getCause());
        assertTrue(exporter.snapshot().delegateClosed());
        assertThrows(ZeroException.class, exporter::close);
        assertEquals(1, actual.closes.get());
    }

    /** 并发关闭不阻塞实际完成归还，且唯一拥有的delegate只关一次。 */
    @Test void concurrentCloseUsesOneCleanupAndDoesNotDeadlockCompletion() throws Exception {
        var actual = new ControlledExporter();
        var exporter = new BoundedTraceExporter(actual, 1, Duration.ofSeconds(1));
        exporter.export(span());
        var started = new CountDownLatch(2);
        try (var workers = Executors.newFixedThreadPool(2)) {
            var first = workers.submit(() -> { started.countDown(); exporter.close(); });
            var second = workers.submit(() -> { started.countDown(); exporter.close(); });
            assertTrue(started.await(3, TimeUnit.SECONDS));
            actual.work.getFirst().complete(null);
            first.get(3, TimeUnit.SECONDS); second.get(3, TimeUnit.SECONDS);
        }
        assertEquals(1, actual.closes.get());
        assertEquals(0, exporter.snapshot().inFlight());
        assertTrue(exporter.snapshot().delegateClosed());
    }

    /** 缺失或不可观察阶段是未知完成，不假称结束后关闭正在使用的出口。 */
    @Test void unknownCompletionRetainsResponsibilityWithoutRetry() {
        for (boolean missing : new boolean[] {false, true}) {
            var closes = new AtomicInteger();
            var exporter = new BoundedTraceExporter(new TraceExporter() {
                @Override public java.util.concurrent.CompletionStage<Void> export(final SpanData data) {
                    return missing ? null : new UnobservableCompletion();
                }
                @Override public void close() { closes.incrementAndGet(); }
            }, 1, Duration.ofMillis(10));
            assertThrows(CompletionException.class, () -> exporter.export(span()).toCompletableFuture().join());
            assertEquals(1, exporter.snapshot().inFlight());
            assertThrows(ZeroException.class, exporter::close);
            assertEquals(0, closes.get());
        }
    }

    /** 同步拒绝前未取得实际阶段，名额归还；清理失败只尝试一次并可重复观察。 */
    @Test void submissionAndCloseFailuresStayObservable() {
        var attempts = new AtomicInteger();
        var cleanup = new IllegalStateException("controlled cleanup failure");
        var exporter = new BoundedTraceExporter(new TraceExporter() {
            @Override public java.util.concurrent.CompletionStage<Void> export(final SpanData data) {
                throw new IllegalStateException("rejected before admission");
            }
            @Override public void close() { attempts.incrementAndGet(); throw cleanup; }
        }, 1, Duration.ofSeconds(1));
        assertThrows(CompletionException.class, () -> exporter.export(span()).toCompletableFuture().join());
        assertEquals(0, exporter.snapshot().inFlight());
        var first = assertThrows(ZeroException.class, exporter::close);
        var second = assertThrows(ZeroException.class, exporter::close);
        assertNotSame(first, second);
        assertSame(cleanup, first.getCause());
        assertSame(cleanup, second.getCause());
        assertFalse(exporter.snapshot().delegateClosed());
        assertEquals(1, attempts.get());
    }

    /** 配置错误不转移或关闭delegate所有权，不把0当默认/无限。 */
    @Test void invalidConfigurationDoesNotTakeDelegateOwnership() {
        var actual = new ControlledExporter();
        assertThrows(IllegalArgumentException.class, () -> new BoundedTraceExporter(actual, 0, Duration.ofSeconds(1)));
        assertThrows(IllegalArgumentException.class, () -> new BoundedTraceExporter(actual, 1, Duration.ZERO));
        assertThrows(IllegalArgumentException.class, () -> new BoundedTraceExporter(actual, 1, Duration.ofMinutes(6)));
        assertEquals(0, actual.closes.get());
    }

    private static SpanData span() {
        return new SpanData(new TraceContext("1".repeat(32), "2".repeat(16), null), "export",
                TraceSpanKind.INTERNAL, Instant.EPOCH, Instant.EPOCH, Map.of("phase", "test"), null);
    }

    /** 无线程/端口的受控实际出口阶段，不提前完成。 */
    private static final class ControlledExporter implements TraceExporter {
        /** 实际stage由测试显式结束。 */
        private final List<CompletableFuture<Void>> work = new ArrayList<>();
        /** 精确关闭次数。 */
        private final AtomicInteger closes = new AtomicInteger();
        @Override public CompletableFuture<Void> export(final SpanData data) {
            var actual = new CompletableFuture<Void>(); work.add(actual); return actual;
        }
        @Override public void close() { closes.incrementAndGet(); }
    }

    /** 自定义阶段只通过显式完成回调提供观察。 */
    private static final class CallbackCompletion extends CompletableFuture<Void> {
        private int observations;

        @Override public Future.State state() {
            throw new UnsupportedOperationException("use completion callback");
        }

        @Override public CompletableFuture<Void> whenComplete(final BiConsumer<? super Void, ? super Throwable> action) {
            observations++;
            return super.whenComplete(action);
        }
    }

    /** 非法provider：不允许观察完成；包装器不能推断真实操作已结束。 */
    private static final class UnobservableCompletion extends CompletableFuture<Void> {
        @Override public CompletableFuture<Void> whenComplete(final BiConsumer<? super Void, ? super Throwable> action) {
            throw new IllegalStateException("completion observation rejected");
        }
    }
}
