package group.zn.zero.boss;

/** 借用的线程安全纯验证Service；在状态锁外执行，不得自行修改Boss或发起写副作用。 @author zn */
@FunctionalInterface
public interface BossResultValidator {
    /** 返回服务端推导影响；不接收客户端damage作为权威事实。拒绝抛Boss INVALID_EVIDENCE。 */
    BossEffect validate(BossValidationContext context, BossEvidence evidence);
}
