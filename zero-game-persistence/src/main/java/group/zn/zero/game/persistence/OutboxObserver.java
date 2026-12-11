package group.zn.zero.game.persistence;

/** 投递边界的可观察端口；由组合根绑定日志和指标，领域不依赖具体监控库。 @author zn */
@FunctionalInterface
public interface OutboxObserver {
    /** 固定低基数信号；不得以事件或玩家标识扩展标签。 @author zn */
    enum Signal {
        /** 成功领取。 */ CLAIM,
        /** broker 确认。 */ PUBLISHED,
        /** 进入退避。 */ RETRY,
        /** 进入死信。 */ DEAD,
        /** 租约已失效。 */ LEASE_LOST,
        /** 首次应用。 */ APPLIED,
        /** 已有 inbox。 */ DUPLICATE,
        /** 持久隔离。 */ QUARANTINE,
        /** 消费者分区退避。 */ CONSUMER_RETRY,
        /** broker 追加结果或本地确认未知。 */ PUBLISH_UNKNOWN
    }
    /** 记录已完成的边界动作；实现必须线程安全，失败向组合根传播，不撤销业务事实。
     * @param signal 固定动作。
     * @param event 事件；无法解码的隔离允许 null。
     * @param elapsedNanos 发布或应用耗时，非负。
     * @param error 稳定失败码；成功允许 null。
     */
    void record(Signal signal, WalletChangedEvent event, long elapsedNanos, OutboxErrorCode error);
}
