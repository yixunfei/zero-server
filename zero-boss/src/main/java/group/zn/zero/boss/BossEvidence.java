package group.zn.zero.boss;

import group.zn.zero.core.error.ZeroException;
import java.util.ArrayList;
import java.util.List;

/** 不可变动作快照；先检查4096项协议硬上限再复制，服务预算可更小。 @author zn */
public record BossEvidence(List<BossAction> actions) {
    public BossEvidence {
        if (actions == null) throw ZeroException.of(BossErrorCode.INVALID_EVIDENCE);
        int size = actions.size();
        if (size < 1 || size > 4096) throw ZeroException.of(BossErrorCode.INVALID_EVIDENCE);
        // 不调用外部集合的toArray/iterator：复制次数及分配由已验证数量控制。
        var copy = new ArrayList<BossAction>(size);
        for (int i = 0; i < size; i++) {
            BossAction action = actions.get(i);
            if (action == null) throw ZeroException.of(BossErrorCode.INVALID_EVIDENCE);
            copy.add(action);
        }
        if (actions.size() != size) throw ZeroException.of(BossErrorCode.INVALID_EVIDENCE);
        actions = List.copyOf(copy);
    }
}
