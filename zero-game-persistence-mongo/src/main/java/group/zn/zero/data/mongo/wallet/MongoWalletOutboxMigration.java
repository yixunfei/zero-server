package group.zn.zero.data.mongo.wallet;

import com.mongodb.client.MongoCollection;
import com.mongodb.client.MongoDatabase;
import com.mongodb.client.model.Filters;
import com.mongodb.client.model.Sorts;
import com.mongodb.client.model.Updates;
import group.zn.zero.game.persistence.WalletChangedEvent;
import group.zn.zero.game.persistence.WalletDirection;
import group.zn.zero.game.persistence.WalletEventHashes;
import java.time.Instant;
import java.util.Date;
import java.util.List;
import java.util.Objects;
import org.bson.Document;

/** 显式、可续跑的 B3a outbox v1 到 B3b v2 单向迁移；不触碰钱包权威集合。 @author zn */
public final class MongoWalletOutboxMigration {
    /** 待迁移集合。 */
    private final MongoCollection<Document> outbox;
    /** 迁移后固定的 source namespace。 */
    private final String sourceId;

    /** 创建迁移器；调用方必须先停止旧 writer 并完成备份。 */
    public MongoWalletOutboxMigration(MongoDatabase database, String sourceId) {
        Objects.requireNonNull(database, "database");
        if (sourceId == null || sourceId.isBlank()) throw new IllegalArgumentException("sourceId is required");
        this.sourceId = sourceId;
        outbox = database.getCollection("wallet_outbox").withWriteConcern(com.mongodb.WriteConcern.MAJORITY);
    }

    /** 迁移指定数量的旧 PENDING 事件；dryRun 只验证并计数，重复调用可续跑。 */
    public MigrationBatch migrate(int limit, boolean dryRun) {
        if (limit <= 0 || limit > 1000) throw new IllegalArgumentException("limit must be 1..1000");
        validateExisting();
        List<Document> batch = outbox.find(Filters.eq("schemaVersion", 1)).sort(Sorts.ascending("_id")).limit(limit).into(new java.util.ArrayList<>());
        int migrated = 0;
        for (Document old : batch) {
            WalletChangedEvent event = convert(old);
            if (dryRun) {
                migrated++;
                continue;
            }
            var result = outbox.updateOne(Filters.and(Filters.eq("_id", old.getString("_id")),
                            Filters.eq("schemaVersion", 1), Filters.eq("status", "PENDING")),
                    Updates.combine(Updates.set("schemaVersion", 2), Updates.set("eventSchemaVersion", 1),
                            Updates.set("eventType", "WalletChanged"), Updates.set("sourceId", sourceId),
                            Updates.set("aggregateId", event.aggregateId()),
                            Updates.set("traceId", event.traceId()), Updates.set("traceOrigin", "migrated"),
                            Updates.set("eventHash", event.eventHash()), Updates.set("attemptsTotal", 0),
                            Updates.set("attemptsInCycle", 0), Updates.set("replayGeneration", 0),
                            Updates.set("nextAttemptAt", Date.from(Instant.now()))));
            if (result.getModifiedCount() == 1) migrated++;
            else if (outbox.find(Filters.and(Filters.eq("_id", old.getString("_id")),
                    Filters.eq("schemaVersion", 2))).first() == null) {
                throw new IllegalStateException("outbox changed during migration; stop and inspect event " + old.getString("_id"));
            }
        }
        return new MigrationBatch(batch.size(), migrated, dryRun);
    }

    private WalletChangedEvent convert(Document old) {
        if (!"PENDING".equals(old.getString("status")) || old.getInteger("schemaVersion", -1) != 1) {
            throw new IllegalStateException("only schema v1 PENDING outbox records can be migrated");
        }
        Date createdAt = old.getDate("createdAt");
        if (createdAt == null) throw new IllegalStateException("legacy outbox event has no createdAt");
        String traceId = "migrated:" + old.getString("requestHash");
        String aggregateId = aggregateId(old.getString("realmId"), old.getLong("playerUid"), old.getString("currencyId"));
        WalletChangedEvent incomplete = new WalletChangedEvent(1, sourceId, old.getString("_id"),
                aggregateId, createdAt.toInstant(), traceId, old.getString("realmId"),
                old.getLong("playerUid"), old.getString("currencyId"), old.getString("transactionId"),
                WalletDirection.valueOf(old.getString("direction")), old.getLong("amountMinor"),
                old.getString("reasonCode"), old.getString("sourceRef"), old.getString("requestHash"),
                old.getLong("balanceAfter"), old.getLong("accountVersion"), "0".repeat(64));
        String hash = WalletEventHashes.sha256(1, sourceId, incomplete.eventId(), incomplete.aggregateId(),
                incomplete.occurredAt(), traceId, incomplete);
        return new WalletChangedEvent(1, sourceId, incomplete.eventId(), incomplete.aggregateId(),
                incomplete.occurredAt(), traceId, incomplete.realmId(), incomplete.playerUid(),
                incomplete.currencyId(), incomplete.transactionId(), incomplete.direction(), incomplete.amountMinor(),
                incomplete.reasonCode(), incomplete.sourceRef(), incomplete.requestHash(), incomplete.balanceAfter(),
                incomplete.accountVersion(), hash);
    }

    /** 一轮迁移计数。 */
    public record MigrationBatch(int scanned, int migratedOrValid, boolean dryRun) { }

    /** 从头扫描所有 v1 记录；dry-run 只读，apply 按批条件更新并可在中断后重跑。 */
    public int migrateAll(boolean dryRun) {
        validateExisting();
        String cursor = null;
        int total = 0;
        while (true) {
            var filter = cursor == null ? Filters.eq("schemaVersion", 1)
                    : Filters.and(Filters.eq("schemaVersion", 1), Filters.gt("_id", cursor));
            List<Document> batch = outbox.find(filter).sort(Sorts.ascending("_id")).limit(100)
                    .into(new java.util.ArrayList<>());
            if (batch.isEmpty()) return total;
            cursor = batch.getLast().getString("_id");
            for (Document document : batch) convert(document);
            if (dryRun) total += batch.size();
            else {
                for (Document document : batch) {
                    var result = migrateOne(document);
                    if (result) total++;
                }
            }
        }
    }

    private boolean migrateOne(Document old) {
        WalletChangedEvent event = convert(old);
        var result = outbox.updateOne(Filters.and(Filters.eq("_id", old.getString("_id")),
                        Filters.eq("schemaVersion", 1), Filters.eq("status", "PENDING")),
                Updates.combine(Updates.set("schemaVersion", 2), Updates.set("eventSchemaVersion", 1),
                        Updates.set("eventType", "WalletChanged"), Updates.set("sourceId", sourceId),
                        Updates.set("aggregateId", event.aggregateId()), Updates.set("traceId", event.traceId()),
                        Updates.set("traceOrigin", "migrated"), Updates.set("eventHash", event.eventHash()),
                        Updates.set("attemptsTotal", 0), Updates.set("attemptsInCycle", 0),
                        Updates.set("replayGeneration", 0), Updates.set("nextAttemptAt", new Date())));
        if (result.getModifiedCount() == 1) return true;
        if (outbox.find(Filters.and(Filters.eq("_id", old.getString("_id")),
                Filters.eq("schemaVersion", 2))).first() != null) return false;
        throw new IllegalStateException("outbox changed during migration; stop and inspect event " + old.getString("_id"));
    }

    /** apply 前完整只读核验，包括续跑时已迁移的 v2，拒绝未知格式或换 source。 */
    private void validateExisting() {
        try (var cursor = outbox.find().iterator()) {
            while (cursor.hasNext()) {
                Document document = cursor.next();
                int schema = document.getInteger("schemaVersion", -1);
                if (schema == 1) convert(document);
                else if (schema == 2) {
                    group.zn.zero.game.persistence.OutboxStatus.valueOf(document.getString("status"));
                    WalletChangedEvent event = MongoWalletOutboxStore.toEvent(document);
                    if (!sourceId.equals(event.sourceId())) throw new IllegalStateException("migration source mismatch");
                } else throw new IllegalStateException("unknown outbox schema; migration aborted");
            }
        }
    }

    private String aggregateId(String realmId, long playerUid, String currencyId) {
        return part(realmId) + part(Long.toString(playerUid)) + part(currencyId);
    }

    private String part(String value) { return value.length() + ":" + value; }
}
