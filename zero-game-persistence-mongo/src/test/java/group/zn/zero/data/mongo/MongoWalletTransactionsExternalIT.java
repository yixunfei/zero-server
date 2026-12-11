package group.zn.zero.data.mongo;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.mongodb.MongoException;
import com.mongodb.client.MongoClient;
import com.mongodb.client.MongoClients;
import com.mongodb.client.ClientSession;
import com.mongodb.client.MongoDatabase;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.mongo.wallet.MongoWalletTransactions;
import group.zn.zero.data.mongo.wallet.WalletIdempotencyConflictException;
import group.zn.zero.data.mongo.wallet.WalletWriteUnknownException;
import group.zn.zero.game.persistence.WalletCommand;
import group.zn.zero.game.persistence.WalletDirection;
import group.zn.zero.game.persistence.WalletResult;
import group.zn.zero.game.persistence.WalletStatus;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.function.IntFunction;
import org.bson.Document;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/** 隔离副本集外部验收；应用与管理员 URI 从环境读取，绝不输出凭据。 @author zn */
final class MongoWalletTransactionsExternalIT {
    /** 应用连接。 */
    private MongoClient client;
    /** 仅用于隔离测试库重置与故障注入，不传入被测服务。 */
    private MongoClient admin;
    /** 本任务隔离数据库。 */
    private MongoDatabase database;
    /** 被测事务端口。 */
    private MongoWalletTransactions wallet;

    /** 每例使用显式隔离库，清除本验收数据；不能指向业务数据库。 */
    @BeforeEach void open() {
        var settings = MongoDriverSettings.fromSystemProperties();
        if (!"wallet_b3a_accept".equals(settings.databaseName())) {
            throw new IllegalStateException("External IT requires dedicated wallet_b3a_accept database");
        }
        client = new MongoDataAdapter().createClient(settings);
        database = client.getDatabase(settings.databaseName());
        String adminUri = System.getenv("ZERO_MONGO_ADMIN_URI");
        assertNotNull(adminUri, "isolated admin URI required for fixture setup");
        admin = MongoClients.create(adminUri);
        admin.getDatabase(database.getName()).drop();
        wallet = new MongoWalletTransactions(client, database.getName(), Set.of("gold"));
    }

    /** 保留最后一例现场供检查，关闭应用连接。 */
    @AfterEach void close() {
        if (client != null) client.close();
        if (admin != null) admin.close();
    }

    /** 只读 hello 检查真实 standalone，必须在建集合或记账前拒绝。 */
    @Test void standaloneTopologyIsRejectedBeforeWriting() {
        String uri = System.getenv("ZERO_MONGO_STANDALONE_URI");
        assertNotNull(uri, "standalone read-only topology probe URI required");
        try (MongoClient standalone = MongoClients.create(uri)) {
            assertThrows(IllegalStateException.class,
                    () -> new MongoWalletTransactions(standalone, "wallet_topology_probe", Set.of("gold")));
        }
    }

    /** 相同键原结果稳定，冲突不覆盖；并发增量逐条入账，重建 Adapter 可恢复收据。 */
    @Test void replayConflictConcurrentCreditAndReload() throws Exception {
        WalletCommand grant = command("grant", WalletDirection.CREDIT, 100);
        var applied = wallet.apply(grant);
        assertEquals(applied, wallet.apply(grant));
        var conflict = assertThrows(WalletIdempotencyConflictException.class,
                () -> wallet.apply(command("grant", WalletDirection.CREDIT, 101)));
        assertEquals("WALLET_IDEMPOTENCY_CONFLICT", conflict.code());
        concurrent(20, i -> command("credit-" + i, WalletDirection.CREDIT, 1));
        assertEquals(120, wallet.balance("realm-a", 77, "gold").balanceMinor());
        assertCounts(21, 21, 21);
        assertEquals(applied, new MongoWalletTransactions(client, database.getName(), Set.of("gold"))
                .find("realm-a", 77, "gold", "grant").orElseThrow());
        assertLedgerChain();
    }

    /** 首账户创建与同业务键并发必须只产生一个事实；收据拒绝不会因后续入账改变。 */
    @Test void firstAccountSameKeyAndStickyRejection() throws Exception {
        var results = concurrent(16, i -> command("first", WalletDirection.CREDIT, 100));
        results.forEach(result -> assertEquals(results.getFirst(), result));
        assertCounts(1, 1, 1);
        var refused = command("debit", WalletDirection.DEBIT, 200);
        assertEquals(WalletStatus.REJECTED, wallet.apply(refused).status());
        wallet.apply(command("later", WalletDirection.CREDIT, 300));
        assertEquals(WalletStatus.REJECTED, wallet.apply(refused).status());
        assertEquals(400, wallet.balance("realm-a", 77, "gold").balanceMinor());
        assertCounts(2, 3, 2);
    }

    /** 不同首笔并发创建与超扣竞争均不能丢失更新或负余额。 */
    @Test void firstAccountDifferentKeysAndConcurrentDebits() throws Exception {
        concurrent(16, i -> command("first-" + i, WalletDirection.CREDIT, 10));
        var results = concurrent(32, i -> command("spend-" + i, WalletDirection.DEBIT, 10));
        assertEquals(16, results.stream().filter(r -> r.status() == WalletStatus.APPLIED).count());
        assertEquals(0, wallet.balance("realm-a", 77, "gold").balanceMinor());
        assertCounts(32, 48, 32);
        assertLedgerChain();
    }

    /** 未知币种、身份隔离与整数溢出不制造余额。 */
    @Test void identityCurrencyAndOverflowBoundaries() {
        wallet.apply(command("max", WalletDirection.CREDIT, Long.MAX_VALUE));
        assertEquals("WALLET_AMOUNT_OVERFLOW",
                wallet.apply(command("overflow", WalletDirection.CREDIT, 1)).reasonCode());
        assertEquals(0, wallet.balance("realm-b", 77, "gold").balanceMinor());
        assertTrue(wallet.find("realm-a", 78, "gold", "max").isEmpty());
        assertEquals("WALLET_UNKNOWN_CURRENCY", assertThrows(ZeroException.class,
                () -> wallet.balance("realm-a", 77, "silver")).code());
        assertThrows(IllegalArgumentException.class, () -> wallet.balance("realm-a", -1, "gold"));
        database.getCollection("wallet_accounts").updateOne(new Document("playerUid", 77L),
                new Document("$set", new Document("version", Long.MAX_VALUE)));
        assertEquals("WALLET_AMOUNT_OVERFLOW",
                wallet.apply(command("version-overflow", WalletDirection.DEBIT, 1)).reasonCode());
        assertCounts(1, 3, 1);
    }

    /** 最后一张 outbox 写入被验证器拒绝，前面的账户、账本和收据必须一起回滚。 */
    @Test void failureAtOutboxRollsBackAllDocuments() {
        admin.getDatabase(database.getName()).runCommand(new Document("collMod", "wallet_outbox")
                .append("validator", new Document("blocked", new Document("$exists", true)))
                .append("validationLevel", "strict").append("validationAction", "error"));
        assertEquals("GAME_DATA_UNAVAILABLE", assertThrows(ZeroException.class,
                () -> wallet.apply(command("rollback", WalletDirection.CREDIT, 10))).code());
        assertCounts(0, 0, 0);
        assertEquals(0, database.getCollection("wallet_accounts").countDocuments());
        admin.getDatabase(database.getName()).runCommand(new Document("collMod", "wallet_outbox")
                .append("validator", new Document()));
        assertEquals(WalletStatus.APPLIED, wallet.apply(command("rollback", WalletDirection.CREDIT, 10)).status());
        assertCounts(1, 1, 1);
    }

    /** 真实 Mongo commit 连接中断由驱动安全重试；不把此单节点测试当成选举验证。 */
    @Test void droppedCommitConnectionRetriesWithoutDuplicate() {
        String adminUri = System.getenv("ZERO_MONGO_ADMIN_URI");
        assertNotNull(adminUri, "fault test requires isolated admin URI");
        try (MongoClient admin = MongoClients.create(adminUri)) {
            MongoDatabase control = admin.getDatabase("admin");
            control.runCommand(new Document("configureFailPoint", "failCommand")
                    .append("mode", new Document("times", 1))
                    .append("data", new Document("failCommands", List.of("commitTransaction"))
                            .append("closeConnection", true)));
            try {
                assertEquals(WalletStatus.APPLIED, wallet.apply(command("commit-retry", WalletDirection.CREDIT, 10)).status());
                assertCounts(1, 1, 1);
            } finally {
                control.runCommand(new Document("configureFailPoint", "failCommand").append("mode", "off"));
            }
        }
    }

    /** 驱动边界注入提交后响应丢失，核验真实持久收据；未提交注入保持 UNKNOWN。 */
    @Test void lostReplyResolvesReceiptAndUnresolvedRemainsUnknown() {
        var recovered = new MongoWalletTransactions(faultClient(true), database.getName(), Set.of("gold"));
        var command = command("lost-response", WalletDirection.CREDIT, 10);
        assertEquals(WalletStatus.APPLIED, recovered.apply(command).status());
        assertCounts(1, 1, 1);
        var uncertain = new MongoWalletTransactions(faultClient(false), database.getName(), Set.of("gold"));
        assertThrows(WalletIdempotencyConflictException.class,
                () -> uncertain.apply(command("lost-response", WalletDirection.CREDIT, 11)));
        assertEquals("WALLET_WRITE_UNKNOWN", assertThrows(WalletWriteUnknownException.class,
                () -> uncertain.apply(command("not-submitted", WalletDirection.CREDIT, 10))).code());
        assertTrue(wallet.find("realm-a", 77, "gold", "not-submitted").isEmpty());
        assertEquals(10, wallet.balance("realm-a", 77, "gold").balanceMinor());
        assertEquals(WalletStatus.APPLIED, wallet.apply(command("not-submitted", WalletDirection.CREDIT, 10)).status());
        assertCounts(2, 2, 2);
    }

    private MongoClient faultClient(boolean afterCommit) {
        return (MongoClient) Proxy.newProxyInstance(MongoClient.class.getClassLoader(),
                new Class<?>[]{MongoClient.class}, (proxy, method, args) -> {
                    Object value = invoke(client, method, args);
                    if (!method.getName().equals("startSession")) return value;
                    return Proxy.newProxyInstance(ClientSession.class.getClassLoader(),
                            new Class<?>[]{ClientSession.class}, (session, operation, parameters) -> {
                                if (!operation.getName().equals("withTransaction")) return invoke(value, operation, parameters);
                                if (afterCommit) invoke(value, operation, parameters);
                                throw new MongoException(91, "test injected lost transaction response");
                            });
                });
    }

    private Object invoke(Object target, java.lang.reflect.Method method, Object[] args) throws Throwable {
        try { return method.invoke(target, args); }
        catch (InvocationTargetException error) { throw error.getCause(); }
    }

    private List<WalletResult> concurrent(int count, IntFunction<WalletCommand> commands) throws Exception {
        var pool = Executors.newFixedThreadPool(8);
        var ready = new CountDownLatch(Math.min(count, 8));
        var start = new CountDownLatch(1);
        try {
            var calls = new ArrayList<Future<WalletResult>>();
            for (int i = 0; i < count; i++) {
                final int index = i;
                calls.add(pool.submit(() -> {
                    ready.countDown();
                    if (!start.await(10, TimeUnit.SECONDS)) throw new IllegalStateException("start barrier timeout");
                    return wallet.apply(commands.apply(index));
                }));
            }
            assertTrue(ready.await(10, TimeUnit.SECONDS), "worker start timeout");
            start.countDown();
            var results = new ArrayList<WalletResult>();
            for (var call : calls) results.add(call.get(45, TimeUnit.SECONDS));
            return results;
        } finally {
            start.countDown();
            pool.shutdownNow();
            assertTrue(pool.awaitTermination(10, TimeUnit.SECONDS), "workers did not stop");
        }
    }

    private void assertCounts(long ledger, long receipts, long outbox) {
        assertEquals(ledger, database.getCollection("wallet_ledger").countDocuments());
        assertEquals(receipts, database.getCollection("wallet_receipts").countDocuments());
        assertEquals(outbox, database.getCollection("wallet_outbox").countDocuments());
    }

    private void assertLedgerChain() {
        long balance = 0;
        long version = 0;
        for (Document entry : database.getCollection("wallet_ledger").find().sort(new Document("accountVersion", 1))) {
            assertEquals(balance, entry.getLong("balanceBefore"));
            assertEquals(version, entry.getLong("versionBefore"));
            balance = Math.addExact(balance, entry.getLong("deltaMinor"));
            assertEquals(balance, entry.getLong("balanceAfter"));
            assertEquals(++version, entry.getLong("accountVersion"));
            assertEquals(1, entry.getInteger("schemaVersion"));
            assertNotNull(entry.getDate("createdAt"));
        }
        assertEquals(balance, wallet.balance("realm-a", 77, "gold").balanceMinor());
    }

    private WalletCommand command(String id, WalletDirection direction, long amount) {
        return new WalletCommand("realm-a", 77, "gold", id, direction, amount, "acceptance", "case-1");
    }
}
