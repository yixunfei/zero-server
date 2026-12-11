const serviceQuartzTaskTestJava = r'''package group.zn.zero.prototype;

import java.time.Instant;
import java.util.Date;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Checks UTC triggering and actual-stage admission with the selected scheduler. @author zn */
class ServiceQuartzTaskTest {
    @Test void calendarUsesUtcAndRejectsUnboundedDefault() {
        var trigger = org.quartz.TriggerBuilder.newTrigger()
                .startAt(Date.from(Instant.parse("2026-01-02T02:03:00Z")))
                .withSchedule(ServiceQuartzTask.schedule(2, 3, 4)).build();
        assertEquals("UTC", trigger.getTimeZone().getID());
        assertEquals("4 3 2 * * ?", trigger.getCronExpression());
        assertEquals(Date.from(Instant.parse("2026-01-02T02:03:04Z")),
                trigger.getFireTimeAfter(Date.from(Instant.parse("2026-01-02T02:03:03Z"))));
        assertThrows(IllegalArgumentException.class, () -> ServiceQuartzTask.schedule(-1, -1, -1));
    }

    @Test void actualQuartzFireSkipsBusyAndWaitsForUserStage() throws Exception {
        var active = new CompletableFuture<Void>();
        var entered = new CountDownLatch(1);
        var calls = new AtomicInteger();
        var ready = new AtomicBoolean(true);
        // Fixed current UTC minute gives one trigger per second throughout the minute.
        var now = java.time.ZonedDateTime.now(java.time.ZoneOffset.UTC);
        var minute = now.getSecond() >= 56 ? now.plusMinutes(1).getMinute() : now.getMinute();
        var task = new ServiceQuartzTask("test", ServiceQuartzTask.schedule(-1, minute, -1),
                Runnable::run, ready, () -> {
                    calls.incrementAndGet();
                    entered.countDown();
                    return active;
                });
        try {
            task.start();
            assertTrue(entered.await(7, TimeUnit.SECONDS));
            task.tick();
            assertEquals(1, calls.get());
            var closing = task.quiesce().toCompletableFuture();
            assertFalse(closing.isDone());
            active.completeExceptionally(new IllegalStateException("synthetic"));
            closing.get(4, TimeUnit.SECONDS);
            assertEquals(1, task.failureCount());
            task.tick();
            assertEquals(1, calls.get());
        } finally {
            active.complete(null);
            task.quiesce().toCompletableFuture().get(4, TimeUnit.SECONDS);
        }
    }
}
''';
