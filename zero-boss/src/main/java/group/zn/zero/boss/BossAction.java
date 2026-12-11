package group.zn.zero.boss;

import group.zn.zero.core.error.ZeroException;

/** 不可信的有限动作；elapsedMillis只是待验证的相对时间，绝非可信服务器时间。 @author zn */
public record BossAction(int sequence, String actionId, long elapsedMillis) {
    public BossAction {
        BossInputs.id(actionId);
        if (actionId.length() > 32 || sequence < 1 || sequence > 4096 || elapsedMillis < 0 || elapsedMillis > 300000) {
            throw ZeroException.of(BossErrorCode.INVALID_EVIDENCE);
        }
    }
}
