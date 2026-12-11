package group.zn.zero.boss;

/** 查询本人原键；NOT_RECORDED仅在当前同epoch且无已登记在途时成立，不能跨重启推广。 @author zn */
public record BossSubmissionStatus(Status status, BossReceipt receipt) {
    /** 不把取消、网络无响应或新owner无记录伪装为未执行。 */
    public enum Status { COMMITTED, REJECTED, IN_PROGRESS, NOT_RECORDED, UNKNOWN_EPOCH }
}
