package group.zn.zero.auth;

import group.zn.zero.data.mapping.ZeroDataId;
import group.zn.zero.data.mapping.ZeroDataObject;
import group.zn.zero.data.mapping.ZeroDataVersion;
import group.zn.zero.data.model.VersionedEntity;

/**
 * 不可变账号；id 为规范化账号名，playerId 独立于凭据。禁止向客户端序列化此对象。
 * @param id 唯一账号名。 @param version CAS 版本。 @param playerId 玩家标识。
 * @param passwordHash 带盐的版本化密码哈希。 @author zn
 */
@ZeroDataObject(namespace = "auth", collection = "account")
public record Account(@ZeroDataId String id, @ZeroDataVersion long version,
        String playerId, String passwordHash) implements VersionedEntity<String> {
    /** 返回版本副本；线程安全、不修改原对象。 @param version 新版本。 @return 不可变副本。 */
    @Override public Account withVersion(final long version) {
        return new Account(id, version, playerId, passwordHash);
    }
    /** 返回脱敏摘要；线程安全。 @return 不含账号或哈希的摘要。 */
    @Override public String toString() { return "Account[redacted]"; }
}

