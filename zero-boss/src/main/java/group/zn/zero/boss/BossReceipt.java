package group.zn.zero.boss;

/** 不可变终态收据；COMMITTED是权威提交而非通知已送达，REJECTED保证本次未改变HP/消费许可。 @author zn */
public record BossReceipt(String receiptId, String epoch, String operationId, String attemptId,
        String bossId, Outcome outcome, long damage, long hp, long version, BossErrorCode rejection) {
    /** 收据只有确认提交或确认拒绝；在途与未知epoch由查询结果分别表达。 */
    public enum Outcome { COMMITTED, REJECTED }
}
