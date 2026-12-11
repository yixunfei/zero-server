const serviceLeaseWatchesJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;

/** Bounded actual waiting, with independent admission and one timer per admitted waiter. @author zn */
final class ServiceLeaseWatches {
    private final int capacity;
    private final Set<Waiter> waiters = new LinkedHashSet<>();

    private static final class Waiter {
        private final CompletableFuture<JsonObject> result = new CompletableFuture<>();
        private ScheduledFuture<?> timeout;
    }

    ServiceLeaseWatches(final int capacity) { this.capacity = capacity; }

    synchronized CompletionStage<JsonObject> await(final ScheduledExecutorService timer, final int waitMillis,
            final JsonObject unchanged, final CompletionStage<Void> disconnected) {
        if (waiters.size() == capacity) return CompletableFuture.completedStage(ServiceLeaseProtocol.result("busy"));
        var waiter = new Waiter();
        waiter.timeout = timer.schedule(() -> finish(waiter, unchanged), waitMillis, TimeUnit.MILLISECONDS);
        waiters.add(waiter);
        disconnected.whenComplete((ignored, failure) -> finish(waiter, ServiceLeaseProtocol.result("closed")));
        return waiter.result.minimalCompletionStage();
    }

    void finishAll(final JsonObject result) {
        List<Waiter> pending;
        synchronized (this) {
            pending = List.copyOf(waiters);
            waiters.clear();
        }
        pending.forEach(waiter -> complete(waiter, result));
    }

    private void finish(final Waiter waiter, final JsonObject result) {
        synchronized (this) {
            if (!waiters.remove(waiter)) return;
        }
        complete(waiter, result);
    }

    private static void complete(final Waiter waiter, final JsonObject result) {
        waiter.timeout.cancel(false);
        waiter.result.complete(result);
    }
}
''';
