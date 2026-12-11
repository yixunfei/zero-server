package group.zn.zero.game.persistence;

import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.function.Supplier;
import group.zn.zero.core.error.ZeroException;

/** 玩家钱包业务服务；Mongo/SQL 细节通过端口注入。 @author zn */
public final class PersistentWallet {
    /** 事务持久化端口。 */
    private final WalletTransactionPort transactions;
    /** 受管 IO 执行域；业务线程不执行阻塞存储操作。 */
    private final Executor io;

    /** 创建钱包服务；不创建线程。 @param transactions 持久化端口。 @param io 受管 IO 执行器。 */
    public PersistentWallet(WalletTransactionPort transactions, Executor io) {
        this.transactions = Objects.requireNonNull(transactions, "transactions");
        this.io = Objects.requireNonNull(io, "io");
    }

    /** 异步提交货币变更；成功只表示事务已确认。 */
    public CompletionStage<WalletResult> apply(WalletCommand command) {
        Objects.requireNonNull(command, "command");
        return execute(() -> transactions.apply(command), GameDataError.WALLET_WRITE_UNKNOWN);
    }

    /** 异步读取既有结果；未知提交只能按同一业务键核验。 */
    public CompletionStage<Optional<WalletResult>> find(WalletCommand command) {
        Objects.requireNonNull(command, "command");
        return execute(() -> transactions.find(command), GameDataError.GAME_DATA_UNAVAILABLE);
    }

    /** 按认证玩家和交易 ID 查询收据；调用方不得用新键替代未知结果。 */
    public CompletionStage<Optional<WalletResult>> find(
            String realmId, long playerUid, String currencyId, String transactionId) {
        return execute(() -> transactions.find(realmId, playerUid, currencyId, transactionId),
                GameDataError.GAME_DATA_UNAVAILABLE);
    }

    /** 异步读取余额视图；查询失败不返回默认余额冒充成功。 */
    public CompletionStage<WalletBalance> balance(String realmId, long playerUid, String currencyId) {
        return execute(() -> transactions.balance(realmId, playerUid, currencyId), GameDataError.GAME_DATA_UNAVAILABLE);
    }

    private <T> CompletionStage<T> execute(Supplier<T> operation, GameDataError fallback) {
        return CompletableFuture.supplyAsync(() -> {
            try { return operation.get(); }
            catch (ZeroException | IllegalArgumentException failure) { throw failure; }
            catch (RuntimeException failure) { throw ZeroException.of(fallback, fallback.message(), failure); }
        }, io);
    }
}
