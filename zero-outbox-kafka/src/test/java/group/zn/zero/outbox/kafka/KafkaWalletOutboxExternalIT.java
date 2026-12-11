package group.zn.zero.outbox.kafka;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.mongodb.client.MongoClient;
import com.mongodb.client.MongoClients;
import group.zn.zero.data.mongo.wallet.MongoWalletChangeProjection;
import group.zn.zero.data.mongo.wallet.MongoWalletConsumerFailures;
import group.zn.zero.data.mongo.wallet.MongoWalletOutboxStore;
import group.zn.zero.data.mongo.wallet.MongoWalletOutboxMigration;
import group.zn.zero.data.mongo.wallet.MongoWalletTransactions;
import group.zn.zero.game.persistence.OutboxDispatcher;
import group.zn.zero.game.persistence.OutboxPublisher;
import group.zn.zero.game.persistence.WalletCommand;
import group.zn.zero.game.persistence.WalletDirection;
import java.time.Clock;
import java.time.Duration;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.Date;
import org.bson.Document;
import com.mongodb.client.model.Filters;
import org.apache.kafka.clients.admin.AdminClient;
import org.apache.kafka.clients.admin.NewTopic;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;

/** 独立 B3b 隔离环境的 Mongo→Outbox→Kafka→inbox 实链验收。 @author zn */
@EnabledIfEnvironmentVariable(named = "B3B_EXTERNAL_ACCEPT", matches = "true")
final class KafkaWalletOutboxExternalIT {
    @Test void outboxMigrationDryRunApplyAndResumePreserveAuthorityCollections() {
        String mongoUri = required("B3B_MONGO_URI");
        String databaseName = "wallet_b3b_migration_" + UUID.randomUUID().toString().replace("-", "");
        try (MongoClient client = MongoClients.create(mongoUri)) {
            var database = client.getDatabase(databaseName);
            String aggregateId = "5:realm1:74:gold";
            String eventId = aggregateId + "2:t1";
            database.getCollection("wallet_outbox").insertOne(new Document("_id", eventId)
                    .append("schemaVersion", 1).append("eventType", "WalletChanged").append("status", "PENDING")
                    .append("realmId", "realm").append("playerUid", 7L).append("currencyId", "gold")
                    .append("transactionId", "t1").append("direction", "CREDIT").append("amountMinor", 5L)
                    .append("reasonCode", "migration-test").append("sourceRef", "isolated-fixture")
                    .append("requestHash", "a".repeat(64)).append("balanceAfter", 5L).append("accountVersion", 1L)
                    .append("aggregateId", aggregateId).append("createdAt", new Date()));
            var migration = new MongoWalletOutboxMigration(database, "b3b-migration-source");
            assertThrows(IllegalStateException.class, () -> new MongoWalletOutboxStore(database));
            assertEquals(1, migration.migrateAll(true));
            assertEquals(1, database.getCollection("wallet_outbox").countDocuments(Filters.eq("schemaVersion", 1)));
            assertEquals(1, migration.migrateAll(false));
            assertEquals(0, migration.migrateAll(false));
            Document migrated = database.getCollection("wallet_outbox").find(new Document("_id", eventId)).first();
            assertEquals(2, migrated.getInteger("schemaVersion"));
            assertEquals("migrated", migrated.getString("traceOrigin"));
            assertEquals(1, new MongoWalletOutboxStore(database).find("b3b-migration-source", eventId)
                    .orElseThrow().eventSchemaVersion());
            assertEquals(0, database.getCollection("wallet_accounts").countDocuments());
            assertEquals(0, database.getCollection("wallet_ledger").countDocuments());
            assertEquals(0, database.getCollection("wallet_receipts").countDocuments());
        }
    }

    @Test void duplicateKafkaDeliveryProducesOneMongoProjection() throws Exception {
        String mongoUri = required("B3B_MONGO_URI");
        String kafka = required("B3B_KAFKA_BOOTSTRAP");
        String databaseName = "wallet_b3b_" + UUID.randomUUID().toString().replace("-", "");
        String sourceId = "b3b-test-" + UUID.randomUUID().toString().replace("-", "");
        String topic = "zero.test.wallet-changed." + UUID.randomUUID().toString().replace("-", "") + ".v1";
        createTopic(kafka, topic);
        try (MongoClient client = MongoClients.create(mongoUri);
             KafkaWalletChangedPublisher publisher = new KafkaWalletChangedPublisher(settings(kafka, topic, sourceId, "producer"))) {
            var database = client.getDatabase(databaseName);
            MongoWalletTransactions wallet = new MongoWalletTransactions(client, databaseName, Set.of("gold"), sourceId);
            WalletCommand command = new WalletCommand("realm", 7, "gold", UUID.randomUUID().toString(),
                    WalletDirection.CREDIT, 25, "acceptance", "external-b3b");
            assertEquals("APPLIED", wallet.apply(command).status().name());

            MongoWalletOutboxStore store = new MongoWalletOutboxStore(database);
            OutboxDispatcher dispatcher = new OutboxDispatcher(store, publisher, Clock.systemUTC(),
                    "b3b-test-worker", Duration.ofSeconds(30), 1);
            assertEquals(1, dispatcher.dispatchOnce());
            var event = store.find(sourceId, command.idempotencyKey()).orElseThrow();
            publisher.publish(event).toCompletableFuture().get();
            publisher.publish(event).toCompletableFuture().get();

            var consumerSettings = new KafkaOutboxSettings(kafka, topic, "consumer-" + databaseName,
                    sourceId, "wallet-projection-" + databaseName, Duration.ofSeconds(10), Map.of(),
                    Map.of());
            var projectionPort = new MongoWalletChangeProjection(client, databaseName);
            var received = new java.util.concurrent.atomic.AtomicInteger();
            try (KafkaWalletChangedConsumer consumer = new KafkaWalletChangedConsumer(consumerSettings,
                    value -> { received.incrementAndGet(); return projectionPort.apply(value); },
                    new MongoWalletConsumerFailures(database))) {
                int applied = 0;
                for (int i = 0; i < 15 && received.get() < 3; i++) applied += consumer.pollOnce(Duration.ofSeconds(1));
                assertEquals(1, applied);
                assertEquals(3, received.get());
            }
            assertEquals(1L, database.getCollection("wallet_event_inbox").countDocuments());
            var projection = database.getCollection("wallet_change_projection").find().first();
            assertTrue(projection != null);
            assertEquals(1L, projection.getLong("observedEventCount"));
            assertEquals(event.eventId(), projection.getString("eventId"));
            assertEquals(event.eventHash(), store.find(sourceId, event.eventId()).orElseThrow().eventHash());
        }
    }

    private KafkaOutboxSettings settings(String bootstrap, String topic, String source, String role) {
        return new KafkaOutboxSettings(bootstrap, topic, "b3b-" + role, source,
                "unused-group-" + role, Duration.ofSeconds(10), Map.of(), Map.of());
    }

    private void createTopic(String bootstrap, String topic) throws Exception {
        try (AdminClient admin = AdminClient.create(Map.of("bootstrap.servers", bootstrap))) {
            admin.createTopics(java.util.List.of(new NewTopic(topic, 3, (short) 1))).all().get();
        }
    }

    private String required(String name) {
        String value = System.getenv(name);
        if (value == null || value.isBlank()) throw new IllegalStateException(name + " is required");
        return value;
    }
}
