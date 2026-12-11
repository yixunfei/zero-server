package group.zn.zero.game.persistence;

import group.zn.zero.data.mapping.ZeroDataId;
import group.zn.zero.data.mapping.ZeroDataObject;
import group.zn.zero.data.mapping.ZeroDataVersion;
import group.zn.zero.data.model.VersionedEntity;

/** UID 唯一占用记录；未绑定成功的预留保留，不回收给其他账号。 @param id UID。
 * @param version CAS 版本。 @param principal 登录 principal。 @author zn */
@ZeroDataObject(namespace = "game", collection = "uid_reservation")
public record UidReservation(@ZeroDataId Long id, @ZeroDataVersion long version, String principal)
        implements VersionedEntity<Long> {
    /** 不可变版本副本，线程安全。 @param version 新版本。 @return 副本。 */
    @Override public UidReservation withVersion(final long version) { return new UidReservation(id, version, principal); }
}

