package group.zn.zero.outbox.kafka;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import com.mongodb.client.MongoClients;
import com.mongodb.client.MongoDatabase;
import com.mongodb.client.model.Updates;
import group.zn.zero.data.mongo.wallet.MongoWalletChangeProjection;
import group.zn.zero.data.mongo.wallet.MongoWalletConsumerFailures;
import group.zn.zero.data.mongo.wallet.MongoWalletOutboxMigration;
import group.zn.zero.data.mongo.wallet.MongoWalletOutboxStore;
import group.zn.zero.data.mongo.wallet.MongoWalletTransactions;
import group.zn.zero.game.persistence.BrokerReceipt;
import group.zn.zero.game.persistence.OutboxClaim;
import group.zn.zero.game.persistence.OutboxReplayRequest;
import group.zn.zero.game.persistence.PublishOutcome;
import group.zn.zero.game.persistence.WalletChangedEvent;
import group.zn.zero.game.persistence.WalletCommand;
import group.zn.zero.game.persistence.WalletConsumerConflictException;
import group.zn.zero.game.persistence.WalletConsumerFailure;
import group.zn.zero.game.persistence.WalletConsumerRetryException;
import group.zn.zero.game.persistence.WalletDirection;
import group.zn.zero.game.persistence.WalletProjectionResult;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import org.bson.Document;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;

/** B3b 独立 Mongo 夹具的 fencing、重放、历史冲突和非空权威数据迁移验证。 @author zn */
@EnabledIfEnvironmentVariable(named = "B3B_EXTERNAL_ACCEPT", matches = "true")
final class MongoWalletOutboxSafetyExternalIT {
    @Test void retryBudgetSurvivesRestartAndQuarantineReplayResolvesInProjectionTransaction() {
        try (var client = MongoClients.create(System.getenv("B3B_MONGO_URI"))) {
            var db = client.getDatabase(databaseName());
            var wallet = new MongoWalletTransactions(client, db.getName(), Set.of("gold"), "safety");
            var command = command("quarantine"); wallet.apply(command);
            var event = new MongoWalletOutboxStore(db).find("safety", command.idempotencyKey()).orElseThrow();
            byte[] bytes = new WalletChangedEventCodec().encode(event);
            String rawHash = sha256(bytes);
            var record = new WalletConsumerFailure("wallet-change-projection-v1", "test", 0, 4, rawHash,
                    "CONSUMER_APPLY_UNKNOWN", "injected", "bytes:" + bytes.length + ":" + java.util.Base64.getEncoder().encodeToString(bytes),
                    event.kafkaKey(), event.sourceId(), event.eventId());
            var failures = new MongoWalletConsumerFailures(db);
            assertEquals(1, failures.beginAttempt(record));
            failures.retry(record, Duration.ofSeconds(30));
            var restarted = new MongoWalletConsumerFailures(db);
            assertThrows(WalletConsumerRetryException.class, () -> restarted.beginAttempt(record));
            db.getCollection("wallet_consumer_failures").updateOne(new Document(), Updates.set("nextAttemptAt", new Date(0)));
            assertEquals(2, restarted.beginAttempt(record));
            restarted.record(record);
            assertEquals(11, restarted.beginAttempt(record));
            assertEquals(0, db.getCollection("wallet_event_inbox").countDocuments());
            String failureId = db.getCollection("wallet_consumer_failures").find().first().getString("_id");
            var projection = new MongoWalletChangeProjection(client, db.getName());
            assertEquals(WalletProjectionResult.APPLIED, projection.replayQuarantined(failureId, rawHash, event, "request", "tester", "restored dependency"));
            assertEquals(WalletProjectionResult.DUPLICATE, projection.replayQuarantined(failureId, rawHash, event, "request", "tester", "restored dependency"));
            assertThrows(IllegalStateException.class, () -> projection.replayQuarantined(failureId, rawHash, event, "request", "other", "different audit"));
            assertEquals("RESOLVED", db.getCollection("wallet_consumer_failures").find().first().getString("status"));
            assertEquals(1, db.getCollection("wallet_event_inbox").countDocuments());
        }
    }

    @Test void concurrentProjectionAndClaimsHaveOneWinner() throws Exception {
        try (var client = MongoClients.create(System.getenv("B3B_MONGO_URI"));
             var executor = java.util.concurrent.Executors.newFixedThreadPool(4)) {
            var db = client.getDatabase(databaseName());
            var wallet = new MongoWalletTransactions(client, db.getName(), Set.of("gold"), "safety");
            var command = command("concurrent"); wallet.apply(command);
            var store = new MongoWalletOutboxStore(db);
            for (String field : List.of("nextAttemptAt", "leaseUntil")) {
                Document explain = db.runCommand(new Document("explain", new Document("find", "wallet_outbox")
                        .append("filter", new Document("status", field.equals("leaseUntil") ? "CLAIMED" : "PENDING"))
                        .append("hint", new Document("status", 1).append(field, 1).append("_id", 1)).append("limit", 1)));
                assertTrue(explain.toJson().contains("IXSCAN"));
                assertFalse(explain.toJson().contains("COLLSCAN"));
            }
            var claims = new ArrayList<java.util.concurrent.Future<List<OutboxClaim>>>();
            for (int i = 0; i < 4; i++) {
                String owner = "worker-" + i;
                claims.add(executor.submit(() -> store.claimDue(owner, Instant.now(), 1, Duration.ofSeconds(30))));
            }
            int winners = 0;
            for (var result : claims) winners += result.get().size();
            assertEquals(1, winners);
            var event = store.find("safety", command.idempotencyKey()).orElseThrow();
            var projection = new MongoWalletChangeProjection(client, db.getName());
            var results = new ArrayList<java.util.concurrent.Future<WalletProjectionResult>>();
            for (int i = 0; i < 8; i++) results.add(executor.submit(() -> projection.apply(event)));
            int applied = 0;
            for (var result : results) if (result.get() == WalletProjectionResult.APPLIED) applied++;
            assertEquals(1, applied);
            assertEquals(1L, db.getCollection("wallet_change_projection").find().first().getLong("observedEventCount"));
        }
    }

    private String sha256(byte[] value) {
        try { return java.util.HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256").digest(value)); }
        catch (java.security.NoSuchAlgorithmException impossible) { throw new IllegalStateException(impossible); }
    }

    @Test void staleLeaseCannotConfirmAndReplayStartsNewBudgetWithIdempotentAudit() {
        try (var client = MongoClients.create(System.getenv("B3B_MONGO_URI"))) {
            var db = client.getDatabase(databaseName());
            var wallet = new MongoWalletTransactions(client, db.getName(), Set.of("gold"), "safety");
            var command = command("lease"); wallet.apply(command);
            var store = new MongoWalletOutboxStore(db);
            var first = store.claimDue("a", Instant.now(), 1, Duration.ofMinutes(1)).getFirst();
            assertTrue(store.claimDue("b", Instant.now(), 1, Duration.ofMinutes(1)).isEmpty());
            db.getCollection("wallet_outbox").updateOne(new Document("_id", command.idempotencyKey()),
                    Updates.combine(Updates.set("leaseUntil", new Date(0)), Updates.set("attemptsInCycle", 9)));
            var second = store.claimDue("b", Instant.now(), 1, Duration.ofMinutes(1)).getFirst();
            assertFalse(store.markPublished(first, new BrokerReceipt("topic", 0, 1), Instant.now()));
            assertFalse(store.markDead(first, PublishOutcome.PERMANENT, "OLD", Instant.now()));
            assertTrue(store.markDead(second, PublishOutcome.UNKNOWN, "OUTBOX_PUBLISH_UNKNOWN", Instant.now()));
            var event = first.event();
            var request = new OutboxReplayRequest(event.sourceId(), event.eventId(), event.eventHash(), 0,
                    "request-1", "acceptance", "verify original-event replay");
            assertTrue(store.replayDead(request)); assertTrue(store.replayDead(request));
            var third = store.claimDue("c", Instant.now(), 1, Duration.ofMinutes(1)).getFirst();
            assertEquals(1, third.attemptsInCycle());
            assertEquals(3, third.attemptsTotal());
            assertEquals(event.eventHash(), third.event().eventHash());
            var stored = db.getCollection("wallet_outbox").find().first();
            assertEquals(1, stored.getInteger("replayGeneration"));
            assertEquals(1, stored.getList("replayAudit", Document.class).size());
            assertFalse(store.replayDead(new OutboxReplayRequest(event.sourceId(), event.eventId(), event.eventHash(), 0,
                    "request-2", "acceptance", "stale generation")));
            assertTrue(store.markPublished(third, new BrokerReceipt("topic", 0, 2), Instant.now()));
            assertFalse(store.replayDead(new OutboxReplayRequest(event.sourceId(), event.eventId(), event.eventHash(), 1,
                    "request-3", "acceptance", "requires force")));
            assertTrue(store.replayDead(new OutboxReplayRequest(event.sourceId(), event.eventId(), event.eventHash(), 1,
                    "request-3", "acceptance", "explicit retention repair", true)));
            assertEquals(event, store.claimDue("d", Instant.now(), 1, Duration.ofMinutes(1)).getFirst().event());
        }
    }

    @Test void outOfOrderAndHistoricalVersionConflictNeverRegressProjection() {
        try (var client = MongoClients.create(System.getenv("B3B_MONGO_URI"))) {
            var db = client.getDatabase(databaseName());
            var wallet = new MongoWalletTransactions(client, db.getName(), Set.of("gold"), "safety");
            var first = command("v1"); var second = command("v2"); wallet.apply(first); wallet.apply(second);
            var store = new MongoWalletOutboxStore(db);
            var e1 = store.find("safety", first.idempotencyKey()).orElseThrow();
            var e2 = store.find("safety", second.idempotencyKey()).orElseThrow();
            var projection = new MongoWalletChangeProjection(client, db.getName());
            assertEquals(WalletProjectionResult.APPLIED, projection.apply(e2));
            assertEquals(WalletProjectionResult.APPLIED, projection.apply(e1));
            assertEquals(WalletProjectionResult.DUPLICATE, projection.apply(e1));
            var conflicting = conflict(e1);
            assertThrows(WalletConsumerConflictException.class, () -> projection.apply(conflicting));
            var snapshot = db.getCollection("wallet_change_projection").find().first();
            assertEquals(2L, snapshot.getLong("accountVersion"));
            assertEquals(10L, snapshot.getLong("balanceAfter"));
            assertEquals(2L, snapshot.getLong("observedEventCount"));
        }
    }

    @Test void interruptedMigrationPreservesNonEmptyAuthorityAndValidatesExistingV2() {
        try (var client = MongoClients.create(System.getenv("B3B_MONGO_URI"))) {
            var db = client.getDatabase(databaseName());
            var wallet = new MongoWalletTransactions(client, db.getName(), Set.of("gold"), "safety");
            wallet.apply(command("migration-1")); wallet.apply(command("migration-2"));
            List<String> before = authority(db);
            assertFalse(before.isEmpty());
            db.getCollection("wallet_outbox").updateMany(new Document(), Updates.combine(
                    Updates.set("schemaVersion", 1), Updates.unset("eventSchemaVersion"),
                    Updates.unset("sourceId"), Updates.unset("eventHash"), Updates.unset("traceId")));
            var migration = new MongoWalletOutboxMigration(db, "safety");
            assertEquals(2, migration.migrateAll(true));
            assertEquals(1, migration.migrate(1, false).migratedOrValid());
            assertThrows(IllegalStateException.class, () -> new MongoWalletOutboxStore(db));
            assertEquals(1, new MongoWalletOutboxMigration(db, "safety").migrateAll(false));
            assertEquals(0, migration.migrateAll(false));
            assertEquals(before, authority(db));
            db.getCollection("wallet_outbox").updateOne(new Document(), Updates.set("eventHash", "0".repeat(64)));
            assertThrows(IllegalStateException.class, () -> migration.migrateAll(false));
            assertEquals(before, authority(db));
        }
    }

    private List<String> authority(MongoDatabase db) {
        List<String> result = new ArrayList<>();
        for (String collection : List.of("wallet_accounts", "wallet_ledger", "wallet_receipts")) {
            try (var cursor = db.getCollection(collection).find().sort(new Document("_id", 1)).iterator()) {
                while (cursor.hasNext()) result.add(collection + ":" + cursor.next().toJson());
            }
        }
        return result;
    }

    private WalletChangedEvent conflict(WalletChangedEvent original) {
        String transaction = "other-transaction";
        return new WalletChangedEvent(1, original.sourceId(), original.aggregateId() + transaction.length() + ":" + transaction,
                original.aggregateId(), original.occurredAt(), original.traceId(), original.realmId(), original.playerUid(),
                original.currencyId(), transaction, original.direction(), original.amountMinor(), original.reasonCode(),
                original.sourceRef(), original.requestHash(), original.balanceAfter(), original.accountVersion(), "b".repeat(64));
    }

    private WalletCommand command(String id) {
        return new WalletCommand("realm", 7, "gold", id, WalletDirection.CREDIT, 5, "test", "b3b-isolated");
    }

    private String databaseName() { return "wallet_b3b_safety_" + UUID.randomUUID().toString().replace("-", ""); }
}
