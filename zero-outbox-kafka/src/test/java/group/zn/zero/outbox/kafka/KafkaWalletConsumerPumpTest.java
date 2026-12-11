package group.zn.zero.outbox.kafka;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertNull;
import java.time.Duration;
import java.util.ArrayDeque;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.apache.kafka.clients.consumer.ConsumerRecord;
import org.apache.kafka.clients.consumer.MockConsumer;
import org.apache.kafka.clients.consumer.OffsetResetStrategy;
import org.apache.kafka.common.TopicPartition;
import org.junit.jupiter.api.Test;

/** 验证数据库阻塞期间仍 poll、分区独立推进，以及撤销后不提交旧位点。 @author zn */
final class KafkaWalletConsumerPumpTest {
    @Test void unavailableFailureStoreKeepsOriginalPartitionPausedWhileOthersCommit() {
        var first = new TopicPartition("test", 0);
        var second = new TopicPartition("test", 1);
        try (var consumer = new MockConsumer<String, byte[]>(OffsetResetStrategy.NONE)) {
            consumer.assign(List.of(first, second)); consumer.seek(first, 0); consumer.seek(second, 0);
            consumer.addRecord(new ConsumerRecord<>("test", 0, 0, "key", new byte[0]));
            consumer.addRecord(new ConsumerRecord<>("test", 1, 0, "key", new byte[0]));
            var jobs = new ArrayDeque<Runnable>();
            var pump = new KafkaWalletConsumerPump(consumer, record -> {
                if (record.partition() == 0) throw new IllegalStateException("Mongo unavailable");
                return 1;
            }, jobs::add);
            pump.tick(Duration.ZERO); pump.tick(Duration.ZERO);
            while (!jobs.isEmpty()) jobs.removeFirst().run();
            pump.tick(Duration.ZERO); pump.tick(Duration.ZERO);
            assertNull(consumer.committed(Set.of(first)).get(first));
            assertEquals(1, consumer.committed(Set.of(second)).get(second).offset());
            assertTrue(consumer.paused().contains(first));
        }
    }

    @Test void blockedPartitionKeepsPollingWhileOtherPartitionCommits() {
        var first = new TopicPartition("test", 0);
        var second = new TopicPartition("test", 1);
        try (var consumer = new MockConsumer<String, byte[]>(OffsetResetStrategy.NONE)) {
            consumer.assign(List.of(first, second));
            consumer.seek(first, 0); consumer.seek(second, 0);
            consumer.addRecord(new ConsumerRecord<>("test", 0, 0, "key", new byte[]{1}));
            consumer.addRecord(new ConsumerRecord<>("test", 1, 0, "key", new byte[]{2}));
            var jobs = new ArrayDeque<Runnable>();
            var pump = new KafkaWalletConsumerPump(consumer, record -> 1, jobs::add);
            pump.tick(Duration.ZERO); pump.tick(Duration.ZERO);
            assertEquals(2, jobs.size());
            assertEquals(Set.of(first, second), consumer.paused());
            jobs.removeLast().run();
            pump.tick(Duration.ZERO);
            long committed = consumer.committed(Set.of(first, second)).values().stream().filter(java.util.Objects::nonNull).count();
            assertEquals(1, committed);
            assertEquals(1, jobs.size());
            jobs.removeFirst().run(); pump.tick(Duration.ZERO);
            assertEquals(1, consumer.committed(Set.of(first)).get(first).offset());
            assertEquals(1, consumer.committed(Set.of(second)).get(second).offset());
        }
    }

    @Test void revokedWorkCannotCommitAfterReassignment() {
        var partition = new TopicPartition("test", 0);
        try (var consumer = new MockConsumer<String, byte[]>(OffsetResetStrategy.NONE)) {
            consumer.assign(List.of(partition)); consumer.seek(partition, 0);
            consumer.addRecord(new ConsumerRecord<>("test", 0, 0, "key", new byte[0]));
            var jobs = new ArrayDeque<Runnable>();
            var pump = new KafkaWalletConsumerPump(consumer, record -> 1, jobs::add);
            pump.tick(Duration.ZERO); pump.tick(Duration.ZERO);
            pump.revoke(List.of(partition));
            jobs.removeFirst().run();
            pump.tick(Duration.ZERO);
            assertNull(consumer.committed(Set.of(partition)).get(partition));
        }
    }
}
