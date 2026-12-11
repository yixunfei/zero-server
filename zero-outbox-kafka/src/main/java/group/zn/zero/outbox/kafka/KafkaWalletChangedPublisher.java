package group.zn.zero.outbox.kafka;

import group.zn.zero.game.persistence.BrokerReceipt;
import group.zn.zero.game.persistence.OutboxPublisher;
import group.zn.zero.game.persistence.WalletChangedEvent;
import java.util.Properties;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.Objects;
import org.apache.kafka.clients.producer.KafkaProducer;
import org.apache.kafka.clients.producer.Producer;
import org.apache.kafka.clients.producer.ProducerConfig;
import org.apache.kafka.clients.producer.ProducerRecord;
import org.apache.kafka.clients.producer.RecordMetadata;
import org.apache.kafka.common.serialization.ByteArraySerializer;
import org.apache.kafka.common.serialization.StringSerializer;

/** Kafka WalletChanged producer；producer ack 只代表 broker 追加确认。 @author zn */
public final class KafkaWalletChangedPublisher implements OutboxPublisher {
    /** Kafka producer；线程安全。 */
    private final Producer<String, byte[]> producer;
    /** 固定 topic。 */
    private final String topic;
    /** 可信来源必须与 producer 配置一致。 */
    private final String expectedSourceId;
    /** 事件 JSON 编解码器。 */
    private final WalletChangedEventCodec codec;

    /** 创建启用 Kafka producer 幂等与 all ack 的发布器。 */
    public KafkaWalletChangedPublisher(KafkaOutboxSettings settings) {
        Objects.requireNonNull(settings, "settings");
        KafkaOutboxMetadata.verifyTopic(settings, settings.producerProperties());
        topic = settings.topic(); codec = new WalletChangedEventCodec();
        expectedSourceId = settings.expectedSourceId();
        producer = new KafkaProducer<>(producerProperties(settings));
    }

    /** 发送稳定 eventId；key 按 sourceId+aggregateId 保留账户分区局部性。 */
    @Override
    public CompletionStage<BrokerReceipt> publish(WalletChangedEvent event) {
        Objects.requireNonNull(event, "event");
        CompletableFuture<BrokerReceipt> result = new CompletableFuture<>();
        try {
            if (!expectedSourceId.equals(event.sourceId())) {
                throw new group.zn.zero.game.persistence.OutboxDispatcher.ProviderUnavailableException("outbox source configuration mismatch");
            }
            producer.send(new ProducerRecord<>(topic, event.kafkaKey(), codec.encode(event)),
                    (metadata, failure) -> complete(result, metadata, failure));
        } catch (RuntimeException failure) {
            result.completeExceptionally(classify(failure));
        }
        return result;
    }

    /** 关闭 producer 并等待已提交回调；调用方提供生命周期边界。 */
    @Override
    public void close() {
        producer.close(java.time.Duration.ofSeconds(10));
    }

    private void complete(CompletableFuture<BrokerReceipt> result, RecordMetadata metadata, Exception failure) {
        if (failure != null) {
            result.completeExceptionally(classify(failure));
        } else {
            result.complete(new BrokerReceipt(metadata.topic(), metadata.partition(), metadata.offset()));
        }
    }

    private Properties producerProperties(KafkaOutboxSettings settings) {
        Properties properties = new Properties();
        properties.putAll(settings.producerProperties());
        properties.put(ProducerConfig.BOOTSTRAP_SERVERS_CONFIG, settings.bootstrapServers());
        properties.put(ProducerConfig.CLIENT_ID_CONFIG, settings.producerClientId());
        properties.put(ProducerConfig.KEY_SERIALIZER_CLASS_CONFIG, StringSerializer.class.getName());
        properties.put(ProducerConfig.VALUE_SERIALIZER_CLASS_CONFIG, ByteArraySerializer.class.getName());
        properties.put(ProducerConfig.ACKS_CONFIG, "all");
        properties.put(ProducerConfig.ENABLE_IDEMPOTENCE_CONFIG, "true");
        properties.put(ProducerConfig.MAX_IN_FLIGHT_REQUESTS_PER_CONNECTION, 5);
        properties.put(ProducerConfig.REQUEST_TIMEOUT_MS_CONFIG, Math.toIntExact(settings.requestTimeout().toMillis()));
        properties.put(ProducerConfig.DELIVERY_TIMEOUT_MS_CONFIG, Math.toIntExact(settings.requestTimeout().toMillis() * 2));
        properties.put(ProducerConfig.MAX_BLOCK_MS_CONFIG, Math.toIntExact(settings.requestTimeout().toMillis()));
        properties.put(ProducerConfig.LINGER_MS_CONFIG, 0);
        properties.put(ProducerConfig.ACKS_CONFIG, "all");
        properties.put(ProducerConfig.ENABLE_IDEMPOTENCE_CONFIG, "true");
        properties.put(ProducerConfig.MAX_IN_FLIGHT_REQUESTS_PER_CONNECTION, 5);
        return properties;
    }

    private RuntimeException classify(Exception failure) {
        if (failure instanceof org.apache.kafka.common.errors.RecordTooLargeException
                || failure instanceof org.apache.kafka.common.errors.SerializationException) {
            return new group.zn.zero.game.persistence.OutboxDispatcher.PermanentPublishException("Kafka record cannot be serialized or accepted");
        }
        if (failure instanceof org.apache.kafka.common.errors.TimeoutException) {
            return new group.zn.zero.game.persistence.OutboxDispatcher.UnknownPublishResultException("Kafka acknowledgement timed out");
        }
        if (failure instanceof org.apache.kafka.common.errors.AuthenticationException
                || failure instanceof org.apache.kafka.common.errors.AuthorizationException
                || failure instanceof org.apache.kafka.common.errors.InvalidTopicException
                || failure instanceof org.apache.kafka.common.config.ConfigException) {
            return new group.zn.zero.game.persistence.OutboxDispatcher.ProviderUnavailableException("Kafka provider configuration failed");
        }
        return failure instanceof RuntimeException runtime ? runtime : new IllegalStateException("Kafka publish failed", failure);
    }
}
