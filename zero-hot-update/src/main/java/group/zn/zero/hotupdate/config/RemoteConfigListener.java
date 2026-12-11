package group.zn.zero.hotupdate.config;

/**
 * 远程配置更新监听器。
 *
 * @author zn
 */
@FunctionalInterface
public interface RemoteConfigListener {

    /**
     * 接收已经通过 provider 校验的新快照。
     *
     * @param snapshot 新快照；不可为空。
     */
    void onSnapshot(RemoteConfigSnapshot snapshot);
}
