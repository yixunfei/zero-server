const serviceKafkaLogExportTestJava = r'''package group.zn.zero.prototype;

import group.zn.zero.log.LogLevel;
import group.zn.zero.log.LogOperation;
import group.zn.zero.log.LogResult;
import group.zn.zero.log.LogSource;
import group.zn.zero.log.LogType;
import group.zn.zero.log.ZeroLogRecord;
import java.time.Instant;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import java.util.function.BooleanSupplier;
import org.apache.kafka.clients.producer.MockProducer;
import org.apache.kafka.common.serialization.StringSerializer;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Exercises actual queue admission, failed completion and bounded cleanup. @author zn */
class ServiceKafkaLogExportTest {
    @Test void actualInFlightCountsAgainstCapacityAndExpiredCloseReleasesProducer() throws Exception {
        var producer = producer();
        var publisher = new ServiceKafkaLogPublisher(producer, "module.probe", "probe", 2, 50);
        try {
            publisher.offer(record());
            await(() -> producer.history().size() == 1);
            publisher.offer(record());
            publisher.offer(record());
            assertTrue(publisher.snapshot().inFlight());
            assertEquals(1, publisher.snapshot().queued());
            assertEquals(1, publisher.snapshot().rejected());
            assertThrows(IllegalStateException.class, publisher::close);
            await(() -> !publisher.snapshot().inFlight());
            assertEquals(2, publisher.snapshot().abandoned());
            assertEquals(0, publisher.snapshot().queued());
            assertTrue(producer.closed());
            publisher.offer(record());
            assertEquals(2, publisher.snapshot().rejected());
        } finally {
            publisher.close();
        }
    }

    @Test void aFailedSendDoesNotConsumeCapacityOrMarkTheNextRecordFailed() throws Exception {
        var producer = producer();
        try (var publisher = new ServiceKafkaLogPublisher(producer, "module.probe", "probe", 1, 5000)) {
            publisher.offer(record());
            await(() -> producer.history().size() == 1);
            assertTrue(producer.errorNext(new IllegalStateException("synthetic failure")));
            await(() -> publisher.snapshot().failed() == 1);
            publisher.offer(record());
            await(() -> producer.history().size() == 2);
            assertTrue(producer.completeNext());
            await(() -> publisher.snapshot().published() == 1);
            assertFalse(publisher.snapshot().inFlight());
            assertEquals(0, publisher.snapshot().rejected());
        }
        assertTrue(producer.closed());
    }

    private static MockProducer<String, String> producer() {
        return new MockProducer<>(false, null, new StringSerializer(), new StringSerializer());
    }

    private static ZeroLogRecord record() {
        return ZeroLogRecord.create(Instant.EPOCH, LogLevel.INFO, LogType.RUNTIME,
                new LogSource("role.probe", "test-instance", "module.probe"),
                new LogOperation("probe", LogResult.SUCCESS, null), "trace-probe", "synthetic", Map.of());
    }

    private static void await(final BooleanSupplier condition) throws InterruptedException {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
        while (!condition.getAsBoolean() && System.nanoTime() < deadline) Thread.sleep(5);
        assertTrue(condition.getAsBoolean());
    }
}
''';
