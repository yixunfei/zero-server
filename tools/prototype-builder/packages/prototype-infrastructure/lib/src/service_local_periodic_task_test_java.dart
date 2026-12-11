const serviceLocalPeriodicTaskAssemblyTestJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** The generated owner binds user stages and waits for their real completion. @author zn */
class ServiceLocalPeriodicTaskAssemblyTest {
    @Test void selectedActionSkipsOverlapRecordsFailureAndDrains() throws Exception {
        var fixture = fixture();
        var selected = new AtomicReference<ServicePeriodicTask>();
        var calls = new AtomicInteger();
        var first = new CompletableFuture<Void>();
        var second = new CompletableFuture<Void>();
        var entered = new CountDownLatch(2);
        var app = ServiceApplication.forLocal(fixture.settings(), id -> resources -> {
            assertThrows(IllegalArgumentException.class, () -> resources.periodicTask("unselected-task"));
            if (id.equals(fixture.owner())) {
                var task = resources.periodicTask(fixture.module());
                selected.set(task);
                task.bind(() -> {
                    int invocation = calls.incrementAndGet();
                    entered.countDown();
                    return invocation == 1 ? first : second;
                });
                assertThrows(IllegalStateException.class, () -> task.bind(() -> CompletableFuture.completedFuture(null)));
                assertEquals(0, calls.get());
            }
            return (subject, request) -> new JsonObject();
        });
        try {
            long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
            while (entered.getCount() == 2 && System.nanoTime() < deadline) Thread.sleep(10);
            assertEquals(1, calls.get());
            Thread.sleep(90);
            assertEquals(1, calls.get());
            first.completeExceptionally(new IllegalStateException("synthetic task failure"));
            assertTrue(entered.await(3, TimeUnit.SECONDS));
            assertEquals(1, selected.get().failureCount());
            var closing = CompletableFuture.runAsync(app::close);
            Thread.sleep(60);
            assertFalse(closing.isDone());
            second.complete(null);
            closing.get(4, TimeUnit.SECONDS);
            Thread.sleep(60);
            assertEquals(2, calls.get());
        } finally {
            first.complete(null); second.complete(null); app.close();
        }
    }

    @Test void factoryFailureLeavesBoundActionUnstartedAndUnboundTaskSealed() throws Exception {
        var fixture = fixture();
        var calls = new AtomicInteger();
        assertThrows(IllegalStateException.class, () -> ServiceApplication.forLocal(fixture.settings(), id -> resources -> {
            if (!id.equals(fixture.owner())) return (subject, request) -> new JsonObject();
            resources.periodicTask(fixture.module()).bind(() -> {
                calls.incrementAndGet(); return CompletableFuture.completedFuture(null);
            });
            throw new IllegalStateException("synthetic factory rejection");
        }));
        assertEquals(0, calls.get());
        var selected = new AtomicReference<ServicePeriodicTask>();
        try (var app = ServiceApplication.forLocal(fixture.settings(), id -> resources -> {
            if (id.equals(fixture.owner())) selected.set(resources.periodicTask(fixture.module()));
            return (subject, request) -> new JsonObject();
        })) {
            assertEquals(0, selected.get().failureCount());
            assertThrows(IllegalStateException.class, () -> selected.get().bind(() -> CompletableFuture.completedFuture(null)));
        }
    }

    private static Fixture fixture() throws Exception {
        var original = ServiceSettings.load(null);
        assertTrue(ServiceLocalPeriodicTaskRuntime.prepare(List.of(), original).isEmpty());
        var prepared = ServiceLocalPeriodicTaskRuntime.prepare(ServiceApplication.SERVICES, original).getFirst();
        var values = new LinkedHashMap<>(original.snapshot());
        values.put(prepared.id() + ".runtime.maintenance.periodic.intervalMillis", "20");
        values.put(prepared.id() + ".runtime.maintenance.periodic.drainMillis", "3000");
        return new Fixture(prepared.id(), prepared.owner(), ServiceSettings.checked(values));
    }

    private record Fixture(String module, String owner, ServiceSettings settings) { }
}
''';
