package group.zn.zero.boss;

/** 借用的线程安全授权来源，锁外调用；不得信任客户端属性，不拥有生命周期。 @author zn */
@FunctionalInterface
public interface BossAccessPolicy {
    /** 返回当前可信属性/权限快照，null明确拒绝；异常区分授权来源故障。 */
    BossGrant grant(String trustedSubject, String bossId);
}
