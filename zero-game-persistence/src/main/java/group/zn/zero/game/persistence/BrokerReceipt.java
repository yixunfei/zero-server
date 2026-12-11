package group.zn.zero.game.persistence;

import java.util.Objects;

/** Kafka broker 追加确认；不表示消费者已经应用事件。 @author zn */
public record BrokerReceipt(String topic, int partition, long offset) {
    /** 创建 broker receipt。 */
    public BrokerReceipt {
        if (topic == null || topic.isBlank() || partition < 0 || offset < 0) {
            throw new IllegalArgumentException("broker receipt is invalid");
        }
        Objects.requireNonNull(topic, "topic");
    }
}
