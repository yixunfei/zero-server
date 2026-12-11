package group.zn.zero.game.persistence;

import group.zn.zero.data.repository.Repository;
import java.security.SecureRandom;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/** 双向 CAS 唯一映射；无同步远程 IO，无截断哈希，竞争不覆盖已有 principal。 @author zn */
public final class PersistentPlayerIds {
    /** 正向唯一键。 */ private final Repository<String, PlayerIdentity> identities;
    /** UID 占用唯一键。 */ private final Repository<Long, UidReservation> reservations;
    /** 并发安全 UID 候选源。 */ private final SecureRandom random = new SecureRandom();

    /** 注入两个独立 Repository；线程安全。 @param identities 正向映射。 @param reservations 唯一占用。 */
    public PersistentPlayerIds(Repository<String, PlayerIdentity> identities,
            Repository<Long, UidReservation> reservations) {
        this.identities = identities; this.reservations = reservations;
    }

    /** 解析或创建稳定 UID；线程安全异步；竞争最多尝试 8 次，孤立预留保留确保不复用。
     * @param principal 已认证 UUID。 @return 稳定 UID。
     * @throws IllegalArgumentException principal 非 UUID；异步后端失败显式返回不可用或写入未知。 */
    public CompletionStage<Long> resolve(String principal) {
        UUID.fromString(principal);
        return resolve(principal, 0).exceptionally(error -> {
            throw RepositoryFailures.map(error, GameDataError.GAME_DATA_UNAVAILABLE);
        });
    }

    private CompletionStage<Long> resolve(String principal, int attempt) {
        if (attempt >= 8) return CompletableFuture.failedFuture(GameDataError.GAME_DATA_UNAVAILABLE.failure());
        return identities.findById(principal).thenCompose(found -> {
            if (found.isPresent()) return verify(found.orElseThrow());
            long candidate = random.nextLong() & Long.MAX_VALUE;
            if (candidate == 0) return resolve(principal, attempt + 1);
            return reservations.save(new UidReservation(candidate, 0, principal))
                    .handle((ignored, error) -> {
                        if (error == null) return bind(principal, candidate);
                        if (RepositoryFailures.conflict(error)) return resolve(principal, attempt + 1);
                        return CompletableFuture.<Long>failedFuture(GameDataError.GAME_WRITE_UNKNOWN.failure());
                    }).thenCompose(stage -> stage);
        });
    }

    private CompletionStage<Long> bind(String principal, long uid) {
        return identities.save(new PlayerIdentity(principal, 0, uid)).handle((ignored, error) -> {
            if (error == null) return CompletableFuture.completedFuture(uid);
            if (!RepositoryFailures.conflict(error)) {
                return CompletableFuture.<Long>failedFuture(GameDataError.GAME_WRITE_UNKNOWN.failure());
            }
            return identities.findById(principal).thenCompose(found -> found.isPresent()
                    ? verify(found.orElseThrow())
                    : CompletableFuture.failedFuture(GameDataError.GAME_DATA_UNAVAILABLE.failure()));
        }).thenCompose(stage -> stage);
    }

    private CompletionStage<Long> verify(PlayerIdentity identity) {
        return reservations.findById(identity.uid()).thenApply(found -> {
            if (found.isEmpty() || !identity.id().equals(found.orElseThrow().principal())) {
                throw GameDataError.GAME_DATA_UNAVAILABLE.failure();
            }
            return identity.uid();
        });
    }
}

