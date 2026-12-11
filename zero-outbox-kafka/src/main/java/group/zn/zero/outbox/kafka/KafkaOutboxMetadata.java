package group.zn.zero.outbox.kafka;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import org.apache.kafka.clients.admin.AdminClient;

/** 启动前确认显式 topic 存在；避免 worker 因配置问题逐条耗尽 outbox。 @author zn */
final class KafkaOutboxMetadata {
    private KafkaOutboxMetadata() { }
    static void verifyTopic(KafkaOutboxSettings settings, Map<String, Object> overrides) {
        Map<String, Object> properties = new HashMap<>(overrides);
        properties.put("bootstrap.servers", settings.bootstrapServers());
        properties.put("request.timeout.ms", Math.toIntExact(settings.requestTimeout().toMillis()));
        properties.put("default.api.timeout.ms", Math.toIntExact(settings.requestTimeout().toMillis()));
        AdminClient admin = AdminClient.create(properties);
        try {
            admin.describeTopics(List.of(settings.topic())).allTopicNames()
                    .get(settings.requestTimeout().toMillis(), TimeUnit.MILLISECONDS);
            var resource = new org.apache.kafka.common.config.ConfigResource(org.apache.kafka.common.config.ConfigResource.Type.TOPIC, settings.topic());
            var configuration = admin.describeConfigs(List.of(resource)).all()
                    .get(settings.requestTimeout().toMillis(), TimeUnit.MILLISECONDS).get(resource);
            if (!"delete".equals(configuration.get("cleanup.policy").value())) {
                throw new group.zn.zero.game.persistence.OutboxDispatcher.ProviderUnavailableException("wallet topic cleanup.policy must be delete");
            }
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
            throw new group.zn.zero.game.persistence.OutboxDispatcher.ProviderUnavailableException("Kafka topic verification interrupted");
        } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException unavailable) {
            throw new group.zn.zero.game.persistence.OutboxDispatcher.ProviderUnavailableException("Kafka topic unavailable or unauthorized");
        } finally {
            admin.close(java.time.Duration.ofSeconds(5));
        }
    }
}
