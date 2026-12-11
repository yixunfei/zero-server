package group.zn.zero.outbox.kafka;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.fail;
import group.zn.zero.game.persistence.WalletProjectionResult;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import org.apache.kafka.clients.consumer.ConsumerRecord;
import org.apache.kafka.clients.consumer.MockConsumer;
import org.apache.kafka.clients.consumer.OffsetResetStrategy;
import org.apache.kafka.common.TopicPartition;
import org.junit.jupiter.api.Test;

/** 消费失败、隔离失败和提交失败都不得跳过原 Kafka 位点。 @author zn */
final class KafkaWalletChangedConsumerTest {
    /** 独立测试分区。 */
    private final TopicPartition partition = new TopicPartition("wallet-test", 0);
    /** 固定的可信来源配置。 */
    private final KafkaOutboxSettings settings = new KafkaOutboxSettings("unused:9092", "wallet-test",
            "test", "source|域", "test-group", Duration.ofSeconds(1), Map.of(), Map.of());

    @Test void backendIllegalStateMustRetryOriginalBatchWithoutQuarantine() {
        FailingCommitConsumer mock = mock();
        AtomicBoolean unavailable = new AtomicBoolean(true);
        AtomicInteger applications = new AtomicInteger();
        try (var consumer = new KafkaWalletChangedConsumer(settings, event -> {
            if (unavailable.get()) throw new IllegalStateException("database unavailable");
            applications.incrementAndGet();
            return WalletProjectionResult.APPLIED;
        }, failures(failure -> fail("transient backend failure must not be quarantined")), mock)) {
            mock.poll(Duration.ZERO);
            byte[] payload = new WalletChangedEventCodec().encode(WalletChangedEventCodecTest.event(7));
            mock.schedulePollTask(() -> mock.addRecord(record(0, payload)));
            assertThrows(RuntimeException.class, () -> consumer.pollOnce(Duration.ofMillis(1)));
            assertEquals(0, mock.position(partition));
            assertNull(mock.committed(Set.of(partition)).get(partition));
            unavailable.set(false);
            mock.schedulePollTask(() -> mock.addRecord(record(0, payload)));
            assertEquals(1, consumer.pollOnce(Duration.ofMillis(1)));
            assertEquals(1, applications.get());
            assertEquals(1, mock.committed(Set.of(partition)).get(partition).offset());
        }
    }

    @Test void quarantineFailureRewindsNullAndEmptyPayloads() {
        FailingCommitConsumer mock = mock();
        AtomicBoolean unavailable = new AtomicBoolean(true);
        AtomicInteger isolated = new AtomicInteger();
        try (var consumer = new KafkaWalletChangedConsumer(settings, event -> {
            fail("invalid event cannot reach projection"); return WalletProjectionResult.APPLIED;
        }, failures(failure -> {
            if (unavailable.get()) throw new IllegalStateException("isolation unavailable");
            assertTrue(failure.rawEvidence().equals("null:") || failure.rawEvidence().equals("bytes:0:"));
            isolated.incrementAndGet();
        }), mock)) {
            mock.poll(Duration.ZERO);
            mock.schedulePollTask(() -> { mock.addRecord(record(0, null)); mock.addRecord(record(1, new byte[0])); });
            assertThrows(RuntimeException.class, () -> consumer.pollOnce(Duration.ofMillis(1)));
            assertEquals(0, mock.position(partition));
            unavailable.set(false);
            mock.schedulePollTask(() -> { mock.addRecord(record(0, null)); mock.addRecord(record(1, new byte[0])); });
            assertEquals(0, consumer.pollOnce(Duration.ofMillis(1)));
            assertEquals(2, isolated.get());
            assertEquals(2, mock.committed(Set.of(partition)).get(partition).offset());
        }
    }

    @Test void commitFailureReplaysCompletedProjectionThroughIdempotencyPort() {
        FailingCommitConsumer mock = mock();
        AtomicInteger calls = new AtomicInteger();
        try (var consumer = new KafkaWalletChangedConsumer(settings, event -> {
            return calls.incrementAndGet() == 1 ? WalletProjectionResult.APPLIED : WalletProjectionResult.DUPLICATE;
        }, failures(failure -> fail("valid event")), mock)) {
            mock.poll(Duration.ZERO);
            byte[] payload = new WalletChangedEventCodec().encode(WalletChangedEventCodecTest.event(7));
            mock.schedulePollTask(() -> mock.addRecord(record(0, payload)));
            mock.failCommit = true;
            assertThrows(org.apache.kafka.clients.consumer.CommitFailedException.class,
                    () -> consumer.pollOnce(Duration.ofMillis(1)));
            assertEquals(0, mock.position(partition));
            mock.failCommit = false;
            mock.schedulePollTask(() -> mock.addRecord(record(0, payload)));
            assertEquals(0, consumer.pollOnce(Duration.ofMillis(1)));
            assertEquals(2, calls.get());
        }
    }

    private group.zn.zero.game.persistence.WalletConsumerFailurePort failures(
            java.util.function.Consumer<group.zn.zero.game.persistence.WalletConsumerFailure> recorder) {
        return new group.zn.zero.game.persistence.WalletConsumerFailurePort() {
            @Override public int beginAttempt(group.zn.zero.game.persistence.WalletConsumerFailure record) { return 1; }
            @Override public void retry(group.zn.zero.game.persistence.WalletConsumerFailure record, Duration delay) { }
            @Override public void applied(group.zn.zero.game.persistence.WalletConsumerFailure record) { }
            @Override public void record(group.zn.zero.game.persistence.WalletConsumerFailure record) { recorder.accept(record); }
        };
    }

    private FailingCommitConsumer mock() {
        var mock = new FailingCommitConsumer();
        mock.updateBeginningOffsets(Map.of(partition, 0L));
        mock.schedulePollTask(() -> { mock.rebalance(List.of(partition)); mock.seek(partition, 0); });
        return mock;
    }

    private ConsumerRecord<String, byte[]> record(long offset, byte[] value) {
        return new ConsumerRecord<>(partition.topic(), partition.partition(), offset,
                WalletChangedEventCodecTest.event(7).kafkaKey(), value);
    }
    /** 仅在明确窗口丢弃 offset 提交，模拟副作用提交后的 Kafka 故障。 */
    private static final class FailingCommitConsumer extends MockConsumer<String, byte[]> {
        /** 测试控制的提交故障窗口。 */
        private boolean failCommit;
        private FailingCommitConsumer() { super(OffsetResetStrategy.NONE); }
        @Override public synchronized void commitSync(Map<TopicPartition, org.apache.kafka.clients.consumer.OffsetAndMetadata> offsets) {
            if (failCommit) throw new org.apache.kafka.clients.consumer.CommitFailedException();
            super.commitSync(offsets);
        }
    }

}
