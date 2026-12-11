const serviceLogCollectionTestJava = r'''package group.zn.zero.prototype;

import com.sun.net.httpserver.HttpServer;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.apache.kafka.clients.consumer.ConsumerRecord;
import org.apache.kafka.clients.consumer.MockConsumer;
import org.apache.kafka.clients.consumer.OffsetAndMetadata;
import org.apache.kafka.clients.consumer.OffsetResetStrategy;
import org.apache.kafka.common.TopicPartition;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Exercises the generated commit boundary with an HTTP peer and Kafka consumer double. @author zn */
class ServiceLogCollectionTest {
    private static final TopicPartition PARTITION = new TopicPartition("logs", 0);
    private static final String RECORD = "{\"schemaVersion\":\"1\",\"message\":\"test\"}";
    private static final ServiceClickHouseLogWriter.Access ACCESS = new ServiceClickHouseLogWriter.Access("writer", "test-only");

    @Test void retriesUnconfirmedWritesAndCommitsOnlyAfterFullResponse() throws Exception {
        var writes = new AtomicInteger();
        var attempts = new AtomicInteger();
        var committed = new CountDownLatch(1);
        var firstClosed = new CountDownLatch(1);
        var body = new AtomicReference<String>();
        var http = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        http.createContext("/", exchange -> {
            try (exchange) {
                body.set(new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8));
                if (writes.getAndIncrement() == 0) exchange.getResponseHeaders().set("X-ClickHouse-Exception-Code", "1");
                exchange.sendResponseHeaders(200, -1);
            }
        });
        http.start();
        var spec = new ServiceLogCollectorRuntime.Spec("module", "service", "logs", "test", null,
                "kafka", "storage", address(http), "test.logs", 2, 1000);
        var prepared = new ServiceLogCollectorRuntime.Prepared(spec, Map.of(), ACCESS);
        var offset = new AtomicReference<OffsetAndMetadata>();
        try (var runtime = new ServiceLogCollectorRuntime()) {
            runtime.start(List.of(prepared), ignored -> {
                boolean first = attempts.getAndIncrement() == 0;
                var consumer = new MockConsumer<byte[], byte[]>(OffsetResetStrategy.EARLIEST) {
                    @Override public void commitSync(final Map<TopicPartition, OffsetAndMetadata> offsets, final Duration timeout) {
                        offset.set(offsets.get(PARTITION));
                        committed.countDown();
                    }
                    @Override public void close(final Duration timeout) {
                        super.close(timeout);
                        if (first) firstClosed.countDown();
                    }
                    @Override public void subscribe(final java.util.Collection<String> topics) {
                        super.subscribe(topics);
                        rebalance(List.of(PARTITION));
                        updateBeginningOffsets(Map.of(PARTITION, 0L));
                        addRecord(record(RECORD));
                    }
                };
                return consumer;
            });
            assertTrue(firstClosed.await(5, TimeUnit.SECONDS));
            assertNull(offset.get());
            assertTrue(committed.await(8, TimeUnit.SECONDS));
        } finally {
            http.stop(0);
        }
        assertEquals(1L, offset.get().offset());
        assertEquals(2, writes.get());
        assertTrue(body.get().contains("\"offset\":0"));
    }

    @Test void rejectsUnsupportedPayloadsAndErrorBodies() throws Exception {
        var requests = new AtomicInteger();
        var http = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        http.createContext("/", exchange -> {
            try (exchange) {
                requests.incrementAndGet();
                exchange.sendResponseHeaders(200, 1);
                exchange.getResponseBody().write(42);
            }
        });
        http.start();
        try (var writer = new ServiceClickHouseLogWriter(address(http), "test.logs", 1000, ACCESS)) {
            assertThrows(ServiceClickHouseLogWriter.InvalidRecord.class, () -> writer.write(record("{")));
            assertThrows(ServiceClickHouseLogWriter.InvalidRecord.class, () -> writer.write(record("{}")));
            assertThrows(ServiceClickHouseLogWriter.InvalidRecord.class, () -> writer.write(record("{\"schemaVersion\":1}")));
            assertThrows(ServiceClickHouseLogWriter.InvalidRecord.class, () -> writer.write(record("{\"schemaVersion\":\"2\"}")));
            assertThrows(ServiceClickHouseLogWriter.InvalidRecord.class, () -> writer.write(record("")));
            assertEquals(0, requests.get());
            assertThrows(java.io.IOException.class, () -> writer.write(record(RECORD)));
            assertEquals(1, requests.get());
        } finally {
            http.stop(0);
        }
    }

    private static ConsumerRecord<byte[], byte[]> record(final String value) {
        return new ConsumerRecord<>(PARTITION.topic(), PARTITION.partition(), 0L, null, value.getBytes(StandardCharsets.UTF_8));
    }

    private static String address(final HttpServer http) { return "http://127.0.0.1:" + http.getAddress().getPort(); }
}
''';
