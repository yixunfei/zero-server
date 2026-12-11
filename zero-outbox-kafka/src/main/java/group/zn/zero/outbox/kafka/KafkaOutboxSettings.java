package group.zn.zero.outbox.kafka;

import java.time.Duration;
import java.util.Map;
import java.util.Objects;

/** Kafka outbox provider 配置；消费组身份必须稳定。 @author zn */
public record KafkaOutboxSettings(String bootstrapServers, String topic, String producerClientId,
        String expectedSourceId,
        String consumerGroupId, Duration requestTimeout, Map<String, Object> producerProperties,
        Map<String, Object> consumerProperties) {
    /** 创建并校验 Kafka outbox 配置。 */
    public KafkaOutboxSettings {
        requireText(bootstrapServers, "bootstrapServers"); requireText(topic, "topic");
        requireText(producerClientId, "producerClientId"); requireText(expectedSourceId, "expectedSourceId");
        requireText(consumerGroupId, "consumerGroupId");
        Objects.requireNonNull(requestTimeout, "requestTimeout");
        Objects.requireNonNull(producerProperties, "producerProperties"); Objects.requireNonNull(consumerProperties, "consumerProperties");
        if (requestTimeout.toMillis() < 100 || requestTimeout.compareTo(Duration.ofSeconds(10)) > 0) {
            throw new IllegalArgumentException("requestTimeout must be 100ms..10s within lease budget");
        }
        producerProperties = Map.copyOf(producerProperties); consumerProperties = Map.copyOf(consumerProperties);
        fixed(producerProperties, "bootstrap.servers", bootstrapServers);
        fixed(producerProperties, "client.id", producerClientId);
        fixed(producerProperties, "acks", "all"); fixed(producerProperties, "enable.idempotence", "true");
        fixed(producerProperties, "max.in.flight.requests.per.connection", "5");
        fixed(producerProperties, "request.timeout.ms", Long.toString(requestTimeout.toMillis()));
        fixed(producerProperties, "delivery.timeout.ms", Long.toString(requestTimeout.toMillis() * 2));
        fixed(producerProperties, "max.block.ms", Long.toString(requestTimeout.toMillis()));
        if (producerProperties.containsKey("transactional.id")) throw new IllegalArgumentException("outbox publisher does not use Kafka transactions");
        fixed(consumerProperties, "bootstrap.servers", bootstrapServers);
        fixed(consumerProperties, "group.id", consumerGroupId);
        fixed(consumerProperties, "enable.auto.commit", "false"); fixed(consumerProperties, "auto.offset.reset", "none");
        fixed(consumerProperties, "max.poll.records", "16");
        fixed(consumerProperties, "allow.auto.create.topics", "false");
        fixed(producerProperties, "key.serializer", "org.apache.kafka.common.serialization.StringSerializer");
        fixed(producerProperties, "value.serializer", "org.apache.kafka.common.serialization.ByteArraySerializer");
        fixed(consumerProperties, "key.deserializer", "org.apache.kafka.common.serialization.StringDeserializer");
        fixed(consumerProperties, "value.deserializer", "org.apache.kafka.common.serialization.ByteArrayDeserializer");
    }

    private static void requireText(String value, String name) {
        if (value == null || value.isBlank()) throw new IllegalArgumentException(name + " must not be blank");
    }

    private static void fixed(Map<String, Object> properties, String name, String expected) {
        if (properties.containsKey(name) && !expected.equals(String.valueOf(properties.get(name)))) {
            throw new IllegalArgumentException("Kafka reliability setting conflict: " + name);
        }
    }
}
