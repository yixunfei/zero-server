package group.zn.zero.data.mongo.wallet;

import com.mongodb.client.model.Filters;

import com.mongodb.MongoException;
import com.mongodb.ReadConcern;
import com.mongodb.ReadPreference;
import com.mongodb.TransactionOptions;
import com.mongodb.WriteConcern;
import com.mongodb.client.ClientSession;
import com.mongodb.client.MongoClient;
import com.mongodb.client.MongoCollection;
import com.mongodb.client.MongoDatabase;
import group.zn.zero.game.persistence.WalletCommand;
import group.zn.zero.game.persistence.WalletBalance;
import group.zn.zero.game.persistence.WalletDirection;
import group.zn.zero.game.persistence.WalletResult;
import group.zn.zero.game.persistence.WalletStatus;
import group.zn.zero.game.persistence.WalletTransactionPort;
import group.zn.zero.game.persistence.WalletChangedEvent;
import group.zn.zero.game.persistence.WalletEventHashes;
import group.zn.zero.game.persistence.GameDataError;
import group.zn.zero.core.error.ZeroException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.Date;
import java.util.concurrent.TimeUnit;
import org.bson.Document;

/** Mongo 副本集钱包事务实现；standalone 拓扑在构造时拒绝。 @author zn */
public final class MongoWalletTransactions implements WalletTransactionPort {
    /** Mongo 客户端；由组合根持有生命周期。 */
    private final MongoClient client;
    /** 账户集合。 */
    private final MongoCollection<Document> accounts;
    /** 不可变账本集合。 */
    private final MongoCollection<Document> ledger;
    /** 幂等收据集合。 */
    private final MongoCollection<Document> receipts;
    /** 事务 outbox 集合。 */
    private final MongoCollection<Document> outbox;
    /** 启动时冻结的币种白名单；整数最小单位精度由业务定义。 */
    private final Set<String> currencies;
    /** 外部事件源身份；必须由部署稳定配置。 */
    private final String sourceId;
    /** 多文档事务采用 snapshot 读和 majority 确认。 */
    private static final TransactionOptions TRANSACTION_OPTIONS = TransactionOptions.builder()
            .readConcern(ReadConcern.SNAPSHOT).writeConcern(WriteConcern.MAJORITY)
            .readPreference(ReadPreference.primary()).maxCommitTime(5L, TimeUnit.SECONDS).build();

    /**
     * 创建事务仓库并检查副本集拓扑、创建集合唯一键索引。
     * @param client 由调用方管理的 Mongo client。
     * @param databaseName 游戏数据数据库名。
     * @param currencies 不可为空的币种白名单，复制后线程安全。
     * @throws IllegalStateException standalone Mongo 不支持本钱包原子边界。
     */
    public MongoWalletTransactions(MongoClient client, String databaseName, Set<String> currencies) {
        this(client, databaseName, currencies, System.getenv().getOrDefault("ZERO_OUTBOX_SOURCE_ID", "wallet-default"));
    }

    /**
     * 创建带稳定事件源身份的钱包事务仓库。
     * @param client 由调用方管理的 Mongo client。
     * @param databaseName 游戏数据数据库名。
     * @param currencies 不可为空的币种白名单。
     * @param sourceId 外部事件源身份；同一钱包库生命周期内必须稳定。
     */
    public MongoWalletTransactions(MongoClient client, String databaseName, Set<String> currencies, String sourceId) {
        this.client = Objects.requireNonNull(client, "client");
        this.currencies = Set.copyOf(currencies);
        this.sourceId = requireText(sourceId, "sourceId");
        if (this.currencies.isEmpty()) throw new IllegalArgumentException("currencies must not be empty");
        this.currencies.forEach(currency -> WalletCommand.requireIdentity("validation", 1, currency, "validation"));
        MongoDatabase database = client.getDatabase(requireText(databaseName, "databaseName"));
        requireReplicaSet(database);
        accounts = database.getCollection("wallet_accounts").withReadPreference(ReadPreference.primary())
                .withReadConcern(ReadConcern.MAJORITY);
        ledger = database.getCollection("wallet_ledger");
        receipts = database.getCollection("wallet_receipts").withReadPreference(ReadPreference.primary())
                .withReadConcern(ReadConcern.MAJORITY);
        outbox = database.getCollection("wallet_outbox");
        if (outbox.find(Filters.or(Filters.ne("schemaVersion", 2), Filters.ne("sourceId", sourceId)))
                .projection(new Document("_id", 1)).first() != null) {
            throw new IllegalStateException("wallet outbox schema/source mismatch; stop writers and run explicit migration");
        }
        accounts.createIndex(new Document("_id", 1));
        ledger.createIndex(new Document("_id", 1));
        receipts.createIndex(new Document("_id", 1));
        outbox.createIndex(new Document("_id", 1));
    }

    /** 事务内先查收据，再对账户做版本条件变更并追加事实与 outbox。 */
    @Override
    public WalletResult apply(WalletCommand command) {
        Objects.requireNonNull(command, "command");
        requireCurrency(command.currencyId());
        String requestHash = requestHash(command);
        for (int attempt = 0; attempt < 3; attempt++) {
            try (ClientSession session = client.startSession()) {
                return session.withTransaction(() -> applyInTransaction(session, command, requestHash),
                        TRANSACTION_OPTIONS);
            } catch (MongoException failure) {
                // 首账户或同键收据的唯一键竞争可能没有 transient 标签；仅重放确定已中止的 duplicate-key。
                if (failure.getCode() == 11000 && attempt < 2) continue;
                return resolveAfterFailure(command, failure);
            }
        }
        throw new IllegalStateException("unreachable wallet retry state");
    }

    /** 按原业务键读取收据，读不到时返回空；查询异常向调用方传播。 */
    @Override
    public Optional<WalletResult> find(WalletCommand command) {
        Objects.requireNonNull(command, "command");
        requireCurrency(command.currencyId());
        Document receipt = receipts.find(new Document("_id", command.idempotencyKey())).first();
        if (receipt == null) return Optional.empty();
        requireMatchingHash(receipt, requestHash(command));
        return Optional.of(toResult(receipt));
    }

    /** 按复合业务键读取收据；不接受客户端提供的金额、方向或原因字段。 */
    @Override
    public Optional<WalletResult> find(String realmId, long playerUid, String currencyId, String transactionId) {
        WalletCommand.requireIdentity(realmId, playerUid, currencyId, transactionId);
        requireCurrency(currencyId);
        String key = walletKey(realmId, playerUid, currencyId, transactionId);
        Document receipt = receipts.find(new Document("_id", key)).first();
        return receipt == null ? Optional.empty() : Optional.of(toResult(receipt));
    }

    /** 从 primary 读取账户余额；未初始化账户返回零余额。 */
    @Override
    public WalletBalance balance(String realmId, long playerUid, String currencyId) {
        WalletCommand.requireIdentity(realmId, playerUid, currencyId, "balance");
        requireCurrency(currencyId);
        String accountId = part(requireText(realmId, "realmId")) + part(Long.toString(playerUid))
                + part(requireText(currencyId, "currencyId"));
        Document account = accounts.find(new Document("_id", accountId)).first();
        if (account == null) return new WalletBalance(realmId, playerUid, currencyId, 0L, 0L);
        return new WalletBalance(realmId, playerUid, currencyId, account.getLong("balanceMinor"), account.getLong("version"));
    }

    private WalletResult applyInTransaction(ClientSession session, WalletCommand command, String requestHash) {
        Document previousReceipt = receipts.find(session, new Document("_id", command.idempotencyKey())).first();
        if (previousReceipt != null) {
            requireMatchingHash(previousReceipt, requestHash);
            return toResult(previousReceipt);
        }
        String accountId = accountId(command);
        Document account = accounts.find(session, new Document("_id", accountId)).first();
        long balance = account == null ? 0L : account.getLong("balanceMinor");
        long version = account == null ? 0L : account.getLong("version");
        WalletResult result = nextResult(command, balance, version);
        if (result.status() == WalletStatus.REJECTED) {
            receipts.insertOne(session, toReceipt(command, requestHash, result));
            return result;
        }
        saveAccount(session, command, accountId, version, result);
        ledger.insertOne(session, toLedger(command, requestHash, balance, result));
        receipts.insertOne(session, toReceipt(command, requestHash, result));
        outbox.insertOne(session, toOutbox(command, requestHash, result));
        return result;
    }

    private WalletResult nextResult(WalletCommand command, long balance, long version) {
        if (command.direction() == WalletDirection.DEBIT && command.amountMinor() > balance) {
            return new WalletResult(command.idempotencyKey(), WalletStatus.REJECTED, balance, version,
                    "WALLET_INSUFFICIENT_BALANCE");
        }
        final long nextBalance;
        final long nextVersion;
        try {
            nextVersion = Math.addExact(version, 1L);
            nextBalance = command.direction() == WalletDirection.CREDIT
                    ? Math.addExact(balance, command.amountMinor()) : Math.subtractExact(balance, command.amountMinor());
        } catch (ArithmeticException overflow) {
            return new WalletResult(command.idempotencyKey(), WalletStatus.REJECTED, balance, version,
                    "WALLET_AMOUNT_OVERFLOW");
        }
        return new WalletResult(command.idempotencyKey(), WalletStatus.APPLIED, nextBalance,
                nextVersion, "APPLIED");
    }

    private void saveAccount(ClientSession session, WalletCommand command, String accountId,
            long version, WalletResult result) {
        Document next = new Document("_id", accountId).append("realmId", command.realmId())
                .append("playerUid", command.playerUid()).append("currencyId", command.currencyId())
                .append("balanceMinor", result.balanceAfter()).append("version", result.accountVersion())
                .append("schemaVersion", 1).append("updatedAt", new Date());
        if (version == 0L) {
            accounts.insertOne(session, next);
            return;
        }
        long matched = accounts.replaceOne(session,
                new Document("_id", accountId).append("version", version), next).getMatchedCount();
        if (matched != 1L) {
            MongoException conflict = new MongoException(112, "wallet account version conflict");
            conflict.addLabel(MongoException.TRANSIENT_TRANSACTION_ERROR_LABEL);
            throw conflict;
        }
    }

    private WalletResult resolveAfterFailure(WalletCommand command, MongoException failure) {
        try {
            Optional<WalletResult> resolved = find(command);
            if (resolved.isPresent()) return resolved.orElseThrow();
        } catch (WalletIdempotencyConflictException conflict) {
            throw conflict;
        } catch (RuntimeException readFailure) {
            failure.addSuppressed(readFailure);
        }
        if (failure.getCode() == 121 || failure.getCode() == 13 || failure.getCode() == 11000) {
            throw ZeroException.of(GameDataError.GAME_DATA_UNAVAILABLE, "wallet transaction aborted", failure);
        }
        throw new WalletWriteUnknownException("wallet transaction result is unknown", failure);
    }

    private Document toLedger(WalletCommand command, String hash, long balanceBefore, WalletResult result) {
        return commandDocument(command, hash).append("_id", command.idempotencyKey())
                .append("deltaMinor", command.direction() == WalletDirection.CREDIT
                        ? command.amountMinor() : -command.amountMinor())
                .append("balanceBefore", balanceBefore).append("balanceAfter", result.balanceAfter())
                .append("versionBefore", result.accountVersion() - 1).append("accountVersion", result.accountVersion());
    }

    private Document toReceipt(WalletCommand command, String hash, WalletResult result) {
        return commandDocument(command, hash).append("_id", command.idempotencyKey())
                .append("status", result.status().name()).append("balanceAfter", result.balanceAfter())
                .append("accountVersion", result.accountVersion()).append("reasonCode", result.reasonCode());
    }

    private Document toOutbox(WalletCommand command, String hash, WalletResult result) {
        Document document = commandDocument(command, hash).append("_id", command.idempotencyKey())
                .append("eventType", "WalletChanged").append("status", "PENDING")
                .append("schemaVersion", 2).append("eventSchemaVersion", 1).append("sourceId", sourceId)
                .append("aggregateId", accountId(command)).append("traceId", "wallet:" + hash)
                .append("traceOrigin", "generated")
                .append("attemptsTotal", 0).append("attemptsInCycle", 0)
                .append("replayGeneration", 0).append("nextAttemptAt", new Date())
                .append("balanceAfter", result.balanceAfter()).append("accountVersion", result.accountVersion());
        WalletChangedEvent event = new WalletChangedEvent(1, sourceId, command.idempotencyKey(),
                accountId(command), document.getDate("createdAt").toInstant(), document.getString("traceId"),
                command.realmId(), command.playerUid(), command.currencyId(), command.transactionId(),
                command.direction(), command.amountMinor(), command.reasonCode(), command.sourceRef(), hash,
                result.balanceAfter(), result.accountVersion(), "0".repeat(64));
        return document.append("eventHash", WalletEventHashes.sha256(1, event.sourceId(), event.eventId(),
                event.aggregateId(), event.occurredAt(), event.traceId(), event));
    }

    private Document commandDocument(WalletCommand command, String hash) {
        return new Document("realmId", command.realmId()).append("playerUid", command.playerUid())
                .append("currencyId", command.currencyId()).append("transactionId", command.transactionId())
                .append("direction", command.direction().name()).append("amountMinor", command.amountMinor())
                .append("reasonCode", command.reasonCode()).append("sourceRef", command.sourceRef())
                .append("requestHash", hash).append("schemaVersion", 1).append("createdAt", new Date());
    }

    private WalletResult toResult(Document receipt) {
        return new WalletResult(receipt.getString("_id"), WalletStatus.valueOf(receipt.getString("status")),
                receipt.getLong("balanceAfter"), receipt.getLong("accountVersion"), receipt.getString("reasonCode"));
    }

    private void requireMatchingHash(Document receipt, String hash) {
        if (!hash.equals(receipt.getString("requestHash"))) {
            throw new WalletIdempotencyConflictException("wallet transaction key was reused with different content");
        }
    }

    private String accountId(WalletCommand command) {
        return part(command.realmId()) + part(Long.toString(command.playerUid())) + part(command.currencyId());
    }

    private String walletKey(String realmId, long playerUid, String currencyId, String transactionId) {
        return part(realmId) + part(Long.toString(playerUid)) + part(currencyId) + part(transactionId);
    }

    private String part(String value) { return value.length() + ":" + value; }

    private String requestHash(WalletCommand command) {
        String canonical = part(command.realmId()) + part(Long.toString(command.playerUid())) + part(command.currencyId())
                + part(command.transactionId()) + part(command.direction().name()) + part(Long.toString(command.amountMinor()))
                + part(command.reasonCode()) + part(command.sourceRef());
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256")
                    .digest(canonical.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException impossible) {
            throw new IllegalStateException("SHA-256 is unavailable", impossible);
        }
    }

    private void requireReplicaSet(MongoDatabase database) {
        Document hello = database.runCommand(new Document("hello", 1));
        if (!hello.containsKey("setName")) {
            throw new IllegalStateException("wallet transactions require a MongoDB replica set");
        }
    }

    private String requireText(String value, String name) {
        if (value == null || value.isBlank()) throw new IllegalArgumentException(name + " must not be blank");
        return value;
    }

    private void requireCurrency(String currency) {
        if (!currencies.contains(currency)) throw ZeroException.of(GameDataError.WALLET_UNKNOWN_CURRENCY);
    }
}
