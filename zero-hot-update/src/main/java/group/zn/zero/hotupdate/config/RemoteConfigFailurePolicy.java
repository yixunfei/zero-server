package group.zn.zero.hotupdate.config;

/**
 * 远程配置不可用时的显式失败策略。
 *
 * @author zn
 */
public enum RemoteConfigFailurePolicy {

    /** 启动阶段或刷新失败时拒绝继续。 */
    FAIL_CLOSED,
    /** 使用最后一次成功快照并保留失败状态。 */
    KEEP_LAST,
    /** 停止订阅，调用方回退到本地配置。 */
    DISABLE_PROVIDER
}
