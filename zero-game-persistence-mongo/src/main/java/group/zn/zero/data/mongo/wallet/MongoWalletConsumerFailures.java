package group.zn.zero.data.mongo.wallet;

import com.mongodb.ReadConcern;
import com.mongodb.ReadPreference;
import com.mongodb.WriteConcern;
import com.mongodb.client.MongoCollection;
import com.mongodb.client.MongoDatabase;
import com.mongodb.client.model.UpdateOptions;
import com.mongodb.client.model.Updates;
import group.zn.zero.game.persistence.WalletConsumerFailure;
import group.zn.zero.game.persistence.WalletConsumerFailurePort;
import java.time.Instant;
import java.util.Date;
import java.util.Objects;
import org.bson.Document;

/** Kafka 消费毒消息的持久隔离集合；以原 Kafka record 位置幂等写入。 @author zn */
public final class MongoWalletConsumerFailures implements WalletConsumerFailurePort {
    /** Mongo server time 来源，调度不依赖 worker 墙钟。 */
    private final MongoDatabase database;
    /** 持久失败记录集合。 */
    private final MongoCollection<Document> failures;

    /** 创建隔离集合和位置唯一索引。 */
    public MongoWalletConsumerFailures(MongoDatabase database) {
        Objects.requireNonNull(database, "database");
        this.database = database;
        failures = database.getCollection("wallet_consumer_failures")
                .withReadPreference(ReadPreference.primary()).withReadConcern(ReadConcern.MAJORITY)
                .withWriteConcern(WriteConcern.MAJORITY);
        failures.createIndex(new Document("_id", 1));
    }

    /** 同一 Kafka 位置重复隔离时保持首次原文和原因，返回前确认 majority 写入。 */
    @Override
    public void record(WalletConsumerFailure failure) {
        Objects.requireNonNull(failure, "failure");
        ensure(failure);
        failures.updateOne(mutableRecord(id(failure)),
                Updates.combine(Updates.set("status", "UNRESOLVED"), Updates.set("errorCode", failure.errorCode()),
                        Updates.set("detail", failure.detail()), Updates.currentDate("isolatedAt")));
    }

    /** 原 record 预算跨进程恢复；退避未到期时不消耗尝试。 */
    @Override public int beginAttempt(WalletConsumerFailure record) {
        ensure(record);
        Document existing = failures.find(new Document("_id", id(record))).first();
        if ("UNRESOLVED".equals(existing.getString("status"))) return 11;
        if ("APPLIED".equals(existing.getString("status")) || "RESOLVED".equals(existing.getString("status"))) return 1;
        Date now = database.runCommand(new Document("hello", 1)).getDate("localTime");
        Date next = existing.getDate("nextAttemptAt");
        if (next != null && next.after(now)) {
            throw new group.zn.zero.game.persistence.WalletConsumerRetryException(
                    java.time.Duration.ofMillis(Math.min(60000, next.getTime() - now.getTime())));
        }
        Document result = failures.findOneAndUpdate(mutableRecord(id(record)),
                Updates.combine(Updates.inc("attempts", 1), Updates.set("status", "PROCESSING"),
                        Updates.currentDate("lastAttemptAt")), new com.mongodb.client.model.FindOneAndUpdateOptions()
                        .returnDocument(com.mongodb.client.model.ReturnDocument.AFTER));
        return result == null ? 11 : result.getInteger("attempts");
    }

    /** 有界退避时间与失败原因在 majority 确认后返回。 */
    @Override public void retry(WalletConsumerFailure failure, java.time.Duration delay) {
        ensure(failure);
        if (delay.isNegative() || delay.compareTo(java.time.Duration.ofSeconds(60)) > 0) {
            throw new IllegalArgumentException("invalid consumer retry budget");
        }
        failures.updateOne(mutableRecord(id(failure)), java.util.List.of(new Document("$set",
                new Document("status", "RETRY_WAIT").append("errorCode", failure.errorCode())
                        .append("detail", failure.detail()).append("nextAttemptAt", new Document("$add", java.util.List.of("$$NOW", delay.toMillis()))))));
    }

    /** 应用确认标记只说明 Mongo inbox/projection 已提交；不代表 Kafka offset 已确认。 */
    @Override public void applied(WalletConsumerFailure record) {
        failures.updateOne(mutableRecord(id(record)), Updates.combine(Updates.set("status", "APPLIED"),
                Updates.unset("nextAttemptAt"), Updates.unset("errorCode"), Updates.currentDate("appliedAt")));
    }

    private void ensure(WalletConsumerFailure failure) {
        String id = id(failure);
        Document value = new Document("consumerId", failure.consumerId())
                .append("topic", failure.topic()).append("partition", failure.partition())
                .append("offset", failure.offset()).append("rawHash", failure.rawHash())
                .append("rawEvidence", failure.rawEvidence()).append("kafkaKey", failure.kafkaKey())
                .append("sourceId", failure.sourceId()).append("eventId", failure.eventId())
                .append("status", "NEW").append("attempts", 0)
                .append("firstSeenAt", Date.from(Instant.now())).append("schemaVersion", 2);
        failures.updateOne(new Document("_id", id), new Document("$setOnInsert", value),
                new UpdateOptions().upsert(true));
        Document stored = failures.find(new Document("_id", id)).first();
        if (!failure.rawHash().equals(stored.getString("rawHash"))
                || !Objects.equals(failure.kafkaKey(), stored.getString("kafkaKey"))) {
            throw new IllegalStateException("consumer record identity conflict");
        }
    }

    private String id(WalletConsumerFailure failure) {
        return part(failure.consumerId()) + part(failure.topic())
                + part(Integer.toString(failure.partition())) + part(Long.toString(failure.offset()));
    }

    private Document mutableRecord(String id) {
        return new Document("_id", id).append("status", new Document("$nin", java.util.List.of("UNRESOLVED", "RESOLVED")));
    }
    private String part(String value) { return value.length() + ":" + value; }
}
