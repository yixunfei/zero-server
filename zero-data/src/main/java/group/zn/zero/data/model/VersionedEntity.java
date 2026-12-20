package group.zn.zero.data.model;

/**
 * 支持乐观锁版本的数据实体。
 *
 * @param <ID> 主键类型。
 * @author zn
 */
public interface VersionedEntity<ID> {

    /**
     * 返回实体主键。
     *
     * @return 普通主键在写入仓库前应已分配。支持组合键的信封仓库允许返回空值，
     *         此时由编解码器从组合键字段派生存储 ID。线程安全性由实现声明。
     */
    ID id();

    /**
     * 返回实体版本号。
     *
     * @return 版本号；线程安全性由实现声明。
     */
    long version();

    /**
     * 返回设置新版本号后的实体副本。保持主键（含组合键字段）与业务内容不变，不修改原对象。
     * 例如不可变记录 {@code Profile(String id, long version, String name)} 的实现可直接
     * {@code return new Profile(id, nextVersion, name);}，其中 nextVersion 为方法收到的版本。
     *
     * @param version 新版本号。
     * @return 带新版本号的实体；不可为空；线程安全性由实现声明。
     */
    VersionedEntity<ID> withVersion(long version);

    /**
     * 返回设置新主键后的实体副本。
     *
     * <p>需要生成普通主键时，请先调用 {@code codec.prepareForSave(entity)}，
     * 再将返回的副本交给仓库。编解码器只在普通主键为空时通过此方法回填生成的 ID。
     * 已有主键的实体无需实现此方法，默认实现会拒绝隐式改写主键。</p>
     *
     * @param id 新主键；不可为空。
     * @return 带新主键的实体；不可为空；线程安全性由实现声明。
     * @throws UnsupportedOperationException 当前实体不支持由框架回填主键时抛出。
     */
    default VersionedEntity<ID> withId(final ID id) {
        throw new UnsupportedOperationException("entity id generation is not supported");
    }
}
