package group.zn.zero.game.persistence;

import group.zn.zero.data.mapping.ZeroDataId;
import group.zn.zero.data.mapping.ZeroDataObject;
import group.zn.zero.data.mapping.ZeroDataVersion;
import group.zn.zero.data.model.VersionedEntity;

/** 正向 principal -> UID 映射；只创建、不覆盖。 @param id 登录 principal。
 * @param version CAS 版本。 @param uid 权威玩家 UID。 @author zn */
@ZeroDataObject(namespace = "game", collection = "identity")
public record PlayerIdentity(@ZeroDataId String id, @ZeroDataVersion long version, long uid)
        implements VersionedEntity<String> {
    /** 不可变版本副本，线程安全。 @param version 新版本。 @return 副本。 */
    @Override public PlayerIdentity withVersion(final long version) { return new PlayerIdentity(id, version, uid); }
}

