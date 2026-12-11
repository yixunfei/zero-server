package group.zn.zero.game.persistence;

import group.zn.zero.data.envelope.EnvelopeRepositoryFactory;
import group.zn.zero.data.repository.Repository;
import group.zn.zero.player.PlayerProfile;
import group.zn.zero.player.PlayerProfileRepository;
import java.util.UUID;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Mongo Repository 抽象的恢复、CAS 与结算契约。 @author zn */
final class GamePersistenceTest {
    /** UID 与档案在两个服务实例之间稳定恢复，绝不从 UUID 截断推导。 */
    @Test void playerIdentityAndProfileAreStableAcrossServiceRestart() {
        try (var factory = EnvelopeRepositoryFactory.inMemory(Runnable::run)) {
            var identities = factory.create(GameRepositories.IDENTITIES);
            var reservations = factory.create(GameRepositories.RESERVATIONS);
            var profileRepo = factory.create(PlayerProfileRepository.DEFINITION);
            String principal = UUID.randomUUID().toString();
            long first;
            {
                var profiles = new PersistentProfiles(new PersistentPlayerIds(identities, reservations), profileRepo);
                var loaded = profiles.load(principal).toCompletableFuture().join();
                first = loaded.uid();
                assertEquals(1, loaded.version());
                assertEquals(loaded, profiles.load(principal).toCompletableFuture().join());
                var renamed = profiles.rename(principal, 1, "NewName").toCompletableFuture().join();
                assertEquals(2, renamed.version());
                assertEquals("NewName", renamed.name());
                assertCode(GameDataError.PROFILE_VERSION_CONFLICT,
                        () -> profiles.rename(principal, 1, "Other").toCompletableFuture().join());
            }
            {
                var restarted = new PersistentProfiles(new PersistentPlayerIds(identities, reservations), profileRepo);
                assertEquals(first, restarted.load(principal).toCompletableFuture().join().uid());
                assertEquals("NewName", restarted.load(principal).toCompletableFuture().join().name());
            }
            long other = new PersistentPlayerIds(identities, reservations).resolve(UUID.randomUUID().toString())
                    .toCompletableFuture().join();
            assertNotEquals(first, other);
        }
    }

    /** 同一 matchId 相同结果只保留一条，冲突不能覆盖，查询按参与者授权。 */
    @Test void settlementIsIdempotentDurableAndParticipantScoped() {
        try (var factory = EnvelopeRepositoryFactory.inMemory(Runnable::run)) {
            var repo = factory.create(GameRepositories.SETTLEMENTS);
            var service = new PersistentSettlements(repo);
            String match = UUID.randomUUID().toString();
            var result = new MatchSettlement(match, 0, "room", "p1", "p2", "finished");
            assertEquals(result.withVersion(1), service.commit(result).toCompletableFuture().join());
            assertEquals(result.withVersion(1), service.commit(result).toCompletableFuture().join());
            assertEquals(result.withVersion(1), service.find(match, "p1").toCompletableFuture().join());
            assertCode(GameDataError.SETTLEMENT_CONFLICT, () -> service.commit(
                    new MatchSettlement(match, 0, "other-room", "p1", "p2", "finished")).toCompletableFuture().join());
            assertCode(GameDataError.SETTLEMENT_FORBIDDEN,
                    () -> service.find(match, "p3").toCompletableFuture().join());
            assertEquals(1, repo.count().toCompletableFuture().join());
        }
    }

    /** 写入结果未知必须要求按 matchId 查询，不能在服务层盲目重试。 */
    @Test void settlementWriteUnknownIsSurfacedWithoutRetry() {
        AtomicInteger writes = new AtomicInteger();
        Repository<String, MatchSettlement> failing = new Repository<>() {
            @Override public CompletableFuture<Optional<MatchSettlement>> findById(String id) {
                return CompletableFuture.completedFuture(Optional.empty());
            }

            @Override public CompletableFuture<Void> save(MatchSettlement value) {
                writes.incrementAndGet();
                return CompletableFuture.failedFuture(new IllegalStateException("write result unknown"));
            }
        };
        var service = new PersistentSettlements(failing);
        CompletionException error = assertThrows(CompletionException.class, () -> service.commit(
                new MatchSettlement(UUID.randomUUID().toString(), 0, "room", "p1", "p2", "finished"))
                .toCompletableFuture().join());
        assertEquals(GameDataError.GAME_WRITE_UNKNOWN,
                ((group.zn.zero.core.error.ZeroException) error.getCause()).errorCode());
        assertEquals(1, writes.get());
    }

    /** 钱包服务只依赖事务端口；结果查询沿用相同业务键。 */
    @Test void walletServiceUsesStableTransactionPort() {
        var calls = new AtomicInteger();
        WalletCommand command = new WalletCommand("realm-1", 7L, "gold", "tx-1",
                WalletDirection.CREDIT, 10L, "reward", "match-1");
        WalletResult result = new WalletResult(command.idempotencyKey(), WalletStatus.APPLIED, 10L, 1L, "APPLIED");
        WalletTransactionPort port = new WalletTransactionPort() {
            @Override public WalletResult apply(WalletCommand value) {
                calls.incrementAndGet();
                assertEquals(command, value);
                return result;
            }

            @Override public Optional<WalletResult> find(WalletCommand value) { return Optional.of(result); }

            @Override public Optional<WalletResult> find(String realm, long uid, String currency, String id) {
                assertEquals("realm-1", realm);
                assertEquals(7L, uid);
                assertEquals("gold", currency);
                assertEquals("tx-1", id);
                return Optional.of(result);
            }

            @Override public WalletBalance balance(String realmId, long playerUid, String currencyId) {
                return new WalletBalance(realmId, playerUid, currencyId, 10L, 1L);
            }
        };
        var wallet = new PersistentWallet(port, (Executor) Runnable::run);
        assertEquals(result, wallet.apply(command).toCompletableFuture().join());
        assertEquals(Optional.of(result), wallet.find(command).toCompletableFuture().join());
        assertEquals(Optional.of(result), wallet.find("realm-1", 7L, "gold", "tx-1").toCompletableFuture().join());
        assertEquals(10L, wallet.balance("realm-1", 7L, "gold").toCompletableFuture().join().balanceMinor());
        assertEquals(1, calls.get());
    }

    /** 货币金额不接受零，方向单独表达增减。 */
    @Test void walletCommandRejectsNonPositiveAmount() {
        assertThrows(IllegalArgumentException.class, () -> new WalletCommand(
                "realm-1", 7L, "gold", "tx-1", WalletDirection.DEBIT, 0L, "purchase", "shop"));
    }

    /** 分隔符和 Unicode 可以出现在业务键中，长度编码仍须区分身份边界。 */
    @Test void walletKeysCannotCollideAcrossFieldBoundaries() {
        var first = new WalletCommand("a|7", 7L, "gold", "tx:奖励", WalletDirection.CREDIT, 1, "r", "s");
        var second = new WalletCommand("a", 7L, "7|gold", "tx:奖励", WalletDirection.CREDIT, 1, "r", "s");
        assertNotEquals(first.idempotencyKey(), second.idempotencyKey());
        assertEquals(first.idempotencyKey(), new WalletCommand("a|7", 7L, "gold", "tx:奖励",
                WalletDirection.DEBIT, 2, "other", "other").idempotencyKey());
    }

    private void assertCode(GameDataError expected, Runnable action) {
        CompletionException error = assertThrows(CompletionException.class, action::run);
        assertEquals(expected, ((group.zn.zero.core.error.ZeroException) error.getCause()).errorCode());
    }
}
