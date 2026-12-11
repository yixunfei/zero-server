package group.zn.zero.boss;

import group.zn.zero.core.error.ZeroException;

/** 原键、原epoch、原许可及原基线必须保留，未知结果不能改键补偿。 @author zn */
public record BossSubmission(String epoch, String attemptId, String operationId, long expectedVersion, BossEvidence evidence) {
    public BossSubmission {
        BossInputs.id(epoch); BossInputs.id(attemptId); BossInputs.id(operationId);
        if (expectedVersion < 0 || expectedVersion == Long.MAX_VALUE || evidence == null) throw ZeroException.of(BossErrorCode.INVALID_REQUEST);
    }
}
