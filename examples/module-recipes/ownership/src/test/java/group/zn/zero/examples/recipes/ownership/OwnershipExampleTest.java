package group.zn.zero.examples.recipes.ownership;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.ownership.OwnershipErrorCode;
import org.junit.jupiter.api.Test;

/** 租约与状态提交接入回归，拒绝操作不能改动权威积分。 @author zn */
class OwnershipExampleTest {
    /** 原请求只提交一次；交接后旧写入、旧重放、旧释放都无权生效。 */
    @Test
    void fencesOldOwnerAndDoesNotReplayStateChanges() {
        var result = OwnershipExample.runFlow();
        assertEquals(1, result.initialVersion());
        assertTrue(result.replayed());
        assertEquals(1, result.firstEpoch());
        assertEquals(2, result.secondEpoch());
        assertEquals(2, result.finalVersion());
        assertEquals(150, result.finalCoins());
        assertTrue(result.oldReleaseRejected());
        // 相同租约下的版本冲突和旧 owner 的写入分开诊断；重放也须先验证 fence。
        assertEquals(OwnershipErrorCode.VERSION_CONFLICT.code(), result.conflictCode());
        assertEquals(OwnershipErrorCode.STALE_FENCE.code(), result.staleWriteCode());
        assertEquals(OwnershipErrorCode.STALE_FENCE.code(), result.staleReplayCode());
    }
}
