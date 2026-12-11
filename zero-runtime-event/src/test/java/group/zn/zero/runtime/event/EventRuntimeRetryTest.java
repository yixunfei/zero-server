package group.zn.zero.runtime.event;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.config.MapZeroConfig;
import group.zn.zero.event.BasicZeroEvent;
import group.zn.zero.event.EventType;
import group.zn.zero.event.deadletter.InMemoryDeadLetterSink;
import group.zn.zero.event.handler.RetryingEventHandler;
import group.zn.zero.runtime.api.GameRuntime;
import group.zn.zero.runtime.assembly.RuntimeComposition;
import group.zn.zero.runtime.assembly.RuntimeProfile;
import group.zn.zero.runtime.bootstrap.RuntimeBasics;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;

/** 通过真实 runtime 装配验证重试执行域、顺序和最终死信。 @author zn */
class EventRuntimeRetryTest {
    /** 本批发布的只读事件。 */
    private static final BasicZeroEvent EVENT = new BasicZeroEvent("runtime-retry", EventType.INTERNAL, "trace-retry");

    @Test void asynchronousRetryPreservesManagedDomainsAndHandlerOrder() throws Exception {
        try (var runtime = runtime()) {
            runtime.start();
            var executors = runtime.require(RuntimeBasics.EXECUTORS);
            var bus = runtime.require(EventRuntime.EVENT_BUS);
            var first = new CompletableFuture<Void>();
            var entered = new CompletableFuture<Void>();
            var order = new CopyOnWriteArrayList<String>();
            var attempts = new AtomicInteger();
            var firstThread = new AtomicReference<String>();
            var policyThread = new AtomicReference<String>();
            var retryThread = new AtomicReference<String>();
            var nextThread = new AtomicReference<String>();
            var failure = new IllegalStateException("transient");
            bus.register(EventType.INTERNAL, event -> {
                order.add("before");
                return CompletableFuture.completedStage(null);
            }, -1);
            bus.register(EventType.INTERNAL, new RetryingEventHandler(event -> {
                int attempt = attempts.incrementAndGet();
                order.add("attempt-" + attempt);
                if (attempt == 1) {
                    firstThread.set(Thread.currentThread().getName());
                    entered.complete(null);
                    return first;
                }
                retryThread.set(Thread.currentThread().getName());
                return CompletableFuture.completedStage(null);
            }, 3, cause -> {
                assertSame(failure, cause);
                policyThread.set(Thread.currentThread().getName());
                return true;
            }, executors.logicExecutor()));
            bus.register(EventType.INTERNAL, event -> {
                order.add("after");
                nextThread.set(Thread.currentThread().getName());
                return CompletableFuture.completedStage(null);
            }, 1);
            var result = bus.publish(EVENT).toCompletableFuture();
            entered.get(5, TimeUnit.SECONDS);
            // 总线当前派发结束后才完成业务，明确由远程 IO 域触发回调。
            CompletableFuture.runAsync(() -> { }, executors.backgroundExecutor()).get(5, TimeUnit.SECONDS);
            CompletableFuture.runAsync(() -> first.completeExceptionally(failure), executors.remoteIoExecutor())
                    .get(5, TimeUnit.SECONDS);
            result.get(5, TimeUnit.SECONDS);
            assertEquals(List.of("before", "attempt-1", "attempt-2", "after"), order);
            assertDomain(firstThread.get(), "background");
            assertDomain(policyThread.get(), "remote-io");
            assertDomain(retryThread.get(), "logic");
            assertDomain(nextThread.get(), "background");
            assertTrue(sink(runtime).deadLetters().isEmpty());
        }
    }

    @Test void exhaustedRetryRecordsOneDeadLetterWithoutReplayingHandlerChain() {
        try (var runtime = runtime()) {
            runtime.start();
            var bus = runtime.require(EventRuntime.EVENT_BUS);
            var before = new AtomicInteger();
            var attempts = new AtomicInteger();
            var after = new AtomicInteger();
            bus.register(EventType.INTERNAL, event -> {
                before.incrementAndGet();
                return CompletableFuture.completedStage(null);
            }, -1);
            bus.register(EventType.INTERNAL, new RetryingEventHandler(event -> {
                attempts.incrementAndGet();
                return CompletableFuture.failedStage(new IllegalStateException("retry exhausted"));
            }, 3, cause -> true, runtime.require(RuntimeBasics.EXECUTORS).logicExecutor()));
            bus.register(EventType.INTERNAL, event -> {
                after.incrementAndGet();
                return CompletableFuture.completedStage(null);
            }, 1);
            assertThrows(ExecutionException.class, () -> bus.publish(EVENT).toCompletableFuture().get(5, TimeUnit.SECONDS));
            assertEquals(1, before.get());
            assertEquals(3, attempts.get());
            assertEquals(1, after.get());
            var letters = sink(runtime).deadLetters();
            assertEquals(1, letters.size());
            assertSame(EVENT, letters.getFirst().event());
            assertNotNull(letters.getFirst().errorCode());
        }
    }

    @Test void terminalSuccessDoesNotRequireAnOpenManagedRetryExecutor() throws Exception {
        ZeroRuntimeExecutors executors;
        try (var runtime = runtime()) {
            runtime.start();
            executors = runtime.require(RuntimeBasics.EXECUTORS);
            CompletableFuture.runAsync(() -> { }, executors.logicExecutor()).get(5, TimeUnit.SECONDS);
        }
        assertThrows(RejectedExecutionException.class, () -> executors.logicExecutor().execute(() -> { }));
        var handler = new RetryingEventHandler(event -> CompletableFuture.completedStage(null), 3,
                cause -> true, executors.logicExecutor());
        handler.handle(EVENT).toCompletableFuture().get(5, TimeUnit.SECONDS);
    }

    private static GameRuntime runtime() {
        return RuntimeComposition.builder(RuntimeProfile.local()).install(RuntimeBasics.module(
                new MapZeroConfig(Map.of()), () -> ZeroRuntimeExecutors.localPrototype("event-retry", 1)))
                .install(EventRuntime.module()).build();
    }

    private static InMemoryDeadLetterSink sink(final GameRuntime runtime) {
        return (InMemoryDeadLetterSink) runtime.require(EventRuntime.DEAD_LETTER_SINK);
    }

    private static void assertDomain(final String threadName, final String role) {
        assertNotNull(threadName);
        assertTrue(threadName.startsWith("event-retry-" + role + "-"), threadName);
    }
}
