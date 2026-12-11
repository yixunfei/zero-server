package group.zn.zero.social;

/** 查询时点的收据状态；NOT_RECORDED 不证明并发请求不会稍后提交。 @author zn */
public enum ReceiptStatus {
    /** 同一进程代际内有已提交结果。 */ COMMITTED,
    /** 原意图仍在权限判断或提交过程中；不能因调用方等待取消而释放。 */ IN_PROGRESS,
    /** 当前代际在查询时点未记录；不是“请求已取消/未执行”的证明。 */ NOT_RECORDED,
    /** 其他代际的结果无法由当前内存 owner 证明。 */ UNKNOWN_EPOCH
}
