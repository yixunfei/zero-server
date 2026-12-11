package group.zn.zero.net;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityContextBridge;
import java.lang.reflect.Proxy;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CancellationException;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertSame;

/** 提交、异步完成、调用方取消和停止准入的预算契约。 @author zn */
class BoundedFrameHandlerTest {
    /** 不允许封装访问连接内部细节。 */
    private final IConnection connection = (IConnection) Proxy.newProxyInstance(
            IConnection.class.getClassLoader(), new Class<?>[] {IConnection.class},
            (proxy, method, args) -> { throw new AssertionError("unexpected connection access"); });
    /** 不可变样本。 */
    private final ProtocolFrame frame = new ProtocolFrame(1, 1, 0, new byte[0], new byte[0]);

    @Test void queuedAndAsyncWorkShareBudgetUntilActualCompletion() {
        var queue = new ArrayList<Runnable>();
        var pending = new CompletableFuture<List<ProtocolFrame>>();
        try (var gate = new BoundedFrameHandler((c, f) -> pending, queue::add, 1)) {
            var result = gate.handle(connection, frame).toCompletableFuture();
            assertEquals(1, queue.size());
            assertEquals(NetErrorCode.INBOUND_OVERFLOW, assertThrows(ZeroException.class,
                    () -> gate.handle(connection, frame)).errorCode());
            assertTrue(result.cancel(true));
            assertEquals(1, gate.inFlight());
            queue.removeFirst().run();
            assertEquals(1, gate.inFlight());
            gate.close();
            var cancelledDrain = gate.drained().toCompletableFuture();
            cancelledDrain.cancel(true);
            assertFalse(gate.drained().toCompletableFuture().isDone());
            assertEquals(NetErrorCode.HANDLER_CLOSED, assertThrows(ZeroException.class,
                    () -> gate.handle(connection, frame)).errorCode());
            pending.complete(List.of(frame));
            gate.drained().toCompletableFuture().join();
            assertEquals(0, gate.inFlight());
        }
    }

    @Test void responseListIsCopiedAndBudgetCanBeReused() {
        var response = new ArrayList<>(List.of(frame));
        try (var gate = new BoundedFrameHandler((c, f) -> CompletableFuture.completedFuture(response), Runnable::run, 1)) {
            var result = gate.handle(connection, frame).toCompletableFuture().join();
            response.clear();
            assertEquals(List.of(frame), result);
            assertThrows(UnsupportedOperationException.class, () -> result.add(frame));
            assertEquals(0, gate.inFlight());
            assertTrue(gate.handle(connection, frame).toCompletableFuture().join().isEmpty());
        }
    }

    /** 入队身份在实际执行时生效，匿名调用和执行器的原上下文保持隔离。 */
    @Test void admissionIdentitySurvivesExecutorHandoff() {
        var now = java.time.Instant.now();
        var identity = new SecurityContext("caller", now, now.plusSeconds(60), "tcp", "peer", "peer",
                "trace", "corr", java.util.Set.of(), java.util.Map.of());
        var queue = new ArrayList<Runnable>();
        var subjects = new ArrayList<String>();
        try (var gate = new BoundedFrameHandler((c, f) -> {
            subjects.add(SecurityContextBridge.current().map(SecurityContext::subject).orElse("anonymous"));
            return CompletableFuture.completedFuture(List.of());
        }, queue::add, 2)) {
            SecurityContextBridge.with(identity, () -> gate.handle(connection, frame));
            gate.handle(connection, frame);
            queue.removeFirst().run();
            SecurityContextBridge.with(identity, queue.removeFirst());
            assertEquals(List.of("caller", "anonymous"), subjects);
            assertTrue(SecurityContextBridge.current().isEmpty());
        }
    }

    @Test void allDelegateFailureModesReleaseExactlyOnce() {
        for (ServerFrameHandler handler : List.<ServerFrameHandler>of(
                (c, f) -> { throw new IllegalStateException("business"); },
                (c, f) -> null,
                (c, f) -> CompletableFuture.completedFuture(null),
                (c, f) -> CompletableFuture.failedFuture(new CancellationException()))) {
            try (var gate = new BoundedFrameHandler(handler, Runnable::run, 1)) {
                assertThrows(RuntimeException.class, () -> gate.handle(connection, frame).toCompletableFuture().join());
                assertEquals(0, gate.inFlight());
                gate.close();
                assertTrue(gate.drained().toCompletableFuture().isDone());
            }
        }
    }

    /** 返回的第三方集合在复制时失败，业务观察阶段必须带原因结束并归还名额。 */
    @Test void responseSnapshotErrorCompletesObserver() {
        var actual = new CompletableFuture<List<ProtocolFrame>>();
        try (var gate = new BoundedFrameHandler((c, f) -> actual, Runnable::run, 1)) {
            var result = gate.handle(connection, frame).toCompletableFuture();
            var failure = new AssertionError("invalid response list");
            actual.complete(new java.util.AbstractList<>() {
                @Override public ProtocolFrame get(final int index) { throw failure; }
                @Override public int size() { return 1; }
            });
            assertTrue(result.isCompletedExceptionally());
            var cause = (ZeroException) assertThrows(java.util.concurrent.CompletionException.class, result::join).getCause();
            assertEquals(NetErrorCode.HANDLER_FAILED, cause.errorCode());
            assertSame(failure, cause.getCause());
            assertEquals(0, gate.inFlight());
        }
    }

    @Test void rejectionDoesNotLeakAdmission() {
        try (var gate = new BoundedFrameHandler((c, f) -> CompletableFuture.completedFuture(List.of()),
                task -> { throw new RejectedExecutionException(); }, 1)) {
            assertThrows(RejectedExecutionException.class, () -> gate.handle(connection, frame));
            assertEquals(0, gate.inFlight());
        }
    }

    @Test void invalidInputsAndRepeatedCloseNeverReopen() {
        ServerFrameHandler handler = (c, f) -> CompletableFuture.completedFuture(List.of());
        assertThrows(IllegalArgumentException.class, () -> new BoundedFrameHandler(handler, Runnable::run, 0));
        assertThrows(NullPointerException.class, () -> new BoundedFrameHandler(null, Runnable::run, 1));
        assertThrows(NullPointerException.class, () -> new BoundedFrameHandler(handler, null, 1));
        try (var gate = new BoundedFrameHandler(handler, Runnable::run, 1)) {
            assertThrows(NullPointerException.class, () -> gate.handle(null, frame));
            assertThrows(NullPointerException.class, () -> gate.handle(connection, null));
            gate.close(); gate.close();
            assertTrue(gate.drained().toCompletableFuture().isDone());
            assertThrows(ZeroException.class, () -> gate.handle(connection, frame));
        }
    }

    @Test void expiredQueuedWorkNeverInvokesDelegateAndReleasesOnlyWhenDequeued() {
        var clock = new AtomicLong();
        var queue = new ArrayList<Runnable>();
        var calls = new AtomicInteger();
        try (var gate = new BoundedFrameHandler((c, f) -> {
            calls.incrementAndGet(); return CompletableFuture.completedFuture(List.of());
        }, queue::add, 1)) {
            var deadline = new RequestDeadline(Duration.ofMillis(1), clock::get);
            var result = gate.handle(connection, frame, deadline).toCompletableFuture();
            clock.set(1000000);
            assertEquals(1, gate.inFlight());
            gate.close();
            assertFalse(gate.drained().toCompletableFuture().isDone());
            queue.removeFirst().run();
            var failure = assertThrows(java.util.concurrent.CompletionException.class, result::join);
            assertEquals(NetErrorCode.REQUEST_TIMEOUT, ((ZeroException) failure.getCause()).errorCode());
            assertEquals(0, calls.get());
            assertEquals(0, gate.inFlight());
            assertTrue(gate.drained().toCompletableFuture().isDone());
        }
    }

    @Test void runningWorkKeepsPermitAfterDeadlineAndCallerCancellation() {
        var clock = new AtomicLong();
        var pending = new CompletableFuture<List<ProtocolFrame>>();
        var calls = new AtomicInteger();
        try (var gate = new BoundedFrameHandler((c, f) -> {
            calls.incrementAndGet(); return pending;
        }, Runnable::run, 1)) {
            var first = gate.handle(connection, frame, new RequestDeadline(Duration.ofMillis(1), clock::get))
                    .toCompletableFuture();
            clock.set(1000000);
            assertFalse(first.isDone());
            first.cancel(true);
            assertFalse(pending.isDone());
            assertEquals(1, gate.inFlight());
            assertEquals(NetErrorCode.INBOUND_OVERFLOW, assertThrows(ZeroException.class, () ->
                    gate.handle(connection, frame, new RequestDeadline(Duration.ofMillis(1), clock::get))).errorCode());
            pending.complete(List.of(frame));
            assertEquals(0, gate.inFlight());
            assertEquals(List.of(frame), gate.handle(connection, frame,
                    new RequestDeadline(Duration.ofMillis(1), clock::get)).toCompletableFuture().join());
            assertEquals(2, calls.get());
        }
    }

    @Test void distinctExplicitDeadlinesReachDelegateWithoutResetOrCrossTalk() {
        var clock = new AtomicLong();
        var first = new RequestDeadline(Duration.ofMillis(1), clock::get);
        var second = new RequestDeadline(Duration.ofMillis(2), clock::get);
        var received = new ArrayList<RequestDeadline>();
        var queue = new ArrayList<Runnable>();
        ServerFrameHandler delegate = new ServerFrameHandler() {
            @Override public java.util.concurrent.CompletionStage<List<ProtocolFrame>> handle(
                    final IConnection current, final ProtocolFrame request) {
                throw new AssertionError("deadline was dropped");
            }
            @Override public java.util.concurrent.CompletionStage<List<ProtocolFrame>> handle(
                    final IConnection current, final ProtocolFrame request, final RequestDeadline deadline) {
                received.add(deadline); return CompletableFuture.completedFuture(List.of());
            }
        };
        try (var gate = new BoundedFrameHandler(delegate, queue::add, 2)) {
            gate.handle(connection, frame, first);
            gate.handle(connection, frame, second);
            clock.set(500000);
            queue.removeFirst().run(); queue.removeFirst().run();
            assertSame(first, received.get(0));
            assertSame(second, received.get(1));
            assertEquals(500000, received.getFirst().remainingNanos());
            assertEquals(1500000, received.getLast().remainingNanos());
            assertEquals(0, gate.inFlight());
        }
    }

    @Test void expiredAdmissionAndDefaultAdapterNeverStartBusiness() {
        var clock = new AtomicLong();
        var deadline = new RequestDeadline(Duration.ofMillis(1), clock::get);
        ServerFrameHandler delegate = (c, f) -> { throw new AssertionError("expired work executed"); };
        clock.set(1000000);
        try (var gate = new BoundedFrameHandler(delegate, task -> {
            throw new AssertionError("expired work queued");
        }, 1)) {
            assertEquals(NetErrorCode.REQUEST_TIMEOUT, assertThrows(ZeroException.class,
                    () -> gate.handle(connection, frame, deadline)).errorCode());
            assertThrows(NullPointerException.class, () -> gate.handle(connection, frame, null));
            assertEquals(0, gate.inFlight());
        }
        assertEquals(NetErrorCode.REQUEST_TIMEOUT, assertThrows(ZeroException.class,
                () -> delegate.handle(connection, frame, deadline)).errorCode());
        assertThrows(NullPointerException.class, () -> delegate.handle(connection, frame, null));
    }
}
