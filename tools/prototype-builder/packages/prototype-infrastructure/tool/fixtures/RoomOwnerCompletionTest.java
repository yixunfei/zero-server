package group.zn.zero.prototype;

import static org.junit.jupiter.api.Assertions.*;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;

/** 真正生成owner的有限调度回归；测试自己取得并关闭执行器，无provider。 @author zn */
final class RoomOwnerCompletionTest {
    @Test void idleCompletionRunsOnceOnTheOriginalOwnerThread() throws Exception {
        try (var f = new Fixture()) {
            var original = new AtomicReference<Thread>(); var count = new AtomicInteger();
            f.owner.submitValue(() -> { original.set(Thread.currentThread()); return null; }).toCompletableFuture().get(3, TimeUnit.SECONDS);
            var done = f.owner.submitCompletion(() -> {
                assertSame(original.get(), Thread.currentThread()); count.incrementAndGet();
                return Protocol.ok("completed", null);
            }).toCompletableFuture().get(3, TimeUnit.SECONDS);
            assertTrue(done.path("ok").asBoolean()); assertEquals(1, count.get());
        }
    }
    @Test void fullNormalQueueStillDrainsCompletionBeforeAnyCapacityCanBeStolen() throws Exception {
        try (var f = new Fixture()) {
            var held = f.block(); var count = new AtomicInteger();
            var ordinary = new ArrayList<CompletionStage<Object>>();
            for (int i = 0; i < 4; i++) ordinary.add(f.owner.submitValue(() -> null));
            var completed = f.owner.submitCompletion(() -> { count.incrementAndGet(); return Protocol.ok("done", null); });
            assertFalse(completed.toCompletableFuture().isDone());
            held.complete(null);
            assertTrue(completed.toCompletableFuture().get(3, TimeUnit.SECONDS).path("ok").asBoolean());
            for (var task : ordinary) task.toCompletableFuture().get(3, TimeUnit.SECONDS);
            assertEquals(1, count.get());
        }
    }
    @Test void arrivalDuringDrainHasOneExecutionAndNoLostWakeup() throws Exception {
        try (var f = new Fixture()) {
            var entered = new CompletableFuture<Void>(); var release = new CompletableFuture<Void>();
            var thread = new AtomicReference<Thread>(); var count = new AtomicInteger();
            var first = f.owner.submitCompletion(() -> {
                thread.set(Thread.currentThread()); entered.complete(null); release.get(3, TimeUnit.SECONDS);
                count.incrementAndGet(); return Protocol.ok("first", null);
            });
            entered.get(3, TimeUnit.SECONDS); var rest = new ArrayList<CompletionStage<?>>();
            try {
                for (int i = 0; i < 64; i++) rest.add(f.owner.submitCompletion(() -> {
                    assertSame(thread.get(), Thread.currentThread()); count.incrementAndGet(); return Protocol.ok("next", null);
                }));
            } finally { release.complete(null); }
            first.toCompletableFuture().get(3, TimeUnit.SECONDS);
            for (var task : rest) task.toCompletableFuture().get(3, TimeUnit.SECONDS);
            f.owner.submitValue(() -> null).toCompletableFuture().get(3, TimeUnit.SECONDS);
            assertEquals(65, count.get());
        }
    }
    @Test void completionBudgetAndCloseAlwaysCompleteEveryFuture() throws Exception {
        try (var f = new Fixture()) {
            var held = f.block(); var tasks = new ArrayList<CompletionStage<?>>(); var count = new AtomicInteger();
            CompletionStage<?> closing;
            try {
                for (int i = 0; i < 1024; i++) tasks.add(f.owner.submitCompletion(() -> {
                    count.incrementAndGet(); return Protocol.ok("not-run", null);
                }));
                var rejected = f.owner.submitCompletion(() -> Protocol.ok("overflow", null));
                assertThrows(CompletionException.class, () -> rejected.toCompletableFuture().join());
                closing = f.owner.closeAfterDrain(() -> {
                    assertEquals(1024, count.get()); return Protocol.ok("closed", null);
                });
                assertFalse(closing.toCompletableFuture().isDone());
                assertSame(closing, f.owner.closeAfterDrain(() -> { throw new AssertionError("duplicate cleanup"); }));
            } finally { held.complete(null); }
            for (var task : tasks) task.toCompletableFuture().get(3, TimeUnit.SECONDS);
            closing.toCompletableFuture().get(3, TimeUnit.SECONDS); assertEquals(1024, count.get());
            assertThrows(CompletionException.class,
                    () -> f.owner.submitCompletion(() -> Protocol.ok("closed", null)).toCompletableFuture().join());
        }
    }
    @Test void closeControlRunsAfterQueuedCommandsAndCompletionsAndRejectsNewWork() throws Exception {
        try (var f = new Fixture()) {
            var held = f.block(); var count = new AtomicInteger();
            var ordinary = new ArrayList<CompletionStage<?>>();
            for (int i = 0; i < 4; i++) ordinary.add(f.owner.submitValue(count::incrementAndGet));
            var completion = f.owner.submitCompletion(() -> { count.incrementAndGet(); return Protocol.ok("saved", null); });
            var closing = f.owner.closeAfterDrain(() -> {
                assertEquals(5, count.get()); count.incrementAndGet(); return Protocol.ok("closed", null);
            });
            assertEquals("ROOM_UNAVAILABLE", f.owner.submit(() -> { count.addAndGet(100); return Protocol.ok("bad", null); })
                    .toCompletableFuture().get(3, TimeUnit.SECONDS).path("code").asText());
            assertThrows(CompletionException.class, () -> f.owner.submitValue(() -> count.addAndGet(100)).toCompletableFuture().join());
            assertThrows(CompletionException.class, () -> f.owner.submitCompletion(() -> {
                count.addAndGet(100); return Protocol.ok("bad", null);
            }).toCompletableFuture().join());
            held.complete(null);
            for (var task : ordinary) task.toCompletableFuture().get(3, TimeUnit.SECONDS);
            completion.toCompletableFuture().get(3, TimeUnit.SECONDS); closing.toCompletableFuture().get(3, TimeUnit.SECONDS);
            assertEquals(6, count.get());
        }
    }
    @Test void callbackExceptionDoesNotDropItsSuccessor() throws Exception {
        try (var f = new Fixture()) {
            var failed = f.owner.submitCompletion(() -> { throw new IllegalStateException("controlled"); });
            assertThrows(CompletionException.class, () -> failed.toCompletableFuture().join());
            var next = f.owner.submitCompletion(() -> Protocol.ok("next", null)).toCompletableFuture().get(3, TimeUnit.SECONDS);
            assertTrue(next.path("ok").asBoolean());
        }
    }
    @Test void shutdownAndUnsafeExecutorAreExplicitlyRejected() {
        var pool = new ThreadPoolExecutor(1, 1, 0, TimeUnit.MILLISECONDS, new ArrayBlockingQueue<>(4));
        try {
            var owner = new RoomOwner(pool); pool.shutdown();
            assertThrows(CompletionException.class,
                    () -> owner.submitCompletion(() -> Protocol.ok("stopped", null)).toCompletableFuture().join());
            assertThrows(CompletionException.class,
                    () -> owner.closeAfterDrain(() -> Protocol.ok("needs-owner", null)).toCompletableFuture().join());
        } finally { pool.shutdownNow(); }
        for (var policy : List.of(new ThreadPoolExecutor.CallerRunsPolicy(), new ThreadPoolExecutor.DiscardPolicy())) {
            var unsafe = new ThreadPoolExecutor(1, 1, 0, TimeUnit.MILLISECONDS, new ArrayBlockingQueue<>(4), policy);
            try { assertThrows(IllegalArgumentException.class, () -> new RoomOwner(unsafe)); }
            finally { unsafe.shutdownNow(); }
        }
        var parallel = new ThreadPoolExecutor(2, 2, 0, TimeUnit.MILLISECONDS, new ArrayBlockingQueue<>(4));
        try { assertThrows(IllegalArgumentException.class, () -> new RoomOwner(parallel)); }
        finally { parallel.shutdownNow(); }
    }
    @Test void terminatedDedicatedExecutorAllowsQuiescentIdempotentClose() throws Exception {
        var pool = new ThreadPoolExecutor(1, 1, 0, TimeUnit.MILLISECONDS, new ArrayBlockingQueue<>(4));
        var owner = new RoomOwner(pool);
        owner.submitValue(() -> null).toCompletableFuture().get(3, TimeUnit.SECONDS);
        pool.shutdown(); assertTrue(pool.awaitTermination(3, TimeUnit.SECONDS));
        owner.close(); owner.close();
        assertThrows(CompletionException.class,
                () -> owner.submitCompletion(() -> Protocol.ok("late", null)).toCompletableFuture().join());
    }
    private static final class Fixture implements AutoCloseable {
        private final ThreadPoolExecutor executor = new ThreadPoolExecutor(1, 1, 0, TimeUnit.MILLISECONDS,
                new ArrayBlockingQueue<>(4), task -> new Thread(task, "completion-owner"), new ThreadPoolExecutor.AbortPolicy());
        private final RoomOwner owner = new RoomOwner(executor);
        private final ArrayList<CompletableFuture<Void>> releases = new ArrayList<>();
        private CompletableFuture<Void> block() throws Exception {
            var entered = new CompletableFuture<Void>(); var release = new CompletableFuture<Void>(); releases.add(release);
            owner.submitValue(() -> { entered.complete(null); release.get(3, TimeUnit.SECONDS); return null; });
            entered.get(3, TimeUnit.SECONDS); return release;
        }
        @Override public void close() throws Exception {
            releases.forEach(value -> value.complete(null)); owner.close(); executor.shutdown();
            assertTrue(executor.awaitTermination(3, TimeUnit.SECONDS));
        }
    }
}
