package group.zn.zero.statesync;

/** 与房间、连接和场景无关的主题全量快照；线程安全、深不可变。 @author zn */
public final class TopicSnapshot {
    /** 已校验的稳定主题名。 */
    private final String topic;
    /** 单主题递增版本；初始为零。 */
    private final long version;
    /** 组件持有的独立字节副本，不暴露给业务。 */
    private final byte[] payload;

    /** 调用方先校验长度；构造后不再借用输入数组。 */
    TopicSnapshot(final String topic, final long version, final byte[] payload) {
        this.topic = topic;
        this.version = version;
        this.payload = payload.clone();
    }

    /** @return 不可变主题名；不是房间 ID 或会话 ID。 */
    public String topic() { return topic; }

    /** @return 当前全量快照的非负版本。 */
    public long version() { return version; }

    /** @return 新分配的可变副本，归调用方所有；修改不影响组件或其他订阅。 */
    public byte[] payload() { return payload.clone(); }

    /** @return 快照字节数，不复制数据。 */
    public int payloadBytes() { return payload.length; }
}
