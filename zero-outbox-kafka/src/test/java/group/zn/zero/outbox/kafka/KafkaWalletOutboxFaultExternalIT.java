package group.zn.zero.outbox.kafka;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import com.mongodb.client.MongoClients;
import com.mongodb.client.model.Updates;
import group.zn.zero.data.mongo.wallet.MongoWalletChangeProjection;
import group.zn.zero.data.mongo.wallet.MongoWalletConsumerFailures;
import group.zn.zero.data.mongo.wallet.MongoWalletOutboxStore;
import group.zn.zero.data.mongo.wallet.MongoWalletTransactions;
import group.zn.zero.game.persistence.BrokerReceipt;
import group.zn.zero.game.persistence.OutboxDispatcher;
import group.zn.zero.game.persistence.OutboxPublisher;
import group.zn.zero.game.persistence.WalletChangedEvent;
import group.zn.zero.game.persistence.WalletCommand;
import group.zn.zero.game.persistence.WalletDirection;
import java.time.Clock;
import java.time.Duration;
import java.util.Date;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicInteger;
import org.apache.kafka.clients.admin.AdminClient;
import org.apache.kafka.clients.admin.NewTopic;
import org.bson.Document;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;

/** 真 broker 写入后丢弃应用确认，验证 UNKNOWN 原事件重投与消费重启去重。 @author zn */
@EnabledIfEnvironmentVariable(named = "B3B_EXTERNAL_ACCEPT", matches = "true")
final class KafkaWalletOutboxFaultExternalIT {
    @Test void existingGroupOffsetOutsideRetentionFailsWithoutAutomaticReset() throws Exception {
        String suffix = UUID.randomUUID().toString().replace("-", "");
        String topic = "zero.test.wallet-retention." + suffix;
        String bootstrap = System.getenv("B3B_KAFKA_BOOTSTRAP");
        String group = "retention-group-" + suffix;
        var settings = new KafkaOutboxSettings(bootstrap, topic, "retention-producer", "source|域", group,
                Duration.ofSeconds(3), Map.of(), Map.of());
        try (var admin = AdminClient.create(Map.of("bootstrap.servers", bootstrap));
             var mongo = MongoClients.create(System.getenv("B3B_MONGO_URI"))) {
            admin.createTopics(List.of(new NewTopic(topic, 1, (short) 1))).all().get();
            var event = WalletChangedEventCodecTest.event(7);
            try (var publisher = new KafkaWalletChangedPublisher(settings)) {
                publisher.publish(event).toCompletableFuture().get(); publisher.publish(event).toCompletableFuture().get();
            }
            var partition = new org.apache.kafka.common.TopicPartition(topic, 0);
            admin.deleteRecords(Map.of(partition, org.apache.kafka.clients.admin.RecordsToDelete.beforeOffset(2))).all().get();
            admin.alterConsumerGroupOffsets(group, Map.of(partition, new org.apache.kafka.clients.consumer.OffsetAndMetadata(0))).all().get();
            var db = mongo.getDatabase("wallet_b3b_retention_" + suffix);
            try (var consumer = new KafkaWalletChangedConsumer(settings, new MongoWalletChangeProjection(mongo, db.getName()),
                    new MongoWalletConsumerFailures(db))) {
                org.junit.jupiter.api.Assertions.assertThrows(org.apache.kafka.clients.consumer.OffsetOutOfRangeException.class, () -> {
                    for (int i = 0; i < 15; i++) consumer.pollOnce(Duration.ofSeconds(1));
                });
            }
            assertEquals(0, admin.listConsumerGroupOffsets(group).partitionsToOffsetAndMetadata().get().get(partition).offset());
            assertEquals(0, db.getCollection("wallet_event_inbox").countDocuments());
        }
    }

    @Test
    @EnabledIfEnvironmentVariable(named = "B3B_BROKER_PAUSE_ACCEPT", matches = "true")
    void pausedIsolatedBrokerKeepsWalletCommittedAndRecoversOriginalOutbox() throws Exception {
        String bootstrap = System.getenv("B3B_KAFKA_BOOTSTRAP");
        assertEquals("127.0.0.1:29092", bootstrap, "pause fixture must use the dedicated B3b broker");
        String suffix = UUID.randomUUID().toString().replace("-", "");
        String topic = "zero.test.wallet-pause." + suffix;
        try (var admin = AdminClient.create(Map.of("bootstrap.servers", bootstrap))) {
            admin.createTopics(List.of(new NewTopic(topic, 1, (short) 1))).all().get();
        }
        var settings = new KafkaOutboxSettings(bootstrap, topic, "pause-test", "pause-source",
                "pause-group-" + suffix, Duration.ofSeconds(2), Map.of(), Map.of());
        try (var mongo = MongoClients.create(System.getenv("B3B_MONGO_URI"));
             var publisher = new KafkaWalletChangedPublisher(settings)) {
            var db = mongo.getDatabase("wallet_b3b_pause_" + suffix);
            var wallet = new MongoWalletTransactions(mongo, db.getName(), Set.of("gold"), "pause-source");
            var command = new WalletCommand("realm", 7, "gold", "pause", WalletDirection.CREDIT, 5, "test", "b3b");
            wallet.apply(command);
            var store = new MongoWalletOutboxStore(db);
            var dispatcher = new OutboxDispatcher(store, publisher, Clock.systemUTC(), "pause-worker", Duration.ofSeconds(30), 1);
            try {
                docker("pause");
                assertEquals(0, dispatcher.dispatchOnce());
                assertEquals("UNKNOWN", db.getCollection("wallet_outbox").find().first().getString("lastPublishOutcome"));
                assertEquals(1, db.getCollection("wallet_ledger").countDocuments());
                assertEquals(5L, db.getCollection("wallet_accounts").find().first().getLong("balanceMinor"));
            } finally { docker("unpause"); }
            db.getCollection("wallet_outbox").updateOne(new Document(), Updates.set("nextAttemptAt", new Date(0)));
            assertEquals(1, dispatcher.dispatchOnce());
            assertEquals("PUBLISHED", db.getCollection("wallet_outbox").find().first().getString("status"));
        }
    }

    private void docker(String operation) throws Exception {
        Process process = new ProcessBuilder("docker", operation, "zero-wallet-b3b-20261024-kafka-1")
                .redirectErrorStream(true).start();
        assertTrue(process.waitFor(20, java.util.concurrent.TimeUnit.SECONDS), "B3b Docker operation timeout");
        assertEquals(0, process.exitValue(), "B3b Docker operation failed");
    }

    @Test void acknowledgedBrokerWriteWithLostApplicationAckReplaysOriginalEvent() throws Exception {
        String suffix = UUID.randomUUID().toString().replace("-", "");
        String topic = "zero.test.wallet-fault." + suffix;
        String bootstrap = System.getenv("B3B_KAFKA_BOOTSTRAP");
        var settings = new KafkaOutboxSettings(bootstrap, topic, "fault-producer", "fault-source",
                "fault-consumer-" + suffix, Duration.ofSeconds(2), Map.of(), Map.of());
        try (var admin = AdminClient.create(Map.of("bootstrap.servers", bootstrap))) {
            admin.createTopics(List.of(new NewTopic(topic, 1, (short) 1))).all().get();
        }
        try (var mongo = MongoClients.create(System.getenv("B3B_MONGO_URI"));
             var publisher = new KafkaWalletChangedPublisher(settings)) {
            var db = mongo.getDatabase("wallet_b3b_fault_" + suffix);
            var wallet = new MongoWalletTransactions(mongo, db.getName(), Set.of("gold"), "fault-source");
            var command = new WalletCommand("realm", 7, "gold", "fault", WalletDirection.CREDIT, 5, "test", "b3b");
            wallet.apply(command);
            var store = new MongoWalletOutboxStore(db);
            OutboxPublisher lostAck = new OutboxPublisher() {
                @Override public java.util.concurrent.CompletionStage<BrokerReceipt> publish(WalletChangedEvent event) {
                    publisher.publish(event).toCompletableFuture().join();
                    return CompletableFuture.failedFuture(new OutboxDispatcher.UnknownPublishResultException("injected after broker ack"));
                }
                @Override public void close() { }
            };
            var failed = new OutboxDispatcher(store, lostAck, Clock.systemUTC(), "lost-ack", Duration.ofSeconds(30), 1);
            assertEquals(0, failed.dispatchOnce());
            var pending = db.getCollection("wallet_outbox").find().first();
            assertEquals("UNKNOWN", pending.getString("lastPublishOutcome"));
            assertEquals("RETRY_WAIT", pending.getString("status"));
            var original = store.find("fault-source", command.idempotencyKey()).orElseThrow();
            db.getCollection("wallet_outbox").updateOne(new Document("_id", command.idempotencyKey()), Updates.set("nextAttemptAt", new Date(0)));
            assertEquals(1, new OutboxDispatcher(store, publisher, Clock.systemUTC(), "recovered", Duration.ofSeconds(30), 1).dispatchOnce());
            assertEquals(original, store.find("fault-source", command.idempotencyKey()).orElseThrow());
            var projection = new MongoWalletChangeProjection(mongo, db.getName());
            var records = new AtomicInteger();
            try (var consumer = new KafkaWalletChangedConsumer(settings, event -> {
                records.incrementAndGet(); return projection.apply(event);
            }, new MongoWalletConsumerFailures(db))) {
                for (int i = 0; i < 15 && records.get() < 2; i++) consumer.pollOnce(Duration.ofSeconds(1));
            }
            assertEquals(2, records.get());
            publisher.publish(original).toCompletableFuture().join();
            try (var restarted = new KafkaWalletChangedConsumer(settings, event -> {
                records.incrementAndGet(); return projection.apply(event);
            }, new MongoWalletConsumerFailures(db))) {
                for (int i = 0; i < 15 && records.get() < 3; i++) restarted.pollOnce(Duration.ofSeconds(1));
            }
            assertEquals(3, records.get());
            assertEquals(1, db.getCollection("wallet_event_inbox").countDocuments());
            assertEquals(1L, db.getCollection("wallet_change_projection").find().first().getLong("observedEventCount"));
        }
    }
}
