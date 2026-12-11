package group.zn.zero.hotupdate.cglib;

/**
 * CGLIB 修复结果。
 *
 * @author zn
 */
public record CglibPatchResult(Status status, String targetClass, String message) {

    /** 结果状态。 */
    public enum Status {
        /** 已由引擎应用。 */
        APPLIED,
        /** 受结构约束拒绝。 */
        STRUCTURAL_CHANGE_REJECTED,
        /** 引擎不可用或应用失败。 */
        FAILED,
        /** 审批或目标策略拒绝。 */
        REJECTED
    }
}
