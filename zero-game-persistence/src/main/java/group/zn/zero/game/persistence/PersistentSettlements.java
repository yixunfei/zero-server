package group.zn.zero.game.persistence;

import group.zn.zero.data.repository.Repository;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/** 单记录结算 CAS；失败不自动重写，结果未知按 matchId 查询。 @author zn */
public final class PersistentSettlements {
    /** 持久事实仓库。 */ private final Repository<String, MatchSettlement> repository;
    /** 创建服务，线程安全。 @param repository 结算仓库。 */
    public PersistentSettlements(Repository<String, MatchSettlement> repository) { this.repository = repository; }

    /** 首次写入或确认相同结果；线程安全异步。 @param candidate 可信房间 owner 提供的终态。
     * @return 已确认记录；写入失败返回 GAME_WRITE_UNKNOWN。 */
    public CompletionStage<MatchSettlement> commit(MatchSettlement candidate) {
        UUID.fromString(candidate.id());
        if (candidate.version() != 0 || candidate.firstPlayer().equals(candidate.secondPlayer())
                || !"finished".equals(candidate.outcome())) {
            return CompletableFuture.failedFuture(GameDataError.INVALID_GAME_DATA.failure());
        }
        return repository.findById(candidate.id()).thenCompose(found -> {
            if (found.isPresent()) return CompletableFuture.completedFuture(confirm(found.orElseThrow(), candidate));
            return repository.save(candidate).handle((ignored, error) -> {
                if (error == null) return CompletableFuture.completedFuture(candidate.withVersion(1));
                if (!RepositoryFailures.conflict(error)) {
                    return CompletableFuture.<MatchSettlement>failedFuture(GameDataError.GAME_WRITE_UNKNOWN.failure());
                }
                return repository.findById(candidate.id()).thenApply(value -> confirm(
                        value.orElseThrow(() -> GameDataError.GAME_WRITE_UNKNOWN.failure()), candidate));
            }).thenCompose(stage -> stage);
        }).exceptionally(error -> { throw RepositoryFailures.map(error, GameDataError.GAME_DATA_UNAVAILABLE); });
    }

    /** 重启后读取结算；只允许参与者。 @param matchId 全局对局 ID。 @param principal 已认证身份。
     * @return 已确认事实。 */
    public CompletionStage<MatchSettlement> find(String matchId, String principal) {
        if (matchId == null || matchId.length() > 64) {
            return CompletableFuture.failedFuture(GameDataError.INVALID_GAME_DATA.failure());
        }
        return repository.findById(matchId).thenApply(found -> {
            var result = found.orElseThrow(() -> GameDataError.SETTLEMENT_UNAVAILABLE.failure());
            if (!result.includes(principal)) throw GameDataError.SETTLEMENT_FORBIDDEN.failure();
            return result;
        }).exceptionally(error -> { throw RepositoryFailures.map(error, GameDataError.GAME_DATA_UNAVAILABLE); });
    }

    private MatchSettlement confirm(MatchSettlement stored, MatchSettlement candidate) {
        if (!stored.sameResult(candidate)) throw GameDataError.SETTLEMENT_CONFLICT.failure();
        return stored;
    }
}

