package group.zn.zero.outbox.kafka;

import static group.zn.zero.outbox.kafka.WalletDeliveryFixture.*;
import com.mongodb.client.model.Updates;
import group.zn.zero.data.mongo.wallet.MongoWalletChangeProjection;
import group.zn.zero.data.mongo.wallet.MongoWalletConsumerFailures;
import group.zn.zero.data.mongo.wallet.MongoWalletOutboxStore;
import group.zn.zero.data.mongo.wallet.MongoWalletTransactions;
import group.zn.zero.game.persistence.OutboxDispatcher;
import group.zn.zero.game.persistence.WalletConsumerConflictException;
import group.zn.zero.game.persistence.WalletConsumerFailure;
import group.zn.zero.game.persistence.WalletConsumerFailurePort;
import group.zn.zero.game.persistence.WalletProjectionResult;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.apache.kafka.clients.admin.ListOffsetsResult;
import org.apache.kafka.clients.admin.OffsetSpec;
import org.apache.kafka.clients.admin.RecordsToDelete;
import org.apache.kafka.clients.consumer.ConsumerRecord;
import org.apache.kafka.clients.consumer.MockConsumer;
import org.apache.kafka.clients.consumer.OffsetAndMetadata;
import org.apache.kafka.clients.consumer.OffsetResetStrategy;
import org.apache.kafka.clients.producer.KafkaProducer;
import org.apache.kafka.clients.producer.ProducerRecord;
import org.apache.kafka.common.TopicPartition;
import org.bson.Document;

/** 真broker毒消息/重复/保留窗口；提交故障模型明确标为MockConsumer。 @author zn */
public final class WalletDeliveryConsumerSafety {
    private WalletDeliveryConsumerSafety() { }
    public static void main(String[] args) {
        try {
            if (args.length != 1) throw new IllegalArgumentException("one fixed consumer mode required");
            switch (args[0]) {
                case "duplicate" -> duplicate();
                case "malformed" -> malformed();
                case "quarantine" -> quarantine();
                case "quarantine-verify" -> quarantineVerify();
                case "commit-controlled" -> commitControlled();
                case "retention" -> retention();
                default -> throw new IllegalArgumentException("unsupported consumer mode");
            }
        } catch (Throwable failure) {
            Throwable cause = failure;
            while (cause.getCause() != null && cause.getCause() != cause) cause = cause.getCause();
            System.out.println("DELIVERY_CONSUMER_FAILED category=" + cause.getClass().getSimpleName());
            System.exit(1);
        }
    }

    private static Map<TopicPartition, OffsetAndMetadata> offsets() throws Exception {
        try (var admin = admin()) {
            return admin.listConsumerGroupOffsets(group()).partitionsToOffsetAndMetadata().get(10, TimeUnit.SECONDS);
        }
    }
    private static Map<TopicPartition, ListOffsetsResult.ListOffsetsResultInfo> ends() throws Exception {
        try (var admin = admin()) {
            var request = new java.util.HashMap<TopicPartition, OffsetSpec>();
            for (int i = 0; i < 3; i++) request.put(new TopicPartition(topic(), i), OffsetSpec.latest());
            return admin.listOffsets(request).all().get(10, TimeUnit.SECONDS);
        }
    }
    private static void consume(KafkaWalletChangedConsumer consumer) throws Exception {
        var expected = ends(); long deadline = System.nanoTime() + Duration.ofSeconds(15).toNanos();
        do {
            consumer.pollOnce(Duration.ofMillis(200));
            var actual = offsets();
            if (expected.entrySet().stream().allMatch(entry ->
                    (entry.getValue().offset() == 0 && actual.get(entry.getKey()) == null)
                    || (actual.get(entry.getKey()) != null
                    && actual.get(entry.getKey()).offset() >= entry.getValue().offset()))) return;
        } while (System.nanoTime() < deadline);
        throw new IllegalStateException("consumer-offset-progress-timeout");
    }
    private static group.zn.zero.game.persistence.WalletChangedEvent original(com.mongodb.client.MongoDatabase db) {
        return new MongoWalletOutboxStore(db).find(source(), command(0, "reward", 77).idempotencyKey()).orElseThrow();
    }
    private static KafkaProducer<String, byte[]> producer() throws Exception {
        var values = new java.util.HashMap<>(properties("ZERO_OUTBOX_KAFKA_PROPERTIES_FILE"));
        values.put("bootstrap.servers", env("ZERO_OUTBOX_KAFKA_BOOTSTRAP"));
        values.put("key.serializer", "org.apache.kafka.common.serialization.StringSerializer");
        values.put("value.serializer", "org.apache.kafka.common.serialization.ByteArraySerializer");
        values.put("acks", "all"); values.put("enable.idempotence", "true");
        values.put("request.timeout.ms", "3000"); values.put("delivery.timeout.ms", "6000");
        values.put("max.block.ms", "3000"); return new KafkaProducer<>(values);
    }

    private static void duplicate() throws Exception {
        try (var mongo = mongo(); var publisher = new KafkaWalletChangedPublisher(settings())) {
            var db = database(mongo); var event = original(db); var before = authority(db);
            var projection = new MongoWalletChangeProjection(mongo, db.getName());
            var failures = new MongoWalletConsumerFailures(db);
            publisher.publish(event).toCompletableFuture().join();
            try (var consumer = new KafkaWalletChangedConsumer(settings(), projection, failures)) { consume(consumer); }
            publisher.publish(event).toCompletableFuture().join();
            try (var restarted = new KafkaWalletChangedConsumer(settings(), projection, failures)) { consume(restarted); }
            check(db.getCollection("wallet_event_inbox").countDocuments(new Document("eventId", event.eventId())) == 1,
                    "duplicate-inbox-side-effect");
            check(before.equals(authority(db)), "duplicate-mutated-assets");
            var record = db.getCollection("wallet_change_projection").find(new Document("aggregateId", event.aggregateId())).first();
            // Projection keys include source/consumer; inspect by owned UID if aggregate is not repeated as a field.
            if (record == null) record = db.getCollection("wallet_change_projection").find(new Document("playerUid", uid(0))).first();
            check(record != null && record.getLong("observedEventCount") == 2, "duplicate-incremented-observation");
        }
        System.out.println("DELIVERY_DUPLICATE broker=real consumerRestart=real originalInbox=1 authority=unchanged");
    }

    private static void malformed() throws Exception {
        try (var mongo = mongo(); var producer = producer()) {
            var db = database(mongo); var before = authority(db);
            var projection = new MongoWalletChangeProjection(mongo, db.getName());
            var failures = new MongoWalletConsumerFailures(db);
            long oldInbox = db.getCollection("wallet_event_inbox").countDocuments();
            var beforeOffset = offsets();
            producer.send(new ProducerRecord<>(topic(), 0, "invalid", (byte[]) null)).get(8, TimeUnit.SECONDS);
            var blocked = new WalletConsumerFailurePort() {
                @Override public int beginAttempt(WalletConsumerFailure value) { return failures.beginAttempt(value); }
                @Override public void retry(WalletConsumerFailure value, Duration delay) { failures.retry(value, delay); }
                @Override public void applied(WalletConsumerFailure value) { failures.applied(value); }
                @Override public void record(WalletConsumerFailure value) { throw new IllegalStateException("controlled-isolation-unavailable"); }
            };
            boolean isolationFailed = false; long deadline = System.nanoTime() + Duration.ofSeconds(15).toNanos();
            try (var consumer = new KafkaWalletChangedConsumer(settings(), projection, blocked)) {
                while (!isolationFailed && System.nanoTime() < deadline) {
                    try { consumer.pollOnce(Duration.ofMillis(200)); }
                    catch (IllegalStateException expected) { isolationFailed = true; }
                }
            }
            check(isolationFailed && beforeOffset.equals(offsets()), "offset-advanced-before-quarantine");
            var original = original(db); byte[] encoded = new WalletChangedEventCodec().encode(original);
            var badSchema = new String(encoded, StandardCharsets.UTF_8).replace("\"eventSchemaVersion\":1", "\"eventSchemaVersion\":2");
            var badHash = new String(encoded, StandardCharsets.UTF_8).replace(original.eventHash(), "0".repeat(64));
            var payloads = List.of(new byte[0], new byte[] {(byte) 0xc3, 0x28}, "{}".getBytes(StandardCharsets.UTF_8),
                    badSchema.getBytes(StandardCharsets.UTF_8), badHash.getBytes(StandardCharsets.UTF_8), encoded);
            for (byte[] bytes : payloads)
                producer.send(new ProducerRecord<>(topic(), 0, "wrong-key", bytes)).get(8, TimeUnit.SECONDS);
            try (var consumer = new KafkaWalletChangedConsumer(settings(), projection, failures)) { consume(consumer); }
            check(db.getCollection("wallet_consumer_failures").countDocuments(new Document("status", "UNRESOLVED")
                    .append("errorCode", "OUTBOX_SCHEMA_INVALID")) == 7, "invalid-records-not-quarantined");
            check(oldInbox == db.getCollection("wallet_event_inbox").countDocuments(), "invalid-event-applied");
            check(before.equals(authority(db)), "bad-record-mutated-assets");
        }
        System.out.println("DELIVERY_MALFORMED broker=real invalid=7 quarantineFailure=offsetUnchanged recovery=committed rawOutput=false");
    }

    private static void quarantine() throws Exception {
        try (var mongo = mongo(); var publisher = new KafkaWalletChangedPublisher(settings())) {
            var db = database(mongo); var command = command(25, "quarantine", 5);
            new MongoWalletTransactions(mongo, db.getName(), Set.of("gold"), source()).apply(command);
            var store = new MongoWalletOutboxStore(db); var event = store.find(source(), command.idempotencyKey()).orElseThrow();
            check(new OutboxDispatcher(store, publisher, Clock.systemUTC(), "quarantine", Duration.ofSeconds(30), 1).dispatchOnce() == 1,
                    "quarantine-source-not-published");
            var projection = new MongoWalletChangeProjection(mongo, db.getName());
            try (var consumer = new KafkaWalletChangedConsumer(settings(), candidate -> {
                if (candidate.eventId().equals(event.eventId())) throw new WalletConsumerConflictException("controlled-conflict");
                return projection.apply(candidate);
            }, new MongoWalletConsumerFailures(db))) { consume(consumer); }
            var failure = db.getCollection("wallet_consumer_failures").find(new Document("eventId", event.eventId())
                    .append("status", "UNRESOLVED")).first();
            check(failure != null, "quarantine-not-persisted");
            check(db.getCollection("wallet_event_inbox").countDocuments(new Document("eventId", event.eventId())) == 0,
                    "quarantined-event-was-applied");
            System.out.println("DELIVERY_QUARANTINE " + new Document("failureId", failure.getString("_id"))
                    .append("rawHash", failure.getString("rawHash")).toJson());
        }
    }
    private static void quarantineVerify() {
        try (var mongo = mongo()) {
            var db = database(mongo); var event = new MongoWalletOutboxStore(db)
                    .find(source(), command(25, "quarantine", 5).idempotencyKey()).orElseThrow();
            var record = db.getCollection("wallet_consumer_failures").find(new Document("eventId", event.eventId())
                    .append("status", "RESOLVED")).first();
            check(record != null && record.get("resolution", Document.class).getString("requestId")
                    .equals("quarantine-replay-" + runId()), "resolution-audit-missing");
            check(db.getCollection("wallet_event_inbox").countDocuments(new Document("eventId", event.eventId())) == 1,
                    "quarantine-replay-not-idempotent");
        }
        System.out.println("DELIVERY_QUARANTINE_VERIFIED inbox=1 status=RESOLVED audit=originalIntent");
    }

    private static void commitControlled() throws Exception {
        try (var mongo = mongo(); var publisher = new KafkaWalletChangedPublisher(settings())) {
            var db = database(mongo); var command = command(26, "commit-controlled", 5);
            new MongoWalletTransactions(mongo, db.getName(), Set.of("gold"), source()).apply(command);
            var store = new MongoWalletOutboxStore(db); var event = store.find(source(), command.idempotencyKey()).orElseThrow();
            var projection = new MongoWalletChangeProjection(mongo, db.getName()); var beforeOffset = offsets();
            var partition = new TopicPartition(topic(), 0); var calls = new AtomicInteger();
            var mock = new FailingCommitConsumer(); mock.updateBeginningOffsets(Map.of(partition, 0L));
            mock.schedulePollTask(() -> { mock.rebalance(List.of(partition)); mock.seek(partition, 0); });
            var inMemory = new WalletConsumerFailurePort() {
                @Override public int beginAttempt(WalletConsumerFailure value) { return 1; }
                @Override public void retry(WalletConsumerFailure value, Duration delay) { throw new IllegalStateException("unexpected-retry"); }
                @Override public void applied(WalletConsumerFailure value) { }
                @Override public void record(WalletConsumerFailure value) { throw new IllegalStateException("unexpected-quarantine"); }
            };
            try (var consumer = new KafkaWalletChangedConsumer(settings(), value -> {
                var result = projection.apply(value);
                check(result == (calls.incrementAndGet() == 1 ? WalletProjectionResult.APPLIED : WalletProjectionResult.DUPLICATE),
                        "commit-replay-not-deduplicated"); return result;
            }, inMemory, mock)) {
                mock.poll(Duration.ZERO);
                byte[] bytes = new WalletChangedEventCodec().encode(event);
                mock.schedulePollTask(() -> mock.addRecord(new ConsumerRecord<>(topic(), 0, 0, event.kafkaKey(), bytes)));
                mock.fail = true; boolean rejected = false;
                try { consumer.pollOnce(Duration.ofMillis(1)); }
                catch (org.apache.kafka.clients.consumer.CommitFailedException expected) { rejected = true; }
                check(rejected && mock.position(partition) == 0, "failed-commit-skipped-event");
                mock.fail = false;
                mock.schedulePollTask(() -> mock.addRecord(new ConsumerRecord<>(topic(), 0, 0, event.kafkaKey(), bytes)));
                check(consumer.pollOnce(Duration.ofMillis(1)) == 0 && calls.get() == 2, "commit-replay-failed");
            }
            check(beforeOffset.equals(offsets()), "model-wrote-real-offset");
            check(new OutboxDispatcher(store, publisher, Clock.systemUTC(), "commit-publish", Duration.ofSeconds(30), 1).dispatchOnce() == 1,
                    "model-event-not-published");
        }
        System.out.println("DELIVERY_COMMIT_CONTROLLED transport=MockConsumer mongo=real replay=DUPLICATE realOffsetFault=not-executed");
    }

    private static void retention() throws Exception {
        var partition = new TopicPartition(topic(), 0); var ends = ends();
        check(ends.get(partition).offset() > 0, "retention-sample-empty");
        try (var mongo = mongo(); var admin = admin()) {
            var db = database(mongo); var before = authority(db);
            long inbox = db.getCollection("wallet_event_inbox").countDocuments();
            check(admin.describeConsumerGroups(List.of(group())).all().get(10, TimeUnit.SECONDS)
                    .get(group()).members().isEmpty(), "retention-requires-stopped-consumers");
            admin.deleteRecords(Map.of(partition, RecordsToDelete.beforeOffset(ends.get(partition).offset())))
                    .all().get(10, TimeUnit.SECONDS);
            admin.alterConsumerGroupOffsets(group(), Map.of(partition, new OffsetAndMetadata(0))).all().get(10, TimeUnit.SECONDS);
            boolean refused = false;
            try (var consumer = new KafkaWalletChangedConsumer(settings(), new MongoWalletChangeProjection(mongo, db.getName()),
                    new MongoWalletConsumerFailures(db))) {
                long deadline = System.nanoTime() + Duration.ofSeconds(15).toNanos();
                while (!refused && System.nanoTime() < deadline) {
                    try { consumer.pollOnce(Duration.ofMillis(200)); }
                    catch (org.apache.kafka.clients.consumer.OffsetOutOfRangeException expected) { refused = true; }
                }
            }
            check(refused && offsets().get(partition).offset() == 0, "retention-offset-was-reset");
            check(inbox == db.getCollection("wallet_event_inbox").countDocuments() && before.equals(authority(db)),
                    "retention-failure-mutated-state");
        }
        System.out.println("DELIVERY_RETENTION broker=real offset=0 reset=none refused=OffsetOutOfRange state=unchanged");
    }

    private static final class FailingCommitConsumer extends MockConsumer<String, byte[]> {
        private boolean fail;
        private FailingCommitConsumer() { super(OffsetResetStrategy.NONE); }
        @Override public synchronized void commitSync(Map<TopicPartition, OffsetAndMetadata> values) {
            if (fail) throw new org.apache.kafka.clients.consumer.CommitFailedException();
            super.commitSync(values);
        }
    }
}
