package group.zn.zero.ownership;

import java.util.Optional;

/** 在权威存储端执行 ownership fencing、CAS 和请求幂等的状态端口。 */
public interface FencedStateStore<T> {
    /** 读取资源当前快照；不存在时返回空。 */
    Optional<StateSnapshot<T>> read(OwnershipResource resource);

    /**
     * 只读查询已提交收据；不取得租约、不写入或重发原操作，线程安全。
     * @param key 资源代际及原请求ID；调用方负责数据访问授权，不可空。
     * @return 命中表示已提交历史结果；空仅表示本次未观察到（可能仍在途或已归档），不能断言未执行。
     * 返回快照遵循read的payload所有权；provider失败必须抛出，不能伪装为空。
     */
    Optional<StateCommitReceipt<T>> findReceipt(StateCommitKey key);

    /** 校验租约并提交状态；旧 epoch、错误版本或请求冲突必须拒绝。 */
    CommitResult<T> commit(StateCommitRequest<T> request);
}
