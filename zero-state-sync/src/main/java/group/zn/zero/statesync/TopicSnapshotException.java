package group.zn.zero.statesync;

/** 主题快照边界的稳定失败类别；消息不包含载荷或身份材料。 @author zn */
public final class TopicSnapshotException extends IllegalStateException {
    /** 序列化标识。 */
    private static final long serialVersionUID = 1L;
    /** 可映射到网络协议的失败类别。 */
    private final Code code;

    /** 组件内部使用，不接受不受信任的异常文本。 */
    TopicSnapshotException(final Code code) {
        super(code.name());
        this.code = code;
    }

    /** @return 稳定错误类别。 */
    public Code code() { return code; }

    /** 准入和版本失败；CAS版本不匹配和旧来源版本由PublishResult返回。 */
    public enum Code {
        /** 未声明的主题。 */ UNKNOWN_TOPIC,
        /** 已停止接收更新。 */ CLOSED,
        /** 包含退役在途的订阅额度不足。 */ SUBSCRIPTION_LIMIT,
        /** CAS版本无法再递增。 */ VERSION_EXHAUSTED,
        /** 相同来源版本携带了不同完整内容。 */ VERSION_CONTENT_CONFLICT,
        /** 同一主题不能混用CAS与外部版本权威。 */ PUBLISH_MODE_CONFLICT
    }
}
