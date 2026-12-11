package group.zn.zero.game.persistence;

/** 一条无法安全应用的 Kafka 钱包事件及其持久隔离信息。 @author zn */
public record WalletConsumerFailure(String consumerId, String topic, int partition, long offset,
        String rawHash, String errorCode, String detail, String rawEvidence, String kafkaKey,
        String sourceId, String eventId) {
    /** 创建失败记录并校验消息身份。 */
    public WalletConsumerFailure {
        require(consumerId, "consumerId"); require(topic, "topic"); require(rawHash, "rawHash");
        require(errorCode, "errorCode"); require(detail, "detail"); require(rawEvidence, "rawEvidence");
        if (partition < 0 || offset < 0) throw new IllegalArgumentException("Kafka position is invalid");
        if (kafkaKey != null && kafkaKey.length() > 2048) throw new IllegalArgumentException("Kafka key is too large");
    }

    private static void require(String value, String name) {
        if (value == null || value.isBlank() || value.length() > 96 * 1024) throw new IllegalArgumentException(name + " is invalid");
    }
}
