package group.zn.zero.data.mongo.wallet;

import com.mongodb.ReadConcern;
import com.mongodb.ReadPreference;
import com.mongodb.WriteConcern;
import com.mongodb.client.MongoCollection;
import com.mongodb.client.MongoDatabase;
import com.mongodb.client.model.Filters;
import com.mongodb.client.model.FindOneAndUpdateOptions;
import com.mongodb.client.model.ReturnDocument;
import com.mongodb.client.model.Sorts;
import com.mongodb.client.model.Updates;
import group.zn.zero.game.persistence.BrokerReceipt;
import group.zn.zero.game.persistence.OutboxClaim;
import group.zn.zero.game.persistence.OutboxStatus;
import group.zn.zero.game.persistence.OutboxStore;
import group.zn.zero.game.persistence.OutboxReplayRequest;
import group.zn.zero.game.persistence.PublishOutcome;
import group.zn.zero.game.persistence.WalletChangedEvent;
import group.zn.zero.game.persistence.WalletDirection;
import group.zn.zero.game.persistence.WalletEventHashes;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Objects;
import java.util.Optional;
import java.util.UUID;
import org.bson.Document;
import org.bson.conversions.Bson;

/**
 * Mongo outbox v2 实现；所有状态推进都使用事件 ID 与租约 token 条件更新。
 *
 * <p>MongoWalletOutboxStore 按事件 ID 和租约 token 更新状态。
 * 钱包事务依赖支持事务的 MongoDB 拓扑，组合根应先完成拓扑检查，再接受记账请求。</p>
 *
 * @author zn
 */
public final class MongoWalletOutboxStore implements OutboxStore {
    /** 用于读取 Mongo server time，避免 worker 墙钟偏差。 */
    private final MongoDatabase database;
    /** outbox 集合。 */
    private final MongoCollection<Document> outbox;

    /** 创建 outbox 状态存储并建立有界扫描索引。 */
    public MongoWalletOutboxStore(MongoDatabase database) {
        Objects.requireNonNull(database, "database");
        this.database = database;
        outbox = database.getCollection("wallet_outbox")
                .withReadPreference(ReadPreference.primary()).withReadConcern(ReadConcern.MAJORITY)
                .withWriteConcern(WriteConcern.MAJORITY);
        outbox.createIndex(new Document("status", 1).append("nextAttemptAt", 1).append("_id", 1));
        outbox.createIndex(new Document("status", 1).append("leaseUntil", 1).append("_id", 1));
        Document legacy = outbox.find(Filters.or(Filters.exists("schemaVersion", false),
                Filters.ne("schemaVersion", 2))).projection(new Document("_id", 1)).first();
        if (legacy != null) {
            throw new IllegalStateException("wallet_outbox contains legacy or mixed schema; run the explicit v2 migration");
        }
    }

    /** 原子领取到期事件；每次只占用 limit 个发送槽。 */
    @Override
    public List<OutboxClaim> claimDue(String owner, Instant now, int limit, Duration lease) {
        requireText(owner, "owner");
        Objects.requireNonNull(now, "now");
        Objects.requireNonNull(lease, "lease");
        if (limit <= 0 || limit > 1000 || lease.isZero() || lease.isNegative()) {
            throw new IllegalArgumentException("invalid outbox claim budget");
        }
        Instant serverNow = serverNow();
        List<OutboxClaim> claims = new ArrayList<>();
        for (int index = 0; index < limit; index++) {
            Document exhausted = outbox.findOneAndUpdate(Filters.and(Filters.eq("status", OutboxStatus.CLAIMED.name()),
                        Filters.gte("attemptsInCycle", 10),
                        Filters.expr(new Document("$lte", List.of("$leaseUntil", "$$NOW")))),
                Updates.combine(Updates.set("status", OutboxStatus.DEAD.name()),
                        Updates.set("lastPublishOutcome", PublishOutcome.UNKNOWN.name()),
                        Updates.set("lastErrorCode", "OUTBOX_PUBLISH_UNKNOWN"),
                        Updates.set("deadAt", Date.from(serverNow)), Updates.unset("leaseOwner"),
                        Updates.unset("leaseToken"), Updates.unset("leaseUntil")));
            if (exhausted == null) break;
        }
        for (int index = 0; index < limit; index++) {
            String token = UUID.randomUUID().toString().replace("-", "");
            Document fields = new Document("status", OutboxStatus.CLAIMED.name())
                    .append("leaseOwner", new Document("$literal", owner)).append("leaseToken", token)
                    .append("leaseUntil", new Document("$add", List.of("$$NOW", lease.toMillis())))
                    .append("attemptsTotal", new Document("$add", List.of("$attemptsTotal", 1)))
                    .append("attemptsInCycle", new Document("$add", List.of("$attemptsInCycle", 1)));
            Document document = outbox.findOneAndUpdate(expiredFilter(), List.of(new Document("$set", fields)),
                    new FindOneAndUpdateOptions().sort(Sorts.ascending("leaseUntil", "_id"))
                            .hint(new Document("status", 1).append("leaseUntil", 1).append("_id", 1)).returnDocument(ReturnDocument.AFTER));
            if (document == null) document = outbox.findOneAndUpdate(dueFilter(), List.of(new Document("$set", fields)),
                    new FindOneAndUpdateOptions().sort(Sorts.ascending("nextAttemptAt", "_id"))
                            .hint(new Document("status", 1).append("nextAttemptAt", 1).append("_id", 1)).returnDocument(ReturnDocument.AFTER));
            if (document == null) break;
            try {
                claims.add(toClaim(document));
            } catch (IllegalArgumentException | IllegalStateException | NullPointerException | ClassCastException invalid) {
                outbox.updateOne(Filters.and(Filters.eq("_id", document.get("_id")), Filters.eq("leaseToken", token),
                                Filters.eq("status", OutboxStatus.CLAIMED.name()),
                                Filters.expr(new Document("$gt", List.of("$leaseUntil", "$$NOW")))),
                        Updates.combine(Updates.set("status", OutboxStatus.DEAD.name()),
                                Updates.set("lastPublishOutcome", PublishOutcome.PERMANENT.name()),
                                Updates.set("lastErrorCode", "OUTBOX_SCHEMA_INVALID"), Updates.currentDate("deadAt"),
                                Updates.unset("leaseToken"), Updates.unset("leaseOwner"), Updates.unset("leaseUntil")));
            }
        }
        return List.copyOf(claims);
    }

    /** broker 确认后推进 PUBLISHED；fencing token 不匹配时返回 false。 */
    @Override
    public boolean markPublished(OutboxClaim claim, BrokerReceipt receipt, Instant now) {
        Objects.requireNonNull(claim, "claim");
        Objects.requireNonNull(receipt, "receipt");
        Objects.requireNonNull(now, "now");
        Instant serverNow = serverNow();
        Bson filter = leaseFilter(claim);
        Document broker = new Document("topic", receipt.topic()).append("partition", receipt.partition())
                .append("offset", receipt.offset()).append("confirmedAt", Date.from(serverNow));
        return outbox.updateOne(filter, Updates.combine(Updates.set("status", OutboxStatus.PUBLISHED.name()),
                Updates.set("brokerReceipt", broker), Updates.set("publishedAt", Date.from(serverNow)),
                Updates.unset("leaseOwner"), Updates.unset("leaseToken"), Updates.unset("leaseUntil")))
                .getModifiedCount() == 1;
    }

    /** 可重试或未知结果后安排下一次发送；旧 fencing token 不覆盖新 owner。 */
    @Override
    public boolean markRetry(OutboxClaim claim, PublishOutcome outcome, String errorCode, Duration retryDelay) {
        Objects.requireNonNull(claim, "claim");
        Objects.requireNonNull(outcome, "outcome");
        requireText(errorCode, "errorCode");
        Objects.requireNonNull(retryDelay, "retryDelay");
        if (retryDelay.isNegative()) throw new IllegalArgumentException("retryDelay must not be negative");
        Instant serverNow = serverNow();
        Bson filter = Filters.and(Filters.eq("_id", claim.event().eventId()),
                Filters.eq("status", OutboxStatus.CLAIMED.name()), Filters.eq("leaseToken", claim.leaseToken()),
                Filters.expr(new Document("$gt", List.of("$leaseUntil", "$$NOW"))));
        return outbox.updateOne(filter, Updates.combine(Updates.set("status", OutboxStatus.RETRY_WAIT.name()),
                Updates.set("lastPublishOutcome", outcome.name()), Updates.set("lastErrorCode", errorCode),
                Updates.set("nextAttemptAt", Date.from(serverNow.plus(retryDelay))), Updates.unset("leaseOwner"),
                Updates.unset("leaseToken"), Updates.unset("leaseUntil"))).getModifiedCount() == 1;
    }

    /** 永久失败后进入 DEAD；旧 token 不能覆盖新 owner。 */
    @Override
    public boolean markDead(OutboxClaim claim, PublishOutcome outcome, String errorCode, Instant now) {
        Objects.requireNonNull(claim, "claim");
        Objects.requireNonNull(outcome, "outcome");
        requireText(errorCode, "errorCode");
        Objects.requireNonNull(now, "now");
        Instant serverNow = serverNow();
        Bson filter = leaseFilter(claim);
        return outbox.updateOne(filter, Updates.combine(Updates.set("status", OutboxStatus.DEAD.name()),
                Updates.set("lastPublishOutcome", outcome.name()), Updates.set("lastErrorCode", errorCode),
                Updates.set("deadAt", Date.from(serverNow)), Updates.unset("leaseOwner"), Updates.unset("leaseToken"),
                Updates.unset("leaseUntil"))).getModifiedCount() == 1;
    }

    /** 仅允许 DEAD 事件按原摘要重新进入 PENDING；审计字段与 generation 同次更新。 */
    @Override
    public boolean replayDead(OutboxReplayRequest request) {
        Objects.requireNonNull(request, "request");
        if (replayRecorded(request)) return true;
        Instant serverNow = serverNow();
        Bson filter = Filters.and(Filters.eq("_id", request.eventId()), Filters.eq("sourceId", request.sourceId()),
                request.forcePublished() ? Filters.in("status", OutboxStatus.DEAD.name(), OutboxStatus.PUBLISHED.name())
                        : Filters.eq("status", OutboxStatus.DEAD.name()), Filters.eq("eventHash", request.eventHash()),
                Filters.eq("replayGeneration", request.expectedGeneration()),
                Filters.ne("replayAudit.requestId", request.requestId()));
        Document audit = new Document("requestId", request.requestId()).append("generation", request.expectedGeneration())
                .append("operator", request.operator()).append("reason", request.reason())
                .append("eventHash", request.eventHash()).append("at", Date.from(serverNow));
        audit.append("forcePublished", request.forcePublished());
        boolean updated = outbox.updateOne(filter, Updates.combine(Updates.set("status", OutboxStatus.PENDING.name()),
                Updates.set("attemptsInCycle", 0),
                Updates.set("nextAttemptAt", Date.from(serverNow)), Updates.inc("replayGeneration", 1),
                Updates.push("replayAudit", audit),
                Updates.set("replayedAt", Date.from(serverNow)), Updates.unset("lastErrorCode"),
                Updates.unset("lastPublishOutcome"))).getModifiedCount() == 1;
        return updated || replayRecorded(request);
    }

    private boolean replayRecorded(OutboxReplayRequest request) {
        Document document = outbox.find(Filters.and(Filters.eq("_id", request.eventId()),
                Filters.eq("sourceId", request.sourceId()))).first();
        if (document == null) return false;
        for (Document audit : document.getList("replayAudit", Document.class, List.of())) {
            if (!request.requestId().equals(audit.getString("requestId"))) continue;
            if (request.expectedGeneration() != audit.getInteger("generation")
                    || !request.eventHash().equals(audit.getString("eventHash"))
                    || !request.operator().equals(audit.getString("operator"))
                    || !request.reason().equals(audit.getString("reason"))) {
                throw new IllegalStateException("outbox replay request identity conflict");
            }
            if (request.forcePublished() != audit.getBoolean("forcePublished", false)) {
                throw new IllegalStateException("outbox replay force flag conflict");
            }
            return true;
        }
        return false;
    }

    /** 按 sourceId 与 eventId 读取原事件；不把 PUBLISHED 解释为消费者完成。 */
    @Override
    public Optional<WalletChangedEvent> find(String sourceId, String eventId) {
        requireText(sourceId, "sourceId");
        requireText(eventId, "eventId");
        Document document = outbox.find(Filters.and(Filters.eq("sourceId", sourceId), Filters.eq("_id", eventId))).first();
        return document == null ? Optional.empty() : Optional.of(toEvent(document));
    }

    private Bson dueFilter() {
        return Filters.and(Filters.eq("schemaVersion", 2), Filters.lt("attemptsInCycle", 10),
                Filters.in("status", OutboxStatus.PENDING.name(), OutboxStatus.RETRY_WAIT.name()),
                Filters.expr(new Document("$lte", List.of("$nextAttemptAt", "$$NOW"))));
    }

    private Bson expiredFilter() {
        return Filters.and(Filters.eq("schemaVersion", 2), Filters.lt("attemptsInCycle", 10),
                Filters.eq("status", OutboxStatus.CLAIMED.name()),
                Filters.expr(new Document("$lte", List.of("$leaseUntil", "$$NOW"))));
    }

    private Bson leaseFilter(OutboxClaim claim) {
        return Filters.and(Filters.eq("_id", claim.event().eventId()),
                Filters.eq("status", OutboxStatus.CLAIMED.name()), Filters.eq("leaseToken", claim.leaseToken()),
                Filters.expr(new Document("$gt", List.of("$leaseUntil", "$$NOW"))));
    }

    private OutboxClaim toClaim(Document document) {
        return new OutboxClaim(toEvent(document), document.getString("leaseOwner"), document.getString("leaseToken"),
                document.getDate("leaseUntil").toInstant(), document.getInteger("attemptsTotal", 0),
                document.getInteger("attemptsInCycle", 0));
    }

    /** 将 Mongo 文档映射为事件并核验不可变摘要。 */
    static WalletChangedEvent toEvent(Document document) {
        int schema = document.getInteger("eventSchemaVersion", -1);
        if (document.getInteger("schemaVersion", -1) != 2
                || schema != 1 || !"WalletChanged".equals(document.getString("eventType"))) {
            throw new IllegalStateException("wallet outbox schema is unsupported");
        }
        Instant occurredAt = document.getDate("createdAt").toInstant();
        WalletChangedEvent event = new WalletChangedEvent(schema, document.getString("sourceId"),
                document.getString("_id"), document.getString("aggregateId"), occurredAt,
                document.getString("traceId"), document.getString("realmId"), document.getLong("playerUid"),
                document.getString("currencyId"), document.getString("transactionId"),
                WalletDirection.valueOf(document.getString("direction")), document.getLong("amountMinor"),
                document.getString("reasonCode"), document.getString("sourceRef"), document.getString("requestHash"),
                document.getLong("balanceAfter"), document.getLong("accountVersion"), document.getString("eventHash"));
        String expected = WalletEventHashes.sha256(schema, event.sourceId(), event.eventId(), event.aggregateId(),
                event.occurredAt(), event.traceId(), event);
        if (!expected.equals(event.eventHash())) throw new IllegalStateException("wallet outbox event hash mismatch");
        return event;
    }

    private static void requireText(String value, String name) {
        if (value == null || value.isBlank()) throw new IllegalArgumentException(name + " must not be blank");
    }

    /** Mongo hello.localTime 是 outbox 状态推进的唯一时钟来源。 */
    private Instant serverNow() {
        Date localTime = database.runCommand(new Document("hello", 1)).getDate("localTime");
        if (localTime == null) throw new IllegalStateException("Mongo hello did not return localTime");
        return localTime.toInstant();
    }
}
