package group.zn.zero.ownership;

import java.util.Objects;

/**
 * 已提交历史结果；查询不产生新版本，也不表示此状态仍是当前版本。
 * record本身不可变；payload沿用状态存储的所有权契约，调用方不得修改共享可变值。
 * @author zn
 */
public record StateCommitReceipt<T>(StateCommitKey key, StateVersion expectedVersion, StateSnapshot<T> result) {
    /** 收据元数据不可空，结果版本必须是原CAS版本的下一版。 */
    public StateCommitReceipt {
        Objects.requireNonNull(key, "key");
        Objects.requireNonNull(expectedVersion, "expectedVersion");
        Objects.requireNonNull(result, "result");
        if (!expectedVersion.next().equals(result.version())) throw new IllegalArgumentException("receipt version mismatch");
    }
}
