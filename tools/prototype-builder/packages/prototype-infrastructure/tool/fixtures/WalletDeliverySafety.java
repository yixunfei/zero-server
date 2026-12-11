package group.zn.zero.outbox.kafka;

import static group.zn.zero.outbox.kafka.WalletDeliveryFixture.*;
import com.mongodb.client.MongoDatabase;
import com.mongodb.client.model.Updates;
import group.zn.zero.data.mongo.wallet.MongoWalletChangeProjection;
import group.zn.zero.data.mongo.wallet.MongoWalletOutboxMigration;
import group.zn.zero.data.mongo.wallet.MongoWalletOutboxStore;
import group.zn.zero.data.mongo.wallet.MongoWalletTransactions;
import group.zn.zero.game.persistence.BrokerReceipt;
import group.zn.zero.game.persistence.OutboxClaim;
import group.zn.zero.game.persistence.OutboxDispatcher;
import group.zn.zero.game.persistence.OutboxPublisher;
import group.zn.zero.game.persistence.OutboxReplayRequest;
import group.zn.zero.game.persistence.PublishOutcome;
import group.zn.zero.game.persistence.WalletChangedEvent;
import group.zn.zero.game.persistence.WalletConsumerConflictException;
import group.zn.zero.game.persistence.WalletProjectionResult;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import org.bson.Document;

/** 借用公开生产端口的受控边界；不替代默认多进程真实投递。 @author zn */
public final class WalletDeliverySafety {
    private WalletDeliverySafety() { }
    public static void main(String[] args) {
        try {
            if (args.length != 1) throw new IllegalArgumentException("one fixed safety mode required");
            switch (args[0]) {
                case "unknown" -> unknown();
                case "lease-replay" -> leaseReplay();
                case "projection-order" -> projectionOrder();
                case "migration" -> migration();
                case "pause-seed" -> pauseSeed();
                case "pause-controlled" -> pauseControlled();
                default -> throw new IllegalArgumentException("unsupported safety mode");
            }
        } catch (Throwable failure) {
            Throwable cause = failure;
            while (cause.getCause() != null && cause.getCause() != cause) cause = cause.getCause();
            System.out.println("DELIVERY_SAFETY_FAILED category=" + cause.getClass().getSimpleName());
            System.exit(1);
        }
    }

    private static MongoWalletTransactions wallet(com.mongodb.client.MongoClient client) {
        return new MongoWalletTransactions(client, database(client).getName(), Set.of("gold"), source());
    }
    private static OutboxDispatcher dispatcher(MongoWalletOutboxStore store, OutboxPublisher publisher, String worker) {
        return new OutboxDispatcher(store, publisher, Clock.systemUTC(), worker, Duration.ofSeconds(30), 1);
    }
    private static Document event(MongoDatabase db, String id) {
        var record = db.getCollection("wallet_outbox").find(new Document("_id", id)).first();
        check(record != null, "original-event-missing"); return record;
    }
    private static void due(MongoDatabase db, String id) {
        db.getCollection("wallet_outbox").updateOne(new Document("_id", id), Updates.set("nextAttemptAt", new Date(0)));
    }

    private static void unknown() throws Exception {
        try (var mongo = mongo(); var publisher = new KafkaWalletChangedPublisher(settings())) {
            var db = database(mongo); var command = command(20, "lost-ack", 5);
            wallet(mongo).apply(command); var before = authority(db);
            var store = new MongoWalletOutboxStore(db);
            var original = store.find(source(), command.idempotencyKey()).orElseThrow();
            OutboxPublisher lostAck = new OutboxPublisher() {
                @Override public java.util.concurrent.CompletionStage<BrokerReceipt> publish(WalletChangedEvent value) {
                    publisher.publish(value).toCompletableFuture().join();
                    return CompletableFuture.failedFuture(new OutboxDispatcher.UnknownPublishResultException("injected-after-broker-ack"));
                }
                @Override public void close() { }
            };
            check(dispatcher(store, lostAck, "lost-ack").dispatchOnce() == 0, "unknown-counted-as-published");
            var pending = event(db, command.idempotencyKey());
            check("UNKNOWN".equals(pending.getString("lastPublishOutcome"))
                    && "RETRY_WAIT".equals(pending.getString("status")), "unknown-not-persisted");
            check(original.equals(store.find(source(), command.idempotencyKey()).orElseThrow()), "unknown-event-changed");
            due(db, command.idempotencyKey());
            check(dispatcher(store, publisher, "recovered").dispatchOnce() == 1, "original-event-not-recovered");
            check(before.equals(authority(db)), "unknown-retried-wallet-intent");
            check(original.equals(store.find(source(), command.idempotencyKey()).orElseThrow()), "retry-created-new-event");
        }
        System.out.println("DELIVERY_UNKNOWN brokerWrite=confirmed applicationAck=lost originalEvent=recovered walletReissued=false");
    }

    private static void leaseReplay() throws Exception {
        try (var mongo = mongo(); var pool = java.util.concurrent.Executors.newFixedThreadPool(4);
                var publisher = new KafkaWalletChangedPublisher(settings())) {
            var db = database(mongo); var command = command(21, "lease", 5);
            wallet(mongo).apply(command); var before = authority(db); var store = new MongoWalletOutboxStore(db);
            var futures = new ArrayList<java.util.concurrent.Future<List<OutboxClaim>>>();
            for (int i = 0; i < 4; i++) {
                String worker = "lease-" + i;
                futures.add(pool.submit(() -> store.claimDue(worker, Instant.now(), 1, Duration.ofMinutes(1))));
            }
            var winners = new ArrayList<OutboxClaim>();
            for (var result : futures) winners.addAll(result.get());
            check(winners.size() == 1, "claim-not-exclusive"); var first = winners.getFirst();
            check(first.event().eventId().equals(command.idempotencyKey()), "unexpected-wallet-data");
            db.getCollection("wallet_outbox").updateOne(new Document("_id", command.idempotencyKey()),
                    Updates.combine(Updates.set("leaseUntil", new Date(0)), Updates.set("attemptsInCycle", 9)));
            var second = store.claimDue("lease-new", Instant.now(), 1, Duration.ofMinutes(1)).getFirst();
            check(!store.markPublished(first, new BrokerReceipt(topic(), 0, 0), Instant.now()), "stale-ack-not-fenced");
            check(!store.markDead(first, PublishOutcome.PERMANENT, "OLD", Instant.now()), "stale-dead-not-fenced");
            check(store.markDead(second, PublishOutcome.UNKNOWN, "OUTBOX_PUBLISH_UNKNOWN", Instant.now()), "dead-not-persisted");
            var original = first.event();
            var request = new OutboxReplayRequest(source(), original.eventId(), original.eventHash(), 0,
                    "dead-replay-" + runId(), "acceptance", "original-event-recovery");
            check(store.replayDead(request) && store.replayDead(request), "same-replay-intent-not-idempotent");
            boolean conflict = false;
            try { store.replayDead(new OutboxReplayRequest(source(), original.eventId(), original.eventHash(), 0,
                    request.requestId(), "other-operator", "original-event-recovery")); }
            catch (IllegalStateException expected) { conflict = true; }
            check(conflict, "replay-audit-conflict-accepted");
            var third = store.claimDue("lease-third", Instant.now(), 1, Duration.ofMinutes(1)).getFirst();
            check(third.attemptsInCycle() == 1 && third.attemptsTotal() == 3, "replay-budget-was-reset-globally");
            var receipt = publisher.publish(third.event()).toCompletableFuture().join();
            check(store.markPublished(third, receipt, Instant.now()), "real-receipt-not-confirmed");
            var brokerReceipt = event(db, original.eventId()).get("brokerReceipt", Document.class);
            check(!store.replayDead(new OutboxReplayRequest(source(), original.eventId(), original.eventHash(), 1,
                    "published-replay-" + runId(), "acceptance", "retention-repair")), "published-replay-not-explicit");
            check(store.replayDead(new OutboxReplayRequest(source(), original.eventId(), original.eventHash(), 1,
                    "published-replay-" + runId(), "acceptance", "retention-repair", true)), "explicit-published-replay-refused");
            check(brokerReceipt.equals(event(db, original.eventId()).get("brokerReceipt", Document.class)), "original-receipt-lost");
            check(dispatcher(store, publisher, "published-replay").dispatchOnce() == 1, "published-replay-not-sent");
            check(before.equals(authority(db)), "replay-mutated-authority");
        }
        System.out.println("DELIVERY_LEASE_REPLAY claimants=4 winners=1 oldAck=fenced oldDead=fenced cycle=1 lifetime=3 audits=checked");
    }

    private static void projectionOrder() throws Exception {
        try (var mongo = mongo(); var publisher = new KafkaWalletChangedPublisher(settings())) {
            var db = database(mongo); var wallet = wallet(mongo);
            var c1 = command(22, "order-v1", 5); var c2 = command(22, "order-v2", 5);
            wallet.apply(c1); wallet.apply(c2); var before = authority(db); var store = new MongoWalletOutboxStore(db);
            var first = store.find(source(), c1.idempotencyKey()).orElseThrow();
            var second = store.find(source(), c2.idempotencyKey()).orElseThrow();
            var projection = new MongoWalletChangeProjection(mongo, db.getName());
            check(projection.apply(second) == WalletProjectionResult.APPLIED && projection.apply(first) == WalletProjectionResult.APPLIED,
                    "out-of-order-not-applied");
            check(projection.apply(first) == WalletProjectionResult.DUPLICATE, "duplicate-not-detected");
            boolean conflict = false;
            try { projection.apply(new WalletChangedEvent(first.eventSchemaVersion(), first.sourceId(), first.eventId(),
                    first.aggregateId(), first.occurredAt(), first.traceId(), first.realmId(), first.playerUid(), first.currencyId(),
                    first.transactionId(), first.direction(), first.amountMinor(), first.reasonCode(), first.sourceRef(),
                    first.requestHash(), first.balanceAfter(), first.accountVersion(), "b".repeat(64))); }
            catch (WalletConsumerConflictException expected) { conflict = true; }
            check(conflict, "historical-hash-conflict-accepted");
            var record = db.getCollection("wallet_change_projection").find(new Document("accountVersion", 2L)
                    .append("balanceAfter", 10L)).first();
            check(record != null && record.getLong("observedEventCount") == 2, "projection-regressed");
            check(before.equals(authority(db)), "consumer-mutated-assets");
            var dispatcher = dispatcher(store, publisher, "order-publish");
            check(dispatcher.dispatchOnce() == 1 && dispatcher.dispatchOnce() == 1, "order-events-not-published");
        }
        System.out.println("DELIVERY_PROJECTION_ORDER latestVersion=2 observed=2 duplicate=deduplicated historyConflict=rejected authority=unchanged");
    }

    private static void migration() throws Exception {
        try (var mongo = mongo(); var publisher = new KafkaWalletChangedPublisher(settings())) {
            var db = database(mongo); var wallet = wallet(mongo);
            var first = command(23, "migration-v1", 5); var second = command(23, "migration-v2", 5);
            wallet.apply(first); wallet.apply(second); var before = authority(db);
            var owned = new Document("_id", new Document("$in", List.of(first.idempotencyKey(), second.idempotencyKey())));
            check(db.getCollection("wallet_outbox").countDocuments(owned) == 2, "migration-sample-missing");
            db.getCollection("wallet_outbox").updateMany(owned, Updates.combine(Updates.set("schemaVersion", 1),
                    Updates.unset("eventSchemaVersion"), Updates.unset("sourceId"), Updates.unset("eventHash"), Updates.unset("traceId")));
            var migration = new MongoWalletOutboxMigration(db, source());
            check(migration.migrateAll(true) == 2, "dry-run-count");
            check(db.getCollection("wallet_outbox").countDocuments(new Document("schemaVersion", 1)) == 2, "dry-run-wrote");
            check(migration.migrate(1, false).migratedOrValid() == 1, "migration-first-batch");
            boolean mixedRejected = false;
            try { new MongoWalletOutboxStore(db); } catch (IllegalStateException expected) { mixedRejected = true; }
            check(mixedRejected, "mixed-schema-started");
            check(new MongoWalletOutboxMigration(db, source()).migrateAll(false) == 1 && migration.migrateAll(false) == 0,
                    "migration-not-resumable");
            check(before.equals(authority(db)), "migration-mutated-nonempty-authority");
            var document = event(db, first.idempotencyKey()); var originalHash = document.getString("eventHash");
            try {
                db.getCollection("wallet_outbox").updateOne(new Document("_id", first.idempotencyKey()), Updates.set("eventHash", "0".repeat(64)));
                boolean rejected = false;
                try { migration.migrateAll(false); } catch (IllegalStateException expected) { rejected = true; }
                check(rejected, "invalid-existing-v2-accepted");
            } finally {
                db.getCollection("wallet_outbox").updateOne(new Document("_id", first.idempotencyKey()), Updates.set("eventHash", originalHash));
            }
            check(before.equals(authority(db)), "validation-mutated-authority");
            var dispatcher = dispatcher(new MongoWalletOutboxStore(db), publisher, "migration-publish");
            check(dispatcher.dispatchOnce() == 1 && dispatcher.dispatchOnce() == 1, "migrated-events-not-published");
        }
        System.out.println("DELIVERY_MIGRATION dryRun=2 partialApply=1 resumed=1 repeated=0 authority=unchanged invalidV2=rejected");
    }

    private static void pauseSeed() {
        try (var mongo = mongo()) { wallet(mongo).apply(command(24, "broker-pause", 5)); }
        System.out.println("DELIVERY_PAUSE_SEEDED wallet=committed");
    }
    /** Publish资源在故障前创建并热身；stdin只接收固定动作，不接收配置或事件。 */
    private static void pauseControlled() throws Exception {
        try (var mongo = mongo(); var publisher = new KafkaWalletChangedPublisher(settings())) {
            var db = database(mongo); var command = command(24, "broker-pause", 5);
            var store = new MongoWalletOutboxStore(db);
            var original = store.find(source(), command.idempotencyKey()).orElseThrow();
            var warm = store.find(source(), command(0, "reward", 77).idempotencyKey()).orElseThrow();
            publisher.publish(warm).toCompletableFuture().join();
            var before = authority(db);
            System.out.println("DELIVERY_PAUSE_READY publisher=authenticated-warmed");
            var input = new java.io.BufferedReader(new java.io.InputStreamReader(System.in, java.nio.charset.StandardCharsets.UTF_8));
            check("dispatch".equals(input.readLine()), "pause-dispatch-barrier");
            check(dispatcher(store, publisher, "paused-existing").dispatchOnce() == 0, "paused-publish-confirmed");
            var pending = event(db, original.eventId());
            check("UNKNOWN".equals(pending.getString("lastPublishOutcome"))
                    && "RETRY_WAIT".equals(pending.getString("status")), "paused-result-not-unknown");
            check(before.equals(authority(db)), "pause-mutated-wallet");
            System.out.println("DELIVERY_PAUSE_UNKNOWN wallet=committed result=unknown");
            check("recover".equals(input.readLine()), "pause-recovery-barrier");
            due(db, original.eventId());
            check(dispatcher(store, publisher, "pause-recovered-existing").dispatchOnce() == 1, "pause-not-recovered");
            check(original.equals(store.find(source(), original.eventId()).orElseThrow())
                    && before.equals(authority(db)), "pause-recovery-changed-intent");
            System.out.println("DELIVERY_PAUSE_RECOVERED originalEvent=published walletReissued=false");
        }
    }
}
