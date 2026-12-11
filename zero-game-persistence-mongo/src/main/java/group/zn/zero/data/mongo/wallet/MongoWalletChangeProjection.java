package group.zn.zero.data.mongo.wallet;

import com.mongodb.MongoException;
import com.mongodb.ReadConcern;
import com.mongodb.ReadPreference;
import com.mongodb.TransactionOptions;
import com.mongodb.WriteConcern;
import com.mongodb.client.ClientSession;
import com.mongodb.client.model.Filters;
import com.mongodb.client.model.Updates;
import com.mongodb.client.MongoClient;
import com.mongodb.client.MongoCollection;
import com.mongodb.client.MongoDatabase;
import group.zn.zero.game.persistence.WalletChangedEvent;
import group.zn.zero.game.persistence.WalletChangeProjectionPort;
import group.zn.zero.game.persistence.WalletProjectionResult;
import group.zn.zero.game.persistence.WalletConsumerConflictException;
import java.time.Instant;
import java.util.Objects;
import java.util.concurrent.TimeUnit;
import org.bson.Document;

/** Mongo 钱包变化观察投影；inbox 与最新版本投影共享一个事务。 @author zn */
public final class MongoWalletChangeProjection implements WalletChangeProjectionPort {
    /** Mongo 客户端；由组合根管理生命周期。 */
    private final MongoClient client;
    /** 数据库名称。 */
    private final String databaseName;
    /** 去重收据集合。 */
    private final MongoCollection<Document> inbox;
    /** 账户最新观察快照集合。 */
    private final MongoCollection<Document> projection;
    /** 观察投影事务配置。 */
    private static final TransactionOptions OPTIONS = TransactionOptions.builder()
            .readConcern(ReadConcern.SNAPSHOT).writeConcern(WriteConcern.MAJORITY)
            .readPreference(ReadPreference.primary()).maxCommitTime(5L, TimeUnit.SECONDS).build();

    /** 创建投影集合并建立事件身份唯一索引。 */
    public MongoWalletChangeProjection(MongoClient client, String databaseName) {
        this.client = Objects.requireNonNull(client, "client");
        this.databaseName = requireText(databaseName, "databaseName");
        MongoDatabase database = client.getDatabase(this.databaseName);
        inbox = database.getCollection("wallet_event_inbox").withReadPreference(ReadPreference.primary());
        projection = database.getCollection("wallet_change_projection").withReadPreference(ReadPreference.primary());
        inbox.createIndex(new Document("_id", 1));
        inbox.createIndex(new Document("consumerId", 1).append("sourceId", 1).append("aggregateId", 1)
                .append("accountVersion", 1), new com.mongodb.client.model.IndexOptions().unique(true));
        projection.createIndex(new Document("_id", 1));
    }

    /** 事务化去重与版本投影；同键异摘要直接抛出完整性冲突。 */
    @Override
    public WalletProjectionResult apply(WalletChangedEvent event) {
        Objects.requireNonNull(event, "event");
        for (int attempt = 0; attempt < 3; attempt++) {
            try (ClientSession session = client.startSession()) {
                return session.withTransaction(() -> applyInTransaction(session, event), OPTIONS);
            } catch (MongoException failure) {
                if (failure.getCode() == 11000 && attempt < 2) continue;
                throw failure;
            }
        }
        throw new IllegalStateException("unreachable projection retry state");
    }

    /** 可信本地工具校验隔离原文后重放；inbox、投影、解决状态与审计在同一事务。
     * @param failureId 原 Kafka record 隔离键。
     * @param rawHash 原始字节摘要；调用方必须从持久原文解码并验证事件，禁止修补载荷。
     * @param event 校验后的原事件。
     * @param requestId 稳定管理请求 ID。
     * @param operator 本地操作人。
     * @param reason 审计原因。
     * @return 首次应用或已存在收据；失败不改变隔离状态，线程安全。
     */
    public WalletProjectionResult replayQuarantined(String failureId, String rawHash, WalletChangedEvent event,
            String requestId, String operator, String reason) {
        requireText(failureId, "failureId"); requireText(rawHash, "rawHash");
        requireText(requestId, "requestId"); requireText(operator, "operator"); requireText(reason, "reason");
        try (ClientSession session = client.startSession()) {
            return session.withTransaction(() -> {
                var failures = client.getDatabase(databaseName).getCollection("wallet_consumer_failures");
                Document stored = failures.find(session, new Document("_id", failureId)).first();
                if (stored == null || !rawHash.equals(stored.getString("rawHash"))
                        || !event.kafkaKey().equals(stored.getString("kafkaKey"))) {
                    throw new IllegalStateException("quarantine replay identity mismatch");
                }
                Document audit = new Document("requestId", requestId).append("operator", operator).append("reason", reason)
                        .append("eventId", event.eventId()).append("eventHash", event.eventHash());
                if ("RESOLVED".equals(stored.getString("status"))) {
                    if (!audit.equals(stored.get("resolution", Document.class))) throw new IllegalStateException("resolution request conflict");
                    return WalletProjectionResult.DUPLICATE;
                }
                if (!"UNRESOLVED".equals(stored.getString("status"))) throw new IllegalStateException("record is not quarantined");
                WalletProjectionResult result = applyInTransaction(session, event);
                failures.updateOne(session, new Document("_id", failureId), Updates.combine(Updates.set("status", "RESOLVED"),
                        Updates.set("resolution", audit), Updates.currentDate("resolvedAt")));
                return result;
            }, OPTIONS);
        }
    }

    private WalletProjectionResult applyInTransaction(ClientSession session, WalletChangedEvent event) {
        MongoDatabase database = client.getDatabase(databaseName);
        MongoCollection<Document> transactionalInbox = database.getCollection("wallet_event_inbox");
        MongoCollection<Document> transactionalProjection = database.getCollection("wallet_change_projection");
        String inboxId = event.consumerKey("wallet-change-projection-v1");
        Document existing = transactionalInbox.find(session, new Document("_id", inboxId)).first();
        if (existing != null) {
            if (!event.eventHash().equals(existing.getString("eventHash"))) {
                throw new WalletConsumerConflictException("wallet consumer event hash conflict");
            }
            return WalletProjectionResult.DUPLICATE;
        }
        String projectionId = part(inboxIdConsumer()) + part(event.sourceId()) + part(event.aggregateId());
        Document versionReceipt = transactionalInbox.find(session, new Document("consumerId", inboxIdConsumer())
                .append("sourceId", event.sourceId()).append("aggregateId", event.aggregateId())
                .append("accountVersion", event.accountVersion())).first();
        if (versionReceipt != null) throw new WalletConsumerConflictException("wallet historical version conflict");
        Document current = transactionalProjection.find(session, new Document("_id", projectionId)).first();
        if (current != null) {
            long version = current.getLong("accountVersion");
            if (version == event.accountVersion() && !event.eventId().equals(current.getString("eventId"))) {
                throw new WalletConsumerConflictException("wallet projection version conflict");
            }
        }
        Instant now = Instant.now();
        transactionalInbox.insertOne(session, new Document("_id", inboxId)
                .append("consumerId", "wallet-change-projection-v1")
                .append("sourceId", event.sourceId()).append("eventId", event.eventId())
                .append("aggregateId", event.aggregateId())
                .append("eventHash", event.eventHash()).append("accountVersion", event.accountVersion())
                .append("appliedAt", java.util.Date.from(now)).append("schemaVersion", 1));
        if (current == null) {
            transactionalProjection.insertOne(session, new Document("_id", projectionId)
                    .append("consumerId", "wallet-change-projection-v1").append("sourceId", event.sourceId())
                    .append("aggregateId", event.aggregateId()).append("realmId", event.realmId())
                    .append("playerUid", event.playerUid()).append("currencyId", event.currencyId())
                    .append("balanceAfter", event.balanceAfter()).append("accountVersion", event.accountVersion())
                    .append("eventId", event.eventId()).append("eventHash", event.eventHash())
                    .append("observedEventCount", 1L).append("updatedAt", java.util.Date.from(now)));
        } else if (current.getLong("accountVersion") < event.accountVersion()) {
            transactionalProjection.updateOne(session, Filters.eq("_id", projectionId), Updates.combine(
                    Updates.inc("observedEventCount", 1L), Updates.set("realmId", event.realmId()),
                    Updates.set("playerUid", event.playerUid()), Updates.set("currencyId", event.currencyId()),
                    Updates.set("balanceAfter", event.balanceAfter()), Updates.set("accountVersion", event.accountVersion()),
                    Updates.set("eventId", event.eventId()), Updates.set("eventHash", event.eventHash()),
                    Updates.set("updatedAt", java.util.Date.from(now))));
        } else {
            transactionalProjection.updateOne(session, Filters.eq("_id", projectionId), Updates.combine(
                    Updates.inc("observedEventCount", 1L), Updates.set("updatedAt", java.util.Date.from(now))));
        }
        return WalletProjectionResult.APPLIED;
    }

    private static String requireText(String value, String name) {
        if (value == null || value.isBlank()) throw new IllegalArgumentException(name + " must not be blank");
        return value;
    }

    private String inboxIdConsumer() { return "wallet-change-projection-v1"; }

    private String part(String value) { return value.length() + ":" + value; }
}
