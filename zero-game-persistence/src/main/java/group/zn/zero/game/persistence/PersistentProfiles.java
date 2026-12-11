package group.zn.zero.game.persistence;

import group.zn.zero.data.repository.Repository;
import group.zn.zero.player.PlayerProfile;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/** 复用 zero-player 档案；不把持久 online 字段视为可恢复会话。 @author zn */
public final class PersistentProfiles {
    /** 稳定 principal 映射。 */ private final PersistentPlayerIds identities;
    /** 已有玩家档案 Repository。 */ private final Repository<Long, PlayerProfile> profiles;
    /** 创建业务服务；线程安全。 @param identities UID 映射。 @param profiles 档案仓库。 */
    public PersistentProfiles(PersistentPlayerIds identities, Repository<Long, PlayerProfile> profiles) {
        this.identities = identities; this.profiles = profiles;
    }
    /** 读取或初始化档案；异步、线程安全。 @param principal 已认证账号。
     * @return 已持久化版本的档案；存储失败不返回默认档案冒充成功。 */
    public CompletionStage<PlayerProfile> load(String principal) {
        return identities.resolve(principal).thenCompose(uid -> profiles.findById(uid).thenCompose(found -> {
            if (found.isPresent()) return CompletableFuture.completedFuture(found.orElseThrow());
            var created = new PlayerProfile(uid, 0, "Player-" + uid, false);
            return profiles.save(created).handle((ignored, error) -> {
                if (error == null) return CompletableFuture.completedFuture(created.withVersion(1));
                if (RepositoryFailures.conflict(error)) return profiles.findById(uid).thenApply(value ->
                        value.orElseThrow(() -> GameDataError.GAME_DATA_UNAVAILABLE.failure()));
                return CompletableFuture.<PlayerProfile>failedFuture(GameDataError.GAME_WRITE_UNKNOWN.failure());
            }).thenCompose(stage -> stage);
        })).exceptionally(error -> { throw RepositoryFailures.map(error, GameDataError.GAME_DATA_UNAVAILABLE); });
    }
    /** 按客户端读取版本改名；重复成功请求以相同内容确认，旧版本不同内容拒绝。
     * @param principal 已认证账号。 @param expectedVersion 读取版本。 @param name 名称 1–32 字符，无控制符。
     * @return 已保存副本；线程安全异步。 */
    public CompletionStage<PlayerProfile> rename(String principal, long expectedVersion, String name) {
        if (expectedVersion < 1 || name == null || name.isBlank() || name.length() > 32
                || name.chars().anyMatch(Character::isISOControl)) {
            return CompletableFuture.failedFuture(GameDataError.INVALID_GAME_DATA.failure());
        }
        return load(principal).thenCompose(current -> {
            if (current.version() == expectedVersion + 1 && current.name().equals(name)) {
                return CompletableFuture.completedFuture(current);
            }
            if (current.version() != expectedVersion) {
                return CompletableFuture.failedFuture(GameDataError.PROFILE_VERSION_CONFLICT.failure());
            }
            var next = new PlayerProfile(current.uid(), current.version(), name, false);
            return profiles.save(next).handle((ignored, error) -> {
                if (error == null) return next.withVersion(expectedVersion + 1);
                if (RepositoryFailures.conflict(error)) throw GameDataError.PROFILE_VERSION_CONFLICT.failure();
                throw GameDataError.GAME_WRITE_UNKNOWN.failure();
            });
        }).exceptionally(error -> { throw RepositoryFailures.map(error, GameDataError.GAME_DATA_UNAVAILABLE); });
    }
}

